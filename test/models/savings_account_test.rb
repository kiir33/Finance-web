require "test_helper"

class SavingsAccountTest < ActiveSupport::TestCase
  test "balance sums deposits and subtracts withdrawals" do
    account = savings_accounts(:one)

    assert_equal BigDecimal("100"), account.balance
  end

  test "can_withdraw? is true within balance" do
    account = savings_accounts(:one)

    assert account.can_withdraw?(50)
    assert account.can_withdraw?(100)
  end

  test "can_withdraw? is false above balance" do
    account = savings_accounts(:one)

    assert_not account.can_withdraw?(150)
  end

  test "can_withdraw? is false for nil amount" do
    account = savings_accounts(:one)

    assert_not account.can_withdraw?(nil)
  end
end
