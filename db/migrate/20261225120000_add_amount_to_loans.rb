class AddAmountToLoans < ActiveRecord::Migration[8.1]
  def change
    add_column :loans, :amount, :decimal, precision: 12, scale: 2
  end
end
