module Api
  module V1
    class SavingsAccountsController < ApplicationController
      before_action :admin_only!, only: %i[create update destroy]

      def index
        accounts = visible_accounts
        render json: { data: accounts }, status: :ok
      end

      def show
        account = visible_accounts.find_by!(public_id: params[:id])
        render json: { data: account }, status: :ok
      end

      def create
        account = SavingsAccount.new(savings_account_params.except(:lock_version, :force_update))
        if account.save
          render json: { data: account }, status: :created
        else
          render json: { error: { code: "invalid_savings_account", message: account.errors.full_messages.join(", ") } }, status: :unprocessable_entity
        end
      end

      def update
        account = visible_accounts.find_by!(public_id: params[:id])

        if force_update?
          permitted = savings_account_params.except(:lock_version, :force_update).to_h
          if account.update_columns(permitted)
            render json: { data: account }, status: :ok
          else
            render json: { error: { code: "invalid_savings_account", message: account.errors.full_messages.join(", ") } }, status: :unprocessable_entity
          end
          return
        end

        if stale_lock?(account)
          render_conflict(account)
          return
        end

        if account.update(savings_account_params.except(:lock_version, :force_update))
          render json: { data: account }, status: :ok
        else
          render json: { error: { code: "invalid_savings_account", message: account.errors.full_messages.join(", ") } }, status: :unprocessable_entity
        end
      end

      def destroy
        account = SavingsAccount.find_by!(public_id: params[:id])
        account.update(deleted_at: Time.current)
        render json: { data: { message: "Savings account deleted" } }, status: :ok
      end

      private

      def visible_accounts
        scope = SavingsAccount.where(deleted_at: nil).joins(:member)
        current_user.admin? ? scope : scope.where(members: { user_id: current_user.id })
      end

      def savings_account_params
        params.permit(:member_id, :public_id, :lock_version, :force_update)
      end
    end
  end
end
