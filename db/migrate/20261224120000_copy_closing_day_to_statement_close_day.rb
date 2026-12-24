# The fork's `closing_day` and upstream's `statement_close_day` are the same
# setting. The app now reads only `statement_close_day`, so carry over the days
# already saved. `closing_day` stays as it was.
class CopyClosingDayToStatementCloseDay < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      UPDATE credit_cards
      SET statement_close_day = closing_day
      WHERE statement_close_day IS NULL AND closing_day IS NOT NULL
    SQL
  end

  def down
  end
end
