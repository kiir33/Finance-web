require "test_helper"

class SavingsTransactionTest < ActiveSupport::TestCase
  test "balance sums deposits and subtracts withdrawals" do
    account = savings_accounts(:one)

    assert_equal BigDecimal("100"), account.balance
  end

  test "withdrawal cannot exceed current balance" do
    account = savings_accounts(:one) # balance is 100

    within = SavingsTransaction.new(savings_account: account, amount: 50, transaction_type: "withdrawal")
    assert within.valid?

    over = SavingsTransaction.new(savings_account: account, amount: 150, transaction_type: "withdrawal")
    assert_not over.valid?
    assert_includes over.errors[:amount].first, "cannot exceed"

    deposit = SavingsTransaction.new(savings_account: account, amount: 1000, transaction_type: "deposit")
    assert deposit.valid?
  end
end
