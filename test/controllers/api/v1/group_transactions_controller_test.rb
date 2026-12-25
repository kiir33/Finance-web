require "test_helper"

module Api
  module V1
    class GroupTransactionsControllerTest < ActionDispatch::IntegrationTest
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
        guest.get api_v1_group_transactions_url, as: :json
        guest.assert_response :unauthorized
      end

      test "admin can list all non-deleted group transactions" do
        @admin.get api_v1_group_transactions_url, headers: @admin_headers, as: :json
        @admin.assert_response :ok
        data = @admin.response.parsed_body["data"]
        assert data.is_a?(Array)
        assert_not_empty data
      end

      test "member can read group transactions (group treasury is visible to members)" do
        @member.get api_v1_group_transactions_url, headers: @member_headers, as: :json
        @member.assert_response :ok
        data = @member.response.parsed_body["data"]
        assert data.is_a?(Array)
        assert_not_empty data
      end

      test "admin can create a group transaction" do
        assert_difference -> { GroupTransaction.count }, 1 do
          @admin.post api_v1_group_transactions_url,
                      params: { group_account_id: group_accounts(:one).id, amount: 100, transaction_type: "deposit" },
                      headers: @admin_headers, as: :json
        end
        @admin.assert_response :created
      end

      test "member cannot create a group transaction (403)" do
        assert_no_difference -> { GroupTransaction.count } do
          @member.post api_v1_group_transactions_url,
                       params: { group_account_id: group_accounts(:one).id, amount: 100, transaction_type: "deposit" },
                       headers: @member_headers, as: :json
        end
        @member.assert_response :forbidden
      end

      test "show returns a group transaction by public_id" do
        tx = group_transactions(:one)
        @admin.get api_v1_group_transaction_url(tx.public_id), headers: @admin_headers, as: :json
        @admin.assert_response :ok
        assert_equal tx.public_id, @admin.response.parsed_body["data"]["public_id"]
      end
    end
  end
end
