require "test_helper"

class LoanTest < ActiveSupport::TestCase
  test "requires a member" do
    loan = Loan.new
    assert_not loan.valid?
    assert_includes loan.errors[:member], "must exist"
  end

  test "generates a public_id before create" do
    loan = Loan.create!(member: members(:one))
    assert loan.public_id.present?
  end

  test "amount must be greater than zero when set" do
    loan = Loan.new(member: members(:one), amount: 0)
    assert_not loan.valid?
    assert_includes loan.errors[:amount], "must be greater than 0"

    loan.amount = -10
    assert_not loan.valid?
    assert_includes loan.errors[:amount], "must be greater than 0"
  end

  test "interest rate must be greater than zero when set" do
    loan = Loan.new(member: members(:one), interest_rate: 0)
    assert_not loan.valid?
    assert_includes loan.errors[:interest_rate], "must be greater than 0"

    loan.interest_rate = -5
    assert_not loan.valid?
    assert_includes loan.errors[:interest_rate], "must be greater than 0"
  end

  test "tenure months must be greater than zero when set" do
    loan = Loan.new(member: members(:one), tenure_months: 0)
    assert_not loan.valid?
    assert_includes loan.errors[:tenure_months], "must be greater than 0"

    loan.tenure_months = -12
    assert_not loan.valid?
    assert_includes loan.errors[:tenure_months], "must be greater than 0"
  end

  test "loan amount within 80 percent savings cap is valid" do
    loan = Loan.new(member: members(:one), amount: 80)
    assert loan.valid?
  end

  test "loan amount exceeding 80 percent savings cap is invalid" do
    loan = Loan.new(member: members(:one), amount: 100)
    assert_not loan.valid?
    assert_match /cannot exceed/, loan.errors[:amount].first
  end

  test "savings cap is fetched from SystemConfig" do
    config = SystemConfig.find_by(config_key: "savings_cap_percentage")
    original_value = config.config_value

    begin
      config.update!(config_value: "50")

      within_cap = Loan.new(member: members(:one), amount: 45)
      assert within_cap.valid?, "expected 45 to be valid with a 50% cap"

      over_cap = Loan.new(member: members(:one), amount: 60)
      assert_not over_cap.valid?, "expected 60 to be invalid with a 50% cap"
    ensure
      config.update!(config_value: original_value)
    end
  end
end
