# frozen_string_literal: true

module Moderation
  # The message ops edits before it is emailed. The reporter is never in it.
  module WarningTemplate
    module_function

    def for(report)
      listing = report.property&.title
      named = listing.presence || "your marketplace listings"
      case report.reason
      when "spam_listings"
        "We've received reports that several of your marketplace listings are duplicated or no longer available, " \
          "including #{named}. Please remove duplicates and listings that are sold or unavailable. " \
          "Listings must be genuine and current under the RealtorIQ broker terms."
      when "fake_or_wrong_details"
        "We've received reports that the details on #{named} are wrong. Please correct the price, photos and " \
          "description, or take the listing down. Listings must be genuine and current under the RealtorIQ broker terms."
      when "duplicate_listings"
        "We've received reports that #{named} #{listing.present? ? "is" : "are"} listed more than once. " \
          "Please keep one listing per property and remove the copies. " \
          "Listings must be genuine and current under the RealtorIQ broker terms."
      when "abusive_behaviour"
        "We've received reports about how your firm has dealt with other brokers. Please keep communication " \
          "professional. Abusive behaviour isn't allowed under the RealtorIQ broker terms."
      else
        "We've reviewed a report about your firm's marketplace listings#{listing.present? ? ", including #{named}" : ""}. " \
          "Please make sure every listing is genuine and current under the RealtorIQ broker terms."
      end
    end
  end
end
