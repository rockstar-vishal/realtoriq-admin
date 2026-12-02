# frozen_string_literal: true

module Moderation
  # Lowers the counting total. It does not lift a suspension; Lift Now does that.
  class WithdrawWarning
    def self.call(warning:, admin:, note:)
      new(warning:, admin:, note:).call
    end

    def initialize(warning:, admin:, note:)
      @warning = warning
      @admin = admin
      @note = note.to_s.strip
    end

    def call
      raise Refusal, "A note is required." if note.blank?
      raise Refusal, "Keep the note under 2,000 characters." if note.length > 2_000

      warning.with_lock do
        raise Refusal, "This warning is already withdrawn." if warning.withdrawn?

        warning.update!(
          withdrawn_at: Time.current,
          withdrawn_by_admin: admin,
          withdraw_note: note
        )
        AuditEvent.record!(
          actor: admin, subject: warning, firm: warning.firm,
          action: "broker_warning.withdrawn", metadata: { note: }
        )
      end
      warning
    end

    private

    attr_reader :warning, :admin, :note
  end
end
