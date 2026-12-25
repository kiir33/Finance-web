class LoansController < ApplicationController
  include ConcurrencyHandling
  before_action :require_admin!, only: %i[new create edit update destroy]
  before_action :set_loan, only: %i[show edit update destroy]

  def index
    @loans = visible_loans.order(created_at: :desc)
  end

  def show
  end

  def new
    @loan = Loan.new
    @members = Member.where(deleted_at: nil).order(:member_id)
  end

  def create
    @loan = Loan.new(loan_params)
    @disbursement_persisted = false
    ActiveRecord::Base.transaction do
      if @loan.save
        create_disbursement_group_transaction(@loan)
      else
        raise ActiveRecord::Rollback
      end
    end

    if @loan.persisted? && @disbursement_persisted
      redirect_to @loan, notice: "Loan was disbursed."
    else
      @members = Member.where(deleted_at: nil).order(:member_id)
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    @members = Member.where(deleted_at: nil).order(:member_id)
  end

  def update
    if @force_update_retry
      permitted = loan_params.except(:lock_version, :force_update).to_h
      if @loan.update_columns(permitted)
        redirect_to @loan, notice: "Loan was updated (overwrote concurrent changes)."
      else
        @members = Member.where(deleted_at: nil).order(:member_id)
        render :edit, status: :unprocessable_entity
      end
    elsif @loan.update(loan_params)
      redirect_to @loan, notice: "Loan was updated."
    else
      @members = Member.where(deleted_at: nil).order(:member_id)
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @loan.update(deleted_at: Time.current)
    redirect_to loans_url, notice: "Loan was archived."
  end

  private

  def set_loan
    @loan = visible_loans.find(params[:id])
  end

  # Admins can see every loan; members are limited to loans belonging to their members.
  def visible_loans
    scope = Loan.where(deleted_at: nil)
    current_user.admin? ? scope : scope.where(member_id: current_user.members.where(deleted_at: nil).ids)
  end

  # Disburses the loan from the group treasury by recording a loan_disbursement
  # GroupTransaction. Raises a rollback if the treasury transaction cannot be
  # created so the loan is not persisted without its treasury entry.
  def create_disbursement_group_transaction(loan)
    treasury_account = GroupAccount.first
    if treasury_account.nil?
      @disbursement_persisted = false
      raise ActiveRecord::Rollback
    end

    @disbursement = treasury_account.group_transactions.build(
      amount: loan.amount,
      transaction_type: "loan_disbursement"
    )

    unless @disbursement.save
      @disbursement_persisted = false
      raise ActiveRecord::Rollback
    end

    @disbursement_persisted = true
  end

  def loan_params
    params.require(:loan).permit(:member_id, :amount, :interest_rate, :tenure_months, :lock_version, :force_update)
  end
end
