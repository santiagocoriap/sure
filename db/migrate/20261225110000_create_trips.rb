class CreateTrips < ActiveRecord::Migration[8.1]
  def change
    create_table :trips, id: :uuid do |t|
      t.references :family, null: false, foreign_key: { on_delete: :cascade }, type: :uuid
      t.references :tag, foreign_key: { on_delete: :nullify }, type: :uuid, index: { unique: true }
      t.string :name, null: false
      t.string :destination
      t.date :starts_on, null: false
      t.date :ends_on, null: false
      t.decimal :budget, precision: 19, scale: 4
      t.string :currency, null: false
      t.string :icon, null: false, default: "plane"
      t.text :notes
      t.timestamps

      t.check_constraint "ends_on >= starts_on", name: "chk_trips_dates_in_order"
    end

    create_table :trip_items, id: :uuid do |t|
      t.references :trip, null: false, foreign_key: { on_delete: :cascade }, type: :uuid
      t.references :category, foreign_key: { on_delete: :nullify }, type: :uuid
      t.string :name, null: false
      t.decimal :amount, precision: 19, scale: 4, null: false
      t.timestamps
    end
  end
end
