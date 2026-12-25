class HomeController < ApplicationController
  def index
    if current_user.admin?
      @treasury = GroupAccount.where(deleted_at: nil).first
      @member_count = Member.where(deleted_at: nil).count
      @active_loan_count = Loan.where(deleted_at: nil).count
      @pending_savings_txns = SavingsTransaction
        .where(deleted_at: nil)
        .includes(savings_account: :member)
        .order(created_at: :desc)
        .limit(5)
      load_sync_status
    else
      load_member_dashboard
      load_sync_status
    end
  end

  private

  def load_sync_status
    @sync_state = SyncState.order(updated_at: :desc).first
    @last_synced_at = @sync_state&.last_synced_at
    @pending_uploads_count = SyncOutbox.count
    @last_sync_result = @sync_state&.last_sync_result || "never_synced"
  end

  helper_method :sync_result_badge_class

  def sync_result_badge_class
    case @last_sync_result
    when "success" then "bg-success"
    when "error" then "bg-danger"
    when "in_progress" then "bg-warning"
    else "bg-text-muted"
    end
  end

  private

  def load_member_dashboard
    @my_member = current_user.members.where(deleted_at: nil).first

    if @my_member
      @my_savings_accounts = @my_member.savings_accounts.where(deleted_at: nil).order(:id)
      @my_active_loans = @my_member.loans.where(deleted_at: nil).order(created_at: :desc)
      @my_repayments = LoanRepayment
        .joins(:loan)
        .where(deleted_at: nil, loans: { member_id: @my_member.id, deleted_at: nil })
        .order(created_at: :desc)
        .limit(5)
    else
      @my_savings_accounts = []
      @my_active_loans = []
      @my_repayments = []
    end
  end
end
