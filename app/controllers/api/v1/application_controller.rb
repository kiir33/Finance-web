module Api
  module V1
    class ApplicationController < ActionController::API
      include Authentication

      # API controllers authenticate via JWT/session and return JSON 401.
      before_action :authenticate_api!

      private

      def admin_only!
        return true if current_user&.admin?

        render json: { error: { code: "forbidden", message: "Admin access required" } }, status: :forbidden
        false
      end

      # Returns true when the client submitted the "Save Anyway" force-update bypass.
      def force_update?
        params[:force_update] == "true"
      end

      # Returns true when the client supplied a lock_version that no longer matches
      # the record's current server-side lock_version (i.e. a stale update).
      def stale_lock?(record)
        params[:lock_version].present? && params[:lock_version].to_i != record.lock_version
      end

      # Renders the standard HTTP 409 conflict response with the current server
      # payload for the concurrent-edit dialog (matches ConcurrencyHandling concern).
      def render_conflict(record)
        render json: {
          error: {
            code: "conflict",
            message: "This record was modified by another session while you were editing.",
            current_data: record.as_json,
            record_type: record.class.name.underscore
          }
        }, status: :conflict
      end
    end
  end
end
