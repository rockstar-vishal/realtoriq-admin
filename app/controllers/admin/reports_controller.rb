# frozen_string_literal: true

module Admin
  class ReportsController < BaseController
    before_action :set_report, only: %i[show mark_in_review dismiss warn]

    def index
      @tab = params[:tab].presence_in(BrokerReport::STATUSES) || "new"
      scope = BrokerReport.across_firms.where(status: @tab)
      scope = scope.admin_search(params[:q]) if params[:q].present?
      scope = scope.where(reason: params[:reason]) if BrokerReport::REASONS.include?(params[:reason])
      @counts = BrokerReport.across_firms.group(:status).count
      @pagy, @reports = pagy(scope.order(created_at: :desc))
      ActiveRecord::Associations::Preloader.new(
        records: @reports,
        associations: [ :reported_firm, :reporter_user, :firm, { property: %i[typology locality] } ]
      ).call
      @snapshots = snapshots_for(@reports.map(&:reported_firm).uniq)
      open_counts = BrokerReport.across_firms.where(status: BrokerReport::OPEN_STATUSES)
        .group(:reported_firm_id).having("COUNT(*) > 1").count
      @open_clusters = Firm.where(id: open_counts.keys).order(:name).map { |firm| [ firm, open_counts[firm.id] ] }
    end

    def show
      @firm = @report.reported_firm
      @counting = @firm.counting_warnings.count
      @report_count = @firm.reports_received.where("broker_reports.created_at >= ?", 12.months.ago).count
      @warnings = @firm.broker_warnings.includes(:admin_user).order(created_at: :desc)
      @dismissed = @firm.reports_received.status_dismissed.includes(:reviewed_by_admin).order(reviewed_at: :desc)
      @others = @firm.reports_received.where(status: BrokerReport::OPEN_STATUSES).where.not(id: @report.id)
        .includes(:firm, :reporter_user).order(created_at: :desc)
      @message = Moderation::WarningTemplate.for(@report)
      @third = @counting == 2 && (@report.status_new? || @report.status_in_review?)
      @manual_suspension = @third && @firm.suspended? && @firm.suspension_kind == "manual"
      @user_count = @firm.users.count
    end

    def mark_in_review
      Moderation::MarkInReview.call(report: @report, admin: current_admin)
      redirect_to admin_report_path(@report), notice: "Marked in review."
    rescue Moderation::Refusal => e
      redirect_to admin_report_path(@report), alert: e.message
    end

    def dismiss
      Moderation::DismissReport.call(report: @report, admin: current_admin, note: params[:note])
      redirect_to admin_report_path(@report), notice: "Report dismissed. The reporter has been told we reviewed it."
    rescue Moderation::Refusal => e
      redirect_to admin_report_path(@report), alert: e.message
    end

    def warn
      result = Moderation::SendWarning.call(
        report: @report,
        admin: current_admin,
        message: params[:message],
        also_ids: params[:also_report_ids],
        confirmed: params[:confirm_suspension] == "1"
      )
      firm_name = @report.reported_firm.name
      if result.warning.emailed_at.nil?
        redirect_to admin_report_path(@report), alert: "Warning #{result.warning.sequence} of 3 recorded, " \
          "but #{firm_name} has no super admin email, so it wasn't emailed. " \
          "Add an email to their super admin, then contact them."
      else
        notice = if result.suspended
          "Warning #{result.warning.sequence} of 3 sent. #{firm_name} is suspended for 30 days."
        else
          "Warning #{result.warning.sequence} of 3 sent."
        end
        redirect_to admin_report_path(@report), notice:
      end
    rescue Moderation::NeedsConfirmation
      redirect_to admin_report_path(@report), alert: "Sending the 3rd warning suspends the firm. Confirm it in the dialog."
    rescue Moderation::Refusal => e
      redirect_to admin_report_path(@report), alert: e.message
    end

    private

    def set_report
      @report = BrokerReport.across_firms.includes(
        :reported_firm, :reporter_user, :firm, :reviewed_by_admin,
        property: %i[typology locality created_by_user]
      ).find(params[:id])
    end

    def snapshots_for(firms)
      firms.each_with_object({}) do |firm, map|
        next if firm.nil?

        map[firm.id] = {
          warnings: firm.counting_warnings.count,
          reports: firm.reports_received.where("broker_reports.created_at >= ?", 12.months.ago).count
        }
      end
    end
  end
end
