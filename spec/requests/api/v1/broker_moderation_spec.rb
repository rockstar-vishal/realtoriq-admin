# frozen_string_literal: true

require "rails_helper"

RSpec.describe "API v1 broker moderation" do
  let(:plan) { create(:plan) }
  let(:city) { create(:city, name: "Pune") }
  let(:locality) { create(:locality, city:, name: "Baner") }
  let(:extra_locality) { create(:locality, city:, name: "Balewadi") }
  let(:typology) { create(:typology, name: "2 BHK") }
  let(:viewer) do
    create(:firm, status: :active, name: "Aarav Realty", city:, locality:,
      activated_at: Time.find_zone!("Asia/Kolkata").parse("2026-01-02 10:00"))
  end
  let(:target) do
    create(:firm, status: :active, name: "Shree Sai Realty", city:, locality:,
      about: "Family brokerage since 2004", rera_number: "A52100045678",
      activated_at: Time.find_zone!("Asia/Kolkata").parse("2026-03-14 10:00"))
  end
  let!(:viewer_subscription) { create(:subscription, firm: viewer, plan:) }
  let!(:target_subscription) { create(:subscription, firm: target, plan:) }
  let!(:admin) { create(:user, :super_admin, firm: viewer) }
  let!(:agent) { create(:user, firm: viewer, role: :agent) }
  let!(:target_admin) { create(:user, :super_admin, firm: target) }
  let!(:extra_area) { FirmLocality.create!(firm: target, locality: extra_locality) }
  let!(:mobile) { create(:contact_channel, :mobile, firm: target, value: "+919811112222") }
  let!(:whatsapp) { create(:contact_channel, :whatsapp, :verified, firm: target, value: "+919833334444") }
  let!(:email) { create(:contact_channel, :email, :verified, firm: target) }
  let!(:new_status) { create(:lead_status, :new_lead) }
  let!(:property_type) { create(:property_type) }

  def auth(user)
    post "/api/v1/auth/otp", params: { mobile: user.mobile }, as: :json
    request_id = response.parsed_body["request_id"]
    post "/api/v1/auth/verify", params: { request_id:, code: deliverer.last.code }, as: :json
    { "Authorization" => "Bearer #{response.parsed_body['access_token']}" }
  end

  def listing(**overrides)
    create(:property, {
      firm: target, typology:, city:, locality:, listed_on_marketplace: true, status: "available",
      building_name: "Palm Court Tower", address: "14 Lane Number 7, Unit 12B",
      description: "Corner unit with a terrace", confidential_note: "Client is ZQX secret buyer"
    }.merge(overrides))
  end

  def characters(count, unit: "क")
    unit * count
  end

  def refute_private(body = response.body)
    [ "Palm Court Tower", "14 Lane Number 7", "Unit 12B", "Corner unit with a terrace", "ZQX secret buyer" ].each do |secret|
      expect(body).not_to include(secret)
    end
  end

  describe "GET /brokers/:id" do
    it "returns the public profile and verified lines only" do
      sale = listing
      listing(listing_for: "rent", price: 45_000)

      get "/api/v1/brokers/#{target.id}", headers: auth(admin)

      broker = response.parsed_body["broker"]
      expect(response).to have_http_status(:ok)
      expect(broker).to include(
        "id" => target.id,
        "name" => "Shree Sai Realty",
        "initials" => "SS",
        "logo_url" => nil,
        "city" => "Pune",
        "locality" => "Baner",
        "areas" => [ "Baner", "Balewadi" ],
        "member_since" => "2026-03-14",
        "rera_number" => "A52100045678",
        "about" => "Family brokerage since 2004",
        "own_firm" => false,
        "blocked" => false,
        "blocked_on" => nil,
        "can_moderate" => true
      )
      expect(broker["verified"]).to eq("mobile" => false, "whatsapp" => true, "email" => true)
      expect(broker["contacts"]).to eq("mobile" => nil, "whatsapp" => "+919833334444")
      expect(broker["listings"]).to eq("all" => 2, "sale" => 1, "rent" => 1)
      refute_private
      expect(sale.code).to be_present
    end

    it "lets an agent open the page with no actions" do
      get "/api/v1/brokers/#{target.id}", headers: auth(agent)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("broker", "can_moderate")).to be(false)
    end

    it "returns the caller's own firm without moderation" do
      get "/api/v1/brokers/#{viewer.id}", headers: auth(admin)

      broker = response.parsed_body["broker"]
      expect(broker["own_firm"]).to be(true)
      expect(broker["can_moderate"]).to be(false)
      expect(broker["name"]).to eq("Aarav Realty")
    end

    it "is the same 404 when the firm is not on the marketplace" do
      suspended = create(:firm, :suspended, name: "Closed Desk")
      missing = "00000000-0000-0000-0000-000000000000"
      headers = auth(admin)

      [ suspended.id, missing ].each do |id|
        get "/api/v1/brokers/#{id}", headers: headers

        expect(response).to have_http_status(:not_found)
        expect(response.parsed_body.dig("error", "message")).to eq("This Broker Isn't on the Marketplace")
        expect(response.body).not_to include("Closed Desk")
      end
    end

    it "hides a firm that blocked the viewer, and limits a firm the viewer blocked" do
      headers = auth(admin)
      Current.set(firm: target) do
        FirmBlock.create!(firm: target, blocked_firm: viewer, created_by_user: target_admin)
      end

      suspended = create(:firm, :suspended, name: "Closed Desk")
      get "/api/v1/brokers/#{suspended.id}", headers: headers
      ineligible = response.parsed_body

      get "/api/v1/brokers/#{target.id}", headers: headers

      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body).to eq(ineligible)
      expect(response.body).not_to include("Shree Sai Realty")

      Current.set(firm: target) { FirmBlock.across_firms.find_by!(firm_id: target.id).destroy! }
      post "/api/v1/brokers/#{target.id}/block", headers: headers

      get "/api/v1/brokers/#{target.id}", headers: headers

      broker = response.parsed_body["broker"]
      expect(response).to have_http_status(:ok)
      expect(broker["blocked"]).to be(true)
      expect(broker["blocked_on"]).to eq(Time.find_zone!("Asia/Kolkata").today.iso8601)
      expect(broker["contacts"]).to be_nil
      expect(broker["about"]).to be_nil
      expect(broker["listings"]).to be_nil
      expect(broker["can_moderate"]).to be(true)

      get "/api/v1/brokers/#{target.id}/listings", headers: headers

      expect(response.parsed_body["properties"]).to eq([])
    end

    it "does not let the review demo moderate, including its own page" do
      demo = create(:firm, status: :active, review_demo: true, name: "Review Desk", city:, locality:)
      create(:subscription, firm: demo, plan:)
      demo_admin = create(:user, :super_admin, firm: demo)
      headers = auth(demo_admin)

      get "/api/v1/brokers/#{demo.id}", headers: headers

      expect(response.parsed_body.dig("broker", "own_firm")).to be(true)
      expect(response.parsed_body.dig("broker", "can_moderate")).to be(false)

      get "/api/v1/brokers/#{target.id}", headers: headers

      expect(response).to have_http_status(:not_found)

      post "/api/v1/brokers/#{target.id}/block", headers: headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("invalid_target")
    end
  end

  describe "GET /brokers/:id/listings" do
    it "returns the same safe cards and leaves out a hidden listing from the counts" do
      shown = listing(price: 9_500_000)
      hidden = listing(price: 8_800_000)
      headers = auth(admin)

      post "/api/v1/properties/#{hidden.id}/hide", headers: headers
      get "/api/v1/brokers/#{target.id}", headers: headers

      expect(response.parsed_body.dig("broker", "listings")).to eq("all" => 1, "sale" => 1, "rent" => 0)

      get "/api/v1/brokers/#{target.id}/listings", headers: headers

      body = response.parsed_body
      expect(body["properties"].map { |row| row["id"] }).to eq([ shown.id ])
      expect(body["properties"].first["title"]).to eq("2 BHK in Baner")
      expect(body["properties"].first["firm"]["whatsapp"]).to eq("+919833334444")
      expect(body["pagination"]).to include("page" => 1)
      refute_private
    end

    it "rejects a listing_for that is neither sale nor rent" do
      get "/api/v1/brokers/#{target.id}/listings", params: { listing_for: "office" }, headers: auth(admin)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("invalid")
    end
  end

  describe "block, unblock, hide, and unhide" do
    it "is idempotent and writes an audit only when the row changes" do
      row = listing
      headers = auth(admin)

      2.times { post "/api/v1/brokers/#{target.id}/block", headers: headers }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("broker", "blocked")).to be(true)
      expect(FirmBlock.across_firms.where(firm_id: viewer.id, blocked_firm_id: target.id).count).to eq(1)
      expect(AuditEvent.where(action: "broker.blocked").count).to eq(1)

      2.times { delete "/api/v1/brokers/#{target.id}/block", headers: headers }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("broker", "blocked")).to be(false)
      expect(FirmBlock.across_firms.where(firm_id: viewer.id).count).to eq(0)
      expect(AuditEvent.where(action: "broker.unblocked").count).to eq(1)

      2.times { post "/api/v1/properties/#{row.id}/hide", headers: headers }
      expect(response.parsed_body).to eq("hidden" => true)
      expect(HiddenListing.across_firms.where(firm_id: viewer.id, property_id: row.id).count).to eq(1)
      expect(AuditEvent.where(action: "listing.hidden").count).to eq(1)

      2.times { delete "/api/v1/properties/#{row.id}/hide", headers: headers }
      expect(response.parsed_body).to eq("hidden" => false)
      expect(HiddenListing.across_firms.count).to eq(0)
      expect(AuditEvent.where(action: "listing.unhidden").count).to eq(1)
    end

    it "refuses an agent and a listing that is not another firm's marketplace stock" do
      own = listing(firm: viewer, building_name: "Own Tower")
      demo = create(:firm, status: :active, review_demo: true, name: "Review Desk")
      demo_listing = listing(firm: demo, building_name: "Review Tower")
      gone = listing
      gone.firm.suspend!(reason: "Payment overdue")
      headers = auth(admin)
      agent_headers = auth(agent)

      post "/api/v1/brokers/#{target.id}/block", headers: agent_headers
      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body.dig("error", "code")).to eq("forbidden_role")

      post "/api/v1/properties/#{own.id}/hide", headers: headers
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("invalid_target")

      post "/api/v1/properties/#{demo_listing.id}/hide", headers: headers
      expect(response.parsed_body.dig("error", "code")).to eq("invalid_target")

      post "/api/v1/properties/#{gone.id}/hide", headers: headers
      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body.dig("error", "message")).to eq("This Listing Is Not on the Marketplace")

      get "/api/v1/settings/blocked_brokers", headers: agent_headers
      expect(response).to have_http_status(:forbidden)
    end

    it "lists blocked brokers and hidden cards without the private fields" do
      row = listing
      headers = auth(admin)
      post "/api/v1/properties/#{row.id}/hide", headers: headers
      post "/api/v1/brokers/#{target.id}/block", headers: headers

      get "/api/v1/settings/blocked_brokers", headers: headers

      broker = response.parsed_body["brokers"].sole
      expect(broker).to include("id" => target.id, "name" => "Shree Sai Realty", "reported" => false)
      expect(broker["blocked_on"]).to eq(Time.find_zone!("Asia/Kolkata").today.iso8601)

      get "/api/v1/settings/hidden_listings", headers: headers

      card = response.parsed_body["listings"].sole
      expect(card).to include(
        "id" => row.id, "title" => "2 BHK in Baner", "listing_for" => "sale", "firm_name" => "Shree Sai Realty"
      )
      expect(card.keys).to eq(%w[id title price listing_for firm_name hidden_on])
      refute_private
    end
  end

  describe "POST /brokers/:id/reports" do
    it "accepts 200 code points, strips controls, and notifies only the reporter" do
      row = listing
      token = "ZQXBODYTOKEN"
      body = "\u0001\u0002#{characters(200)}#{token}"
      headers = auth(admin)

      post "/api/v1/brokers/#{target.id}/reports",
        params: { report: { reason: "spam_listings", body:, property_id: row.id, also_block: true } },
        headers: headers, as: :json

      expect(response).to have_http_status(:created)
      payload = response.parsed_body
      expect(payload.dig("report", "reason")).to eq("spam_listings")
      expect(payload.dig("broker", "blocked")).to be(true)
      stored = BrokerReport.across_firms.sole
      expect(stored.body).to eq("#{characters(200)}#{token}")
      expect(stored.body).not_to include("\u0001")
      expect(stored.also_blocked).to be(true)
      expect(stored.property_id).to eq(row.id)

      event = AuditEvent.find_by!(action: "broker.reported")
      expect(event.metadata).to eq("reason" => "spam_listings")
      expect(event.metadata.to_json).not_to include(token)

      note = Notification.across_firms.find_by!(kind: "broker_report_received", user_id: admin.id)
      expect(note.title).to eq("Report Received")
      expect(note.body).to eq(
        "We've got your report about Shree Sai Realty. Our team will review it and let you know here. They won't see your name."
      )
      expect(note.data).to eq("page" => "brokers", "item" => target.id)
      expect(Notifications::Target.url(note.data)).to eq("/brokers/#{target.id}")
      expect(Notification.across_firms.where(user_id: target_admin.id)).to be_none
    end

    it "counts Devanagari and emoji as code points and keeps newlines" do
      headers = auth(admin)

      post "/api/v1/brokers/#{target.id}/reports",
        params: { report: { reason: "other", body: characters(199) } },
        headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "message")).to eq("Write at least 200 characters.")

      post "/api/v1/brokers/#{target.id}/reports",
        params: { report: { reason: "other", body: characters(200) } },
        headers: headers, as: :json
      expect(response).to have_http_status(:created)

      BrokerReport.across_firms.delete_all
      post "/api/v1/brokers/#{target.id}/reports",
        params: { report: { reason: "other", body: characters(199, unit: "😀") } },
        headers: headers, as: :json
      expect(response.parsed_body.dig("error", "message")).to eq("Write at least 200 characters.")

      post "/api/v1/brokers/#{target.id}/reports",
        params: { report: { reason: "other", body: characters(200, unit: "😀") } },
        headers: headers, as: :json
      expect(response).to have_http_status(:created)
      expect(BrokerReport.across_firms.order(:created_at).last.body.length).to eq(200)

      BrokerReport.across_firms.delete_all
      post "/api/v1/brokers/#{target.id}/reports",
        params: { report: { reason: "other", body: characters(2001) } },
        headers: headers, as: :json
      expect(response.parsed_body.dig("error", "message")).to eq("Keep the report to 2,000 characters.")

      post "/api/v1/brokers/#{target.id}/reports",
        params: { report: { reason: "other", body: "#{"क" * 100}\n#{"क" * 99}" } },
        headers: headers, as: :json
      expect(response).to have_http_status(:created)
      expect(BrokerReport.across_firms.sole.body).to include("\n")
    end

    it "requires a reason and a listing that belongs to that broker" do
      headers = auth(admin)
      own = listing(firm: viewer)
      private_row = listing(listed_on_marketplace: false)
      mapped = listing(listed_on_marketplace: true)
      lead = create(:lead, firm: viewer, lead_status: new_status, property_type:)
      Current.set(firm: viewer) { create(:lead_property, lead:, firm: viewer, property: mapped) }
      mapped.update!(listed_on_marketplace: false)

      post "/api/v1/brokers/#{target.id}/reports",
        params: { report: { body: characters(200) } }, headers: headers, as: :json
      expect(response.parsed_body.dig("error", "message")).to eq("Choose a reason.")

      post "/api/v1/brokers/#{target.id}/reports",
        params: { report: { reason: "nope", body: characters(200) } }, headers: headers, as: :json
      expect(response.parsed_body.dig("error", "message")).to eq("Choose a reason.")

      post "/api/v1/brokers/#{target.id}/reports",
        params: { report: { reason: "other", body: characters(200), property_id: own.id } },
        headers: headers, as: :json
      expect(response.parsed_body.dig("error", "message")).to eq("That listing isn't one you can report for this broker.")

      post "/api/v1/brokers/#{target.id}/reports",
        params: { report: { reason: "other", body: characters(200), property_id: private_row.id } },
        headers: headers, as: :json
      expect(response.parsed_body.dig("error", "message")).to eq("That listing isn't one you can report for this broker.")

      post "/api/v1/brokers/#{target.id}/reports",
        params: { report: { reason: "fake_or_wrong_details", body: characters(200), property_id: mapped.id } },
        headers: headers, as: :json
      expect(response).to have_http_status(:created)
      expect(BrokerReport.across_firms.sole.property_id).to eq(mapped.id)
    end

    it "allows one open report and five reports per IST day" do
      headers = auth(admin)
      text = characters(200)

      post "/api/v1/brokers/#{target.id}/reports",
        params: { report: { reason: "abusive_behaviour", body: text } }, headers: headers, as: :json
      expect(response).to have_http_status(:created)

      post "/api/v1/brokers/#{target.id}/reports",
        params: { report: { reason: "duplicate_listings", body: text } }, headers: headers, as: :json
      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body.dig("error", "code")).to eq("report_already_open")
      expect(response.parsed_body.dig("error", "message")).to eq(
        "You've Already Reported This Broker. We're Reviewing It"
      )

      BrokerReport.across_firms.update_all(status: "dismissed")
      others = Array.new(4) { create(:firm, status: :active) }
      others.each do |firm|
        post "/api/v1/brokers/#{firm.id}/reports",
          params: { report: { reason: "spam_listings", body: text } }, headers: headers, as: :json
        expect(response).to have_http_status(:created)
      end

      sixth = create(:firm, status: :active)
      post "/api/v1/brokers/#{sixth.id}/reports",
        params: { report: { reason: "spam_listings", body: text } }, headers: headers, as: :json
      expect(response).to have_http_status(:too_many_requests)
      expect(response.parsed_body.dig("error", "code")).to eq("report_limit_reached")
      expect(response.parsed_body.dig("error", "message")).to eq("You Can Send Up to 5 Reports a Day")

      travel 1.day do
        post "/api/v1/brokers/#{sixth.id}/reports",
          params: { report: { reason: "spam_listings", body: text } }, headers: auth(admin), as: :json
        expect(response).to have_http_status(:created)
      end
    end
  end

  describe "a block on the marketplace" do
    it "drops the firm from discovery and keeps a mapped listing with no contacts" do
      row = listing
      lead = create(:lead, firm: viewer, lead_status: new_status, property_type:)
      headers = auth(admin)

      post "/api/v1/leads/#{lead.id}/properties", params: { property_id: row.id }, headers: headers, as: :json
      expect(response).to have_http_status(:created)

      post "/api/v1/brokers/#{target.id}/block", headers: headers

      get "/api/v1/properties/marketplace", headers: headers
      expect(response.parsed_body["properties"].map { |item| item["id"] }).not_to include(row.id)

      get "/api/v1/properties/#{row.id}/marketplace", headers: headers
      property = response.parsed_body["property"]
      expect(response).to have_http_status(:ok)
      expect(property["blocked"]).to be(true)
      expect(property["firm"]).to include("id" => target.id, "mobile" => nil, "whatsapp" => nil)
      refute_private

      get "/api/v1/leads/#{lead.id}", headers: headers
      mapped = response.parsed_body.dig("lead", "mapped_properties").sole["property"]
      expect(mapped["blocked"]).to be(true)
      expect(mapped["listed_by_firm_id"]).to eq(target.id)
      expect(mapped["listed_mobile"]).to be_nil
      expect(mapped["listed_whatsapp"]).to be_nil
      expect(mapped).not_to have_key("building_name")
      refute_private

      other = listing
      post "/api/v1/leads/#{lead.id}/properties", params: { property_id: other.id }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("isn't one of this firm's records")

      get "/api/v1/properties/#{other.id}/marketplace", headers: headers
      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body.dig("error", "message")).to eq("Property not found")

      delete "/api/v1/brokers/#{target.id}/block", headers: headers
      get "/api/v1/properties/#{other.id}/marketplace", headers: headers
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("property", "blocked")).to be(false)
    end

    it "hides one listing from the firm that hid it and still opens it" do
      row = listing
      headers = auth(admin)
      stranger_firm = create(:firm, status: :active)
      create(:subscription, firm: stranger_firm, plan:)
      stranger = create(:user, :super_admin, firm: stranger_firm)

      post "/api/v1/properties/#{row.id}/hide", headers: headers
      get "/api/v1/properties/marketplace", headers: headers
      expect(response.parsed_body["properties"].map { |item| item["id"] }).not_to include(row.id)

      get "/api/v1/properties/#{row.id}/marketplace", headers: headers
      expect(response.parsed_body.dig("property", "hidden")).to be(true)
      expect(response.parsed_body.dig("property", "blocked")).to be(false)
      refute_private

      get "/api/v1/properties/marketplace", headers: auth(stranger)
      expect(response.parsed_body["properties"].map { |item| item["id"] }).to include(row.id)
    end

    it "does not tell the firm that was blocked" do
      row = listing
      unshared = listing(listed_on_marketplace: false)
      lead = create(:lead, firm: viewer, lead_status: new_status, property_type:, budget_max: 12_000_000)
      Current.set(firm: viewer) do
        lead.localities << locality
        lead.typologies << typology
        create(:lead_property, lead:, firm: viewer, property: row)
      end
      headers = auth(admin)

      get "/api/v1/properties/#{unshared.id}/marketplace", headers: headers
      expect(response).to have_http_status(:not_found)
      unshared_body = response.parsed_body

      Current.set(firm: target) do
        FirmBlock.create!(firm: target, blocked_firm: viewer, created_by_user: target_admin)
      end

      get "/api/v1/properties/#{row.id}/marketplace", headers: headers
      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body).to eq(unshared_body)

      get "/api/v1/leads/#{lead.id}", headers: headers
      mapped = response.parsed_body.dig("lead", "mapped_properties").sole["property"]
      expect(mapped["blocked"]).to be(false)
      expect(mapped["listed_mobile"]).to be_nil
      expect(mapped["listed_whatsapp"]).to be_nil
      expect(mapped["listed_by"]).to eq("Shree Sai Realty")
      expect(mapped["listed_by_firm_id"]).to eq(target.id)
      refute_private

      Current.firm = viewer
      matches = Inventory::MatchInventory.new(lead:).call
      expect(matches.map { |item| item[:id] }).not_to include(row.id)
      channels = Firms::PublicContacts.for([ row.firm_id ], viewer:)
      built = Inventory::MatchInventory.new(lead:).send(:serialize_property, row, channels)
      expect(built[:blocked]).to be(false)
      expect(built[:listed_mobile]).to be_nil
      expect(built[:listed_whatsapp]).to be_nil
      expect(built[:listed_by]).to eq("Shree Sai Realty")
      expect(built[:title]).to eq("2 BHK in Baner")
    end

    it "unblocks a firm after it is suspended" do
      headers = auth(admin)
      post "/api/v1/brokers/#{target.id}/block", headers: headers
      target.suspend!(reason: "Payment overdue")

      delete "/api/v1/brokers/#{target.id}/block", headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq("broker" => nil)
      expect(FirmBlock.across_firms.where(firm_id: viewer.id, blocked_firm_id: target.id)).to be_none
      expect(AuditEvent.where(action: "broker.unblocked").count).to eq(1)
    end

    it "drops a hidden listing after that firm blocks the viewer" do
      row = listing
      headers = auth(admin)
      post "/api/v1/properties/#{row.id}/hide", headers: headers
      get "/api/v1/settings/hidden_listings", headers: headers
      expect(response.parsed_body["listings"].map { |card| card["id"] }).to eq([ row.id ])
      get "/api/v1/settings/blocked_brokers", headers: headers
      blocked_before = response.parsed_body

      Current.set(firm: target) do
        FirmBlock.create!(firm: target, blocked_firm: viewer, created_by_user: target_admin)
      end

      get "/api/v1/settings/hidden_listings", headers: headers
      expect(response.parsed_body["listings"].map { |card| card["id"] }).not_to include(row.id)

      get "/api/v1/settings/blocked_brokers", headers: headers
      expect(response.parsed_body).to eq(blocked_before)
    end

    it "does not publish an unverified number on the marketplace card" do
      listing
      get "/api/v1/properties/marketplace", headers: auth(admin)

      firm = response.parsed_body["properties"].sole["firm"]
      expect(firm["mobile"]).to be_nil
      expect(firm["whatsapp"]).to eq("+919833334444")
      expect(mobile.value).to eq("+919811112222")
    end
  end
end
