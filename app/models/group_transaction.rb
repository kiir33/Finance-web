class GroupTransaction < ApplicationRecord
  include Syncable

  belongs_to :group_account

  validates :group_account, presence: true
  validates :amount, presence: true, numericality: { greater_than: 0 }
  validates :transaction_type, presence: true, inclusion: { in: %w[deposit withdrawal loan_disbursement] }
  validate :treasury_cannot_go_negative

  before_create :generate_public_id

  private

  def generate_public_id
    self.public_id ||= SecureRandom.uuid
  end

  # Treasury rule: a withdrawal may not drive the group treasury (cash + bank) below zero.
  def treasury_cannot_go_negative
    return if amount.nil? || group_account.nil? || transaction_type == "deposit"

    treasury = (group_account.cash_balance || 0) + (group_account.bank_balance || 0)
    return if amount <= treasury

    errors.add(:amount, "exceeds available treasury balance of #{treasury}")
  end
end
