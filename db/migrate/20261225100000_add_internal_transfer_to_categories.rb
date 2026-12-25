# A category can mean "money moved between my own accounts". Its transactions
# then carry the funds_movement kind, which every report already leaves out.
class AddInternalTransferToCategories < ActiveRecord::Migration[8.1]
  NAMES = %w[transfer transfers transferencia transferencias].freeze

  def up
    add_column :categories, :internal_transfer, :boolean, null: false, default: false, if_not_exists: true

    names = NAMES.map { |name| connection.quote(name) }.join(", ")
    execute "UPDATE categories SET internal_transfer = TRUE WHERE LOWER(TRIM(name)) IN (#{names})"
    execute <<~SQL
      UPDATE transactions SET kind = 'funds_movement', updated_at = NOW()
      FROM categories
      WHERE categories.id = transactions.category_id
        AND categories.internal_transfer
        AND transactions.kind = 'standard'
    SQL
  end

  # The kinds stay: a rollback cannot tell which rows it changed.
  def down
    remove_column :categories, :internal_transfer
  end
end
