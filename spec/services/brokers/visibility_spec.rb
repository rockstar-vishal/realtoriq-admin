# frozen_string_literal: true

require "rails_helper"

RSpec.describe "broker visibility across marketplace reads" do
  let(:owner) { create(:firm, status: :active, name: "Owner Realty") }
  let(:buyer) { create(:firm, status: :active, name: "Buyer Realty") }
  let(:third) { create(:firm, status: :active, name: "Third Realty") }
  let(:owner_user) { create(:user, :super_admin, firm: owner) }
  let(:buyer_user) { create(:user, :super_admin, firm: buyer) }
  let(:city) { create(:city, name: "Pune") }
  let(:locality) { create(:locality, city:, name: "Baner") }
  let(:typology) { create(:typology, name: "2 BHK") }
  let!(:ready) { create(:property_type, name: "Ready possession") }
  let!(:lead_status) { create(:lead_status, :new_lead) }
  let!(:listing) do
    create(:property, firm: owner, typology:, city:, locality:, listed_on_marketplace: true,
      status: "available", price: 9_500_000, lat: BigDecimal("18.55"), lng: BigDecimal("73.8"),
      building_name: "Palm Court Tower", address: "14 Lane Number 7", description: "Corner unit")
  end
  let!(:buyer_lead) do
    Current.set(firm: buyer) do
      create(:lead, firm: buyer, lead_status:, property_type: ready, transaction_type: "sale",
        budget_max: 12_000_000).tap do |lead|
        lead.localities << locality
        lead.typologies << typology
      end
    end
  end

  after { Current.reset }

  def directory_ids
    Inventory::MarketplaceListings.new(query: "").scope.map(&:id)
  end

  def block_from(from, to, user)
    Current.set(firm: from) { Brokers::SetBlock.block!(firm: to, user:) }
  end

  it "drops a firm blocked in either direction and restores it on unblock" do
    Current.firm = buyer
    expect(directory_ids).to include(listing.id)

    block_from(owner, buyer, owner_user)
    Current.firm = buyer
    expect(directory_ids).not_to include(listing.id)

    Current.set(firm: owner) { Brokers::SetBlock.unblock!(firm: buyer, user: owner_user) }
    Current.firm = buyer
    expect(directory_ids).to include(listing.id)

    block_from(buyer, owner, buyer_user)
    Current.firm = buyer
    expect(directory_ids).not_to include(listing.id)
    expect(Booking.listing_bookable?(buyer, listing)).to be(false)
    expect(Leads::Import.allocate.send(:shared_listing, id: listing.id)).to be_nil
  end

  it "hides a listing for the firm that hid it and leaves every other firm alone" do
    Current.firm = third
    expect(directory_ids).to include(listing.id)

    Current.set(firm: buyer) do
      expect(Brokers::HideListing.hide(viewer: buyer, user: buyer_user, property_id: listing.id)).to eq(:hidden)
    end
    Current.firm = buyer
    expect(directory_ids).not_to include(listing.id)
    expect(Leads::Import.allocate.send(:shared_listing, id: listing.id)).to be_nil

    Current.firm = third
    expect(directory_ids).to include(listing.id)
    expect(Booking.listing_bookable?(third, listing)).to be(true)

    Current.set(firm: buyer) do
      Brokers::HideListing.unhide(viewer: buyer, user: buyer_user, property_id: listing.id)
    end
    Current.firm = buyer
    expect(directory_ids).to include(listing.id)
  end

  it "filters the shared-properties cache after the read and does not put the viewer in the key" do
    memory = ActiveSupport::Cache::MemoryStore.new
    allow(Rails).to receive(:cache).and_return(memory)
    key = Matches::InventoryPool.shared_properties_cache_key(locality.id)
    expect(key).to eq("matches/shared-properties/v5/#{locality.id}")
    expect(key).not_to include(buyer.id)

    Current.firm = buyer
    first = Matches::InventoryPool.call(locality_ids: [ locality.id ], price_cap: nil)
    expect(first[:properties].map(&:id)).to include(listing.id)
    expect(memory.read(key).map { |row| row["id"] }).to include(listing.id)

    block_from(buyer, owner, buyer_user)
    Current.firm = buyer
    second = Matches::InventoryPool.call(locality_ids: [ locality.id ], price_cap: nil)
    expect(second[:properties].map(&:id)).not_to include(listing.id)
    expect(memory.read(key).map { |row| row["id"] }).to include(listing.id)
    expect(Matches::InventoryPool.shared_properties_cache_key(locality.id)).to eq(key)
  end

  it "filters a pin-box the same way" do
    box = { min_lat: 18, max_lat: 19, min_lng: 73, max_lng: 74, city_id: city.id }
    Current.firm = buyer
    open = Matches::InventoryPool.call(locality_ids: [], price_cap: nil, boxes: [ box ], centers: false)
    expect(open[:properties].map(&:id)).to include(listing.id)

    block_from(owner, buyer, owner_user)
    Current.firm = buyer
    closed = Matches::InventoryPool.call(locality_ids: [], price_cap: nil, boxes: [ box ], centers: false)
    expect(closed[:properties].map(&:id)).not_to include(listing.id)
  end

  it "drops the blocked firm from match inventory, firms to contact, and lead matches" do
    Current.firm = buyer
    expect(Inventory::MatchInventory.new(lead: buyer_lead).send(:shared_properties).map(&:id)).to include(listing.id)

    Current.set(firm: buyer) { create(:lead_property, lead: buyer_lead, firm: buyer, property: listing) }
    Current.firm = owner
    firms = Inventory::MarketplaceFirms.new(property: listing).call
    expect(firms.map { |row| row[:id] }).to include(buyer.id)
    expect(firms.find { |row| row[:id] == buyer.id }[:blocked]).to be(false)
    leads = Inventory::MarketplaceLeadMatches.new(property: listing).send(:candidates)
    expect(leads.map(&:id)).to include(buyer_lead.id)

    block_from(owner, buyer, owner_user)
    Current.firm = buyer
    expect(Inventory::MatchInventory.new(lead: buyer_lead).send(:shared_properties).map(&:id)).not_to include(listing.id)
    Current.firm = owner
    expect(Inventory::MarketplaceFirms.new(property: listing).call.map { |row| row[:id] }).not_to include(buyer.id)
    expect(Inventory::MarketplaceLeadMatches.new(property: listing).send(:candidates).map(&:id)).not_to include(buyer_lead.id)
  end

  it "removes a blocked firm from a digest that was saved before the block" do
    digest = Current.set(firm: buyer) do
      MatchDigest.create!(
        generated_at: Time.current,
        fingerprint: "before-block",
        lead_items: [
          {
            "id" => "kept",
            "match_ids" => [ "property:#{listing.id}", "property:p1", "a" ],
            "match_count" => 3,
            "new_count" => 3
          },
          { "id" => "dropped", "match_ids" => [ "property:#{listing.id}" ], "match_count" => 1, "new_count" => 1 }
        ],
        listing_items: [
          { "kind" => "property", "id" => listing.id, "name" => "2 BHK in Baner" },
          { "kind" => "project", "id" => "catalog-1", "name" => "Launch Tower" }
        ]
      )
    end

    leads, listings = Matches::VisibleDigest.call(digest)
    expect(leads.map { |item| item["id"] }).to eq(%w[kept dropped])
    expect(listings.map { |item| item["id"] }).to eq([ listing.id, "catalog-1" ])

    block_from(buyer, owner, buyer_user)
    leads, listings = Matches::VisibleDigest.call(digest.reload)
    expect(leads.map { |item| item["id"] }).to eq([ "kept" ])
    expect(leads.first["match_ids"]).to eq([ "property:p1", "a" ])
    expect(leads.first["match_count"]).to eq(2)
    expect(leads.first["new_count"]).to eq(2)
    expect(listings.map { |item| item["id"] }).to eq([ "catalog-1" ])

    shown = Api::V1::MatchDigestSerializer.call(digest)
    expect(shown[:lead_items].first).not_to have_key("match_ids")
    expect(shown[:listing_items].map { |item| item["id"] }).to eq([ "catalog-1" ])
  end

  it "drops a hidden listing from that firm's digest and leaves an unknown id" do
    digest = Current.set(firm: buyer) do
      MatchDigest.create!(
        generated_at: Time.current,
        fingerprint: "before-hide",
        lead_items: [
          { "id" => "kept", "match_ids" => [ "property:#{listing.id}", "property:p1" ], "match_count" => 2, "new_count" => 1 }
        ],
        listing_items: [ { "kind" => "property", "id" => listing.id } ]
      )
    end
    Current.set(firm: buyer) do
      Brokers::HideListing.hide(viewer: buyer, user: buyer_user, property_id: listing.id)
    end

    leads, listings = Matches::VisibleDigest.call(digest)
    expect(leads.sole["match_ids"]).to eq([ "property:p1" ])
    expect(listings).to eq([])
  end
end
