# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Admin moderation" do
  before { sign_in_admin }

  let(:reported) { create(:firm, name: "Shree Sai Realty") }
  let(:reporter_firm) { create(:firm, name: "Nest Realty") }
  let!(:owner) { create(:user, :super_admin, firm: reported, name: "Sandeep Patil", email: "sandeep@shreesai.example") }
  let!(:reporter) { create(:user, :super_admin, firm: reporter_firm, name: "Priya Kulkarni") }
  let(:body) { "The same flat is listed again at a different price and the photos are old. " * 4 }

  def file_report
    Current.set(firm: reporter_firm) do
      BrokerReport.create!(
        firm: reporter_firm, reporter_user: reporter, reported_firm: reported,
        reason: "spam_listings", body:, also_blocked: true
      )
    end
  end

  it "counts new reports in the nav and runs every review action" do
    report = file_report
    other = Current.set(firm: reporter_firm) do
      BrokerReport.create!(
        firm: reporter_firm, reporter_user: reporter, reported_firm: reported,
        reason: "duplicate_listings", body:, also_blocked: false
      )
    end

    get admin_firms_path
    link = Nokogiri::HTML(response.body).at_css(%(a[href="#{admin_reports_path}"]))
    expect(link.text).to include("Reports")
    expect(link.at_css(".tag-solid").text).to eq("2")

    get admin_reports_path
    expect(response.body).to include("Shree Sai Realty has 2 open reports")
    expect(response.body).to include("Priya Kulkarni")
    expect(response.body).to include("Spam Listings")

    get admin_reports_path(q: "Nest", reason: "spam_listings")
    expect(response.body).to include(report.id)
    expect(response.body).not_to include(other.id)

    get admin_report_path(report)
    expect(response.body).to include("Report on Shree Sai Realty")
    expect(response.body).to include("Also blocked")
    expect(response.body).to include("Send Warning")
    expect(response.body).to include("Close with this warning")

    patch mark_in_review_admin_report_path(report)
    expect(report.reload).to be_status_in_review
    expect(AuditEvent.where(action: "broker_report.marked_in_review", subject: report)).to exist

    patch dismiss_admin_report_path(report)
    expect(response).to redirect_to(admin_report_path(report))
    follow_redirect!
    expect(response.body).to include("A note is required.")
    expect(report.reload).to be_status_in_review

    patch dismiss_admin_report_path(other), params: { note: "Pricing dispute between firms" }
    expect(other.reload).to be_status_dismissed
    expect(Notification.across_firms.find_by(dedupe_key: "broker_report_reviewed:#{other.id}")).to be_present

    kept = file_report
    post warn_admin_report_path(kept), params: { message: "Please remove the duplicate listings." }
    expect(kept.reload).to be_status_warned
    expect(reported.counting_warnings.count).to eq(1)

    warning = reported.broker_warnings.sole
    patch withdraw_admin_warning_path(warning), params: { note: "The firm corrected the listings." }
    expect(warning.reload).to be_withdrawn
    expect(reported.counting_warnings.count).to eq(0)
    expect(reported.reload).to be_active

    2.times do
      row = file_report
      post warn_admin_report_path(row), params: { message: "Please correct the listings." }
    end
    third = file_report
    post warn_admin_report_path(third), params: { message: "Please correct the listings." }
    expect(reported.reload).to be_active
    expect(flash[:alert]).to include("Confirm it in the dialog")

    post warn_admin_report_path(third), params: {
      message: "Please correct the listings.", confirm_suspension: "1"
    }
    expect(reported.reload.suspension_kind).to eq("moderation")

    get admin_firm_path(reported, tab: "moderation")
    expect(response.body).to include("Lift Now")
    expect(response.body).to include("Reports against this firm")
    expect(response.body).to include("Reports this firm filed")

    patch lift_admin_firm_path(reported)
    expect(reported.reload).to be_active
    expect(reported.warnings_reset_at).to be_present
    expect(AuditEvent.where(subject: reported, action: "firm.suspension_lifted").count).to eq(1)
  end

  it "records the warning and alerts when the firm has no email" do
    owner.update!(email: nil)
    report = file_report

    post warn_admin_report_path(report), params: { message: "Please correct the listings." }

    expect(report.reload).to be_status_warned
    expect(reported.broker_warnings.sole.emailed_at).to be_nil
    expect(flash[:alert]).to eq(
      "Warning 1 of 3 recorded, but Shree Sai Realty has no super admin email, " \
      "so it wasn't emailed. Add an email to their super admin, then contact them."
    )

    get admin_firm_path(reported, tab: "moderation")
    expect(response.body).to include("Not emailed")
  end

  it "disables the third warning while the firm is suspended manually" do
    reported.suspend!(reason: "Payment overdue")
    2.times do
      row = file_report
      post warn_admin_report_path(row), params: { message: "Please correct the listings." }
    end
    third = file_report

    get admin_report_path(third)
    expect(response.body).to include("This firm is suspended manually. Activate it first, then send the 3rd warning.")
    button = Nokogiri::HTML(response.body).at_xpath("//button[contains(., 'Send Warning 3 of 3')]")
    expect(button["disabled"]).to be_present

    post warn_admin_report_path(third), params: {
      message: "Please correct the listings.", confirm_suspension: "1"
    }
    expect(flash[:alert]).to eq("This firm is suspended manually. Activate it first, then send the 3rd warning.")
    expect(reported.reload.suspension_kind).to eq("manual")
    expect(reported.suspended_until).to be_nil
    expect(reported.broker_warnings.count).to eq(2)
  end
end
