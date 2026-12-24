# The fork's AddCycleFieldsToCreditCards made credit_limit (19, 4). Upstream's
# column holds cents, and RedbarkAccount::Processor compares it at that scale.
# The precision stays wide for currencies with large amounts.
class RoundCreditLimitToCents < ActiveRecord::Migration[8.1]
  def up
    change_column :credit_cards, :credit_limit, :decimal, precision: 19, scale: 2
  end

  def down
    change_column :credit_cards, :credit_limit, :decimal, precision: 19, scale: 4
  end
end
