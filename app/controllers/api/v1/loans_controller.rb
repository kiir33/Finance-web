module Api
  module V1
    class LoansController < ApplicationController
      before_action :admin_only!, only: %i[create update destroy]

      def index
        loans = visible_loans
        render json: { data: loans }, status: :ok
      end

      def show
        loan = visible_loans.find_by!(public_id: params[:id])
        render json: { data: loan }, status: :ok
      end

      def create
        loan = Loan.new(loan_params.except(:lock_version, :force_update))
        if loan.save
          render json: { data: loan }, status: :created
        else
          render json: { error: { code: "invalid_loan", message: loan.errors.full_messages.join(", ") } }, status: :unprocessable_entity
        end
      end

      def update
        loan = visible_loans.find_by!(public_id: params[:id])

        if force_update?
          permitted = loan_params.except(:lock_version, :force_update).to_h
          if loan.update_columns(permitted)
            render json: { data: loan }, status: :ok
          else
            render json: { error: { code: "invalid_loan", message: loan.errors.full_messages.join(", ") } }, status: :unprocessable_entity
          end
          return
        end

        if stale_lock?(loan)
          render_conflict(loan)
          return
        end

        if loan.update(loan_params.except(:lock_version, :force_update))
          render json: { data: loan }, status: :ok
        else
          render json: { error: { code: "invalid_loan", message: loan.errors.full_messages.join(", ") } }, status: :unprocessable_entity
        end
      end

      def destroy
        loan = Loan.find_by!(public_id: params[:id])
        loan.update(deleted_at: Time.current)
        render json: { data: { message: "Loan deleted" } }, status: :ok
      end

      private

      def visible_loans
        scope = Loan.where(deleted_at: nil).joins(:member)
        current_user.admin? ? scope : scope.where(members: { user_id: current_user.id })
      end

      def loan_params
        params.permit(:member_id, :amount, :public_id, :lock_version, :force_update)
      end
    end
  end
end
