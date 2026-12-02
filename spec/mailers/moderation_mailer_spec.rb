# frozen_string_literal: true

require "rails_helper"

RSpec.describe ModerationMailer do
  let(:reported) { create(:firm, name: "Shree Sai Realty") }
  let(:reporter_firm) { create(:firm, name: "Nest\nRealty") }
  let(:reporter) { create(:user, :super_admin, firm: reporter_firm, name: "Priya Kulkarni") }

  it "escapes the report body and strips newlines from the subject" do
    Current.firm = reporter_firm
    report = BrokerReport.create!(
      firm: reporter_firm, reporter_user: reporter, reported_firm: reported,
      reason: "other", also_blocked: false,
      body: "#{"<script>alert(1)</script> " * 12}end"
    )

    mail = described_class.report_filed(report.id, "ops@example.com")

    expect(mail.subject).to eq("Report: Nest Realty reported Shree Sai Realty (Other)")
    expect(mail.subject).not_to include("\n")
    expect(mail.html_part.body.decoded).to include("&lt;script&gt;")
    expect(mail.html_part.body.decoded).not_to include("<script>")
    expect(mail.text_part.body.decoded).to include("<script>alert(1)</script>")
    expect(mail.html_part.body.decoded).to include("None attached")
  end

  it "prices an attached listing without a view helper" do
    Current.firm = reporter_firm
    property = create(:property, firm: reported, price: 12_500_000, building_name: "Sai Krupa Heights")
    report = BrokerReport.create!(
      firm: reporter_firm, reporter_user: reporter, reported_firm: reported, property:,
      reason: "spam_listings", also_blocked: true,
      body: "The same flat is listed again at a different price and the photos are old. " * 4
    )

    html = described_class.report_filed(report.id, "ops@example.com").html_part.body.decoded

    expect(html).to include("₹1,25,00,000")
    expect(html).to include(property.title)
  end
end
