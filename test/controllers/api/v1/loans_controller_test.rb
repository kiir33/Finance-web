require "test_helper"

module Api
  module V1
    class LoansControllerTest < ActionDispatch::IntegrationTest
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
        guest.get api_v1_loans_url, as: :json
        guest.assert_response :unauthorized
      end

      test "admin can list all non-deleted loans" do
        @admin.get api_v1_loans_url, headers: @admin_headers, as: :json
        @admin.assert_response :ok
        data = @admin.response.parsed_body["data"]
        assert data.is_a?(Array)
        assert_not_empty data
      end

      test "member sees only their own loans" do
        @member.get api_v1_loans_url, headers: @member_headers, as: :json
        @member.assert_response :ok
        data = @member.response.parsed_body["data"]
        assert data.is_a?(Array)
        assert_equal 1, data.length
        assert data.all? { |l| l["member_id"] == members(:one).id }
      end

      test "admin can create a loan" do
        assert_difference -> { Loan.count }, 1 do
          @admin.post api_v1_loans_url,
                      params: { member_id: members(:one).id },
                      headers: @admin_headers, as: :json
        end
        @admin.assert_response :created
      end

      test "member cannot create a loan (403)" do
        assert_no_difference -> { Loan.count } do
          @member.post api_v1_loans_url,
                       params: { member_id: members(:one).id },
                       headers: @member_headers, as: :json
        end
        @member.assert_response :forbidden
      end

      test "show returns a loan by public_id" do
        loan = loans(:one)
        @admin.get api_v1_loan_url(loan.public_id), headers: @admin_headers, as: :json
        @admin.assert_response :ok
        assert_equal loan.public_id, @admin.response.parsed_body["data"]["public_id"]
      end

      test "admin can update a loan" do
        loan = loans(:one)
        @admin.patch api_v1_loan_url(loan.public_id),
                     params: { lock_version: loan.lock_version },
                     headers: @admin_headers, as: :json
        @admin.assert_response :ok
      end

      test "member cannot update a loan (403)" do
        loan = loans(:one)
        @member.patch api_v1_loan_url(loan.public_id),
                      params: { lock_version: loan.lock_version },
                      headers: @member_headers, as: :json
        @member.assert_response :forbidden
      end

      test "admin 409 on stale lock_version update" do
        loan = loans(:one)
        @admin.patch api_v1_loan_url(loan.public_id),
                     params: { lock_version: 999 },
                     headers: @admin_headers, as: :json
        @admin.assert_response :conflict
        body = @admin.response.parsed_body
        assert_equal "conflict", body["error"]["code"]
        assert body["error"]["current_data"].present?
      end

      test "admin force_update bypasses stale lock_version" do
        loan = loans(:one)
        @admin.patch api_v1_loan_url(loan.public_id),
                     params: { member_id: members(:one).id, lock_version: 999, force_update: "true" },
                     headers: @admin_headers, as: :json
        @admin.assert_response :ok
      end

      test "admin soft-deletes a loan" do
        loan = loans(:two)
        assert_difference -> { Loan.where(deleted_at: nil).count }, -1 do
          @admin.delete api_v1_loan_url(loan.public_id), headers: @admin_headers, as: :json
        end
        @admin.assert_response :ok
        assert loan.reload.deleted_at.present?
      end

      test "member cannot delete a loan (403)" do
        loan = loans(:one)
        assert_no_difference -> { Loan.count } do
          @member.delete api_v1_loan_url(loan.public_id), headers: @member_headers, as: :json
        end
        @member.assert_response :forbidden
      end
    end
  end
end
