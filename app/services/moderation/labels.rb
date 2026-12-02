# frozen_string_literal: true

module Moderation
  module Labels
    REASONS = {
      "spam_listings" => "Spam Listings",
      "fake_or_wrong_details" => "Fake or Wrong Details",
      "duplicate_listings" => "Duplicate Listings",
      "abusive_behaviour" => "Abusive Behaviour",
      "other" => "Other"
    }.freeze

    module_function

    def reason(value)
      REASONS.fetch(value.to_s, value.to_s.humanize)
    end
  end
end
