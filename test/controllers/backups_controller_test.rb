require "test_helper"

class BackupsControllerTest < ActionDispatch::IntegrationTest
  setup do
    post session_url, params: { email: "admin@example.com", password: "password123" }
  end

  test "index renders for a signed-in admin" do
    get backups_url
    assert_response :success
    assert_select "h1", text: "Backup / Restore"
  end

  test "index lists no backups when none exist" do
    get backups_url
    assert_response :success
    assert_select "p", text: /No backups yet/
  end

  test "redirects to login when not signed in" do
    delete destroy_session_url
    get backups_url
    assert_redirected_to new_session_url
  end

  test "member cannot access backups" do
    delete destroy_session_url
    post session_url, params: { email: "member@example.com", password: "password123" }

    get backups_url
    assert_redirected_to root_path
  end

  test "create action requires admin" do
    delete destroy_session_url
    post session_url, params: { email: "member@example.com", password: "password123" }

    post backups_url
    assert_redirected_to root_path
  end
end
