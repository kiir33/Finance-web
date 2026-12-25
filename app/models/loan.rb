class Loan < ApplicationRecord
  include Syncable

  belongs_to :member

  validates :member, presence: true
  validates :amount, numericality: { greater_than: 0 }, allow_nil: true
  validates :interest_rate, numericality: { greater_than: 0 }, allow_nil: true
  validates :tenure_months, numericality: { greater_than: 0 }, allow_nil: true
  validate :amount_within_savings_cap

  before_create :generate_public_id

  has_many :loan_repayments, dependent: :destroy

  # Current outstanding balance: original loan amount minus non-deleted principal repayments.
  def outstanding_balance
    (amount || 0) - (loan_repayments.where(deleted_at: nil).sum(:principal_amount) || 0)
  end

  # Derived loan status. A loan with a positive outstanding balance is active;
  # once fully repaid it is considered repaid.
  def status
    outstanding_balance.positive? ? "Active" : "Repaid"
  end

  # Maximum loan amount is a percentage of the member's total savings.
  # The cap percentage is read from SystemConfig["savings_cap_percentage"]
  # (seeded as 80, i.e. an 80% savings cap).
  SAVINGS_CAP_CONFIG_KEY = "savings_cap_percentage"
  DEFAULT_CAP_PERCENTAGE = BigDecimal("80")

  private

  def generate_public_id
    self.public_id ||= SecureRandom.uuid
  end

  def amount_within_savings_cap
    return if amount.nil? || member.nil?

    max_amount = member_total_savings * savings_cap_percentage / 100

    return if amount <= max_amount

    errors.add(:amount, :exceeds_savings_cap,
               message: "cannot exceed #{savings_cap_percentage}% of total savings (max #{max_amount})")
  end

  def savings_cap_percentage
    config = SystemConfig.find_by(config_key: SAVINGS_CAP_CONFIG_KEY)
    config&.config_value&.to_d || DEFAULT_CAP_PERCENTAGE
  end

  def member_total_savings
    member.savings_accounts.sum(BigDecimal("0")) { |account| account.balance || 0 }
  end
end
