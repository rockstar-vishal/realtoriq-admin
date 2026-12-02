# frozen_string_literal: true

module Moderation
  # One warning can close several open reports on the same firm. The 3rd
  # counting warning suspends the firm for 30 days, and only after ops confirms.
  class SendWarning
    Result = Struct.new(:warning, :reports, :suspended, keyword_init: true)

    def self.call(report:, admin:, message:, also_ids:, confirmed:)
      result = nil
      ApplicationRecord.transaction do
        result = new(report:, admin:, message:, also_ids:, confirmed:).apply
      end
      deliver(result)
      result
    end

    def self.deliver(result)
      recipient = Moderation::Recipient.for(result.warning.firm)
      if recipient.email.present?
        if result.suspended
          ModerationMailer.suspension(result.warning.id).deliver_later
        else
          ModerationMailer.warning(result.warning.id).deliver_later
        end
        result.warning.update!(emailed_at: Time.current)
      else
        Rails.logger.error("[moderation] warning #{result.warning.id} has no super admin email")
      end
      result.reports.each { |row| NotifyReporter.call(row) }
    end

    def initialize(report:, admin:, message:, also_ids:, confirmed:)
      @report = report
      @admin = admin
      @message = message.to_s.strip
      @also_ids = Array(also_ids).map(&:to_s)
      @confirmed = confirmed
    end

    def apply
      raise Refusal, "Write the message to the firm's super admin." if message.blank?
      raise Refusal, "Keep the message under 5,000 characters." if message.length > 5_000

      firm = report.reported_firm
      firm.lock!
      raise Refusal, "This report is already closed." unless report.status_new? || report.status_in_review?

      sequence = firm.counting_warnings.count + 1
      if sequence > 3
        raise Refusal, "This firm already has 3 warnings in the last 12 months."
      end
      # A manual suspension must never become a 30-day moderation suspension.
      # The lift job would reopen the firm, including one suspended for non-payment.
      if sequence == 3 && firm.suspended? && firm.suspension_kind == "manual"
        raise Refusal, "This firm is suspended manually. Activate it first, then send the 3rd warning."
      end
      raise NeedsConfirmation if sequence == 3 && !confirmed

      rows = reports_to_close(firm)
      warning = firm.broker_warnings.create!(
        admin_user: admin,
        message:,
        sequence:,
        suspends: sequence == 3
      )
      now = Time.current
      rows.each do |row|
        row.update!(
          status: "warned",
          broker_warning_id: warning.id,
          reviewed_by_admin: admin,
          reviewed_at: now
        )
      end
      AuditEvent.record!(
        actor: admin, subject: warning, firm:,
        action: "broker_warning.sent",
        metadata: { sequence:, report_ids: rows.map(&:id), suspends: warning.suspends }
      )

      suspended = false
      if sequence == 3
        suspend(firm, warning)
        suspended = true
      end
      Result.new(warning:, reports: rows, suspended:)
    end

    private

    attr_reader :report, :admin, :message, :also_ids, :confirmed

    def reports_to_close(firm)
      ids = ([ report.id ] + also_ids).uniq
      rows = BrokerReport.across_firms
        .where(id: ids, reported_firm_id: firm.id, status: BrokerReport::OPEN_STATUSES)
        .lock
        .to_a
      raise Refusal, "This report is already closed." unless rows.any? { |row| row.id == report.id }

      rows
    end

    def suspend(firm, warning)
      until_at = 30.days.from_now
      reason = "Three warnings in 12 months (latest: #{Labels.reason(report.reason)})"
      firm.update!(
        status: "suspended",
        suspension_kind: "moderation",
        suspended_at: Time.current,
        suspended_until: until_at,
        suspension_reason: reason
      )
      AuditEvent.record!(
        actor: admin, subject: firm, action: "firm.suspended",
        metadata: { reason:, kind: "moderation", until: until_at.iso8601, broker_warning_id: warning.id }
      )
    end
  end
end
