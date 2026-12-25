class SavingsTransaction < ApplicationRecord
  include Syncable

  belongs_to :savings_account

  validates :savings_account, presence: true
  validates :amount, presence: true, numericality: { greater_than: 0 }
  validates :transaction_type, presence: true, inclusion: { in: %w[deposit withdrawal] }
  validate :withdrawal_within_balance

  before_create :generate_public_id

  private

  def generate_public_id
    self.public_id ||= SecureRandom.uuid
  end

  # Business rule: a withdrawal cannot exceed the savings account's current balance.
  def withdrawal_within_balance
    return if amount.nil? || savings_account.nil? || transaction_type != "withdrawal"

    return if savings_account.can_withdraw?(amount)

    errors.add(:amount, "cannot exceed current savings balance of #{savings_account.balance}")
  end
end
