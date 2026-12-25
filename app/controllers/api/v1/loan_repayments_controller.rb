module Api
  module V1
    class LoanRepaymentsController < ApplicationController
      before_action :admin_only!, only: %i[create]

      def index
        repayments = visible_repayments
        render json: { data: repayments }, status: :ok
      end

      def show
        repayment = visible_repayments.find_by!(public_id: params[:id])
        render json: { data: repayment }, status: :ok
      end

      def create
        repayment = LoanRepayment.new(loan_repayment_params.except(:lock_version, :force_update))
        if repayment.save
          render json: { data: repayment }, status: :created
        else
          render json: { error: { code: "invalid_loan_repayment", message: repayment.errors.full_messages.join(", ") } }, status: :unprocessable_entity
        end
      end

      private

      def visible_repayments
        scope = LoanRepayment.where(deleted_at: nil).joins(loan: :member)
        current_user.admin? ? scope : scope.where(members: { user_id: current_user.id })
      end

      def loan_repayment_params
        params.permit(:loan_id, :amount, :principal_amount, :interest_amount, :date,
                      :public_id, :lock_version, :force_update)
      end
    end
  end
end
