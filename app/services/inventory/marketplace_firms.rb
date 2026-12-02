# frozen_string_literal: true

module Inventory
  # Other firms the listing broker may contact about this property.
  # A firm name and its phone lines only. No lead is serialized.
  class MarketplaceFirms
    def initialize(property:)
      @property = property
    end

    def call
      return [] unless property.listed_on_marketplace? && property.available?
      return [] if Current.firm&.review_demo? || property.firm&.review_demo?

      firms = Firm.marketplace_visible_to(Current.firm).where(id: firm_ids).order(:name).to_a
      contacts = Firms::PublicContacts.for(firms.map(&:id))
      firms.map { |firm| payload(firm, contacts[firm.id] || {}) }
    end

    private

    attr_reader :property

    def firm_ids
      (score_firm_ids + mapped_firm_ids).uniq
    end

    def mapped_firm_ids
      LeadProperty.unscoped
        .where(property_id: property.id, firm_id: Firm.marketplace_visible_to(Current.firm).select(:id))
        .where.not(firm_id: property.firm_id)
        .distinct
        .pluck(:firm_id)
    end

    def score_firm_ids
      MarketplaceLeadMatches.new(property:).scored_rows.filter_map { |row| row[:firm_id] }
    end

    def payload(firm, contacts)
      {
        id: firm.id,
        name: firm.name,
        mobile: contacts[:mobile],
        whatsapp: contacts[:whatsapp],
        blocked: false
      }
    end
  end
end
