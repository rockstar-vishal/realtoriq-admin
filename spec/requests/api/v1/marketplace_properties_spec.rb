# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Shared property marketplace" do
  let(:plan) { create(:plan) }
  let(:firm) { create(:firm, status: :active, name: "Shah Realty") }
  let(:other_firm) { create(:firm, status: :active, name: "Mehta Estates") }
  let!(:subscription) { create(:subscription, firm:, plan:) }
  let!(:other_subscription) { create(:subscription, firm: other_firm, plan:) }
  let!(:broker) { create(:user, :manager, firm:) }
  let!(:owner) { create(:user, :manager, firm: other_firm) }
  let!(:new_status) { create(:lead_status, :new_lead) }
  let!(:ready_type) { create(:property_type, name: "Ready possession") }
  let!(:under_type) { create(:property_type, name: "Under construction") }
  let(:city) { create(:city, name: "Mumbai", state: "Maharashtra") }
  let(:locality) { create(:locality, city:, name: "Worli") }
  let(:typology) { create(:typology, name: "2 BHK") }
  let!(:mobile) { create(:contact_channel, :mobile, :verified, firm: other_firm, value: "+919800011122") }
  let!(:whatsapp) { create(:contact_channel, :whatsapp, :verified, firm: other_firm, value: "+919800011133") }
  let!(:listing) do
    create(:property, firm: other_firm, typology:, price: 10_000_000, carpet_area_sqft: 700,
      description: "Sea-facing unit", confidential_note: "Owner is travelling",
      city:, locality:, building_name: "Sea Face Tower", address: "12 Sea Face", lat: 19.0, lng: 72.8)
  end

  def auth(user)
    post "/api/v1/auth/otp", params: { mobile: user.mobile }, as: :json
    request_id = response.parsed_body["request_id"]
    post "/api/v1/auth/verify", params: { request_id:, code: deliverer.last.code }, as: :json
    { "Authorization" => "Bearer #{response.parsed_body['access_token']}" }
  end

  def lead_for(property_type, name: "Secret Client")
    create(:lead, firm:, lead_status: new_status, assigned_user: broker, name:,
      budget_max: 10_000_000, transaction_type: "sale", property_type:).tap do |lead|
      lead.typologies << typology
      lead.localities << locality
    end
  end

  it "shows a safe card and lets the other firm map an under-construction lead" do
    lead = lead_for(under_type)

    get "/api/v1/properties/#{listing.id}/marketplace", headers: auth(broker), as: :json

    expect(response).to have_http_status(:ok)
    body = response.parsed_body["property"]
    expect(body["title"]).to eq("2 BHK in Worli")
    expect(body["category"]).to eq("residential")
    expect(body["pre_leased"]).to be(false)
    expect(body["lease"]).to be_nil
    expect(body["area"]).to include("unit" => "sqft", "sqft" => 700)
    expect(body).not_to have_key("description")
    expect(body.dig("firm", "name")).to eq("Mehta Estates")
    expect(body.dig("firm", "mobile")).to eq(mobile.value)
    expect(body.dig("firm", "whatsapp")).to eq(whatsapp.value)
    expect(response.body).not_to include("Sea Face Tower", "12 Sea Face", "Owner is travelling", "Sea-facing")

    post "/api/v1/leads/#{lead.id}/properties", params: { property_id: listing.id },
      headers: auth(broker), as: :json

    expect(response).to have_http_status(:created)
    mapped = response.parsed_body.dig("lead", "mapped_properties", 0, "property")
    expect(mapped["marketplace"]).to be(true)
    expect(mapped["listed_by"]).to eq("Mehta Estates")
    expect(mapped["listed_mobile"]).to eq(mobile.value)
    expect(mapped["listed_whatsapp"]).to eq(whatsapp.value)
    expect(mapped).not_to have_key("building")
    expect(mapped).not_to have_key("building_name")
  end

  it "refuses to map a listing once that firm is suspended" do
    other_firm.suspend!(reason: "Payment overdue")
    lead = lead_for(under_type)

    post "/api/v1/leads/#{lead.id}/properties", params: { property_id: listing.id },
      headers: auth(broker), as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body.dig("error", "message")).to include("isn't one of this firm's records")
    expect(response.body).not_to include("Sea Face Tower", "Owner is travelling")
    expect(LeadProperty.across_firms.where(lead_id: lead.id)).to be_empty
  end

  it "refuses to map a rent lead onto a sale listing or a project" do
    rental_lead = create(:lead, :rent, firm:, lead_status: new_status, assigned_user: broker)
    headers = auth(broker)

    post "/api/v1/leads/#{rental_lead.id}/properties", params: { property_id: listing.id },
      headers:, as: :json
    expect(response).to have_http_status(:unprocessable_content)

    project = create(:project, firm:, city:, locality:)
    post "/api/v1/leads/#{rental_lead.id}/projects", params: { project_id: project.id },
      headers:, as: :json
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "tells the listing firm which firm mapped a client, without the client's name" do
    lead = lead_for(under_type, name: "Secret Client")
    post "/api/v1/leads/#{lead.id}/properties", params: { property_id: listing.id },
      headers: auth(broker), as: :json
    expect(response).to have_http_status(:created)

    post "/api/v1/leads/#{lead.id}/visits",
      params: { visited_on: "2026-09-20", property_ids: [ listing.id ] },
      headers: auth(broker), as: :json
    expect(response).to have_http_status(:created)
    visit_property = response.parsed_body.dig("visit", "properties", 0)
    expect(visit_property).not_to have_key("building")
    expect(visit_property).not_to have_key("building_name")

    post "/api/v1/properties/#{listing.id}/lead_matches", headers: auth(owner), as: :json

    expect(response).to have_http_status(:ok)
    firms = response.parsed_body["marketplace_firms"]
    expect(firms.map { |row| row["name"] }).to eq([ "Shah Realty" ])
    expect(firms.first.keys).to contain_exactly("id", "name", "mobile", "whatsapp", "blocked")
    expect(response.body).not_to include("Secret Client")
    expect(response.parsed_body["marketplace_matches"]).to eq([])

    get "/api/v1/properties/#{listing.id}/visitors", headers: auth(owner), as: :json
    expect(response.parsed_body["visitors"]).to eq([])
    expect(response.body).not_to include("Secret Client")
  end

  it "shows another firm's matching lead as the firm, with locality and configuration" do
    lead = lead_for(ready_type, name: "Secret Client")

    post "/api/v1/properties/#{listing.id}/lead_matches", headers: auth(owner), as: :json

    expect(response).to have_http_status(:ok)
    row = response.parsed_body["marketplace_matches"].first
    expect(row).to eq(
      "firm_id" => firm.id,
      "firm_name" => "Shah Realty",
      "blocked" => false,
      "code" => lead.code,
      "localities" => [ "Worli" ],
      "configurations" => [ "2 BHK" ],
      "marketplace" => true,
      "distance_m" => nil,
      "group" => "locality"
    )
    expect(response.parsed_body["matches"].map { |match| match["name"] }).not_to include("Secret Client")
    expect(response.body).not_to include("Secret Client")
  end

  it "orders other firms' lead codes by score, then firm name" do
    closer = create(:firm, status: :active, name: "Zeta Homes")
    create(:subscription, firm: closer, plan:)
    create(:user, :manager, firm: closer)
    dead = create(:lead_status, :dead)
    best = create(:lead, firm: closer, lead_status: dead, dead_reason: "Gone quiet",
      name: "Hidden Best", budget_max: 10_000_000, transaction_type: "sale", property_type: ready_type)
    best.typologies << typology
    best.localities << locality
    weaker = lead_for(ready_type, name: "Hidden Weaker")
    weaker.update!(budget_max: 9_000_000)

    post "/api/v1/properties/#{listing.id}/lead_matches", headers: auth(owner), as: :json

    rows = response.parsed_body["marketplace_matches"]
    expect(rows.map { |row| row["code"] }).to eq([ best.code, weaker.code ])
    expect(rows.first.keys).not_to include("score", "name", "mobile")
    expect(response.body).not_to include("Hidden Best", "Hidden Weaker")
  end

  it "identifies each firm by id when two firms share a name" do
    lead = lead_for(ready_type, name: "Secret Client")
    twin = create(:firm, status: :active, name: firm.name)
    create(:subscription, firm: twin, plan:)
    twin_user = create(:user, :manager, firm: twin)
    twin_lead = create(:lead, firm: twin, lead_status: new_status, assigned_user: twin_user,
      name: "Other Client", budget_max: 10_000_000, transaction_type: "sale", property_type: ready_type)
    twin_lead.typologies << typology
    twin_lead.localities << locality

    post "/api/v1/properties/#{listing.id}/lead_matches", headers: auth(owner), as: :json

    rows = response.parsed_body["marketplace_matches"]
    expect(rows.map { |row| row["firm_id"] }).to contain_exactly(firm.id, twin.id)
    expect(rows.map { |row| row["code"] }).to contain_exactly(lead.code, twin_lead.code)
    expect(response.body).not_to include("Secret Client", "Other Client")
  end

  it "lets another firm explore only their own leads that clear the marketplace score" do
    shown = lead_for(ready_type, name: "Shown Client")
    lead_for(ready_type, name: "Budget Miss").update!(budget_max: 1_000_000)

    post "/api/v1/properties/#{listing.id}/lead_matches", headers: auth(broker), as: :json

    expect(response).to have_http_status(:ok)
    names = response.parsed_body["matches"].map { |match| match["name"] }
    expect(names).to eq([ "Shown Client" ])
    expect(response.parsed_body["matches"]).to all(satisfy { |row| !row.key?("sort") })
    shown_match = response.parsed_body["matches"].find { |match| match["name"] == "Shown Client" }
    expect(shown_match["mobile"]).to eq(shown.mobile)
    expect(response.parsed_body["marketplace_matches"]).to eq([])
    expect(response.parsed_body["marketplace_firms"]).to eq([])
    expect(response.body).not_to include("Owner is travelling", "Sea-facing", "Budget Miss")
  end

  it "does not let another firm explore a listing that is no longer shared" do
    listing.update!(listed_on_marketplace: false)

    post "/api/v1/properties/#{listing.id}/lead_matches", headers: auth(broker), as: :json

    expect(response).to have_http_status(:not_found)
  end

  it "does not open a shared listing once the owner is inactive" do
    other_firm.suspend!(reason: "Closed")

    get "/api/v1/properties/#{listing.id}/marketplace", headers: auth(broker), as: :json
    expect(response).to have_http_status(:not_found)

    post "/api/v1/properties/#{listing.id}/lead_matches", headers: auth(broker), as: :json
    expect(response).to have_http_status(:not_found)
  end

  it "hides the limited page once the listing is no longer shared" do
    listing.update!(listed_on_marketplace: false)

    get "/api/v1/properties/#{listing.id}/marketplace", headers: auth(broker), as: :json

    expect(response).to have_http_status(:not_found)
  end

  describe "GET /properties/marketplace" do
    def browse(user = broker, **params)
      get "/api/v1/properties/marketplace", params:, headers: auth(user), as: :json
      response.parsed_body
    end

    it "shows a pre-leased shop's category, area, and lease without the private fields" do
      shop = create(:typology, name: "Shop", code: "shop", category: "commercial")
      shared = create(:property, firm: other_firm, typology: shop, price: 8_500_000,
        carpet_area_sqft: 450, pre_leased: true,
        details: { "lease_monthly_rent" => 120_000, "tenant_type" => "fb" },
        city: listing.city, locality: listing.locality, building_name: listing.building_name,
        address: listing.address, lat: listing.lat, lng: listing.lng)

      get "/api/v1/properties/#{shared.id}/marketplace", headers: auth(broker), as: :json

      body = response.parsed_body["property"]
      expect(response).to have_http_status(:ok)
      expect(body["category"]).to eq("commercial")
      expect(body["pre_leased"]).to be(true)
      expect(body["area"]).to include("unit" => "sqft", "sqft" => 450)
      expect(body["lease"]).to include(
        "monthly_rent" => 120_000, "tenant_type" => "fb", "yield_percent" => "16.94"
      )
      expect(body).not_to have_key("floor_band")
      expect(response.body).not_to include("Sea Face Tower", "Owner is travelling")
    end

    it "lists another firm's shared available property without the private fields" do
      row = browse["properties"].find { |item| item["id"] == listing.id }

      expect(response).to have_http_status(:ok)
      expect(row["title"]).to eq("2 BHK in Worli")
      expect(row["listing_for"]).to eq("sale")
      expect(row["locality"]).to eq("Worli")
      expect(row["city"]).to eq("Mumbai")
      expect(row.dig("firm", "name")).to eq("Mehta Estates")
      expect(row.dig("firm", "mobile")).to eq(mobile.value)
      expect(row.dig("firm", "whatsapp")).to eq(whatsapp.value)
      expect(row["category"]).to eq("residential")
      expect(row["pre_leased"]).to be(false)
      expect(row).not_to have_key("area")
      expect(row.keys).to contain_exactly(
        "id", "code", "title", "listing_for", "price", "typology", "locality", "city", "firm",
        "category", "pre_leased"
      )
      expect(response.body).not_to include("Sea Face Tower", "12 Sea Face", "Owner is travelling", "Sea-facing")
    end

    it "leaves out own stock, unshared or unavailable listings, and suspended firms" do
      own = create(:property, firm:, typology:, city:, locality:)
      hidden = create(:property, firm: other_firm, typology:, listed_on_marketplace: false,
        city: listing.city, locality: listing.locality, building_name: listing.building_name,
        address: listing.address, lat: listing.lat, lng: listing.lng)
      booked = create(:property, firm: other_firm, typology:, status: "booked",
        city: listing.city, locality: listing.locality, building_name: listing.building_name,
        address: listing.address, lat: listing.lat, lng: listing.lng)
      quiet = create(:firm, :suspended, name: "Quiet Realty")
      quiet_listing = create(:property, firm: quiet, typology:,
        city:, locality:, building_name: "Quiet House")

      ids = browse["properties"].map { |row| row["id"] }

      expect(ids).to include(listing.id)
      expect(ids).not_to include(own.id, hidden.id, booked.id, quiet_listing.id)
    end

    it "searches the firm, locality, city, and configuration, not the building or description" do
      half = create(:typology, name: "2.5 BHK")
      half_listing = create(:property, firm: other_firm, typology: half,
        city: listing.city, locality: listing.locality, building_name: listing.building_name,
        address: listing.address, lat: listing.lat, lng: listing.lng)
      rental = create(:property, firm: other_firm, typology:, listing_for: "rent", price: 50_000,
        city: listing.city, locality: listing.locality, building_name: listing.building_name,
        address: listing.address, lat: listing.lat, lng: listing.lng)

      expect(browse(q: "2bhk")["properties"].map { |row| row["id"] }).to include(listing.id, rental.id)
      expect(browse(q: "2bhk")["properties"].map { |row| row["id"] }).not_to include(half_listing.id)
      expect(browse(q: "worli")["properties"].map { |row| row["id"] }).to include(listing.id)
      expect(browse(q: "mumbai")["properties"].map { |row| row["id"] }).to include(listing.id)
      expect(browse(q: "mehta")["properties"].map { |row| row["id"] }).to include(listing.id)
      expect(browse(q: "seaface")["properties"]).to eq([])
      expect(browse(q: "seafacing")["properties"]).to eq([])
      expect(browse(q: "!!!")["properties"]).to eq([])
    end

    it "does not list a firm's own properties to that firm" do
      expect(browse(owner)["properties"].map { |row| row["id"] }).not_to include(listing.id)
    end
  end
end
