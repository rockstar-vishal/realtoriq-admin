# frozen_string_literal: true

# Open /rails/mailers/moderation_mailer when a report exists. Demo firms are
# preferred so a preview never invents a tenant. This does not write.
class ModerationMailerPreview < ActionMailer::Preview
  def report_filed
    ModerationMailer.report_filed(sample_report.id, Ops::FailedJobsAlertJob::DEFAULT_RECIPIENT)
  end

  def warning
    ModerationMailer.warning(sample_warning.id)
  end

  def suspension
    warning = BrokerWarning.across_firms
      .joins(:firm)
      .where(firms: { suspension_kind: "moderation" })
      .where.not(firms: { suspended_until: nil })
      .order(created_at: :desc)
      .first
    warning ||= sample_warning
    ModerationMailer.suspension(warning.id)
  end

  private

  def sample_report
    scope = BrokerReport.across_firms.order(created_at: :desc)
    demo_ids = Firm.where(field_demo: true).select(:id)
    scope.where(reported_firm_id: demo_ids).first || scope.first ||
      raise("File a broker report first, then open this preview.")
  end

  def sample_warning
    scope = BrokerWarning.across_firms.order(created_at: :desc)
    demo_ids = Firm.where(field_demo: true).select(:id)
    scope.where(firm_id: demo_ids).first || scope.first ||
      raise("Send a warning first, then open this preview.")
  end
end
