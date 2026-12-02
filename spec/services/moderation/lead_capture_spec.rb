# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Suspended firms still capture leads" do
  let(:firm) { create(:firm, status: :active) }
  let!(:owner) { create(:user, :super_admin, firm:) }
  let!(:status) { create(:lead_status, :new_lead) }
  let!(:under_construction) { create(:property_type, name: "Under construction") }
  let!(:home) { create(:typology, name: "2 BHK", code: "2_bhk_capture") }
  let!(:city) { create(:city, name: "Pune Capture", state: "Maharashtra") }
  let!(:locality) { create(:locality, city:, name: "Baner Capture") }
  let!(:website_source) { create(:lead_source, name: "Website", category: "other") }
  let!(:meta_source) { create(:lead_source, name: "Social / Meta", category: "social") }
  let!(:microsite_source) { create(:lead_source, name: "Builder Microsite", category: "other") }

  before do
    status
    under_construction
    meta_source
    microsite_source
    firm.suspend!(reason: "Three warnings in 12 months (latest: Spam Listings)")
  end

  it "saves a Facebook lead" do
    Current.firm = firm
    project = create(:project, firm:, city:, locality:, starting_budget: 12_000_000)
    create(:project_typology, project:, typology: home)
    connection = create(:facebook_connection, firm:, connected_by_user: owner)
    page = create(:facebook_page, firm:, facebook_connection: connection)
    form = create(:facebook_lead_form, firm:, facebook_page: page, project:, category: "residential")

    result = Facebook::LeadImporter.call(
      import: create(:facebook_lead_import, firm:, facebook_page: page),
      form:,
      payload: {
        "field_data" => [
          { "name" => "full_name", "values" => [ "Rhea Kapoor" ] },
          { "name" => "phone_number", "values" => [ "9876500191" ] }
        ]
      }
    )

    expect(result.status).to eq(:created), result.error.to_s
    expect(result.lead.firm_id).to eq(firm.id)
  end

  it "saves an inbound lead" do
    project = create(:project, firm:, city:, locality:, name: "Lodha Palava Capture", starting_budget: 14_200_000)
    create(:project_typology, project:, typology: home)

    result = Inbound::ReceiveLead.call(
      firm:, channel: "general", kind: "projects",
      payload: { "name" => "Rahul Sharma", "mobile" => "9876500192", "listing" => project.code }
    )

    expect(result).to be_ok
    expect(result.status).to eq("created")
    expect(result.lead.firm_id).to eq(firm.id)
    expect(result.lead.lead_source).to eq(website_source)
  end

  it "saves a LaunchIQ push" do
    catalog = create(:project, :catalog, firm: nil, city:, locality:, external_ref: "PRMCAP01",
      starting_budget: 8_000_000, name: "Market Shop Capture")
    create(:project_typology, project: catalog, typology: home, starting_price: 8_000_000)
    Current.firm = firm
    link = ProjectShareLink.create!(firm:, user: owner, project: catalog)

    result = Realtoriq::ReceiveEnquiry.call(
      event: "enquiry",
      pushed_at: Time.current.utc.iso8601,
      submitted_at: Time.current.utc.iso8601,
      enquiry_id: SecureRandom.uuid,
      project_code: "PRMCAP01",
      share_token: link.token,
      name: "Meera Shah",
      phone: "9876500193"
    )

    expect(result).to be_ok
    expect(Lead.unscoped.where(firm:, mobile: "+919876500193")).to exist
  end

  it "saves a repeat LaunchIQ enquiry and does not email the suspended firm" do
    catalog = create(:project, :catalog, firm: nil, city:, locality:, external_ref: "PRMCAP02",
      starting_budget: 8_000_000, name: "Market Shop Repeat")
    create(:project_typology, project: catalog, typology: home, starting_price: 8_000_000)
    Current.firm = firm
    link = ProjectShareLink.create!(firm:, user: owner, project: catalog)
    payload = {
      event: "enquiry",
      pushed_at: Time.current.utc.iso8601,
      submitted_at: Time.current.utc.iso8601,
      project_code: "PRMCAP02",
      share_token: link.token,
      name: "Meera Shah",
      phone: "9876500195"
    }

    first = Realtoriq::ReceiveEnquiry.call(payload.merge(enquiry_id: SecureRandom.uuid))
    expect(first).to be_ok
    lead = Lead.unscoped.find_by!(firm:, mobile: "+919876500195")

    expect {
      second = Realtoriq::ReceiveEnquiry.call(payload.merge(enquiry_id: SecureRandom.uuid, message: "Is this still available?"))
      expect(second).to be_ok
    }.not_to have_enqueued_job(Realtoriq::EnquiryMailJob)

    followup = LeadFollowup.unscoped.find_by!(lead_id: lead.id)
    expect(followup.comment).to include("Marketplace enquiry")
    expect(followup.comment).to include("Is this still available?")
  end

  it "still refuses a firm that is pending" do
    firm.update!(status: "pending", suspension_kind: nil, suspended_at: nil, suspension_reason: nil)
    Current.firm = firm
    project = create(:project, firm:, city:, locality:, starting_budget: 12_000_000)
    create(:project_typology, project:, typology: home)
    connection = create(:facebook_connection, firm:, connected_by_user: owner)
    page = create(:facebook_page, firm:, facebook_connection: connection)
    form = create(:facebook_lead_form, firm:, facebook_page: page, project:, category: "residential")

    result = Facebook::LeadImporter.call(
      import: create(:facebook_lead_import, firm:, facebook_page: page),
      form:,
      payload: {
        "field_data" => [
          { "name" => "full_name", "values" => [ "Rhea Kapoor" ] },
          { "name" => "phone_number", "values" => [ "9876500194" ] }
        ]
      }
    )

    expect(result.status).to eq(:invalid)
    expect(result.error).to eq("This firm is not active.")
  end

  it "does not send match digests to a suspended firm" do
    expect(Matches::Eligible.firm?(firm)).to be(false)
  end
end
