require "csv"

# CSV import/export for the admin web dashboard.
#
# Export: members, loans, savings_accounts, savings_transactions,
#         loan_repayments, group_accounts, group_transactions,
#         audit_logs, system_configs, users.
# Import: members, loans.
class CsvController < ApplicationController
  before_action :require_admin!

  EXPORT_RESOURCES = %w[
    members loans savings_accounts savings_transactions loan_repayments
    group_accounts group_transactions audit_logs system_configs users
  ].freeze

  IMPORT_RESOURCES = %w[members loans].freeze

  def index; end

  helper_method :export_resource_options

  def export_resource_options
    EXPORT_RESOURCES.map { |r| [r.humanize, r] }
  end

  # Stream a CSV dump of the given resource.
  def export
    resource = params[:resource].to_s

    unless EXPORT_RESOURCES.include?(resource)
      redirect_to csv_path, alert: "Invalid export resource." and return
    end

    csv = build_export_csv(resource)
    send_data csv,
              filename: "#{resource.pluralize}-#{Date.current}.csv",
              type: "text/csv; charset=utf-8",
              disposition: "attachment"
  end

  # Show the import form.
  def import_form; end

  # Import records from an uploaded CSV file.
  def import
    resource = params[:resource].to_s
    file = params[:file]

    unless IMPORT_RESOURCES.include?(resource)
      redirect_to csv_import_path, alert: "Invalid import resource." and return
    end

    unless file
      redirect_to csv_import_path, alert: "Please choose a CSV file." and return
    end

    result = import_csv(resource, file)

    if result[:errors].any?
      redirect_to csv_import_path, alert: result[:errors].join("; ")
    else
      redirect_to csv_import_path, notice: "Imported #{result[:count]} #{resource.humanize.downcase}."
    end
  end

  private

  def build_export_csv(resource)
    CSV.generate(headers: true) do |csv|
      case resource
      when "members" then export_members(csv)
      when "loans" then export_loans(csv)
      when "savings_accounts" then export_savings_accounts(csv)
      when "savings_transactions" then export_savings_transactions(csv)
      when "loan_repayments" then export_loan_repayments(csv)
      when "group_accounts" then export_group_accounts(csv)
      when "group_transactions" then export_group_transactions(csv)
      when "audit_logs" then export_audit_logs(csv)
      when "system_configs" then export_system_configs(csv)
      when "users" then export_users(csv)
      end
    end
  end

  def export_members(csv)
    csv << %w[id member_id name phone_number address user_id public_id created_at updated_at deleted_at]
    Member.where(deleted_at: nil).order(:member_id).each do |m|
      csv << [m.id, m.member_id, m.name, m.phone_number, m.address, m.user_id, m.public_id, m.created_at, m.updated_at, m.deleted_at]
    end
  end

  def export_loans(csv)
    csv << %w[id member_id amount interest_rate tenure_months public_id status outstanding_balance created_at updated_at deleted_at]
    Loan.where(deleted_at: nil).includes(:member).order(:id).each do |l|
      csv << [l.id, l.member&.member_id, l.amount, l.interest_rate, l.tenure_months, l.public_id, l.status, l.outstanding_balance, l.created_at, l.updated_at, l.deleted_at]
    end
  end

  def export_savings_accounts(csv)
    csv << %w[id member_id balance public_id created_at updated_at deleted_at]
    SavingsAccount.where(deleted_at: nil).includes(:member).order(:id).each do |a|
      csv << [a.id, a.member&.member_id, a.balance, a.public_id, a.created_at, a.updated_at, a.deleted_at]
    end
  end

  def export_savings_transactions(csv)
    csv << %w[id savings_account_id amount transaction_type public_id created_at updated_at deleted_at]
    SavingsTransaction.where(deleted_at: nil).includes(savings_account: :member).order(:id).each do |t|
      csv << [t.id, t.savings_account_id, t.amount, t.transaction_type, t.public_id, t.created_at, t.updated_at, t.deleted_at]
    end
  end

  def export_loan_repayments(csv)
    csv << %w[id loan_id amount principal_amount interest_amount public_id created_at updated_at deleted_at]
    LoanRepayment.where(deleted_at: nil).includes(:loan).order(:id).each do |r|
      csv << [r.id, r.loan_id, r.amount, r.principal_amount, r.interest_amount, r.public_id, r.created_at, r.updated_at, r.deleted_at]
    end
  end

  def export_group_accounts(csv)
    csv << %w[id cash_balance bank_balance public_id created_at updated_at deleted_at]
    GroupAccount.where(deleted_at: nil).order(:id).each do |a|
      csv << [a.id, a.cash_balance, a.bank_balance, a.public_id, a.created_at, a.updated_at, a.deleted_at]
    end
  end

  def export_group_transactions(csv)
    csv << %w[id group_account_id amount transaction_type public_id created_at updated_at deleted_at]
    GroupTransaction.where(deleted_at: nil).order(:id).each do |t|
      csv << [t.id, t.group_account_id, t.amount, t.transaction_type, t.public_id, t.created_at, t.updated_at, t.deleted_at]
    end
  end

  def export_audit_logs(csv)
    csv << %w[id user_id action details public_id created_at updated_at]
    AuditLog.order(created_at: :desc).each do |a|
      csv << [a.id, a.user_id, a.action, a.details, a.public_id, a.created_at, a.updated_at]
    end
  end

  def export_system_configs(csv)
    csv << %w[config_key config_value config_type description public_id created_at updated_at deleted_at]
    SystemConfig.order(:config_key).each do |c|
      csv << [c.config_key, c.config_value, c.config_type, c.description, c.public_id, c.created_at, c.updated_at, c.deleted_at]
    end
  end

  def export_users(csv)
    csv << %w[id email role public_id created_at updated_at]
    User.order(:email).each do |u|
      csv << [u.id, u.email, u.role, u.public_id, u.created_at, u.updated_at]
    end
  end

  def import_csv(resource, file)
    case resource
    when "members" then import_members(file)
    when "loans" then import_loans(file)
    end
  end

  def import_members(file)
    errors = []
    count = 0

    CSV.foreach(file.path, headers: true) do |row|
      member_id = row["member_id"]&.strip
      name = row["name"]&.strip
      next if member_id.blank? || name.blank?

      member = Member.find_or_initialize_by(member_id: member_id)
      member.name = name
      member.phone_number = row["phone_number"]&.strip
      member.address = row["address"]&.strip
      member.user ||= current_user

      if member.save
        count += 1
      else
        errors << "Row #{row.lineno}: member #{member_id} - #{member.errors.full_messages.join(", ")}"
      end
    end

    { count: count, errors: errors }
  end

  def import_loans(file)
    errors = []
    count = 0

    CSV.foreach(file.path, headers: true) do |row|
      member_code = row["member_id"]&.strip
      amount = row["amount"]&.strip
      next if member_code.blank? || amount.blank?

      member = Member.find_by(member_id: member_code)
      unless member
        errors << "Row #{row.lineno}: unknown member #{member_code}"
        next
      end

      loan = Loan.new(
        member: member,
        amount: amount,
        interest_rate: row["interest_rate"]&.strip,
        tenure_months: row["tenure_months"]&.strip
      )

      if loan.save
        count += 1
      else
        errors << "Row #{row.lineno}: loan for member #{member_code} - #{loan.errors.full_messages.join(", ")}"
      end
    end

    { count: count, errors: errors }
  end
end
