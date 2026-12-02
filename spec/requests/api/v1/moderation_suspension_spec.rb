# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Moderation suspension sign-in" do
  let(:plan) { create(:plan) }
  let(:firm) { create(:firm, status: :active) }
  let!(:subscription) { create(:subscription, firm:, plan:) }
  let!(:user) { create(:user, :super_admin, firm:) }

  def headers
    post "/api/v1/auth/otp", params: { mobile: user.mobile }, as: :json
    request_id = response.parsed_body["request_id"]
    post "/api/v1/auth/verify", params: { request_id:, code: deliverer.last.code }, as: :json
    { "Authorization" => "Bearer #{response.parsed_body.fetch("access_token")}" }
  end

  def sign_in
    post "/api/v1/auth/otp", params: { mobile: user.mobile }, as: :json
    request_id = response.parsed_body["request_id"]
    post "/api/v1/auth/verify", params: { request_id:, code: deliverer.last.code }, as: :json
  end

  it "returns kind and until for a moderation suspension, and the old message for a manual one" do
    until_at = Time.zone.parse("2027-01-04 11:40")
    auth = headers
    firm.update!(
      status: "suspended", suspension_kind: "moderation", suspended_at: Time.current,
      suspended_until: until_at, suspension_reason: "Three warnings in 12 months (latest: Spam Listings)"
    )

    get "/api/v1/me", headers: auth
    body = response.parsed_body["error"]
    expect(body["code"]).to eq("account_suspended")
    expect(body["message"]).to eq(
      "This account is suspended until #{Moderation::Clock.stamp(until_at)}. Your super admin has the details by email."
    )
    expect(body["details"]).to eq("kind" => "moderation", "until" => until_at.iso8601)

    firm.suspend!(reason: "Payment overdue")
    sign_in
    manual = response.parsed_body["error"]
    expect(manual["code"]).to eq("account_suspended")
    expect(manual["message"]).to eq("This account is suspended. Contact your RM.")
    expect(manual["details"]).to eq("kind" => "manual", "until" => nil)
  end

  it "returns a lapsed firm to subscription_lapsed after the suspension lifts" do
    auth = headers
    subscription.update!(current_period_start: 2.months.ago.to_date, current_period_end: 1.day.ago.to_date)
    firm.update!(
      status: "suspended", suspension_kind: "moderation", suspended_at: Time.current,
      suspended_until: 30.days.from_now, suspension_reason: "Three warnings in 12 months (latest: Other)"
    )

    Moderation::LiftSuspension.call(firm:, actor: nil)

    get "/api/v1/me", headers: auth
    expect(response.parsed_body.dig("error", "code")).to eq("subscription_lapsed")
  end
end
