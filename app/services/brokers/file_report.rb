# frozen_string_literal: true

module Brokers
  class FileReport
    Result = Struct.new(:ok?, :status, :error_code, :error_message, :report, :firm, keyword_init: true)
    OpenReport = Class.new(StandardError)
    DailyLimit = Class.new(StandardError)

    def self.call(viewer:, user:, firm_id:, attributes:)
      new(viewer:, user:, firm_id:, attributes:).call
    end

    def initialize(viewer:, user:, firm_id:, attributes:)
      @viewer = viewer
      @user = user
      @firm_id = firm_id
      @attributes = attributes.to_h.symbolize_keys
    end

    def call
      state, firm = Access.action(viewer:, firm_id:)
      return failure("not_found", "This Broker Isn't on the Marketplace", :not_found) if state == :not_found
      return failure("invalid_target", "You can't moderate this broker.", :unprocessable_content) if state == :invalid_target

      reason = attributes[:reason].to_s
      return failure("invalid", "Choose a reason.", :unprocessable_content) unless BrokerReport::REASONS.include?(reason)

      text = BrokerReport.clean_body(attributes[:body])
      if text.length < BrokerReport::BODY_MIN
        return failure("invalid", "Write at least 200 characters.", :unprocessable_content)
      end
      if text.length > BrokerReport::BODY_MAX
        return failure("invalid", "Keep the report to 2,000 characters.", :unprocessable_content)
      end

      property = resolve_property(firm)
      if property == :invalid
        return failure("invalid", "That listing isn't one you can report for this broker.", :unprocessable_content)
      end

      report = write(firm, reason, text, property)
      BrokerReports::Filed.call(report)
      Result.new(ok?: true, report:, firm:)
    rescue OpenReport
      failure(
        "report_already_open",
        "You've Already Reported This Broker. We're Reviewing It",
        :conflict
      )
    rescue DailyLimit
      failure("report_limit_reached", "You Can Send Up to 5 Reports a Day", :too_many_requests)
    end

    private

    attr_reader :viewer, :user, :firm_id, :attributes

    def write(firm, reason, text, property)
      report = nil
      BrokerReport.transaction do
        viewer.lock!
        raise OpenReport if BrokerReport.exists?(reported_firm_id: firm.id, status: BrokerReport::OPEN_STATUSES)

        raise DailyLimit if daily_count >= BrokerReport::DAILY_LIMIT

        report = BrokerReport.create!(
          reporter_user: user,
          reported_firm: firm,
          property:,
          reason:,
          body: text,
          also_blocked: also_block?,
          status: "new"
        )
        SetBlock.block!(firm:, user:) if report.also_blocked?
        AuditEvent.record!(
          actor: user, firm: viewer, subject: firm, action: "broker.reported",
          metadata: { reason: report.reason }
        )
      end
      report
    end

    def daily_count
      start = Time.find_zone!(Lead::NCD_ZONE).now.beginning_of_day
      BrokerReport.where(created_at: start...(start + 1.day)).count
    end

    def also_block?
      ActiveModel::Type::Boolean.new.cast(attributes[:also_block]) == true
    end

    def resolve_property(reported)
      raw = attributes[:property_id].presence
      return nil if raw.blank?

      property = Property.unscoped.find_by(id: raw)
      return :invalid if property.nil? || property.firm_id != reported.id
      return property if on_marketplace?(property) || mapped?(property)

      :invalid
    end

    def on_marketplace?(property)
      property.listed_on_marketplace? && property.available? &&
        Firm.marketplace_eligible.exists?(id: property.firm_id)
    end

    def mapped?(property)
      LeadProperty.unscoped.exists?(firm_id: viewer.id, property_id: property.id)
    end

    def failure(code, message, status)
      Result.new(ok?: false, status:, error_code: code, error_message: message)
    end
  end
end
