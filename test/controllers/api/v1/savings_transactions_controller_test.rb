require "test_helper"

module Api
  module V1
    class SavingsTransactionsControllerTest < ActionDispatch::IntegrationTest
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
        guest.get api_v1_savings_transactions_url, as: :json
        guest.assert_response :unauthorized
      end

      test "admin can list all non-deleted savings transactions" do
        @admin.get api_v1_savings_transactions_url, headers: @admin_headers, as: :json
        @admin.assert_response :ok
        data = @admin.response.parsed_body["data"]
        assert data.is_a?(Array)
        assert_not_empty data
      end

      test "member sees only their own savings transactions" do
        @member.get api_v1_savings_transactions_url, headers: @member_headers, as: :json
        @member.assert_response :ok
        data = @member.response.parsed_body["data"]
        assert data.is_a?(Array)
        assert_equal 1, data.length
        assert data.all? { |t| t["savings_account_id"] == savings_accounts(:one).id }
      end

      test "admin can create a savings transaction" do
        assert_difference -> { SavingsTransaction.count }, 1 do
          @admin.post api_v1_savings_transactions_url,
                      params: { savings_account_id: savings_accounts(:one).id, amount: 50, transaction_type: "deposit" },
                      headers: @admin_headers, as: :json
        end
        @admin.assert_response :created
      end

      test "member cannot create a savings transaction (403)" do
        assert_no_difference -> { SavingsTransaction.count } do
          @member.post api_v1_savings_transactions_url,
                       params: { savings_account_id: savings_accounts(:one).id, amount: 50, transaction_type: "deposit" },
                       headers: @member_headers, as: :json
        end
        @member.assert_response :forbidden
      end

      test "show returns a savings transaction by public_id" do
        tx = savings_transactions(:one)
        @admin.get api_v1_savings_transaction_url(tx.public_id), headers: @admin_headers, as: :json
        @admin.assert_response :ok
        assert_equal tx.public_id, @admin.response.parsed_body["data"]["public_id"]
      end
    end
  end
end
