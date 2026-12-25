# Money that moves between the user's own accounts is not income or expense.
# A paired Transfer already says so. This covers a movement with no pair: one
# the user marks by hand, or one in a category flagged `internal_transfer`.
# Both use the existing `funds_movement` kind, so every report agrees.
module Transaction::InternalTransferable
  extend ActiveSupport::Concern

  included do
    before_save :follow_internal_transfer_category,
                if: -> { will_save_change_to_category_id? && !will_save_change_to_kind? }
  end

  class_methods do
    # The bulk form of the callback, for writes that skip it. Paired legs keep
    # the kind their Transfer gave them.
    def follow_internal_transfer_categories!(scope)
      flagged = Category.where(internal_transfer: true).select(:id)
      ids = scope.where(kind: "standard", category_id: flagged).pluck(:id)
      return 0 if ids.empty?

      where(id: ids).update_all(kind: "funds_movement", updated_at: Time.current)
      Entry.where(entryable_type: "Transaction", entryable_id: ids).touch_all
    end

    def release_internal_transfers!(scope)
      ids = scope.where(kind: "funds_movement").where.missing(:transfer_as_inflow, :transfer_as_outflow).pluck(:id)
      return 0 if ids.empty?

      where(id: ids).update_all(kind: "standard", updated_at: Time.current)
      Entry.where(entryable_type: "Transaction", entryable_id: ids).touch_all
    end
  end

  # A leg of a confirmed transfer gets its kind from that transfer.
  def internal_transfer_switchable?
    (standard? || funds_movement?) && !transfer&.confirmed?
  end

  private
    def follow_internal_transfer_category
      if category&.internal_transfer?
        self.kind = "funds_movement" if standard?
      elsif funds_movement? && transfer.nil? && left_internal_transfer_category?
        self.kind = "standard"
      end
    end

    def left_internal_transfer_category?
      category_id_in_database.present? &&
        Category.exists?(id: category_id_in_database, internal_transfer: true)
    end
end
