# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Moderation warnings" do
  include ActiveSupport::Testing::TimeHelpers
  include ActiveJob::TestHelper

  let(:admin) { create(:admin_user, name: "Ananya Ops") }
  let(:reported) { create(:firm, name: "Shree Sai Realty") }
  let(:reporter_firm) { create(:firm, name: "Nest Realty") }
  let!(:owner) { create(:user, :super_admin, firm: reported, name: "Sandeep Patil", email: "sandeep@shreesai.example") }
  let!(:reporter) { create(:user, :super_admin, firm: reporter_firm, name: "Priya Kulkarni", mobile: "+919800011763") }
  let!(:subscription) { create(:subscription, firm: reported) }

  def body
    "The same flat is listed again at a different price and the photos are old. " * 4
  end

  def file_report(reason: "spam_listings", firm: reporter_firm, user: reporter)
    Current.set(firm:) do
      BrokerReport.create!(
        firm:, reporter_user: user, reported_firm: reported, reason:, body:, also_blocked: false
      )
    end
  end

  def warn(report, confirmed: false, also_ids: [])
    Moderation::SendWarning.call(
      report:, admin:, message: "Please correct the listings.", also_ids:, confirmed:
    )
  end

  describe "counting" do
    it "ignores warnings older than 12 months and withdrawn warnings" do
      travel_to(Time.zone.parse("2026-12-02 12:00")) do
        Current.firm = reported
        old = reported.broker_warnings.create!(admin_user: admin, message: "Old", sequence: 1, created_at: 13.months.ago)
        withdrawn = reported.broker_warnings.create!(
          admin_user: admin, message: "Withdrawn", sequence: 1, withdrawn_at: Time.current
        )
        current = reported.broker_warnings.create!(admin_user: admin, message: "Current", sequence: 1)

        expect(reported.counting_warnings).to contain_exactly(current)
        expect(reported.counting_warnings).not_to include(old, withdrawn)
      end
    end

    it "resets the count after a lift" do
      Current.firm = reported
      warning = reported.broker_warnings.create!(admin_user: admin, message: "One", sequence: 1, created_at: 1.day.ago)
      reported.update!(warnings_reset_at: Time.current)

      expect(reported.counting_warnings).not_to include(warning)

      fresh = reported.broker_warnings.create!(admin_user: admin, message: "After", sequence: 1)
      expect(reported.counting_warnings).to contain_exactly(fresh)
    end

    it "numbers each warning from the count at the time it is sent" do
      first = warn(file_report)
      second = warn(file_report(reason: "duplicate_listings"))

      expect(first.warning.sequence).to eq(1)
      expect(second.warning.sequence).to eq(2)
      expect(reported.counting_warnings.pluck(:sequence)).to contain_exactly(1, 2)
    end
  end

  describe "warn" do
    it "closes the ticked reports and emails the super admin with no reporter data" do
      first = file_report
      other_firm = create(:firm, name: "Om Properties")
      other_user = create(:user, :super_admin, firm: other_firm, name: "Rakesh More", mobile: "+919800022222")
      second = file_report(reason: "duplicate_listings", firm: other_firm, user: other_user)

      result = warn(first, also_ids: [ second.id ])
      perform_enqueued_jobs

      expect(first.reload).to be_status_warned
      expect(second.reload).to be_status_warned
      expect(second.broker_warning_id).to eq(result.warning.id)
      mail = ActionMailer::Base.deliveries.last
      expect(mail.to).to eq([ "sandeep@shreesai.example" ])
      expect(mail.subject).to eq("Warning 1 of 3 from RealtorIQ")
      expect(mail.reply_to).to eq([ "realtoriq@kgen.tech" ])
      text = mail.text_part.body.decoded
      html = mail.html_part.body.decoded
      [ text, html ].each do |part|
        expect(part).to include("Please correct the listings.")
        expect(part).not_to include("Priya")
        expect(part).not_to include("Nest Realty")
        expect(part).not_to include("+919800011763")
        expect(part).not_to include("Rakesh")
        expect(part).not_to include("Om Properties")
        expect(part).not_to include("+919800022222")
      end
      expect(Notification.across_firms.where(kind: "broker_report_reviewed").count).to eq(2)
    end

    it "refuses a third warning without confirmation and does not email" do
      2.times { |n| warn(file_report(reason: BrokerReport::REASONS[n])) }
      ActionMailer::Base.deliveries.clear

      expect {
        warn(file_report(reason: "other"), confirmed: false)
      }.to raise_error(Moderation::NeedsConfirmation)

      expect(reported.reload).to be_active
      expect(reported.broker_warnings.count).to eq(2)
      expect(ActionMailer::Base.deliveries).to be_empty
    end

    it "refuses a third warning while the firm is suspended manually" do
      reported.suspend!(reason: "Payment overdue", actor: admin)
      warn(file_report)
      warn(file_report(reason: "duplicate_listings"))
      report = file_report(reason: "other")
      ActionMailer::Base.deliveries.clear

      expect {
        warn(report, confirmed: true)
      }.to raise_error(
        Moderation::Refusal,
        "This firm is suspended manually. Activate it first, then send the 3rd warning."
      )

      reported.reload
      expect(reported).to be_suspended
      expect(reported.suspension_kind).to eq("manual")
      expect(reported.suspended_until).to be_nil
      expect(reported.broker_warnings.count).to eq(2)
      expect(report.reload).to be_status_new
      expect(ActionMailer::Base.deliveries).to be_empty
    end

    it "emails the earliest-created super admin when the firm has more than one" do
      owner.update!(created_at: 2.days.ago, email: "first@shreesai.example")
      # The users table allows one super admin per firm. This example drops
      # that index inside the spec transaction, which rolls the index back.
      ActiveRecord::Base.connection.execute("DROP INDEX index_users_one_super_admin_per_firm")
      create(
        :user, :super_admin, firm: reported, name: "Later Admin",
        email: "later@shreesai.example", created_at: 1.hour.ago
      )

      warn(file_report)
      perform_enqueued_jobs

      expect(ActionMailer::Base.deliveries.last.to).to eq([ "first@shreesai.example" ])
      expect(Moderation::Recipient.for(reported).email).to eq("first@shreesai.example")
    end

    it "suspends for 30 days on the confirmed third warning and sends the suspension email" do
      period_end = subscription.current_period_end
      2.times { |n| warn(file_report(reason: BrokerReport::REASONS[n])) }
      ActionMailer::Base.deliveries.clear

      result = warn(file_report(reason: "abusive_behaviour"), confirmed: true)
      perform_enqueued_jobs

      reported.reload
      expect(result.suspended).to be(true)
      expect(reported).to be_suspended
      expect(reported.suspension_kind).to eq("moderation")
      expect(reported.suspended_until).to be_within(1.minute).of(30.days.from_now)
      expect(reported.suspension_reason).to eq("Three warnings in 12 months (latest: Abusive Behaviour)")
      expect(subscription.reload.current_period_end).to eq(period_end)
      mail = ActionMailer::Base.deliveries.last
      expect(mail.subject).to include("is suspended on RealtorIQ until")
      expect(mail.subject).not_to include("Warning")
      expect(mail.text_part.body.decoded).not_to include("Priya")
      expect(mail.html_part.body.decoded).not_to include("Nest Realty")
      expect(ActionMailer::Base.deliveries.map(&:subject)).not_to include("Warning 3 of 3 from RealtorIQ")
    end
  end

  describe "lift" do
    it "lifts only moderation suspensions, and a second run does nothing" do
      reported.update!(
        status: "suspended", suspension_kind: "moderation", suspended_at: 31.days.ago,
        suspended_until: 1.hour.ago, suspension_reason: "Three warnings in 12 months (latest: Other)"
      )
      manual = create(:firm, name: "Manual Realty")
      manual.update!(
        status: "suspended", suspension_kind: "manual", suspended_at: 2.days.ago,
        suspended_until: 1.hour.ago, suspension_reason: "Left as a manual suspension"
      )

      Moderation::LiftExpiredSuspensionsJob.perform_now
      Moderation::LiftExpiredSuspensionsJob.perform_now

      expect(reported.reload).to be_active
      expect(reported.suspension_kind).to be_nil
      expect(reported.warnings_reset_at).to be_present
      expect(manual.reload).to be_suspended
      expect(AuditEvent.where(subject: reported, action: "firm.suspension_lifted").count).to eq(1)
    end

    it "lifts from Lift Now" do
      reported.update!(
        status: "suspended", suspension_kind: "moderation", suspended_at: Time.current,
        suspended_until: 30.days.from_now, suspension_reason: "Three warnings in 12 months (latest: Other)"
      )

      Moderation::LiftSuspension.call(firm: reported, actor: admin)

      expect(reported.reload).to be_active
      expect(reported.warnings_reset_at).to be_present
    end
  end
end
