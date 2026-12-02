# frozen_string_literal: true

module Api
  module V1
    class BrokerSettingsController < AuthenticatedController
      before_action :require_super_admin

      def blocked
        rows = FirmBlock.order(created_at: :desc, id: :desc).to_a
        firms = Firm.where(id: rows.map(&:blocked_firm_id)).index_by(&:id)
        reported = BrokerReport.where(reported_firm_id: firms.keys).distinct.pluck(:reported_firm_id).to_set

        render json: {
          brokers: rows.filter_map { |row|
            firm = firms[row.blocked_firm_id]
            next if firm.nil?

            {
              id: firm.id,
              name: firm.name,
              logo_url: firm.public_logo? ? BlobUrl.call(firm.logo) : nil,
              initials: Sites::PagesController.helpers.site_initials(firm),
              blocked_on: ist_date(row.created_at),
              reported: reported.include?(firm.id)
            }
          }
        }, status: :ok
      end

      def hidden
        rows = HiddenListing.order(created_at: :desc, id: :desc).to_a
        properties = Property.unscoped
          .where(id: rows.map(&:property_id))
          .includes(:firm, :typology, :locality, :city)
          .index_by(&:id)
        blocked_us = FirmBlock.across_firms.where(blocked_firm_id: current_firm.id).pluck(:firm_id).to_set

        render json: {
          listings: rows.filter_map { |row|
            property = properties[row.property_id]
            next if property.nil? || blocked_us.include?(property.firm_id)

            card = Inventory::PropertyCard.for(property)
            {
              id: property.id,
              title: card[:title],
              price: property.price,
              listing_for: property.listing_for,
              firm_name: card[:firm_name],
              hidden_on: ist_date(row.created_at)
            }
          }
        }, status: :ok
      end

      private

      def ist_date(time)
        return nil if time.nil?

        time.in_time_zone(Lead::NCD_ZONE).to_date.iso8601
      end
    end
  end
end
