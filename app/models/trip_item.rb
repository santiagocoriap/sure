# One line of a trip's plan, such as "Hotel" or "Flights".
class TripItem < ApplicationRecord
  belongs_to :trip
  belongs_to :category, optional: true

  validates :name, presence: true
  validates :amount, numericality: { greater_than_or_equal_to: 0 }
  validate :category_in_family

  private
    def category_in_family
      errors.add(:category, :invalid) if category && category.family_id != trip&.family_id
    end
end
