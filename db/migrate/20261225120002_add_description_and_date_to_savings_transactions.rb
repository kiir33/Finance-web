class AddDescriptionAndDateToSavingsTransactions < ActiveRecord::Migration[8.1]
  def change
    add_column :savings_transactions, :description, :text
    add_column :savings_transactions, :date, :date
  end
end
