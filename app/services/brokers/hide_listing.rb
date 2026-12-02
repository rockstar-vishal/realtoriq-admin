# frozen_string_literal: true

module Brokers
  class HideListing
    def self.hide(viewer:, user:, property_id:)
      property = Property.unscoped.includes(:firm).find_by(id: property_id)
      return :missing if property.nil?
      if property.firm_id == viewer.id || viewer.review_demo? || property.firm&.review_demo?
        return :invalid
      end
      return :missing unless property.listed_on_marketplace? && property.available? && property.firm&.active?
      return :missing if FirmBlock.blocking?(viewer.id, property.firm_id)

      created = false
      HiddenListing.transaction(requires_new: true) do
        unless HiddenListing.exists?(property_id: property.id)
          HiddenListing.create!(property:, created_by_user: user)
          created = true
        end
      end
      if created
        AuditEvent.record!(
          actor: user, firm: viewer, subject: property, action: "listing.hidden"
        )
      end
      :hidden
    rescue ActiveRecord::RecordNotUnique
      :hidden
    end

    def self.unhide(viewer:, user:, property_id:)
      row = HiddenListing.find_by(property_id:)
      return :shown if row.nil?

      property = Property.unscoped.find_by(id: property_id)
      row.destroy!
      if property
        AuditEvent.record!(
          actor: user, firm: viewer, subject: property, action: "listing.unhidden"
        )
      end
      :shown
    end
  end
end
