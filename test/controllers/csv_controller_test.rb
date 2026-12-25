require "test_helper"

class CsvControllerTest < ActionDispatch::IntegrationTest
  setup do
    post session_url, params: { email: "admin@example.com", password: "password123" }
  end

  test "index renders for a signed-in admin" do
    get csv_url
    assert_response :success
    assert_select "h1", text: "CSV Import / Export"
  end

  test "redirects to login when not signed in" do
    delete destroy_session_url
    get csv_url
    assert_redirected_to new_session_url
  end

  test "member cannot access csv" do
    delete destroy_session_url
    post session_url, params: { email: "member@example.com", password: "password123" }

    get csv_url
    assert_redirected_to root_path
  end

  test "export members returns csv" do
    post csv_export_url, params: { resource: "members" }
    assert_response :success
    assert_equal "text/csv", response.media_type
    assert_includes response.content_type, "charset=utf-8"
    assert_includes response.body, "member_id"
    assert_includes response.body, "John Doe"
  end

  test "export loans returns csv with interest rate column" do
    post csv_export_url, params: { resource: "loans" }
    assert_response :success
    assert_includes response.body, "interest_rate"
    assert_includes response.body, "tenure_months"
  end

  test "rejects invalid export resource" do
    post csv_export_url, params: { resource: "not_a_resource" }
    assert_redirected_to csv_url
  end

  test "import form renders" do
    get csv_import_url
    assert_response :success
    assert_select "h1", text: "Import CSV"
  end

  test "import members from csv" do
    write_test_csv("members_import.csv", "member_id,name,phone_number,address\n201,Jane Smith,555-0001,1 Main St\n")
    uploaded = fixture_file_upload("members_import.csv", "text/csv")

    post csv_import_url, params: { resource: "members", file: uploaded }

    assert_redirected_to csv_import_url
    assert Member.where(member_id: "201").exists?
  end

  test "import loans from csv" do
    write_test_csv("loans_import.csv", "member_id,amount,interest_rate,tenure_months\n101,50.00,12.00,12\n")
    uploaded = fixture_file_upload("loans_import.csv", "text/csv")

    post csv_import_url, params: { resource: "loans", file: uploaded }

    assert_redirected_to csv_import_url
    assert Loan.where(member: members(:one), amount: 50.00).exists?
  end

  test "rejects invalid import resource" do
    write_test_csv("members_import.csv", "member_id,name\n201,Jane\n")
    uploaded = fixture_file_upload("members_import.csv", "text/csv")

    post csv_import_url, params: { resource: "not_a_resource", file: uploaded }
    assert_redirected_to csv_import_url
  end

  private

  def write_test_csv(filename, content)
    path = Rails.root.join("test", "fixtures", "files", filename)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end
end
