# The ordered list of a card's statements. Banks move the closing and due
# dates each month, so the dates the user recorded always win. The card's
# usual days only fill the months with no recorded statement near them.
#
# Statements are found by position in this list and never by calendar month,
# because one month can hold two due dates and another can hold none.
class CreditCard::StatementSchedule
  Statement = Data.define(:closing_on, :due_on, :cycle) do
    # Recorded by the user, not worked out from the usual days.
    def confirmed? = cycle.present?
  end

  def initialize(closing_day:, due_day:, cycles: [])
    @closing_day = closing_day
    @due_day = due_day
    @recorded = cycles.reject(&:marked_for_destruction?)
                      .map { |cycle| Statement.new(closing_on: cycle.closing_on, due_on: cycle.due_on, cycle: cycle) }
                      .sort_by(&:closing_on)
  end

  # Statements that close from `from` to `to`, in order.
  def closing_between(from, to)
    statements = recorded.select { |statement| statement.closing_on.between?(from, to) }
    (statements + projected(from, to)).sort_by(&:closing_on)
  end

  def due_between(from, to)
    closing_between(from - LONGEST_GRACE, to).select { |statement| statement.due_on.between?(from, to) }.sort_by(&:due_on)
  end

  # The statement a purchase made on `date` is billed in.
  def covering(date)
    # A guessed closing day must not decide which statement a purchase is in.
    return recorded.find { |statement| statement.closing_on.between?(date, date + SEARCH_AHEAD) } if closing_day.blank?

    closing_between(date, date + SEARCH_AHEAD).first
  end

  # The statement `offset` places after the first one due on or after `date`.
  def nth_due_from(date, offset)
    due_between(date, date + SEARCH_AHEAD + (offset * 32))[offset]
  end

  # The statement whose due date is nearest to `date`.
  def nearest_due(date)
    due_between(date - SEARCH_AHEAD, date + SEARCH_AHEAD).min_by { |statement| (statement.due_on - date).abs }
  end

  private
    LONGEST_GRACE = 60
    SEARCH_AHEAD = 62
    # Used only for a card with a due day and no closing day.
    TYPICAL_GRACE = 10

    attr_reader :closing_day, :due_day, :recorded

    def projected(from, to)
      return [] if due_day.blank?

      statements = []
      month = from.beginning_of_month
      while month <= to.end_of_month.next_month
        closing_on = closing_day.present? ? day_in_month(closing_day, month) : day_in_month(due_day, month) - TYPICAL_GRACE
        if closing_on.between?(from, to) && !replaced_by_recorded?(closing_on)
          statements << Statement.new(closing_on: closing_on, due_on: due_after(closing_on), cycle: nil)
        end
        month = month.next_month
      end
      statements
    end

    def replaced_by_recorded?(closing_on)
      recorded.any? { |statement| (statement.closing_on - closing_on).abs < CreditCardBillingCycle::MIN_DAYS_APART }
    end

    # The due day can fall in the closing month (closes the 3rd, due the 13th).
    def due_after(closing_on)
      return closing_on + TYPICAL_GRACE if closing_day.blank?

      candidate = day_in_month(due_day, closing_on)
      candidate > closing_on ? candidate : day_in_month(due_day, closing_on.next_month)
    end

    def day_in_month(day, date)
      Date.new(date.year, date.month, [ day, date.end_of_month.day ].min)
    end
end
