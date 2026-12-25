# The choices at the top of the Analytics page, read from the URL.
class Analytics::Filters
  PERIODS = %w[this_month last_month last_90_days this_year last_12_months all_time custom].freeze
  DEFAULT_PERIOD = "this_month"

  attr_reader :family, :period_key, :currency, :account_ids, :category_ids, :tag_ids

  def initialize(family, params = {}, user: nil, today: Date.current)
    @family = family
    @user = user
    @today = today
    @params = params.to_h.with_indifferent_access
    @period_key = PERIODS.include?(@params[:period]) ? @params[:period] : DEFAULT_PERIOD
    @period_key = DEFAULT_PERIOD if @period_key == "custom" && custom_range.nil?
    @currency = currency_options.include?(@params[:currency]) ? @params[:currency] : family.currency
    @account_ids = ids(:account_ids)
    @category_ids = ids(:category_ids)
    @tag_ids = ids(:tag_ids)
  end

  # What the period covers so far: never after today.
  def range = full_range.begin..[ full_range.end, today ].min

  # What the period covers when it is over.
  def full_range
    @full_range ||= case period_key
    when "this_month" then month_range(today)
    when "last_month" then month_range(month_range(today).begin - 1)
    when "last_90_days" then (today - 89)..today
    when "this_year" then today.beginning_of_year..today.end_of_year
    when "last_12_months" then (today - 1.year + 1)..today
    when "all_time" then (first_date || month_range(today).begin)..today
    when "custom" then custom_range
    end
  end

  def running? = full_range.end > today
  def days = (range.end - range.begin).to_i + 1
  def full_days = (full_range.end - full_range.begin).to_i + 1

  # The period before, cut to the same number of days when this one is still
  # running: 24 days of this month against 24 days of the last one.
  def comparison
    @comparison ||= begin
      first = comparison_start
      last = running? ? first + (days - 1) : first + (comparison_length - 1)
      first..[ last, range.begin - 1 ].min
    end
  end

  def narrowed? = account_ids.any? || category_ids.any? || tag_ids.any?

  # The family currency, then those its amounts can be converted into.
  def currency_options
    @currency_options ||= [ family.currency ] | ExchangeRate
      .where(from_currency: family.currency, to_currency: family.accounts.visible.distinct.pluck(:currency))
      .distinct.order(:to_currency).pluck(:to_currency)
  end

  def to_params
    {
      period: period_key,
      currency: (currency if currency != family.currency),
      start_date: (range.begin.iso8601 if period_key == "custom"),
      end_date: (full_range.end.iso8601 if period_key == "custom"),
      account_ids: account_ids.presence,
      category_ids: category_ids.presence,
      tag_ids: tag_ids.presence
    }.compact
  end

  private
    attr_reader :today, :params, :user

    # Never the date of an account this user cannot see.
    def first_date
      accounts = user ? user.finance_accounts : family.accounts.visible
      Entry.where(account_id: accounts.select(:id), entryable_type: "Transaction", date: ..today).minimum(:date)
    end

    def ids(key)
      Array(params[key]).map(&:to_s).grep(/\A\h{8}-(\h{4}-){3}\h{12}\z/).uniq
    end

    def month_range(date)
      return date.beginning_of_month..date.end_of_month unless family.uses_custom_month_start?

      family.custom_month_start_for(date)..family.custom_month_end_for(date)
    end

    def comparison_start
      case period_key
      when "this_month", "last_month" then month_range(full_range.begin - 1).begin
      when "this_year", "last_12_months" then full_range.begin - 1.year
      else full_range.begin - full_days
      end
    end

    def comparison_length = (full_range.begin - comparison_start).to_i

    def custom_range
      first = Date.iso8601(params[:start_date].to_s)
      last = Date.iso8601(params[:end_date].to_s)
      first..last if first <= last && first <= today && first > 30.years.ago.to_date
    rescue Date::Error
      nil
    end
end
