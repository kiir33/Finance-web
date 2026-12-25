class SavingsTransactionsController < ApplicationController
  before_action :require_admin!, only: %i[new create]
  before_action :set_members_and_accounts, only: %i[new create]

  def index
    @transactions = visible_transactions.order(created_at: :desc)
  end

  def show
    @transaction = visible_transactions.find(params[:id])
  end

  def new
    @transaction = SavingsTransaction.new
  end

  def create
    @transaction = SavingsTransaction.new(transaction_params)
    if @transaction.save
      redirect_to @transaction, notice: "Savings transaction was recorded."
    else
      set_members_and_accounts
      render :new, status: :unprocessable_entity
    end
  end

  private

  def set_members_and_accounts
    @members = Member.where(deleted_at: nil).order(:member_id)
    @accounts = SavingsAccount
      .where(deleted_at: nil)
      .joins(:member)
      .order("members.member_id ASC, savings_accounts.id ASC")
  end

  # Admins can see every transaction; members only transactions on their own accounts.
  def visible_transactions
    scope = SavingsTransaction.where(deleted_at: nil)
    return scope if current_user.admin?

    account_ids = SavingsAccount
      .where(member_id: current_user.members.where(deleted_at: nil).ids)
      .ids
    scope.where(savings_account_id: account_ids)
  end

  def transaction_params
    params.require(:savings_transaction)
      .permit(:savings_account_id, :amount, :transaction_type, :description, :date)
  end
end
