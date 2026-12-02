# frozen_string_literal: true

module BrokerReports
  # Runs after the report commits. BM1 tells the reporter. BM2 adds the ops
  # email in this same service.
  class Filed
    def self.call(report)
      firm = Firm.find(report.reported_firm_id)
      Notifications::Record.call(
        user: report.reporter_user,
        kind: "broker_report_received",
        title: "Report Received",
        body: "We've got your report about #{firm.name}. Our team will review it and let you know here. They won't see your name.",
        dedupe_key: "broker_report_received:#{report.id}",
        data: { "page" => "brokers", "item" => report.reported_firm_id }
      )
    end
  end
end
