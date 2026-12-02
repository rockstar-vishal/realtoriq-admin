# frozen_string_literal: true

module Moderation
  # Ends a moderation suspension and resets the warning count. Not activate!:
  # that refuses a lapsed subscription, and a lapsed firm should land on the
  # lapsed-subscription screen, not stay suspended.
  class LiftSuspension
    def self.call(firm:, actor:)
      new(firm:, actor:).call
    end

    def initialize(firm:, actor:)
      @firm = firm
      @actor = actor
    end

    def call
      firm.with_lock do
        return firm unless firm.suspended? && firm.suspension_kind == "moderation"

        firm.update!(
          status: "active",
          suspended_at: nil,
          suspended_until: nil,
          suspension_reason: nil,
          suspension_kind: nil,
          warnings_reset_at: Time.current
        )
        AuditEvent.record!(
          actor:, subject: firm, action: "firm.suspension_lifted",
          metadata: { via: actor.present? ? "ops" : "job" }
        )
      end
      firm
    end

    private

    attr_reader :firm, :actor
  end
end
