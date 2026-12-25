class AddInterestRateAndTenureMonthsToLoans < ActiveRecord::Migration[8.1]
  def change
    add_column :loans, :interest_rate, :decimal, precision: 5, scale: 2
    add_column :loans, :tenure_months, :integer
  end
end
