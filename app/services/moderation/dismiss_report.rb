# frozen_string_literal: true

module Moderation
  # Closes a report without a warning, then tells the reporter we reviewed it.
  class DismissReport
    def self.call(report:, admin:, note:)
      new(report:, admin:, note:).call
    end

    def initialize(report:, admin:, note:)
      @report = report
      @admin = admin
      @note = note.to_s.strip
    end

    def call
      raise Refusal, "A note is required." if note.blank?
      raise Refusal, "Keep the note under 2,000 characters." if note.length > 2_000

      ApplicationRecord.transaction do
        report.lock!
        raise Refusal, "This report is already closed." unless report.status_new? || report.status_in_review?

        report.update!(
          status: "dismissed",
          reviewed_by_admin: admin,
          reviewed_at: Time.current,
          resolution_note: note
        )
        AuditEvent.record!(
          actor: admin, subject: report, firm: report.reported_firm,
          action: "broker_report.dismissed", metadata: { note: }
        )
      end
      NotifyReporter.call(report)
      report
    end

    private

    attr_reader :report, :admin, :note
  end
end
