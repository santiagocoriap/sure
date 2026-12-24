class AddStatementCycleToCreditCards < ActiveRecord::Migration[8.1]
  # `if_not_exists`: the fork's AddCycleFieldsToCreditCards already added due_day.
  def change
    add_column :credit_cards, :statement_close_day, :integer
    add_column :credit_cards, :due_day, :integer, if_not_exists: true

    add_check_constraint :credit_cards,
                         "statement_close_day BETWEEN 1 AND 31",
                         name: "chk_credit_cards_statement_close_day"
    add_check_constraint :credit_cards,
                         "due_day BETWEEN 1 AND 31",
                         name: "chk_credit_cards_due_day",
                         if_not_exists: true
  end
end
