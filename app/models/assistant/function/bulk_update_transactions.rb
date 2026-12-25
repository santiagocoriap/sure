class Assistant::Function::BulkUpdateTransactions < Assistant::Function
  include LedgerSupport

  MAX_TRANSACTIONS = 200

  class << self
    def name = "bulk_update_transactions"

    def description
      <<~INSTRUCTIONS
        Sets the category of up to #{MAX_TRANSACTIONS} transactions at once, or adds and removes
        tags on them. Their other tags stay. To put transactions on a trip, add the
        trip's tag. Get the ids from get_transactions.
      INSTRUCTIONS
    end
  end

  def params_schema
    build_schema(
      required: %w[transaction_ids],
      properties: {
        transaction_ids: { type: "array", items: { type: "string" }, description: "Transaction IDs, at most #{MAX_TRANSACTIONS}" },
        category_id: { type: "string", description: "Category ID from get_categories" },
        add_tag_ids: { type: "array", items: { type: "string" }, description: "Tag IDs to add" },
        remove_tag_ids: { type: "array", items: { type: "string" }, description: "Tag IDs to remove" }
      }
    )
  end

  private
    def perform(params)
      ids = Array(params["transaction_ids"]).map(&:to_s).uniq
      raise InvalidInput.new("invalid_transaction_ids", "Pass 1 to #{MAX_TRANSACTIONS} transaction ids.") unless ids.size.between?(1, MAX_TRANSACTIONS)

      category = family_category(params["category_id"])
      add, remove = %w[add_tag_ids remove_tag_ids].map { |key| family_tag_ids(params[key], key) }
      raise InvalidInput.new("nothing_to_change", "Pass category_id, add_tag_ids or remove_tag_ids.") if category.nil? && add.empty? && remove.empty?

      entries = family.entries.where(account_id: family.accounts.annotatable_by(user).select(:id), entryable_type: "Transaction", entryable_id: ids.grep(UUID)).excluding_split_parents
      found = entries.pluck(:entryable_id)
      categorized = tagged = 0
      Entry.transaction do
        categorized = Entry.where(id: entries.pluck(:id)).includes(:entryable).bulk_update!({ category_id: category.id }) if category
        tagged = Tag.change_on!(entries, add: add, remove: remove) if add.any? || remove.any?
      end

      { success: true, matched: found.size, categorized: categorized, tags_changed: tagged, not_found: ids - found, message: "Changed #{[ categorized, tagged ].max} of #{ids.size} transactions." }
    end
end
