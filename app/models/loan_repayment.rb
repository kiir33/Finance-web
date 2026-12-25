class LoanRepayment < ApplicationRecord
  include Syncable

  belongs_to :loan

  validates :loan, presence: true
  validate :repayment_has_positive_amount
  validate :principal_within_outstanding_balance

  before_create :generate_public_id
  before_create :set_amount_total

  # Total money received in this repayment (principal + interest).
  def total_amount
    (principal_amount || 0) + (interest_amount || 0)
  end

  private

  def generate_public_id
    self.public_id ||= SecureRandom.uuid
  end

  # Keep the legacy `amount` column in sync with the principal/interest parts
  # so existing views, serializers and sync slices keep working.
  def set_amount_total
    self.amount ||= total_amount if total_amount.positive?
  end

  # A repayment must repay a positive amount: principal, interest, or the
  # legacy `amount` total (used by the sync/mobile path).
  def repayment_has_positive_amount
    return if (amount || 0) > 0 || (principal_amount || 0) > 0 || (interest_amount || 0) > 0

    errors.add(:base, "Repayment must include a positive principal, interest, or total amount")
  end

  # The principal repaid in a single repayment may not exceed the loan's
  # outstanding principal balance.
  def principal_within_outstanding_balance
    return if principal_amount.nil? || principal_amount <= 0 || loan.nil?

    outstanding = loan.outstanding_balance
    return if principal_amount <= outstanding

    errors.add(:principal_amount,
               "cannot exceed outstanding balance of #{outstanding}")
  end
end
