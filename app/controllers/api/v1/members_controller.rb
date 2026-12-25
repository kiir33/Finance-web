module Api
  module V1
    class MembersController < ApplicationController
      before_action :admin_only!, only: %i[create update destroy]

      def index
        members = visible_members
        render json: { data: members }, status: :ok
      end

      def show
        member = visible_members.find_by!(public_id: params[:id])
        render json: { data: member }, status: :ok
      end

      def create
        member = Member.new(member_params.except(:lock_version, :force_update))
        if member.save
          render json: { data: member }, status: :created
        else
          render json: { error: { code: "invalid_member", message: member.errors.full_messages.join(", ") } }, status: :unprocessable_entity
        end
      end

      def update
        member = visible_members.find_by!(public_id: params[:id])

        if force_update?
          permitted = member_params.except(:lock_version, :force_update).to_h
          if member.update_columns(permitted)
            render json: { data: member }, status: :ok
          else
            render json: { error: { code: "invalid_member", message: member.errors.full_messages.join(", ") } }, status: :unprocessable_entity
          end
          return
        end

        if stale_lock?(member)
          render_conflict(member)
          return
        end

        if member.update(member_params.except(:lock_version, :force_update))
          render json: { data: member }, status: :ok
        else
          render json: { error: { code: "invalid_member", message: member.errors.full_messages.join(", ") } }, status: :unprocessable_entity
        end
      end

      def destroy
        member = Member.find_by!(public_id: params[:id])
        member.update(deleted_at: Time.current)
        render json: { data: { message: "Member deleted" } }, status: :ok
      end

      private

      def visible_members
        scope = Member.where(deleted_at: nil)
        current_user.admin? ? scope : scope.where(user_id: current_user.id)
      end

      def member_params
        params.permit(:member_id, :name, :phone_number, :address, :user_id, :lock_version, :force_update)
      end
    end
  end
end
