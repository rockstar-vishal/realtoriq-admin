# frozen_string_literal: true

module Api
  module V1
    module MatchDigestSerializer
      def self.call(digest)
        leads, listings = Matches::VisibleDigest.call(digest)
        {
          generated_at: digest.generated_at,
          lead_items: without_ids(leads).first(Matches::CurateFirm::LEAD_CAP),
          listing_items: without_ids(listings).first(Matches::CurateFirm::LISTING_CAP)
        }
      end

      def self.without_ids(items)
        Array(items).map { |item| item.except("match_ids") }
      end
      private_class_method :without_ids
    end
  end
end
