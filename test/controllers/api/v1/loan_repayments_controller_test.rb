require "test_helper"

module Api
  module V1
    class LoanRepaymentsControllerTest < ActionDispatch::IntegrationTest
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
        guest.get api_v1_loan_repayments_url, as: :json
        guest.assert_response :unauthorized
      end

      test "admin can list all non-deleted loan repayments" do
        @admin.get api_v1_loan_repayments_url, headers: @admin_headers, as: :json
        @admin.assert_response :ok
        data = @admin.response.parsed_body["data"]
        assert data.is_a?(Array)
        assert_not_empty data
      end

      test "member sees only their own loan repayments" do
        @member.get api_v1_loan_repayments_url, headers: @member_headers, as: :json
        @member.assert_response :ok
        data = @member.response.parsed_body["data"]
        assert data.is_a?(Array)
        assert_equal 1, data.length
        assert data.all? { |r| r["loan_id"] == loans(:one).id }
      end

      test "admin can create a loan repayment" do
<<<<<<< HEAD
        assert_difference -> { LoanRepayment.count }, 1 do
          @admin.post api_v1_loan_repayments_url,
                      params: { loan_id: loans(:one).id, amount: 25 },
=======
<<<<<<< HEAD
        member = members(:one)
        loan = Loan.create!(member: member, amount: 70.00)
        assert_difference -> { LoanRepayment.count }, 1 do
          @admin.post api_v1_loan_repayments_url,
                      params: { loan_id: loan.id, principal_amount: 25, interest_amount: 5 },
=======
        assert_difference -> { LoanRepayment.count }, 1 do
          @admin.post api_v1_loan_repayments_url,
                      params: { loan_id: loans(:one).id, amount: 25 },
>>>>>>> origin/main
>>>>>>> origin/main
                      headers: @admin_headers, as: :json
        end
        @admin.assert_response :created
      end

      test "member cannot create a loan repayment (403)" do
        assert_no_difference -> { LoanRepayment.count } do
          @member.post api_v1_loan_repayments_url,
                       params: { loan_id: loans(:one).id, amount: 25 },
                       headers: @member_headers, as: :json
        end
        @member.assert_response :forbidden
      end

      test "show returns a loan repayment by public_id" do
        repayment = loan_repayments(:one)
        @admin.get api_v1_loan_repayment_url(repayment.public_id), headers: @admin_headers, as: :json
        @admin.assert_response :ok
        assert_equal repayment.public_id, @admin.response.parsed_body["data"]["public_id"]
      end
    end
  end
end
