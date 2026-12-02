# frozen_string_literal: true

module Matches
  # A digest is stored before a later block. Drop blocked firms and hidden
  # listings when it is read. An id this database does not know is left in
  # place: only a resolved property of a blocked firm, or a hidden listing, goes.
  class VisibleDigest
    def self.call(digest)
      new(digest).call
    end

    def initialize(digest)
      @digest = digest
    end

    def call
      [ filter_leads, filter_listings ]
    end

    private

    attr_reader :digest

    def filter_leads
      Array(digest.lead_items).filter_map { |item| filter_lead(item) }
    end

    def filter_listings
      Array(digest.listing_items).filter_map { |item| filter_listing(item) }
    end

    def filter_lead(item)
      ids = Array(item["match_ids"])
      kept = ids.reject { |token| drop_property?(token) }
      return item if kept == ids
      return nil if kept.empty?

      item.merge(
        "match_ids" => kept,
        "match_count" => kept.size,
        "new_count" => [ item["new_count"].to_i, kept.size ].min
      )
    end

    def filter_listing(item)
      return item unless item["kind"] == "property"
      return nil if hidden_ids.include?(item["id"].to_s)

      owner = owners[item["id"].to_s]
      return nil if owner.present? && blocked_ids.include?(owner)

      item
    end

    def drop_property?(token)
      kind, id = token.to_s.split(":", 2)
      return false unless kind == "property" && id.present?
      return true if hidden_ids.include?(id)

      owner = owners[id]
      owner.present? && blocked_ids.include?(owner)
    end

    def property_ids
      @property_ids ||= begin
        from_leads = Array(digest.lead_items).flat_map { |item|
          Array(item["match_ids"]).filter_map { |token|
            kind, id = token.to_s.split(":", 2)
            id if kind == "property" && id.present?
          }
        }
        from_listings = Array(digest.listing_items).filter_map { |item|
          item["id"].to_s if item["kind"] == "property" && item["id"].present?
        }
        (from_leads + from_listings).uniq
      end
    end

    def owners
      @owners ||= Property.unscoped.where(id: property_ids).pluck(:id, :firm_id).to_h
    end

    def blocked_ids
      @blocked_ids ||= FirmBlock.hidden_firm_ids_for(digest.firm_id).pluck(:id).to_set
    end

    def hidden_ids
      @hidden_ids ||= HiddenListing.property_ids_for(digest.firm_id).pluck(:property_id).to_set
    end
  end
end
