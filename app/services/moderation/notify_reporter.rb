# frozen_string_literal: true

module Moderation
  # The same note whether ops warned or dismissed. It never says which.
  module NotifyReporter
    module_function

    def call(report)
      firm = Firm.find(report.reported_firm_id)
      Notifications::Record.call(
        user: report.reporter_user,
        kind: "broker_report_reviewed",
        title: "Report Reviewed",
        body: "Thanks. We reviewed your report about #{firm.name} and took appropriate action.",
        dedupe_key: "broker_report_reviewed:#{report.id}",
        data: { "page" => "brokers", "item" => report.reported_firm_id }
      )
    end
  end
end
