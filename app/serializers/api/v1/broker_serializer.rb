# frozen_string_literal: true

module Api
  module V1
    module BrokerSerializer
      module_function

      def call(viewer:, user:, firm:, state:)
        blocked = state == :blocked
        {
          id: firm.id,
          name: firm.name,
          initials: Sites::PagesController.helpers.site_initials(firm),
          logo_url: firm.public_logo? ? BlobUrl.call(firm.logo) : nil,
          city: firm.city&.name,
          locality: firm.locality&.name,
          areas: areas(firm),
          member_since: ist_date(firm.activated_at),
          verified: verified(firm),
          rera_number: firm.rera_number,
          about: blocked ? nil : firm.about,
          contacts: blocked ? nil : contacts(viewer, firm),
          listings: blocked ? nil : listing_counts(viewer, firm),
          own_firm: state == :own,
          blocked:,
          blocked_on: blocked ? blocked_on(viewer, firm) : nil,
          can_moderate: moderate?(viewer, user, firm, state)
        }
      end

      def areas(firm)
        names = [ firm.locality&.name ]
        extras = FirmLocality.across_firms.where(firm_id: firm.id).includes(:locality)
          .order(:created_at, :id).map { |row| row.locality&.name }
        (names + extras).compact.uniq
      end

      def verified(firm)
        rows = ContactChannel.across_firms.where(firm_id: firm.id).to_a
        {
          mobile: rows.any? { |row| row.mobile? && row.verified? },
          whatsapp: rows.any? { |row| row.whatsapp? && row.verified? },
          email: rows.any? { |row| row.email? && row.verified? }
        }
      end

      def contacts(viewer, firm)
        lines = Firms::PublicContacts.for([ firm.id ], viewer:)[firm.id] || {}
        { mobile: lines[:mobile], whatsapp: lines[:whatsapp] }
      end

      def listing_counts(viewer, firm)
        counts = listing_scope(viewer, firm).group(:listing_for).count
        sale = counts["sale"].to_i
        rent = counts["rent"].to_i
        { all: sale + rent, sale:, rent: }
      end

      def listing_scope(viewer, firm)
        scope = Property.unscoped.where(
          firm_id: firm.id, listed_on_marketplace: true, status: "available"
        )
        return scope if firm.id == viewer.id

        scope.where.not(id: HiddenListing.property_ids_for(viewer.id))
      end

      def blocked_on(viewer, firm)
        row = FirmBlock.find_by(blocked_firm_id: firm.id)
        ist_date(row&.created_at)
      end

      def moderate?(viewer, user, firm, state)
        user.super_admin? && state != :own && !viewer.review_demo? && !firm.review_demo?
      end

      def ist_date(time)
        return nil if time.nil?

        time.in_time_zone(Lead::NCD_ZONE).to_date.iso8601
      end
    end
  end
end
