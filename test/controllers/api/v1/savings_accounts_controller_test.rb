require "test_helper"

module Api
  module V1
    class SavingsAccountsControllerTest < ActionDispatch::IntegrationTest
      setup do
        @admin = open_session
        @admin.post api_v1_auth_login_url,
                    params: { email: "admin@example.com", password: "password123" }, as: :json
        @admin_headers = { "Authorization" => "Bearer #{@admin.response.parsed_body["data"]["token"]}" }

        @member = open_session
        @member.post api_v1_auth_login_url,
                     params: { email: "member@example.com", password: "password123" }, as: :json
        @member_headers = { "Authorization" => "Bearer #{@member.response.parsed_body["data"]["token"]}" }
      end

      test "index requires authentication" do
        guest = open_session
        guest.get api_v1_savings_accounts_url, as: :json
        guest.assert_response :unauthorized
      end

      test "admin can list all non-deleted savings accounts" do
        @admin.get api_v1_savings_accounts_url, headers: @admin_headers, as: :json
        @admin.assert_response :ok
        data = @admin.response.parsed_body["data"]
        assert data.is_a?(Array)
        assert_not_empty data
      end

      test "member sees only their own savings accounts" do
        @member.get api_v1_savings_accounts_url, headers: @member_headers, as: :json
        @member.assert_response :ok
        data = @member.response.parsed_body["data"]
        assert data.is_a?(Array)
        assert_equal 1, data.length
        assert data.all? { |a| a["member_id"] == members(:one).id }
      end

      test "admin can create a savings account" do
        assert_difference -> { SavingsAccount.count }, 1 do
          @admin.post api_v1_savings_accounts_url,
                      params: { member_id: members(:one).id },
                      headers: @admin_headers, as: :json
        end
        @admin.assert_response :created
      end

      test "member cannot create a savings account (403)" do
        assert_no_difference -> { SavingsAccount.count } do
          @member.post api_v1_savings_accounts_url,
                       params: { member_id: members(:one).id },
                       headers: @member_headers, as: :json
        end
        @member.assert_response :forbidden
      end

      test "show returns a savings account by public_id" do
        account = savings_accounts(:one)
        @admin.get api_v1_savings_account_url(account.public_id), headers: @admin_headers, as: :json
        @admin.assert_response :ok
        assert_equal account.public_id, @admin.response.parsed_body["data"]["public_id"]
      end

      test "admin can update a savings account" do
        account = savings_accounts(:one)
        @admin.patch api_v1_savings_account_url(account.public_id),
                     params: { lock_version: account.lock_version },
                     headers: @admin_headers, as: :json
        @admin.assert_response :ok
      end

      test "member cannot update a savings account (403)" do
        account = savings_accounts(:one)
        @member.patch api_v1_savings_account_url(account.public_id),
                      params: { lock_version: account.lock_version },
                      headers: @member_headers, as: :json
        @member.assert_response :forbidden
      end

      test "admin 409 on stale lock_version update" do
        account = savings_accounts(:one)
        @admin.patch api_v1_savings_account_url(account.public_id),
                     params: { lock_version: 999 },
                     headers: @admin_headers, as: :json
        @admin.assert_response :conflict
        body = @admin.response.parsed_body
        assert_equal "conflict", body["error"]["code"]
        assert body["error"]["current_data"].present?
      end

      test "admin force_update bypasses stale lock_version" do
        account = savings_accounts(:one)
        @admin.patch api_v1_savings_account_url(account.public_id),
                     params: { member_id: members(:one).id, lock_version: 999, force_update: "true" },
                     headers: @admin_headers, as: :json
        @admin.assert_response :ok
      end

      test "admin soft-deletes a savings account" do
        account = savings_accounts(:two)
        assert_difference -> { SavingsAccount.where(deleted_at: nil).count }, -1 do
          @admin.delete api_v1_savings_account_url(account.public_id), headers: @admin_headers, as: :json
        end
        @admin.assert_response :ok
        assert account.reload.deleted_at.present?
      end

      test "member cannot delete a savings account (403)" do
        account = savings_accounts(:one)
        assert_no_difference -> { SavingsAccount.count } do
          @member.delete api_v1_savings_account_url(account.public_id), headers: @member_headers, as: :json
        end
        @member.assert_response :forbidden
      end
    end
  end
end
