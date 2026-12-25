require "test_helper"

module Api
  module V1
    class MembersControllerTest < ActionDispatch::IntegrationTest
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
        guest.get api_v1_members_url, as: :json
        guest.assert_response :unauthorized
      end

      test "admin can list all non-deleted members" do
        @admin.get api_v1_members_url, headers: @admin_headers, as: :json
        @admin.assert_response :ok
        data = @admin.response.parsed_body["data"]
        assert data.is_a?(Array)
        assert_not_empty data
      end

      test "member sees only their own member record" do
        @member.get api_v1_members_url, headers: @member_headers, as: :json
        @member.assert_response :ok
        data = @member.response.parsed_body["data"]
        assert data.is_a?(Array)
        assert data.all? { |m| m["user_id"] == users(:member).id }
      end

      test "admin can create a member" do
        assert_difference -> { Member.count }, 1 do
          @admin.post api_v1_members_url,
                      params: { member_id: "801", name: "API Member", phone_number: "555-0001", address: "1 Main St", user_id: users(:member).id },
                      headers: @admin_headers, as: :json
        end
        @admin.assert_response :created
      end

      test "member cannot create a member (403)" do
        assert_no_difference -> { Member.count } do
          @member.post api_v1_members_url,
                       params: { member_id: "802", name: "Member Write", phone_number: "555-0002", address: "2 Main St", user_id: users(:member).id },
                       headers: @member_headers, as: :json
        end
        @member.assert_response :forbidden
      end

      test "show returns a member by public_id" do
        member = members(:one)
        @admin.get api_v1_member_url(member.public_id), headers: @admin_headers, as: :json
        @admin.assert_response :ok
        assert_equal member.public_id, @admin.response.parsed_body["data"]["public_id"]
      end

      test "member can only see their own member record" do
        own_member = members(:one)   # linked to users(:member)
        @member.get api_v1_member_url(own_member.public_id), headers: @member_headers, as: :json
        @member.assert_response :ok

        other_member = members(:two) # linked to users(:member_two)
        @member.get api_v1_member_url(other_member.public_id), headers: @member_headers, as: :json
        @member.assert_response :not_found
      end

      test "admin can update a member" do
        member = members(:one)
        @admin.patch api_v1_member_url(member.public_id),
                     params: { name: "Updated Name", lock_version: member.lock_version },
                     headers: @admin_headers, as: :json
        @admin.assert_response :ok
        assert_equal "Updated Name", member.reload.name
      end

      test "member cannot update a member (403)" do
        member = members(:one)
        @member.patch api_v1_member_url(member.public_id),
                      params: { name: "Member Update Attempt" },
                      headers: @member_headers, as: :json
        @member.assert_response :forbidden
      end

      test "admin 409 on stale lock_version update" do
        member = members(:one)
        @admin.patch api_v1_member_url(member.public_id),
                     params: { name: "Stale Update", lock_version: 999 },
                     headers: @admin_headers, as: :json
        @admin.assert_response :conflict
        body = @admin.response.parsed_body
        assert_equal "conflict", body["error"]["code"]
        assert body["error"]["current_data"].present?
      end

      test "admin force_update bypasses stale lock_version" do
        member = members(:one)
        @admin.patch api_v1_member_url(member.public_id),
                     params: { name: "Force Updated", lock_version: 999, force_update: "true" },
                     headers: @admin_headers, as: :json
        @admin.assert_response :ok
        assert_equal "Force Updated", member.reload.name
      end

      test "admin soft-deletes a member" do
        member = members(:two)
        assert_difference -> { Member.where(deleted_at: nil).count }, -1 do
          @admin.delete api_v1_member_url(member.public_id), headers: @admin_headers, as: :json
        end
        @admin.assert_response :ok
        assert member.reload.deleted_at.present?
      end

      test "member cannot delete a member (403)" do
        member = members(:two)
        assert_no_difference -> { Member.count } do
          @member.delete api_v1_member_url(member.public_id), headers: @member_headers, as: :json
        end
        @member.assert_response :forbidden
      end
    end
  end
end
