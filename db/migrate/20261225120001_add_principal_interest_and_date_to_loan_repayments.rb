class AddPrincipalInterestAndDateToLoanRepayments < ActiveRecord::Migration[8.1]
  def change
    add_column :loan_repayments, :principal_amount, :decimal, precision: 12, scale: 2
    add_column :loan_repayments, :interest_amount, :decimal, precision: 12, scale: 2
    add_column :loan_repayments, :date, :date
  end
end
