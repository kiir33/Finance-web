module Api
  module V1
    class SavingsTransactionsController < ApplicationController
      before_action :admin_only!, only: %i[create]

      def index
        transactions = visible_transactions
        render json: { data: transactions }, status: :ok
      end

      def show
        tx = visible_transactions.find_by!(public_id: params[:id])
        render json: { data: tx }, status: :ok
      end

      def create
        tx = SavingsTransaction.new(savings_transaction_params.except(:lock_version, :force_update))
        if tx.save
          render json: { data: tx }, status: :created
        else
          render json: { error: { code: "invalid_savings_transaction", message: tx.errors.full_messages.join(", ") } }, status: :unprocessable_entity
        end
      end

      private

      def visible_transactions
        scope = SavingsTransaction.where(deleted_at: nil).joins(savings_account: :member)
        current_user.admin? ? scope : scope.where(members: { user_id: current_user.id })
      end

      def savings_transaction_params
        params.permit(:savings_account_id, :amount, :transaction_type, :public_id, :lock_version, :force_update)
      end
    end
  end
end
