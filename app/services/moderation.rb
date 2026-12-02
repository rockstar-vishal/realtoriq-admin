# frozen_string_literal: true

# Ops review of broker reports: warnings and the 30-day suspension.
module Moderation
  class Error < StandardError; end
  class NeedsConfirmation < Error; end
  class Refusal < Error; end
end
