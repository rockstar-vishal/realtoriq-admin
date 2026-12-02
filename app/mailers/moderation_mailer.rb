# frozen_string_literal: true

# Ops gets the report. The warned firm's super admin gets the warning or the
# suspension. Arguments are ids: a FirmScoped row cannot ride on GlobalID
# once the tenant is unset.
class ModerationMailer < ApplicationMailer
  def report_filed(report_id, to)
    @report = BrokerReport.across_firms.includes(
      :reported_firm, :reporter_user, :firm, property: %i[typology locality]
    ).find(report_id)
    @reported = @report.reported_firm
    @reporter_firm = @report.firm
    @reporter = @report.reporter_user
    @warning_count = @reported.counting_warnings.count
    @report_count = @reported.reports_received.where("broker_reports.created_at >= ?", 12.months.ago).count
    @reason = Moderation::Labels.reason(@report.reason)
    @listing = listing_line(@report.property)
    @filed = "#{Moderation::Clock.stamp(@report.created_at)} IST"
    @url = admin_report_url(@report)
    mail(
      to:,
      subject: Moderation::Clock.subject(
        "Report: #{@reporter_firm.name} reported #{@reported.name} (#{@reason})"
      )
    )
  end

  def warning(warning_id)
    load_warning(warning_id)
    mail(
      to: @to,
      reply_to: Ops::FailedJobsAlertJob::DEFAULT_RECIPIENT,
      subject: "Warning #{@warning.sequence} of 3 from RealtorIQ"
    )
  end

  def suspension(warning_id)
    load_warning(warning_id)
    @until_date = Moderation::Clock.date(@firm.suspended_until)
    mail(
      to: @to,
      reply_to: Ops::FailedJobsAlertJob::DEFAULT_RECIPIENT,
      subject: Moderation::Clock.subject(
        "#{@firm.name} is suspended on RealtorIQ until #{@until_date}"
      )
    )
  end

  private

  def load_warning(warning_id)
    @warning = BrokerWarning.across_firms.includes(:firm).find(warning_id)
    @firm = @warning.firm
    @recipient = Moderation::Recipient.for(@firm)
    @to = @recipient.email
    raise ArgumentError, "No email for firm #{@firm.id}" if @to.blank?
  end

  def listing_line(property)
    return "None attached" if property.nil?

    "#{property.title} · ₹#{grouped_rupees(property.price)} · #{property.listing_for.to_s.humanize}"
  end

  # Indian grouping, same as the admin rupees helper. ActionMailer in Rails 8
  # does not expose helpers the way a controller does.
  def grouped_rupees(amount)
    digits = amount.to_i.abs.to_s
    grouped = if digits.length <= 3
      digits
    else
      head = digits[0..-4].reverse.scan(/\d{1,2}/).join(",").reverse
      "#{head},#{digits[-3..]}"
    end
    "#{"-" if amount.to_i.negative?}#{grouped}"
  end
end
