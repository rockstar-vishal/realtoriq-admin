# frozen_string_literal: true

# One listing this firm does not want in its own marketplace. The other firm
# is not affected, and the row is not a block.
class HiddenListing < ApplicationRecord
  include FirmScoped

  belongs_to :property, -> { unscope(where: :firm_id) }
  belongs_to :created_by_user, -> { unscope(where: :firm_id) }, class_name: "User"
  belongs_to_same_firm :created_by_user

  validates :property_id, uniqueness: { scope: :firm_id }

  # Subquery of property ids. Callers exclude these after a shared cache read,
  # so a viewer's hides never become part of a cache key.
  def self.property_ids_for(firm_id)
    return none if firm_id.blank?

    across_firms.where(firm_id: firm_id).select(:property_id)
  end
end
