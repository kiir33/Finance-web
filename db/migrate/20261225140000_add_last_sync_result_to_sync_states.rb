class AddLastSyncResultToSyncStates < ActiveRecord::Migration[8.1]
  def change
    add_column :sync_states, :last_sync_result, :string, default: "success", null: false
  end
end
