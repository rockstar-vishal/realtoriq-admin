# frozen_string_literal: true

module Moderation
  # new → in_review. Closing the report is a separate action.
  class MarkInReview
    def self.call(report:, admin:)
      new(report:, admin:).call
    end

    def initialize(report:, admin:)
      @report = report
      @admin = admin
    end

    def call
      report.with_lock do
        return report if report.status_in_review?
        raise Refusal, "This report is already closed." unless report.status_new?

        report.update!(status: "in_review")
        AuditEvent.record!(
          actor: admin, subject: report, firm: report.reported_firm,
          action: "broker_report.marked_in_review"
        )
      end
      report
    end

    private

    attr_reader :report, :admin
  end
end
