# A trip with its own dates and budget. It owns one tag: a transaction with
# that tag is part of the trip.
class Trip < ApplicationRecord
  include Monetizable

  ICONS = %w[plane car train-front ship tent-tree mountain palmtree building-2 bike heart].freeze

  belongs_to :family
  belongs_to :tag, optional: true
  has_many :items, class_name: "TripItem", dependent: :destroy

  accepts_nested_attributes_for :items, allow_destroy: true,
    reject_if: ->(attributes) { attributes["id"].blank? && attributes["name"].blank? && attributes["amount"].blank? }

  validates :name, :starts_on, :ends_on, :currency, presence: true
  validates :icon, inclusion: { in: ICONS }
  validates :budget, numericality: { greater_than: 0 }, allow_nil: true
  validates :tag_id, uniqueness: true, allow_nil: true
  validate :ends_after_start
  validate :tag_in_family
  validate :known_currency

  before_validation :assign_currency, on: :create
  before_create :assign_tag

  monetize :budget

  scope :newest_first, -> { order(starts_on: :desc, created_at: :desc) }

  def days = (ends_on - starts_on).to_i + 1

  def status(today = Date.current)
    return :upcoming if today < starts_on
    return :past if today > ends_on

    :current
  end

  def days_until_start(today = Date.current) = (starts_on - today).to_i

  # 1 on the first day.
  def current_day(today = Date.current) = (today - starts_on).to_i + 1

  # The budget, else what the plan adds up to.
  def spending_limit
    budget || items.sum(&:amount).then { |planned| planned if planned.positive? }
  end

  # `accounts` are the accounts the reader may see.
  def report(accounts:) = Trip::Report.new(self, accounts: accounts)

  # Puts entries on the trip. Their other tags stay. Returns how many changed.
  def add_entries!(entries)
    return 0 if tag.nil?

    Tag.change_on!(entries.excluding_split_parents, add: [ tag_id ])
  end

  private
    def assign_currency
      self.currency = currency.presence || family&.currency
    end

    # A tag of the same name is the user's own start on this trip, so use it.
    def assign_tag
      return if tag

      existing = family.tags.find_by(name: name)
      existing = nil if existing && Trip.exists?(tag_id: existing.id)
      self.tag = existing || family.tags.create!(name: unused_tag_name, color: Tag::COLORS.sample)
    end

    def unused_tag_name
      return name unless family.tags.exists?(name: name)

      "#{name} (#{I18n.l(starts_on, format: :short_with_year)})"
    end

    def ends_after_start
      return if starts_on.blank? || ends_on.blank? || ends_on >= starts_on

      errors.add(:ends_on, :before_start)
    end

    def tag_in_family
      errors.add(:tag, :invalid) if tag && tag.family_id != family_id
    end

    def known_currency
      Money::Currency.new(currency) if currency.present?
    rescue Money::Currency::UnknownCurrencyError
      errors.add(:currency, :invalid)
    end
end
