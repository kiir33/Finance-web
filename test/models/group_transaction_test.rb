require "test_helper"

class GroupTransactionTest < ActiveSupport::TestCase
  test "treasury balance cannot go negative on withdrawal" do
    account = group_accounts(:one) # cash 1000 + bank 5000 = 6000

    within = GroupTransaction.new(group_account: account, amount: 6000, transaction_type: "withdrawal")
    assert within.valid?

    over = GroupTransaction.new(group_account: account, amount: 6001, transaction_type: "withdrawal")
    assert_not over.valid?
    assert_includes over.errors[:amount].first, "exceeds"

    deposit = GroupTransaction.new(group_account: account, amount: 100000, transaction_type: "deposit")
    assert deposit.valid?
  end
end
