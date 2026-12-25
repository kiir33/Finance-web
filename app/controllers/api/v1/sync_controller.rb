module Api
  module V1
    class SyncController < ApplicationController
      # Batch upload of client-side changes since last sync.
      def upload
        changes = params[:changes] || []

        results = nil
        ActiveRecord::Base.transaction do
          results = changes.map do |change|
            process_change(change)
          end

          if results.detect { |r| r[:error] == "conflict" } ||
             results.detect { |r| r[:error] == "forbidden" }
            raise ActiveRecord::Rollback
          end
        end

        conflict = results.detect { |r| r[:error] == "conflict" }
        if conflict
          render json: {
            error: { code: "conflict", message: "Record was updated by another session", current: conflict[:current] }
          }, status: :conflict
          return
        end

        forbidden = results.detect { |r| r[:error] == "forbidden" }
        if forbidden
          render json: {
            error: { code: "forbidden", message: "Admin access required" }
          }, status: :forbidden
          return
        end

        # Upsert sync state per device
        device_id = params[:device_id]
        if device_id
          sync_state = SyncState.find_or_initialize_by(device_id: device_id)
          sync_state.last_synced_at = Time.current
          sync_state.save!
        end

        render json: {
          data: { mappings: results.compact },
          meta: { server_time: Time.current.iso8601 }
        }, status: :ok
      end

      # Delta download: all sync_outbox entries changed after `since`.
      def download
        since = params[:since] || "1970-01-01T00:00:00Z"

        changes = SyncOutbox.where("changed_at > ?", since).order(:changed_at)

        # Upsert sync state per device after successful download
        device_id = params[:device_id]
        if device_id
          sync_state = SyncState.find_or_initialize_by(device_id: device_id)
          sync_state.last_synced_at = Time.current
          sync_state.save!
        end

        render json: {
          data: {
            changes: changes.map do |change|
              {
                record_type: change.record_type,
                record_id: change.record_id,
                public_id: change.public_id,
                changed_at: change.changed_at.iso8601,
                deleted: change.deleted
              }
            end
          },
          meta: { server_time: Time.current.iso8601 }
        }, status: :ok
      end

      private

      def process_change(change)
        record_type = change[:record_type]
        op = change[:op]
        payload = change[:payload]
        local_temp_id = change[:local_temp_id]
        public_id = change[:public_id]

        case record_type
        when "member"
          process_member_change(op, payload, local_temp_id, public_id)
        when "loan"
          process_loan_change(op, payload, local_temp_id, public_id)
        when "savings_account"
          process_savings_account_change(op, payload, local_temp_id, public_id)
        when "savings_transaction"
          process_savings_transaction_change(op, payload, local_temp_id, public_id)
        when "loan_repayment"
          process_loan_repayment_change(op, payload, local_temp_id, public_id)
        when "group_transaction"
          process_group_transaction_change(op, payload, local_temp_id, public_id)
        when "group_account"
          process_group_account_change(op, payload, local_temp_id, public_id)
        when "system_config"
          process_system_config_change(op, payload, public_id)
        else
          { local_temp_id: local_temp_id, error: "unknown_record_type" }
        end
      end

      def process_member_change(op, payload, local_temp_id, public_id)
        case op
        when "create"
          member = Member.new(payload.permit(:member_id, :name, :phone_number, :address, :user_id))
          member.public_id = public_id if public_id.present?
          if member.save
            { local_temp_id: local_temp_id, public_id: member.public_id }
          else
            { local_temp_id: local_temp_id, error: member.errors.full_messages }
          end
        when "update"
          member = Member.find_by(public_id: public_id)
          unless member
            return { public_id: public_id, error: "not_found" }
          end
          if stale?(member, payload[:lock_version])
            return { public_id: public_id, error: "conflict", current: member_slice(member) }
          end
          if member.update(payload.permit(:member_id, :name, :phone_number, :address, :user_id))
            { public_id: member.public_id }
          else
            { public_id: public_id, error: member.errors.full_messages }
          end
        when "delete"
          member = Member.find_by(public_id: public_id)
          if member
            member.update(deleted_at: Time.current)
            { public_id: public_id }
          else
            { public_id: public_id, error: "not_found" }
          end
        end
      end

      def process_loan_change(op, payload, local_temp_id, public_id)
        case op
        when "create"
          loan = Loan.new(payload.permit(:member_id, :public_id, :lock_version))
          if loan.save
            { local_temp_id: local_temp_id, public_id: loan.public_id }
          else
            { local_temp_id: local_temp_id, error: loan.errors.full_messages }
          end
        when "update"
          loan = Loan.find_by(public_id: public_id)
          unless loan
            return { public_id: public_id, error: "not_found" }
          end
          if stale?(loan, payload[:lock_version])
            return { public_id: public_id, error: "conflict", current: loan_slice(loan) }
          end
          if loan.update(payload.permit(:member_id, :lock_version))
            { public_id: loan.public_id }
          else
            { public_id: public_id, error: loan.errors.full_messages }
          end
        when "delete"
          loan = Loan.find_by(public_id: public_id)
          if loan
            loan.update(deleted_at: Time.current)
            { public_id: public_id }
          else
            { public_id: public_id, error: "not_found" }
          end
        end
      end

      def process_savings_account_change(op, payload, local_temp_id, public_id)
        case op
        when "create"
          account = SavingsAccount.new(payload.permit(:member_id, :public_id, :lock_version))
          if account.save
            { local_temp_id: local_temp_id, public_id: account.public_id }
          else
            { local_temp_id: local_temp_id, error: account.errors.full_messages }
          end
        when "update"
          account = SavingsAccount.find_by(public_id: public_id)
          unless account
            return { public_id: public_id, error: "not_found" }
          end
          if stale?(account, payload[:lock_version])
            return { public_id: public_id, error: "conflict", current: account_slice(account) }
          end
          if account.update(payload.permit(:member_id, :lock_version))
            { public_id: account.public_id }
          else
            { public_id: public_id, error: account.errors.full_messages }
          end
        when "delete"
          account = SavingsAccount.find_by(public_id: public_id)
          if account
            account.update(deleted_at: Time.current)
            { public_id: public_id }
          else
            { public_id: public_id, error: "not_found" }
          end
        end
      end

      def process_savings_transaction_change(op, payload, local_temp_id, public_id)
        case op
        when "create"
          transaction = SavingsTransaction.new(payload.permit(:savings_account_id, :amount, :transaction_type, :public_id, :lock_version))
          transaction.public_id = public_id if public_id.present?
          if transaction.save
            { local_temp_id: local_temp_id, public_id: transaction.public_id }
          else
            { local_temp_id: local_temp_id, error: transaction.errors.full_messages }
          end
        when "update"
          transaction = SavingsTransaction.find_by(public_id: public_id)
          unless transaction
            return { public_id: public_id, error: "not_found" }
          end
          if stale?(transaction, payload[:lock_version])
            return { public_id: public_id, error: "conflict", current: savings_transaction_slice(transaction) }
          end
          if transaction.update(payload.permit(:savings_account_id, :amount, :transaction_type, :lock_version))
            { public_id: transaction.public_id }
          else
            { public_id: public_id, error: transaction.errors.full_messages }
          end
        when "delete"
          transaction = SavingsTransaction.find_by(public_id: public_id)
          if transaction
            transaction.update(deleted_at: Time.current)
            { public_id: public_id }
          else
            { public_id: public_id, error: "not_found" }
          end
        end
      end

      def process_loan_repayment_change(op, payload, local_temp_id, public_id)
        case op
        when "create"
          repayment = LoanRepayment.new(payload.permit(:loan_id, :amount, :public_id, :lock_version))
          repayment.public_id = public_id if public_id.present?
          if repayment.save
            { local_temp_id: local_temp_id, public_id: repayment.public_id }
          else
            { local_temp_id: local_temp_id, error: repayment.errors.full_messages }
          end
        when "update"
          repayment = LoanRepayment.find_by(public_id: public_id)
          unless repayment
            return { public_id: public_id, error: "not_found" }
          end
          if stale?(repayment, payload[:lock_version])
            return { public_id: public_id, error: "conflict", current: loan_repayment_slice(repayment) }
          end
          if repayment.update(payload.permit(:loan_id, :amount, :lock_version))
            { public_id: repayment.public_id }
          else
            { public_id: public_id, error: repayment.errors.full_messages }
          end
        when "delete"
          repayment = LoanRepayment.find_by(public_id: public_id)
          if repayment
            repayment.update(deleted_at: Time.current)
            { public_id: public_id }
          else
            { public_id: public_id, error: "not_found" }
          end
        end
      end

      def process_group_transaction_change(op, payload, local_temp_id, public_id)
        case op
        when "create"
          transaction = GroupTransaction.new(payload.permit(:group_account_id, :amount, :transaction_type, :public_id, :lock_version))
          transaction.public_id = public_id if public_id.present?
          if transaction.save
            { local_temp_id: local_temp_id, public_id: transaction.public_id }
          else
            { local_temp_id: local_temp_id, error: transaction.errors.full_messages }
          end
        when "update"
          transaction = GroupTransaction.find_by(public_id: public_id)
          unless transaction
            return { public_id: public_id, error: "not_found" }
          end
          if stale?(transaction, payload[:lock_version])
            return { public_id: public_id, error: "conflict", current: group_transaction_slice(transaction) }
          end
          if transaction.update(payload.permit(:group_account_id, :amount, :transaction_type, :lock_version))
            { public_id: transaction.public_id }
          else
            { public_id: public_id, error: transaction.errors.full_messages }
          end
        when "delete"
          transaction = GroupTransaction.find_by(public_id: public_id)
          if transaction
            transaction.update(deleted_at: Time.current)
            { public_id: public_id }
          else
            { public_id: public_id, error: "not_found" }
          end
        end
      end

      def process_group_account_change(op, payload, local_temp_id, public_id)
        case op
        when "create"
          account = GroupAccount.new(payload.permit(:cash_balance, :bank_balance, :public_id, :lock_version))
          account.public_id = public_id if public_id.present?
          if account.save
            { local_temp_id: local_temp_id, public_id: account.public_id }
          else
            { local_temp_id: local_temp_id, error: account.errors.full_messages }
          end
        when "update"
          account = GroupAccount.find_by(public_id: public_id)
          unless account
            return { public_id: public_id, error: "not_found" }
          end
          if stale?(account, payload[:lock_version])
            return { public_id: public_id, error: "conflict", current: group_account_slice(account) }
          end
          if account.update(payload.permit(:cash_balance, :bank_balance, :lock_version))
            { public_id: account.public_id }
          else
            { public_id: public_id, error: account.errors.full_messages }
          end
        when "delete"
          account = GroupAccount.find_by(public_id: public_id)
          if account
            account.update(deleted_at: Time.current)
            { public_id: public_id }
          else
            { public_id: public_id, error: "not_found" }
          end
        end
      end

      def process_system_config_change(op, payload, public_id)
        return { error: "forbidden" } unless current_user&.admin?

        case op
        when "create"
          config = SystemConfig.new(payload.permit(:config_key, :config_value, :config_type, :description))
          if config.save
            { config_key: config.config_key }
          else
            { config_key: payload[:config_key], error: config.errors.full_messages }
          end
        when "update"
          config = SystemConfig.find_by(config_key: public_id)
          unless config
            return { config_key: public_id, error: "not_found" }
          end
          if stale?(config, payload[:lock_version])
            return { config_key: public_id, error: "conflict", current: config_slice(config) }
          end
          if config.update(payload.permit(:config_value, :config_type, :description))
            { config_key: config.config_key }
          else
            { config_key: public_id, error: config.errors.full_messages }
          end
        when "delete"
          config = SystemConfig.find_by(config_key: public_id)
          if config
            config.update(deleted_at: Time.current)
            { config_key: public_id }
          else
            { config_key: public_id, error: "not_found" }
          end
        end
      end

      def stale?(record, member_lock_version)
        return false if member_lock_version.nil?
        record.lock_version != member_lock_version.to_i
      end

      def member_slice(member)
        { id: member.public_id, member_id: member.member_id, name: member.name,
          lock_version: member.lock_version, updated_at: member.updated_at, deleted_at: member.deleted_at }
      end

      def loan_slice(loan)
        { id: loan.public_id, member_id: loan.member_id, lock_version: loan.lock_version,
          updated_at: loan.updated_at, deleted_at: loan.deleted_at }
      end

      def account_slice(account)
        { id: account.public_id, member_id: account.member_id, lock_version: account.lock_version,
          updated_at: account.updated_at, deleted_at: account.deleted_at }
      end

      def config_slice(config)
        { key: config.config_key, value: config.config_value, type: config.config_type,
          lock_version: config.lock_version, updated_at: config.updated_at }
      end

      def savings_transaction_slice(transaction)
        { id: transaction.public_id, savings_account_id: transaction.savings_account_id, amount: transaction.amount,
          transaction_type: transaction.transaction_type, lock_version: transaction.lock_version,
          updated_at: transaction.updated_at, deleted_at: transaction.deleted_at }
      end

      def loan_repayment_slice(repayment)
        { id: repayment.public_id, loan_id: repayment.loan_id, amount: repayment.amount, lock_version: repayment.lock_version,
          updated_at: repayment.updated_at, deleted_at: repayment.deleted_at }
      end

      def group_transaction_slice(transaction)
        { id: transaction.public_id, group_account_id: transaction.group_account_id, amount: transaction.amount,
          transaction_type: transaction.transaction_type, lock_version: transaction.lock_version,
          updated_at: transaction.updated_at, deleted_at: transaction.deleted_at }
      end

      def group_account_slice(account)
        { id: account.public_id, cash_balance: account.cash_balance, bank_balance: account.bank_balance,
          lock_version: account.lock_version, updated_at: account.updated_at, deleted_at: account.deleted_at }
      end
    end
  end
end
