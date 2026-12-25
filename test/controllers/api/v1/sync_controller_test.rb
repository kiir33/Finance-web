require "test_helper"

module Api
  module V1
    class SyncControllerTest < ActionDispatch::IntegrationTest
      setup do
        @admin = users(:admin)
        post api_v1_auth_login_url, params: { email: "admin@example.com", password: "password123" }, as: :json
        @token = response.parsed_body["data"]["token"]
        @headers = { "Authorization" => "Bearer #{@token}" }
      end

      test "download requires authentication" do
        # open_session gives a fresh client without the login cookie from setup
        guest = open_session
        guest.get api_v1_sync_url, as: :json
        guest.assert_response :unauthorized
      end

      test "download returns delta since a timestamp" do
        member = Member.create!(member_id: "901", name: "Sync Member", user: users(:member))

        get api_v1_sync_url, params: { since: "1970-01-01T00:00:00Z" }, headers: @headers, as: :json
        assert_response :ok
        changes = response.parsed_body["data"]["changes"]
        assert changes.any? { |c| c["record_type"] == "member" && c["public_id"] == member.public_id }
      end

      test "upload applies a create change and returns public_id mapping" do
        temp_id = "temp-member-903"
        post api_v1_sync_url,
             params: { device_id: "device-1",
                       changes: [ { record_type: "member", op: "create", local_temp_id: temp_id,
                                    payload: { member_id: "903", name: "Upload Member", user_id: users(:member).id } } ] },
             headers: @headers, as: :json
        assert_response :ok
        mappings = response.parsed_body["data"]["mappings"]
        assert mappings.any? { |m| m["local_temp_id"] == temp_id && m["public_id"].present? }
        assert Member.find_by(member_id: "903")
      end

      test "upload detects lock_version conflict and returns 409" do
        member = Member.create!(member_id: "904", name: "Conflict Member", user: users(:member))
        original_version = member.lock_version
        member.increment!(:lock_version)

        post api_v1_sync_url,
             params: { device_id: "device-1",
                       changes: [ { record_type: "member", op: "update", public_id: member.public_id,
                                    payload: { name: "Changed", lock_version: original_version } } ] },
             headers: @headers, as: :json
        assert_response :conflict
        assert_equal "conflict", response.parsed_body["error"]["code"]
      end

      test "soft delete produces a tombstone in download" do
        member = Member.create!(member_id: "905", name: "Tombstone Member", user: users(:member))

        get api_v1_sync_url, params: { since: "1970-01-01T00:00:00Z" }, headers: @headers, as: :json
        create_change = response.parsed_body["data"]["changes"].find { |c| c["public_id"] == member.public_id }
        assert_not create_change["deleted"]

        member.update!(deleted_at: Time.current)
        get api_v1_sync_url, params: { since: "1970-01-01T00:00:00Z" }, headers: @headers, as: :json
        delete_change = response.parsed_body["data"]["changes"].find { |c| c["public_id"] == member.public_id && c["deleted"] }
        assert delete_change, "expected a tombstone for the soft-deleted member"
      end

      test "download excludes changes older than since" do
        member = Member.create!(member_id: "902", name: "Old Member", user: users(:member))
        future = 1.day.from_now.iso8601
        get api_v1_sync_url, params: { since: future }, headers: @headers, as: :json
        assert_response :ok
        changes = response.parsed_body["data"]["changes"]
        assert changes.none? { |c| c["public_id"] == member.public_id }
      end

      test "member system_config upload is forbidden with 403" do
        post api_v1_auth_login_url, params: { email: "member@example.com", password: "password123" }, as: :json
        member_token = response.parsed_body["data"]["token"]
        member_headers = { "Authorization" => "Bearer #{member_token}" }

        post api_v1_sync_url,
             params: { device_id: "device-1",
                       changes: [ { record_type: "system_config", op: "create",
                                    payload: { config_key: "test_key", config_value: "test", config_type: "savings", description: "x" } } ] },
             headers: member_headers, as: :json
        assert_response :forbidden
        assert_equal "forbidden", response.parsed_body["error"]["code"]
      end

      test "batch upload rolls back earlier changes on conflict" do
        member_a = Member.create!(member_id: "906", name: "Member A", user: users(:member))
        member_b = Member.create!(member_id: "907", name: "Member B", user: users(:member))
        original_b_version = member_b.lock_version
        member_b.increment!(:lock_version)

        post api_v1_sync_url,
             params: { device_id: "device-1",
                       changes: [
                         { record_type: "member", op: "update", public_id: member_a.public_id,
                           payload: { name: "Changed A", lock_version: member_a.lock_version } },
                         { record_type: "member", op: "update", public_id: member_b.public_id,
                           payload: { name: "Changed B", lock_version: original_b_version } }
                       ] },
             headers: @headers, as: :json
        assert_response :conflict

        # Member A must be unchanged because the whole batch rolled back
        assert_equal "Member A", Member.find(member_a.id).name
      end

      test "upload applies a savings_transaction create change and returns public_id mapping" do
        member = Member.create!(member_id: "910", name: "ST Member", user: users(:member))
        account = SavingsAccount.create!(member: member)

        temp_id = "temp-st-910"
        post api_v1_sync_url,
             params: { device_id: "device-1",
                       changes: [ { record_type: "savings_transaction", op: "create", local_temp_id: temp_id,
                                    payload: { savings_account_id: account.id, amount: 100.00, transaction_type: "deposit" } } ] },
             headers: @headers, as: :json
        assert_response :ok
        mappings = response.parsed_body["data"]["mappings"]
        mapping = mappings.find { |m| m["local_temp_id"] == temp_id }
        assert mapping, "expected a mapping for the savings_transaction temp id"
        assert mapping["public_id"].present?
        assert SavingsTransaction.find_by(public_id: mapping["public_id"])
      end

      test "upload applies a savings_transaction update change" do
        member = Member.create!(member_id: "911", name: "ST Update Member", user: users(:member))
        account = SavingsAccount.create!(member: member)
        transaction = SavingsTransaction.create!(savings_account: account, amount: 50.00, transaction_type: "deposit")

        post api_v1_sync_url,
             params: { device_id: "device-1",
                       changes: [ { record_type: "savings_transaction", op: "update", public_id: transaction.public_id,
                                    payload: { amount: 75.00 } } ] },
             headers: @headers, as: :json
        assert_response :ok
        assert_equal 75.00, transaction.reload.amount
      end

      test "upload soft-deletes a savings_transaction" do
        member = Member.create!(member_id: "912", name: "ST Delete Member", user: users(:member))
        account = SavingsAccount.create!(member: member)
        transaction = SavingsTransaction.create!(savings_account: account, amount: 50.00, transaction_type: "deposit")

        post api_v1_sync_url,
             params: { device_id: "device-1",
                       changes: [ { record_type: "savings_transaction", op: "delete", public_id: transaction.public_id } ] },
             headers: @headers, as: :json
        assert_response :ok
        assert transaction.reload.deleted_at.present?
      end

      test "upload detects savings_transaction lock_version conflict and returns 409" do
        member = Member.create!(member_id: "913", name: "ST Conflict Member", user: users(:member))
        account = SavingsAccount.create!(member: member)
        transaction = SavingsTransaction.create!(savings_account: account, amount: 50.00, transaction_type: "deposit")
        original_version = transaction.lock_version
        transaction.increment!(:lock_version)

        post api_v1_sync_url,
             params: { device_id: "device-1",
                       changes: [ { record_type: "savings_transaction", op: "update", public_id: transaction.public_id,
                                    payload: { amount: 999.00, lock_version: original_version } } ] },
             headers: @headers, as: :json
        assert_response :conflict
        assert_equal "conflict", response.parsed_body["error"]["code"]
      end

      test "upload applies a loan_repayment create change and returns public_id mapping" do
        member = Member.create!(member_id: "920", name: "LR Member", user: users(:member))
        loan = Loan.create!(member: member)

        temp_id = "temp-lr-920"
        post api_v1_sync_url,
             params: { device_id: "device-1",
                       changes: [ { record_type: "loan_repayment", op: "create", local_temp_id: temp_id,
                                    payload: { loan_id: loan.id, amount: 25.00 } } ] },
             headers: @headers, as: :json
        assert_response :ok
        mappings = response.parsed_body["data"]["mappings"]
        mapping = mappings.find { |m| m["local_temp_id"] == temp_id }
        assert mapping, "expected a mapping for the loan_repayment temp id"
        assert mapping["public_id"].present?
        assert LoanRepayment.find_by(public_id: mapping["public_id"])
      end

      test "upload applies a loan_repayment update change" do
        member = Member.create!(member_id: "921", name: "LR Update Member", user: users(:member))
        loan = Loan.create!(member: member)
        repayment = LoanRepayment.create!(loan: loan, amount: 25.00)

        post api_v1_sync_url,
             params: { device_id: "device-1",
                       changes: [ { record_type: "loan_repayment", op: "update", public_id: repayment.public_id,
                                    payload: { amount: 40.00 } } ] },
             headers: @headers, as: :json
        assert_response :ok
        assert_equal 40.00, repayment.reload.amount
      end

      test "upload soft-deletes a loan_repayment" do
        member = Member.create!(member_id: "922", name: "LR Delete Member", user: users(:member))
        loan = Loan.create!(member: member)
        repayment = LoanRepayment.create!(loan: loan, amount: 25.00)

        post api_v1_sync_url,
             params: { device_id: "device-1",
                       changes: [ { record_type: "loan_repayment", op: "delete", public_id: repayment.public_id } ] },
             headers: @headers, as: :json
        assert_response :ok
        assert repayment.reload.deleted_at.present?
      end

      test "upload detects loan_repayment lock_version conflict and returns 409" do
        member = Member.create!(member_id: "923", name: "LR Conflict Member", user: users(:member))
        loan = Loan.create!(member: member)
        repayment = LoanRepayment.create!(loan: loan, amount: 25.00)
        original_version = repayment.lock_version
        repayment.increment!(:lock_version)

        post api_v1_sync_url,
             params: { device_id: "device-1",
                       changes: [ { record_type: "loan_repayment", op: "update", public_id: repayment.public_id,
                                    payload: { amount: 999.00, lock_version: original_version } } ] },
             headers: @headers, as: :json
        assert_response :conflict
        assert_equal "conflict", response.parsed_body["error"]["code"]
      end

      test "upload applies a group_transaction create change and returns public_id mapping" do
        group_account = GroupAccount.create!(cash_balance: 1000.00, bank_balance: 5000.00)

        temp_id = "temp-gt-930"
        post api_v1_sync_url,
             params: { device_id: "device-1",
                       changes: [ { record_type: "group_transaction", op: "create", local_temp_id: temp_id,
                                    payload: { group_account_id: group_account.id, amount: 100.00, transaction_type: "deposit" } } ] },
             headers: @headers, as: :json
        assert_response :ok
        mappings = response.parsed_body["data"]["mappings"]
        mapping = mappings.find { |m| m["local_temp_id"] == temp_id }
        assert mapping, "expected a mapping for the group_transaction temp id"
        assert mapping["public_id"].present?
        assert GroupTransaction.find_by(public_id: mapping["public_id"])
      end

      test "upload applies a group_transaction update change" do
        group_account = GroupAccount.create!(cash_balance: 1000.00, bank_balance: 5000.00)
        transaction = GroupTransaction.create!(group_account: group_account, amount: 100.00, transaction_type: "deposit")

        post api_v1_sync_url,
             params: { device_id: "device-1",
                       changes: [ { record_type: "group_transaction", op: "update", public_id: transaction.public_id,
                                    payload: { amount: 200.00 } } ] },
             headers: @headers, as: :json
        assert_response :ok
        assert_equal 200.00, transaction.reload.amount
      end

      test "upload soft-deletes a group_transaction" do
        group_account = GroupAccount.create!(cash_balance: 1000.00, bank_balance: 5000.00)
        transaction = GroupTransaction.create!(group_account: group_account, amount: 100.00, transaction_type: "deposit")

        post api_v1_sync_url,
             params: { device_id: "device-1",
                       changes: [ { record_type: "group_transaction", op: "delete", public_id: transaction.public_id } ] },
             headers: @headers, as: :json
        assert_response :ok
        assert transaction.reload.deleted_at.present?
      end

      test "upload detects group_transaction lock_version conflict and returns 409" do
        group_account = GroupAccount.create!(cash_balance: 1000.00, bank_balance: 5000.00)
        transaction = GroupTransaction.create!(group_account: group_account, amount: 100.00, transaction_type: "deposit")
        original_version = transaction.lock_version
        transaction.increment!(:lock_version)

        post api_v1_sync_url,
             params: { device_id: "device-1",
                       changes: [ { record_type: "group_transaction", op: "update", public_id: transaction.public_id,
                                    payload: { amount: 999.00, lock_version: original_version } } ] },
             headers: @headers, as: :json
        assert_response :conflict
        assert_equal "conflict", response.parsed_body["error"]["code"]
      end

      test "upload applies a group_account create change and returns public_id mapping" do
        temp_id = "temp-ga-940"
        post api_v1_sync_url,
             params: { device_id: "device-1",
                       changes: [ { record_type: "group_account", op: "create", local_temp_id: temp_id,
                                    payload: { cash_balance: 1000.00, bank_balance: 5000.00 } } ] },
             headers: @headers, as: :json
        assert_response :ok
        mappings = response.parsed_body["data"]["mappings"]
        mapping = mappings.find { |m| m["local_temp_id"] == temp_id }
        assert mapping, "expected a mapping for the group_account temp id"
        assert mapping["public_id"].present?
        assert GroupAccount.find_by(public_id: mapping["public_id"])
      end

      test "upload applies a group_account update change" do
        account = GroupAccount.create!(cash_balance: 1000.00, bank_balance: 5000.00)

        post api_v1_sync_url,
             params: { device_id: "device-1",
                       changes: [ { record_type: "group_account", op: "update", public_id: account.public_id,
                                    payload: { cash_balance: 2000.00 } } ] },
             headers: @headers, as: :json
        assert_response :ok
        assert_equal 2000.00, account.reload.cash_balance
      end

      test "upload soft-deletes a group_account" do
        account = GroupAccount.create!(cash_balance: 1000.00, bank_balance: 5000.00)

        post api_v1_sync_url,
             params: { device_id: "device-1",
                       changes: [ { record_type: "group_account", op: "delete", public_id: account.public_id } ] },
             headers: @headers, as: :json
        assert_response :ok
        assert account.reload.deleted_at.present?
      end

      test "upload detects group_account lock_version conflict and returns 409" do
        account = GroupAccount.create!(cash_balance: 1000.00, bank_balance: 5000.00)
        original_version = account.lock_version
        account.increment!(:lock_version)

        post api_v1_sync_url,
             params: { device_id: "device-1",
                       changes: [ { record_type: "group_account", op: "update", public_id: account.public_id,
                                    payload: { cash_balance: 9999.00, lock_version: original_version } } ] },
             headers: @headers, as: :json
        assert_response :conflict
        assert_equal "conflict", response.parsed_body["error"]["code"]
      end

      test "download defaults since to epoch when not provided" do
        old_change = SyncOutbox.create!(record_type: "member", record_id: "999", public_id: "old-public-id",
                                        changed_at: 2.years.ago, deleted: false)

        get api_v1_sync_url, headers: @headers, as: :json
        assert_response :ok
        changes = response.parsed_body["data"]["changes"]
        assert changes.any? { |c| c["public_id"] == old_change.public_id },
               "expected pre-existing change to be returned with default since=epoch"
      end

      test "download upserts sync_state last_synced_at per device_id" do
        get api_v1_sync_url, params: { since: "1970-01-01T00:00:00Z", device_id: "device-download-1" },
             headers: @headers, as: :json
        assert_response :ok
        sync_state = SyncState.find_by(device_id: "device-download-1")
        assert sync_state, "expected a sync_state row for the device"
        assert sync_state.last_synced_at.present?
        assert sync_state.last_synced_at > 1.minute.ago
      end

      test "download updates an existing sync_state last_synced_at" do
        SyncState.create!(device_id: "device-download-2", last_synced_at: 1.day.ago)

        get api_v1_sync_url, params: { since: "1970-01-01T00:00:00Z", device_id: "device-download-2" },
             headers: @headers, as: :json
        assert_response :ok
        assert SyncState.find_by(device_id: "device-download-2").last_synced_at > 1.minute.ago
      end
    end
  end
end
