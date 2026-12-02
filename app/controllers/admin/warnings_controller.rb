# frozen_string_literal: true

module Admin
  class WarningsController < BaseController
    def withdraw
      warning = BrokerWarning.across_firms.find(params[:id])
      Moderation::WithdrawWarning.call(warning:, admin: current_admin, note: params[:note])
      redirect_back fallback_location: admin_firm_path(warning.firm, tab: "moderation"),
        notice: "Warning withdrawn. The suspension, if any, is unchanged."
    rescue Moderation::Refusal => e
      redirect_back fallback_location: admin_reports_path, alert: e.message
    end
  end
end
