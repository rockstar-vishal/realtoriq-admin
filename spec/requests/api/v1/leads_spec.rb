# frozen_string_literal: true

require "rails_helper"

RSpec.describe "API v1 leads" do
  let(:plan) { create(:plan) }
  let(:firm) { create(:firm, status: :active) }
  let!(:subscription) { create(:subscription, firm:, plan:) }

  let!(:super_admin) { create(:user, :super_admin, firm:) }
  let!(:manager) { create(:user, :manager, firm:) }
  let!(:agent) { create(:user, firm:, role: :agent) }

  let!(:new_status) { create(:lead_status, :new_lead) }
  let!(:dead_status) { create(:lead_status, :dead) }
  let!(:property_type) { create(:property_type) }
  let!(:match_typology) { create(:typology) }
  let!(:match_city) { create(:city) }
  let!(:match_locality) { create(:locality, city: match_city, name: "Worli") }

  def stamp_code(lead, code)
    Lead.across_firms.where(id: lead.id).update_all(code:)
  end

  def auth(user)
    post "/api/v1/auth/otp", params: { mobile: user.mobile }, as: :json
    request_id = response.parsed_body["request_id"]
    post "/api/v1/auth/verify", params: { request_id:, code: deliverer.last.code }, as: :json
    { "Authorization" => "Bearer #{response.parsed_body['access_token']}" }
  end

  def valid_attributes(overrides = {})
    {
      name: "Rhea Kapoor", mobile: "98201 44210", transaction_type: "sale",
      property_type_id: property_type.id, budget: 16_000_000,
      typology_ids: [ match_typology.id ], locality_ids: [ match_locality.id ]
    }.merge(overrides)
  end

  describe "POST /leads" do
    it "creates a lead and opens its status history" do
      headers = auth(manager)

      # across_firms because the spec has no Current.firm — the fail-closed
      # default scope would otherwise count zero on both sides and pass for
      # the wrong reason.
      expect {
        post "/api/v1/leads", params: valid_attributes, headers: headers, as: :json
      }.to change { Lead.across_firms.count }.by(1)

      body = response.parsed_body
      expect(response).to have_http_status(:created)
      expect(body.dig("lead", "code")).to eq("L-0001")
      expect(body.dig("lead", "status", "name")).to eq("New")
      # The opening row exists so the dead-leads report can see when the lead
      # entered the pipeline, not only when it left.
      expect(body.dig("lead", "status_history").size).to eq(1)
      expect(body.dig("lead", "budget")).to eq(16_000_000)
      expect(body.dig("lead", "budget_max")).to eq(16_000_000)
      expect(body.dig("lead", "budget_min")).to be_nil
    end

    it "creates the first followup in the same transaction" do
      when_at = 2.days.from_now.change(usec: 0)

      post "/api/v1/leads",
        params: valid_attributes(followup: { comment: "Opening call", next_action_at: when_at.iso8601 }),
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:created)
      lead = Lead.across_firms.find(response.parsed_body.dig("lead", "id"))
      expect(lead.next_action_at).to eq(when_at)
      expect(lead.lead_followups.sole.comment).to eq("Opening call")
      expect(response.parsed_body.dig("lead", "last_followup_comment")).to eq("Opening call")
    end

    it "ignores top-level next_action_at on create — NCD is a followup write" do
      post "/api/v1/leads",
        params: valid_attributes(next_action_at: 2.days.from_now.iso8601, next_action_note: "ignored"),
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:created)
      lead = Lead.across_firms.find(response.parsed_body.dig("lead", "id"))
      expect(lead.next_action_at).to be_nil
      expect(lead.lead_followups.count).to eq(0)
      expect(response.parsed_body["lead"]).not_to have_key("next_action_note")
    end

    it "refuses a nested followup whose next call is in the past" do
      post "/api/v1/leads",
        params: valid_attributes(followup: {
          comment: "Opening call", next_action_at: 5.minutes.ago.iso8601
        }),
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("next_call_in_past")
      expect(response.parsed_body.dig("error", "message")).to eq("The next call must be in the future.")
      expect(Lead.across_firms.count).to eq(0)
    end

    it "refuses a nested followup with a date and no comment" do
      post "/api/v1/leads",
        params: valid_attributes(followup: { next_action_at: 2.days.from_now.iso8601 }),
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("comment_required")
      expect(Lead.across_firms.count).to eq(0)
    end

    it "refuses a lead with no budget, and ignores budget_min on write" do
      post "/api/v1/leads",
        params: valid_attributes.except(:budget).merge(budget_min: 12_000_000, budget_max: 18_000_000),
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("invalid")
      expect(Lead.across_firms.count).to eq(0)
    end

    it "normalises the mobile" do
      post "/api/v1/leads", params: valid_attributes(mobile: "098201 44210"),
        headers: auth(manager), as: :json

      expect(response.parsed_body.dig("lead", "mobile")).to eq("+919820144210")
    end

    it "attaches the preferred configurations" do
      typologies = [ create(:typology, name: "Penthouse A"), create(:typology, name: "Villa A") ]

      post "/api/v1/leads",
        params: valid_attributes(typology_ids: typologies.map(&:id)),
        headers: auth(manager), as: :json

      expect(response.parsed_body.dig("lead", "typologies").size).to eq(2)
    end

    it "accepts a lead with no name" do
      post "/api/v1/leads", params: valid_attributes(name: nil), headers: auth(manager), as: :json

      expect(response).to have_http_status(:created)
      expect(response.parsed_body.dig("lead", "display_name")).to eq("+91 98201 44210")
    end

    it "refuses a sale lead with no property type" do
      post "/api/v1/leads", params: valid_attributes(property_type_id: nil),
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "message")).to match(/required for a sale lead/)
    end

    it "refuses a rental lead carrying a property type" do
      post "/api/v1/leads",
        params: valid_attributes(transaction_type: "rent"),
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "assigns an agent's own lead to them, or they'd never see it again" do
      post "/api/v1/leads", params: valid_attributes, headers: auth(agent), as: :json

      expect(response.parsed_body.dig("lead", "assigned_user", "id")).to eq(agent.id)
    end

    it "leaves a manager's lead unassigned unless they say otherwise" do
      post "/api/v1/leads", params: valid_attributes, headers: auth(manager), as: :json

      expect(response.parsed_body.dig("lead", "assigned_user")).to be_nil
    end

    it "assigns a manager's lead to someone in their line when they ask" do
      create(:user_manager, user: agent, manager:, firm:)

      post "/api/v1/leads", params: valid_attributes(assigned_user_id: agent.id),
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:created)
      expect(response.parsed_body.dig("lead", "assigned_user", "id")).to eq(agent.id)
    end

    it "refuses a manager assigning to someone outside their line" do
      outsider = create(:user, firm:, role: :agent)

      post "/api/v1/leads", params: valid_attributes(assigned_user_id: outsider.id),
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "refuses a second sale lead on the same number and names the existing one" do
      headers = auth(manager)
      post "/api/v1/leads", params: valid_attributes, headers: headers, as: :json
      existing_id = response.parsed_body.dig("lead", "id")

      post "/api/v1/leads", params: valid_attributes(name: "Rhea K."), headers: headers, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("duplicate_lead")
      expect(response.parsed_body.dig("error", "details", "lead_id")).to eq(existing_id)
    end

    it "allows the same number once as sale and once as rent" do
      headers = auth(manager)
      post "/api/v1/leads", params: valid_attributes, headers: headers, as: :json

      post "/api/v1/leads",
        params: valid_attributes(transaction_type: "rent", property_type_id: nil, name: "Rhea rent"),
        headers: headers, as: :json

      expect(response).to have_http_status(:created)
      expect(response.parsed_body.dig("lead", "transaction_type")).to eq("rent")
      expect(response.parsed_body["possible_duplicates"].size).to eq(1)
    end

    it "copies budget and notes from a project and maps it" do
      project = create(:project, firm:, name: "From Project",
        starting_budget: 20_000_000, city: create(:city, name: "Thane"),
        locality: create(:locality, name: "Kolshet"))

      post "/api/v1/leads",
        params: valid_attributes(project_id: project.id, budget: nil, notes: nil),
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:created)
      body = response.parsed_body["lead"]
      expect(body["budget"]).to eq(20_000_000)
      expect(body["budget_max"]).to eq(20_000_000)
      expect(body["budget_min"]).to be_nil
      expect(body["notes"]).to include("Client's requirements")
      expect(body["notes"]).to include("Kolshet")
      expect(body["mapped_projects"].map { |m| m.dig("project", "id") }).to eq([ project.id ])
    end
  end

  describe "GET /leads" do
    it "returns the firm's leads with pagination meta" do
      create_list(:lead, 3, firm:, lead_status: new_status)

      get "/api/v1/leads", headers: auth(manager)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["leads"].size).to eq(3)
      expect(response.parsed_body["counts"]).to include(
        "new" => 3, "missed_followup" => 0, "visit_planned" => 0,
        "visited" => 0, "hot_negotiation" => 0, "booked" => 0,
        "worklist" => 3, "todays_calls" => 0
      )
      expect(response.parsed_body["meta"]).to include("total_count" => 3, "per_page" => 25)
    end

    it "includes the list-card fields: source, visit count, last followup, created_at" do
      source = create(:lead_source, name: "99acres")
      lead = create(:lead, firm:, lead_status: new_status, lead_source: source,
                           property_type:)
      create(:lead_visit, firm:, lead:, visited_at: 3.days.ago)
      create(:lead_visit, firm:, lead:, visited_at: 2.days.ago)
      create(:lead_followup, firm:, lead:, comment: "Asked for the floor plan",
                            created_at: 1.day.ago)
      create(:lead_activity, firm:, lead:, kind: "call", body: "This is not the card comment",
                             occurred_at: Time.current)
      create(:lead_activity, firm:, lead:, kind: "status_change", body: nil,
                             occurred_at: Time.current)
      bare = create(:lead, firm:, lead_status: new_status, property_type:)

      get "/api/v1/leads", headers: auth(manager)

      card = response.parsed_body["leads"].find { |row| row["id"] == lead.id }
      expect(card["source"]).to include("id" => source.id, "name" => "99acres")
      expect(card["visit_count"]).to eq(2)
      expect(card["visited"]).to be(true)
      expect(card["last_followup_comment"]).to eq("Asked for the floor plan")
      expect(card["created_at"]).to be_present
      expect(card["transaction_type"]).to eq("sale")
      expect(card["property_type"]).to include("id" => property_type.id)

      empty = response.parsed_body["leads"].find { |row| row["id"] == bare.id }
      expect(empty["source"]).to be_nil
      expect(empty["visit_count"]).to eq(0)
      expect(empty["last_followup_comment"]).to be_nil
    end

    it "defaults to 25 per page rather than 1 when the param is absent" do
      create_list(:lead, 2, firm:, lead_status: new_status)

      get "/api/v1/leads", headers: auth(manager)

      expect(response.parsed_body["leads"].size).to eq(2)
    end

    it "caps per_page" do
      get "/api/v1/leads", params: { per_page: 500 }, headers: auth(manager)

      expect(response.parsed_body.dig("meta", "per_page")).to eq(50)
    end

    it "searches name, mobile and email" do
      target = create(:lead, firm:, lead_status: new_status, name: "Findable Person")
      create(:lead, firm:, lead_status: new_status, name: "Someone Else")

      get "/api/v1/leads", params: { q: "Findable" }, headers: auth(manager)

      expect(response.parsed_body["leads"].map { |l| l["id"] }).to eq([ target.id ])
    end

    it "finds a lead by its exact code, ignoring case and spaces" do
      target = create(:lead, firm:, lead_status: new_status, name: "Coded", mobile: "+919800000011")
      create(:lead, firm:, lead_status: new_status, name: "Other", mobile: "+919800000012")
      stamp_code(target, "L-0001")

      headers = auth(manager)
      [ "L-0001", "l-0001", "l - 0001" ].each do |query|
        get "/api/v1/leads", params: { q: query }, headers: headers

        expect(response.parsed_body["leads"].map { |lead| lead["id"] }).to eq([ target.id ])
      end
    end

    it "finds a bare lead number and ranks it ahead of a phone that contains those digits" do
      numbered = create(:lead, firm:, lead_status: new_status, name: "Numbered",
        mobile: "+919800000222", next_action_at: 5.days.from_now)
      phone = create(:lead, firm:, lead_status: new_status, name: "Phone Hit",
        mobile: "+919822912222", next_action_at: nil)
      high = create(:lead, firm:, lead_status: new_status, name: "Higher", mobile: "+919800001111")
      low = create(:lead, firm:, lead_status: new_status, name: "Lower", mobile: "+919800002222")
      stamp_code(numbered, "L-2291")
      stamp_code(high, "L-12291")
      stamp_code(low, "L-22910")

      headers = auth(manager)
      get "/api/v1/leads", params: { q: "2291" }, headers: headers

      expect(response.parsed_body["leads"].map { |lead| lead["id"] }).to eq([ numbered.id, phone.id ])

      get "/api/v1/leads", params: { q: "12291" }, headers: headers

      expect(response.parsed_body["leads"].map { |lead| lead["id"] }).to eq([ high.id ])

      get "/api/v1/leads", params: { q: "22910" }, headers: headers

      expect(response.parsed_body["leads"].map { |lead| lead["id"] }).to eq([ low.id ])
    end

    it "ranks a lead number first only on the default sort" do
      numbered = create(:lead, firm:, lead_status: new_status, name: "Numbered",
        mobile: "+919800000222", next_action_at: 5.days.from_now)
      phone = create(:lead, firm:, lead_status: new_status, name: "Phone Hit",
        mobile: "+919822912222", next_action_at: 1.day.ago)
      stamp_code(numbered, "L-2291")
      Lead.across_firms.where(id: numbered.id).update_all(created_at: 3.days.ago, updated_at: 3.days.ago)
      Lead.across_firms.where(id: phone.id).update_all(
        created_at: 1.hour.ago, updated_at: 1.hour.ago, booked_at: Time.current
      )
      create(:lead_visit, lead: phone)

      headers = auth(manager)
      get "/api/v1/leads", params: { q: "2291", sort: "ncd" }, headers: headers

      expect(response.parsed_body["leads"].map { |lead| lead["id"] }).to eq([ numbered.id, phone.id ])

      {
        "recent" => phone.id,
        "updated" => phone.id,
        "booked" => phone.id,
        "visited" => phone.id,
        "worklist" => phone.id
      }.each do |sort, first_id|
        get "/api/v1/leads", params: { q: "2291", sort: }, headers: headers

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body["leads"].first["id"]).to eq(first_id), "sort=#{sort}"
      end
    end

    it "finds a lead code longer than 18 digits without casting" do
      digits = "1234567890123456789"
      target = create(:lead, firm:, lead_status: new_status, name: "Long Code", mobile: "+919800009001")
      stamp_code(target, "L-#{digits}")
      headers = auth(manager)

      get "/api/v1/leads", params: { q: "L-#{digits}" }, headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["leads"].map { |lead| lead["id"] }).to eq([ target.id ])

      get "/api/v1/leads", params: { q: digits }, headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["leads"].map { |lead| lead["id"] }).not_to include(target.id)
    end

    it "treats 1 and 0001 as L-0001 and leaves L-1 unmatched" do
      target = create(:lead, firm:, lead_status: new_status, name: "First", mobile: "+919800000002")
      other = create(:lead, firm:, lead_status: new_status, name: "Second", mobile: "+919800000003")
      stamp_code(target, "L-0001")

      headers = auth(manager)
      # "1" is also inside every +91 mobile, so the code hit has to come first.
      get "/api/v1/leads", params: { q: "1" }, headers: headers

      expect(response.parsed_body["leads"].map { |lead| lead["id"] }).to eq([ target.id, other.id ])

      get "/api/v1/leads", params: { q: "0001" }, headers: headers

      expect(response.parsed_body["leads"].map { |lead| lead["id"] }).to eq([ target.id ])

      get "/api/v1/leads", params: { q: "L-1" }, headers: headers

      expect(response.parsed_body["leads"]).to eq([])
    end

    it "keeps a name search in next-action order" do
      create(:lead, firm:, lead_status: new_status, name: "Alpha Later",
        mobile: "+919800000501", next_action_at: 3.days.from_now)
      create(:lead, firm:, lead_status: new_status, name: "Alpha Soon",
        mobile: "+919800000502", next_action_at: nil)

      get "/api/v1/leads", params: { q: "Alpha" }, headers: auth(manager)

      expect(response.parsed_body["leads"].map { |lead| lead["name"] }).to eq([ "Alpha Soon", "Alpha Later" ])
    end

    it "drops a code hit that fails the status or category filter" do
      hot = create(:lead_status, :hot)
      target = create(:lead, firm:, lead_status: hot, name: "Filtered",
        mobile: "+919800000601", category: "residential")
      stamp_code(target, "L-0601")

      headers = auth(manager)
      get "/api/v1/leads", params: { q: "L-0601", status: "new" }, headers: headers

      expect(response.parsed_body["leads"]).to eq([])

      get "/api/v1/leads", params: { q: "L-0601", category: "commercial" }, headers: headers

      expect(response.parsed_body["leads"]).to eq([])

      get "/api/v1/leads", params: { q: "L-0601", status: "hot", category: "residential" }, headers: headers

      expect(response.parsed_body["leads"].map { |lead| lead["id"] }).to eq([ target.id ])
    end

    it "does not find another firm's lead by the same code" do
      other_firm = create(:firm, status: :active)
      theirs = create(:lead, firm: other_firm, lead_status: new_status, name: "Theirs", mobile: "+919800000777")
      ours = create(:lead, firm:, lead_status: new_status, name: "Ours", mobile: "+919800000778")
      expect(Lead.across_firms.find(theirs.id).code).to eq("L-0001")
      expect(Lead.across_firms.find(ours.id).code).to eq("L-0001")

      get "/api/v1/leads", params: { q: "L-0001" }, headers: auth(manager)

      expect(response.parsed_body["leads"].map { |lead| lead["id"] }).to eq([ ours.id ])
    end

    it "filters to overdue followups through missed_followup, not status" do
      overdue = create(:lead, :overdue, firm:, lead_status: new_status)
      create(:lead, :upcoming, firm:, lead_status: new_status)

      get "/api/v1/leads", params: { missed_followup: true }, headers: auth(manager)

      expect(response.parsed_body["leads"].map { |l| l["id"] }).to eq([ overdue.id ])
      expect(response.parsed_body["leads"].first["overdue"]).to be(true)
    end

    it "does not treat missed_followup as a status code" do
      create(:lead, :overdue, firm:, lead_status: new_status)

      get "/api/v1/leads", params: { status: "missed_followup" }, headers: auth(manager)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "message")).to eq("status must be a lead status code.")
    end

    it "ANDs missed_followup with a real status" do
      overdue_new = create(:lead, :overdue, firm:, lead_status: new_status)
      create(:lead, :overdue, firm:, lead_status: create(:lead_status, :hot))
      create(:lead, :upcoming, firm:, lead_status: new_status)

      get "/api/v1/leads", params: { status: "new", missed_followup: true }, headers: auth(manager)

      expect(response.parsed_body["leads"].map { |l| l["id"] }).to eq([ overdue_new.id ])
    end

    it "still applies q when only missed_followup is present" do
      matching = create(:lead, :overdue, firm:, lead_status: new_status, name: "Alpha Kapoor")
      create(:lead, :overdue, firm:, lead_status: new_status, name: "Beta Shah")

      get "/api/v1/leads", params: { q: "Alpha", missed_followup: true }, headers: auth(manager)

      expect(response.parsed_body["leads"].map { |l| l["id"] }).to eq([ matching.id ])
    end

    it "defaults to next-action order with unset dates first" do
      create(:lead, :upcoming, firm:, lead_status: new_status, name: "Later")
      create(:lead, :overdue, firm:, lead_status: new_status, name: "Overdue")
      create(:lead, firm:, lead_status: new_status, name: "New", next_action_at: nil)

      get "/api/v1/leads", headers: auth(manager)

      expect(response.parsed_body["leads"].map { |l| l["name"] }).to eq(%w[New Overdue Later])
    end

    it "sorts overdue work to the top when sort=worklist" do
      create(:lead, firm:, lead_status: new_status, name: "New", next_action_at: nil)
      create(:lead, :overdue, firm:, lead_status: new_status, name: "Now")

      get "/api/v1/leads", params: { sort: "worklist" }, headers: auth(manager)

      expect(response.parsed_body["leads"].first["name"]).to eq("Now")
    end

    it "filters by the stored budget amount lying in the window" do
      in_window = create(:lead, firm:, lead_status: new_status,
        budget_min: nil, budget_max: 12_000_000)
      create(:lead, firm:, lead_status: new_status, budget_min: 8_000_000, budget_max: 9_000_000)

      get "/api/v1/leads", params: { budget_min: 10_000_000, budget_max: 13_000_000 },
        headers: auth(manager)

      expect(response.parsed_body["leads"].map { |l| l["id"] }).to eq([ in_window.id ])
    end

    it "ANDs q with a drawer name filter" do
      both = create(:lead, firm:, lead_status: new_status, name: "Alpha Kapoor")
      create(:lead, firm:, lead_status: new_status, name: "Alpha Shah")
      create(:lead, firm:, lead_status: new_status, name: "Beta Kapoor")

      get "/api/v1/leads", params: { q: "Kapoor", name: "Alpha" }, headers: auth(manager)

      expect(response.parsed_body["leads"].map { |l| l["id"] }).to eq([ both.id ])
    end

    it "ANDs q with today's next-call window and a source" do
      source = create(:lead_source, name: "99acres")
      other = create(:lead_source, name: "Walk-in")
      today = Time.zone.today
      match = create(:lead, firm:, lead_status: new_status, name: "Alpha Kapoor",
        lead_source: source, next_action_at: Time.current)
      create(:lead, firm:, lead_status: new_status, name: "Alpha Shah",
        lead_source: other, next_action_at: Time.current)
      create(:lead, firm:, lead_status: new_status, name: "Alpha Later",
        lead_source: source, next_action_at: 3.days.from_now)

      get "/api/v1/leads",
        params: { q: "Alpha", ncd_from: today.iso8601, ncd_upto: today.iso8601, source_id: source.id },
        headers: auth(manager)

      expect(response.parsed_body["leads"].map { |l| l["id"] }).to eq([ match.id ])
    end

    it "keeps q when side is rent and rejects any other side" do
      create(:lead, firm:, lead_status: new_status, name: "Alpha Kapoor")
      rental = create(:lead, :rent, firm:, lead_status: new_status, name: "Alpha Shah")
      create(:lead, :rent, firm:, lead_status: new_status, name: "Beta Shah")

      get "/api/v1/leads", params: { q: "Alpha", side: "rent" }, headers: auth(manager)

      expect(response.parsed_body["leads"].map { |l| l["id"] }).to eq([ rental.id ])

      get "/api/v1/leads", params: { q: "Alpha", side: "foo" }, headers: auth(manager)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "message")).to eq("side must be sale or rent.")
    end

    it "ANDs q with transaction_type" do
      create(:lead, firm:, lead_status: new_status, name: "Alpha Kapoor")
      rental = create(:lead, :rent, firm:, lead_status: new_status, name: "Alpha Shah")
      create(:lead, :rent, firm:, lead_status: new_status, name: "Beta Shah")

      get "/api/v1/leads", params: { q: "Alpha", transaction_type: "rent" }, headers: auth(manager)

      expect(response.parsed_body["leads"].map { |l| l["id"] }).to eq([ rental.id ])
    end

    it "still applies q when only a card filter is present" do
      matching = create(:lead, firm:, lead_status: new_status, name: "Alpha Kapoor")
      create(:lead, firm:, lead_status: new_status, name: "Beta Shah")

      get "/api/v1/leads", params: { q: "Alpha", status: "new" }, headers: auth(manager)

      expect(response.parsed_body["leads"].map { |l| l["id"] }).to eq([ matching.id ])
    end

    it "filters visited clients by lead visits, not a stored timestamp" do
      visited = create(:lead, firm:, lead_status: new_status)
      create(:lead_visit, firm:, lead: visited)
      create(:lead, firm:, lead_status: new_status)

      get "/api/v1/leads", params: { visited: true }, headers: auth(manager)

      expect(response.parsed_body["leads"].map { |l| l["id"] }).to eq([ visited.id ])
    end

    it "does not treat a historical visit activity as visited" do
      historical = create(:lead, firm:, lead_status: new_status)
      create(:lead_activity, firm:, lead: historical, kind: "visit", body: "Old site visit")

      get "/api/v1/leads", params: { visited: false }, headers: auth(manager)

      row = response.parsed_body["leads"].find { |lead| lead["id"] == historical.id }
      expect(row["visited"]).to be(false)
      expect(row["visit_count"]).to eq(0)
      expect(response.parsed_body.dig("counts", "visited")).to eq(0)
    end

    it "filters hot and negotiation together" do
      hot_status = create(:lead_status, :hot)
      negotiation_status = create(:lead_status, :negotiation)
      hot = create(:lead, firm:, lead_status: hot_status)
      negotiation = create(:lead, firm:, lead_status: negotiation_status)
      create(:lead, firm:, lead_status: new_status)

      get "/api/v1/leads", params: { status: "hot_negotiation" }, headers: auth(manager)
      expect(response.parsed_body["leads"].map { |l| l["id"] }).to contain_exactly(hot.id, negotiation.id)

      get "/api/v1/leads", params: { status: %w[hot negotiation] }, headers: auth(manager)
      expect(response.parsed_body["leads"].map { |l| l["id"] }).to contain_exactly(hot.id, negotiation.id)
    end

    it "keeps card counts unfiltered while the list is filtered" do
      create(:lead, :overdue, firm:, lead_status: new_status, name: "Overdue New")
      create(:lead, firm:, lead_status: create(:lead_status, :booked))

      get "/api/v1/leads", params: { q: "no-such-lead" }, headers: auth(manager)

      expect(response.parsed_body["leads"]).to eq([])
      expect(response.parsed_body["counts"]).to include("new" => 1, "missed_followup" => 1, "booked" => 1)
    end

    it "opens the worklist without Dead, Booked, or unqualified leads" do
      kept_new = create(:lead, firm:, lead_status: new_status, name: "New")
      kept_hot = create(:lead, firm:, lead_status: create(:lead_status, :hot), name: "Hot")
      kept_visit = create(:lead, firm:, lead_status: create(:lead_status, :visit_planned), name: "Visit")
      create(:lead, firm:, lead_status: dead_status, dead_reason: "Not interested", name: "Dead")
      create(:lead, firm:, lead_status: create(:lead_status, :booked), name: "Booked")
      create(:lead, firm:, lead_status: new_status, unqualified: true, name: "Unqualified")

      get "/api/v1/leads", params: { view: "worklist" }, headers: auth(manager)

      expect(response.parsed_body["leads"].map { |lead| lead["id"] }).to contain_exactly(
        kept_new.id, kept_hot.id, kept_visit.id
      )
    end

    it "filters unqualified on and off" do
      unqualified = create(:lead, firm:, lead_status: new_status, unqualified: true, name: "Set aside")
      qualified = create(:lead, firm:, lead_status: new_status, unqualified: false, name: "In play")

      get "/api/v1/leads", params: { unqualified: true }, headers: auth(manager)
      expect(response.parsed_body["leads"].map { |lead| lead["id"] }).to eq([ unqualified.id ])

      get "/api/v1/leads", params: { unqualified: false }, headers: auth(manager)
      expect(response.parsed_body["leads"].map { |lead| lead["id"] }).to eq([ qualified.id ])
    end

    it "counts the worklist and today's calls, and follows category" do
      travel_to Time.zone.local(2026, 10, 27, 11, 0, 0) do
        later_today = Time.zone.local(2026, 10, 27, 15, 0, 0)
        create(:lead, firm:, lead_status: new_status, category: "residential",
          next_action_at: later_today)
        create(:lead, firm:, lead_status: new_status, category: "commercial")
        create(:lead, firm:, lead_status: create(:lead_status, :hot), category: "commercial",
          next_action_at: later_today)
        create(:lead, firm:, lead_status: create(:lead_status, :booked), category: "commercial",
          next_action_at: later_today)

        get "/api/v1/leads", params: { category: "commercial" }, headers: auth(manager)

        expect(response.parsed_body["counts"]).to include(
          "new" => 1, "hot_negotiation" => 1, "booked" => 1,
          "worklist" => 2, "todays_calls" => 2, "missed_followup" => 0, "visited" => 0
        )

        get "/api/v1/leads", params: { category: "residential", q: "nobody" }, headers: auth(manager)

        expect(response.parsed_body["leads"]).to eq([])
        expect(response.parsed_body["counts"]).to include(
          "new" => 1, "worklist" => 1, "todays_calls" => 1, "booked" => 0
        )
      end
    end

    it "lists the latest booking first and a blank booked_at last" do
      create(:lead, firm:, lead_status: create(:lead_status, :booked), name: "Older",
        booked_at: 2.days.ago)
      create(:lead, firm:, lead_status: LeadStatus.find_by!(code: "booked"), name: "Newer",
        booked_at: 1.hour.ago)
      create(:lead, firm:, lead_status: LeadStatus.find_by!(code: "booked"), name: "Blank",
        booked_at: nil)

      get "/api/v1/leads", params: { sort: "booked" }, headers: auth(manager)

      expect(response.parsed_body["leads"].map { |lead| lead["name"] }).to eq(%w[Newer Older Blank])
    end

    it "lists the latest visit first, once, and a lead with no visit last" do
      latest = create(:lead, firm:, lead_status: new_status, name: "Latest")
      create(:lead_visit, firm:, lead: latest, visited_at: 5.days.ago)
      create(:lead_visit, firm:, lead: latest, visited_at: 1.day.ago)
      create(:lead_visit, firm:, lead: latest, visited_at: 3.days.ago)
      older = create(:lead, firm:, lead_status: new_status, name: "Older")
      create(:lead_visit, firm:, lead: older, visited_at: 10.days.ago)
      create(:lead, firm:, lead_status: new_status, name: "None")

      get "/api/v1/leads", params: { sort: "visited" }, headers: auth(manager)

      names = response.parsed_body["leads"].map { |lead| lead["name"] }
      expect(names).to eq(%w[Latest Older None])
      expect(names.uniq).to eq(names)
    end

    it "sorts booked and visited with a typology and a status, without duplicating rows" do
      typology = create(:typology, name: "2 BHK")
      hot = create(:lead_status, :hot)
      earlier = create(:lead, firm:, lead_status: hot, name: "Earlier", booked_at: 2.days.ago)
      later = create(:lead, firm:, lead_status: hot, name: "Later", booked_at: 1.hour.ago)
      [ earlier, later ].each { |lead| lead.typologies << typology }
      create(:lead, firm:, lead_status: hot, name: "Other config")
      create(:lead_visit, firm:, lead: earlier, visited_at: 1.day.ago)
      create(:lead_visit, firm:, lead: later, visited_at: 4.days.ago)
      create(:lead_visit, firm:, lead: earlier, visited_at: 6.days.ago)

      get "/api/v1/leads",
        params: { sort: "booked", typology_ids: [ typology.id ], status: "hot" },
        headers: auth(manager)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["leads"].map { |lead| lead["name"] }).to eq(%w[Later Earlier])

      get "/api/v1/leads",
        params: { sort: "visited", typology_ids: [ typology.id ], status: "hot" },
        headers: auth(manager)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["leads"].map { |lead| lead["name"] }).to eq(%w[Earlier Later])
    end
  end

  describe "visibility" do
    let!(:agents_lead) { create(:lead, :matchable, firm:, lead_status: new_status, assigned_user: agent) }
    let!(:someone_elses) { create(:lead, firm:, lead_status: new_status, assigned_user: manager) }

    it "shows an agent only their own" do
      get "/api/v1/leads", headers: auth(agent)

      expect(response.parsed_body["leads"].map { |l| l["id"] }).to eq([ agents_lead.id ])
      expect(response.parsed_body.dig("counts", "new")).to eq(1)
    end

    it "does not let an agent find another agent's lead by code" do
      stamp_code(someone_elses, "L-0042")

      get "/api/v1/leads", params: { q: "L-0042" }, headers: auth(agent)

      expect(response.parsed_body["leads"]).to eq([])

      get "/api/v1/leads", params: { q: "L-0042" }, headers: auth(manager)

      expect(response.parsed_body["leads"].map { |lead| lead["id"] }).to eq([ someone_elses.id ])
    end

    it "keeps an agent's worklist and counts to their own leads" do
      create(:lead, firm:, lead_status: dead_status, dead_reason: "Not interested", assigned_user: agent)

      get "/api/v1/leads", params: { view: "worklist" }, headers: auth(agent)

      expect(response.parsed_body["leads"].map { |lead| lead["id"] }).to eq([ agents_lead.id ])
      expect(response.parsed_body.dig("counts", "worklist")).to eq(1)
      expect(response.parsed_body.dig("counts", "new")).to eq(1)
    end

    it "shows a manager the whole pipeline" do
      get "/api/v1/leads", headers: auth(manager)

      expect(response.parsed_body["leads"].size).to eq(2)
    end

    it "returns 404, not 403, for a lead the agent may not see" do
      # A 403 would confirm the record exists.
      get "/api/v1/leads/#{someone_elses.id}", headers: auth(agent)

      expect(response).to have_http_status(:not_found)
    end

    it "returns 404 for another firm's lead" do
      other = create(:lead, firm: create(:firm), lead_status: new_status)

      get "/api/v1/leads/#{other.id}", headers: auth(super_admin)

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "PATCH /leads/:id assignment" do
    let!(:lead) { create(:lead, :matchable, firm:, lead_status: new_status, assigned_user: agent) }

    before { create(:user_manager, user: agent, manager:, firm:) }

    it "lets a manager reassign within their active manageables" do
      patch "/api/v1/leads/#{lead.id}", params: { assigned_user_id: manager.id },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:ok)
      expect(lead.reload.assigned_user).to eq(manager)
    end

    it "lets a manager assign to an agent they manage" do
      patch "/api/v1/leads/#{lead.id}", params: { assigned_user_id: agent.id },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:ok)
      expect(lead.reload.assigned_user).to eq(agent)
    end

    it "refuses a firm user outside the manager's line" do
      outsider = create(:user, firm:, role: :agent)

      patch "/api/v1/leads/#{lead.id}", params: { assigned_user_id: outsider.id },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body.dig("error", "code")).to eq("unknown_user")
      expect(lead.reload.assigned_user).to eq(agent)
    end

    it "refuses a disabled user even when they sit in the line" do
      agent.update!(status: :disabled)

      patch "/api/v1/leads/#{lead.id}", params: { assigned_user_id: agent.id },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:not_found)
      expect(lead.reload.assigned_user_id).to eq(agent.id)
    end

    it "lets the super admin assign anyone active in the firm" do
      outsider = create(:user, firm:, role: :agent)

      patch "/api/v1/leads/#{lead.id}", params: { assigned_user_id: outsider.id },
        headers: auth(super_admin), as: :json

      expect(response).to have_http_status(:ok)
      expect(lead.reload.assigned_user).to eq(outsider)
    end

    it "refuses a user from another firm" do
      stranger = create(:user, firm: create(:firm))

      patch "/api/v1/leads/#{lead.id}", params: { assigned_user_id: stranger.id },
        headers: auth(super_admin), as: :json

      expect(response).to have_http_status(:not_found)
      expect(lead.reload.assigned_user).to eq(agent)
    end

    it "lets a manager unassign" do
      patch "/api/v1/leads/#{lead.id}", params: { assigned_user_id: nil },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:ok)
      expect(lead.reload.assigned_user).to be_nil
    end

    it "refuses an agent unassigning — that would hide the lead from every agent" do
      patch "/api/v1/leads/#{lead.id}", params: { assigned_user_id: nil },
        headers: auth(agent), as: :json

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body.dig("error", "code")).to eq("forbidden_role")
      expect(lead.reload.assigned_user_id).to eq(agent.id)
    end

    it "lets an agent reassign only inside their own line" do
      junior = create(:user, firm:, role: :agent)
      create(:user_manager, user: junior, manager: agent, firm:)

      patch "/api/v1/leads/#{lead.id}", params: { assigned_user_id: junior.id },
        headers: auth(agent), as: :json

      expect(response).to have_http_status(:ok)
      expect(lead.reload.assigned_user).to eq(junior)
    end

    it "does not let an agent hand a lead to someone they do not manage" do
      patch "/api/v1/leads/#{lead.id}", params: { assigned_user_id: manager.id, notes: "still mine" },
        headers: auth(agent), as: :json

      expect(response).to have_http_status(:not_found)
      expect(lead.reload.assigned_user_id).to eq(agent.id)
      expect(lead.notes).not_to eq("still mine")
    end

    it "leaves assignment alone when the key is omitted" do
      patch "/api/v1/leads/#{lead.id}", params: { notes: "call tomorrow" },
        headers: auth(agent), as: :json

      expect(response).to have_http_status(:ok)
      expect(lead.reload.assigned_user_id).to eq(agent.id)
      expect(lead.notes).to eq("call tomorrow")
    end

    it "writes budget to budget_max and clears budget_min" do
      lead.update!(budget_min: 8_000_000, budget_max: 12_000_000)

      patch "/api/v1/leads/#{lead.id}", params: { budget: 20_000_000 },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("lead", "budget")).to eq(20_000_000)
      expect(lead.reload.budget_min).to be_nil
      expect(lead.budget_max).to eq(20_000_000)
    end

    it "ignores next_action_at on PATCH — NCD only moves via a followup" do
      original = 3.days.from_now
      lead.update!(next_action_at: original)

      patch "/api/v1/leads/#{lead.id}",
        params: { next_action_at: 1.day.from_now.iso8601, next_action_note: "rewrite" },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:ok)
      expect(lead.reload.next_action_at).to be_within(1.second).of(original)
      expect(lead.lead_followups.count).to eq(0)
    end

    it "refuses flipping type when the other type already exists on that mobile" do
      create(:lead, :rent, firm:, mobile: lead.mobile, lead_status: new_status)

      patch "/api/v1/leads/#{lead.id}", params: { transaction_type: "rent", property_type_id: nil },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("duplicate_lead")
      expect(lead.reload.transaction_type).to eq("sale")
    end

    it "no longer has POST /leads/:id/assign" do
      post "/api/v1/leads/#{lead.id}/assign", params: { assigned_user_id: manager.id },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "PATCH /leads/:id unqualified" do
    let!(:lead) { create(:lead, :matchable, firm:, lead_status: new_status) }

    it "sets the flag and records who did it" do
      patch "/api/v1/leads/#{lead.id}", params: { unqualified: true },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("lead", "unqualified")).to be(true)
      expect(lead.reload).to be_unqualified
      event = AuditEvent.find_by!(action: "lead.unqualified", subject: lead)
      expect(event.metadata["unqualified"]).to be(true)
      expect(event.actor_id).to eq(manager.id)
    end

    it "clears the flag only when false is sent" do
      lead.update!(unqualified: true)

      patch "/api/v1/leads/#{lead.id}", params: { unqualified: false },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:ok)
      expect(lead.reload).not_to be_unqualified
      expect(AuditEvent.where(action: "lead.unqualified", subject: lead).count).to eq(1)

      lead.update!(unqualified: true)
      patch "/api/v1/leads/#{lead.id}", params: { notes: "still unqualified" },
        headers: auth(manager), as: :json

      expect(lead.reload).to be_unqualified
      expect(lead.notes).to eq("still unqualified")
    end

    it "does not audit a flag that did not change" do
      patch "/api/v1/leads/#{lead.id}", params: { unqualified: false },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:ok)
      expect(AuditEvent.where(action: "lead.unqualified", subject: lead)).to be_empty
    end

    it "audits unqualified set on create and ignores the default" do
      post "/api/v1/leads", params: valid_attributes, headers: auth(manager), as: :json

      expect(response).to have_http_status(:created)
      plain = Lead.across_firms.find(response.parsed_body.dig("lead", "id"))
      expect(plain).not_to be_unqualified
      expect(AuditEvent.where(action: "lead.unqualified", subject: plain)).to be_empty

      post "/api/v1/leads", params: valid_attributes(name: "Junk Caller", mobile: "98201 44211", unqualified: true),
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:created)
      flagged = Lead.across_firms.find(response.parsed_body.dig("lead", "id"))
      expect(flagged).to be_unqualified
      event = AuditEvent.find_by!(action: "lead.unqualified", subject: flagged)
      expect(event.metadata["unqualified"]).to be(true)
      expect(event.actor_id).to eq(manager.id)
    end

    it "refuses an agent changing the flag" do
      own = create(:lead, :matchable, firm:, lead_status: new_status, assigned_user: agent)

      patch "/api/v1/leads/#{own.id}", params: { unqualified: true },
        headers: auth(agent), as: :json

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body.dig("error", "code")).to eq("forbidden_role")
      expect(own.reload).not_to be_unqualified

      own.update!(unqualified: true)
      patch "/api/v1/leads/#{own.id}", params: { unqualified: false, notes: "still there" },
        headers: auth(agent), as: :json

      expect(response).to have_http_status(:forbidden)
      expect(own.reload).to be_unqualified
      expect(own.notes).not_to eq("still there")
    end

    it "refuses an agent creating an unqualified lead" do
      post "/api/v1/leads", params: valid_attributes(name: "Junk Caller", mobile: "98201 44211", unqualified: true),
        headers: auth(agent), as: :json

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body.dig("error", "code")).to eq("forbidden_role")
      expect(Lead.across_firms.find_by(name: "Junk Caller")).to be_nil
    end

    it "flags an incomplete lead" do
      bare = create(:lead, firm:, lead_status: new_status)

      patch "/api/v1/leads/#{bare.id}", params: { unqualified: true },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:ok)
      expect(bare.reload).to be_unqualified
      event = AuditEvent.find_by!(action: "lead.unqualified", subject: bare)
      expect(event.metadata["unqualified"]).to be(true)
    end
  end

  describe "PATCH /leads/:id category" do
    let!(:shop) { create(:typology, name: "Shop", code: "shop", category: "commercial") }
    let!(:plot) { create(:typology, name: "Residential plot", code: "residential_plot", category: "land") }
    let!(:lead) do
      create(:lead, :matchable, firm:, lead_status: new_status, property_type:,
        possession_by: Date.new(2027, 6, 1))
    end

    it "switches to the configurations' category, notes it, and clears a plot's possession" do
      patch "/api/v1/leads/#{lead.id}",
        params: { typology_ids: [ shop.id ] },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:ok)
      lead.reload
      expect(lead.category).to eq("commercial")
      expect(lead.property_type).to eq(property_type)
      expect(lead.lead_activities.where(kind: "note").last.body).to eq(
        "Requirement changed from Residential to Commercial (Shop)."
      )
      expect(AuditEvent.find_by!(action: "lead.category_changed", subject: lead).metadata).to include(
        "from" => "residential", "to" => "commercial"
      )

      patch "/api/v1/leads/#{lead.id}",
        params: { typology_ids: [ plot.id ] },
        headers: auth(manager), as: :json

      lead.reload
      expect(response).to have_http_status(:ok)
      expect(lead.category).to eq("land")
      expect(lead.property_type).to be_nil
      expect(lead.possession_by).to be_nil
      expect(lead.lead_activities.where(kind: "note").last.body).to eq(
        "Requirement changed from Commercial to Plot & Land (Residential plot)."
      )
    end

    it "refuses a switch onto a category that is already open for the number" do
      other = create(:lead, firm:, mobile: lead.mobile, lead_status: new_status,
        transaction_type: "sale", category: "commercial", property_type:)
      other.typologies << shop

      patch "/api/v1/leads/#{lead.id}",
        params: { typology_ids: [ shop.id ] },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("duplicate_lead")
      expect(response.parsed_body.dig("error", "message")).to eq(
        "A sale Commercial lead already exists for this number."
      )
      expect(response.parsed_body.dig("error", "details", "category")).to eq("commercial")
      expect(response.parsed_body.dig("error", "details", "lead_id")).to eq(other.id)
      expect(lead.reload.category).to eq("residential")
    end
  end

  describe "POST /leads/:id/status" do
    let!(:hot_status) { create(:lead_status, :hot) }
    let!(:lead) { create(:lead, :matchable, firm:, lead_status: new_status) }

    it "refuses to move a lead back to New" do
      lead.update!(lead_status: hot_status)

      post "/api/v1/leads/#{lead.id}/status", params: { status: new_status.code },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("new_not_allowed")
      expect(lead.reload.lead_status).to eq(hot_status)
    end

    it "refuses Visit Planned and tells the app to plan it on a followup" do
      post "/api/v1/leads/#{lead.id}/status", params: { status: "visit_planned" },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("visit_needs_date")
      expect(response.parsed_body.dig("error", "message")).to eq("Plan a visit with a date.")
      expect(lead.reload.lead_status).to eq(new_status)
    end

    it "clears the planned visit when the status chip leaves Visit Planned" do
      planned = create(:lead_status, :visit_planned)
      lead.update!(lead_status: planned, visit_planned_at: 1.day.from_now)

      post "/api/v1/leads/#{lead.id}/status", params: { status: hot_status.code },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:ok)
      expect(lead.reload.lead_status).to eq(hot_status)
      expect(lead.visit_planned_at).to be_nil
    end

    it "refuses to mark a lead dead without a reason" do
      post "/api/v1/leads/#{lead.id}/status", params: { status: dead_status.code },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("reason_required")
      expect(lead.reload.lead_status).to eq(new_status)
    end

    it "records the reason, the history row and a timeline entry" do
      lead.update!(next_action_at: 2.days.from_now)

      post "/api/v1/leads/#{lead.id}/status",
        params: { status: dead_status.code, reason: "Bought elsewhere" },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:ok)
      lead.reload
      expect(lead.dead_reason).to eq("Bought elsewhere")
      expect(lead.dead_at).to be_present
      expect(lead.next_action_at).to be_nil
      expect(lead.lead_status_changes.into_dead.count).to eq(1)
      expect(lead.lead_activities.status_change.count).to eq(1)
    end

    it "refuses to revive a dead lead while a live lead holds the mobile" do
      post "/api/v1/leads/#{lead.id}/status",
        params: { status: dead_status.code, reason: "Gone quiet" },
        headers: auth(manager), as: :json
      live = create(:lead, firm:, mobile: lead.reload.mobile, lead_status: new_status, transaction_type: "sale")

      post "/api/v1/leads/#{lead.id}/status", params: { status: hot_status.code },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("duplicate_lead")
      expect(response.parsed_body.dig("error", "message")).to eq(
        "A sale Residential lead already exists for this number."
      )
      expect(response.parsed_body.dig("error", "details", "category")).to eq("residential")
      expect(response.parsed_body.dig("error", "details", "lead_id")).to eq(live.id)
      expect(lead.reload.lead_status).to eq(dead_status)
    end

    it "clears the death details when the lead is revived" do
      post "/api/v1/leads/#{lead.id}/status",
        params: { status: dead_status.code, reason: "Gone quiet" },
        headers: auth(manager), as: :json

      post "/api/v1/leads/#{lead.id}/status", params: { status: hot_status.code },
        headers: auth(manager), as: :json

      lead.reload
      expect(lead.lead_status).to eq(hot_status)
      expect(lead.dead_reason).to be_nil
      expect(lead.dead_at).to be_nil
    end

    it "leaves unqualified set when the lead is revived" do
      lead.update!(unqualified: true)
      post "/api/v1/leads/#{lead.id}/status",
        params: { status: dead_status.code, reason: "Gone quiet" },
        headers: auth(manager), as: :json

      post "/api/v1/leads/#{lead.id}/status", params: { status: hot_status.code },
        headers: auth(manager), as: :json

      expect(lead.reload).to be_unqualified
      expect(lead.dead_reason).to be_nil
    end

    it "rejects an unknown status" do
      post "/api/v1/leads/#{lead.id}/status", params: { status: "nonsense" },
        headers: auth(manager), as: :json

      expect(response.parsed_body.dig("error", "code")).to eq("unknown_status")
    end
  end

  describe "activities" do
    let!(:lead) { create(:lead, :matchable, firm:, lead_status: new_status, assigned_user: agent) }

    it "logs a call" do
      post "/api/v1/leads/#{lead.id}/activities",
        params: { kind: "call", body: "Discussed the 3 BHK" },
        headers: auth(agent), as: :json

      expect(response).to have_http_status(:created)
      expect(response.parsed_body.dig("activity", "kind")).to eq("call")
    end

    it "rejects kind=visit because site visits are lead visits" do
      post "/api/v1/leads/#{lead.id}/activities",
        params: { kind: "visit", body: "Site visit" },
        headers: auth(agent), as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(lead.lead_visits).to be_empty
    end

    it "refuses a hand-written status_change" do
      # Pipeline movement goes through the status endpoint, which also writes
      # the reporting record.
      post "/api/v1/leads/#{lead.id}/activities",
        params: { kind: "status_change", body: "sneaky" },
        headers: auth(agent), as: :json

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "returns the timeline newest first" do
      headers = auth(agent)
      create(:lead_activity, firm:, lead:, body: "Older", occurred_at: 2.days.ago)
      create(:lead_activity, firm:, lead:, body: "Newer", occurred_at: 1.hour.ago)

      get "/api/v1/leads/#{lead.id}/activities", headers: headers

      expect(response.parsed_body["activities"].map { |a| a["body"] }).to eq([ "Newer", "Older" ])
    end
  end

  describe "a rejected update" do
    it "leaves the preferred configurations alone" do
      # replace_typologies deletes the join rows immediately, so without a
      # transaction a 422 destroyed data the caller never asked to change.
      typologies = create_list(:typology, 2)
      lead = create(:lead, firm:)
      typologies.each { |t| lead.lead_typologies.create!(typology: t) }
      headers = auth(super_admin)

      patch "/api/v1/leads/#{lead.id}", params: {
        typology_ids: [ typologies.first.id ], email: "not-an-email"
      }, headers: headers, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(lead.reload.typologies.count).to eq(2)
    end

    it "leaves the other attributes alone too" do
      lead = create(:lead, firm:, name: "Original")

      patch "/api/v1/leads/#{lead.id}",
        params: { name: "Changed", email: "not-an-email" },
        headers: auth(super_admin), as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(lead.reload.name).to eq("Original")
    end

    it "saves a name on a lead that has no locality" do
      lead = create(:lead, firm:, name: "Original")
      lead.typologies << create(:typology, name: "Studio Z")

      patch "/api/v1/leads/#{lead.id}",
        params: { name: "Changed" },
        headers: auth(super_admin), as: :json

      expect(response).to have_http_status(:ok)
      expect(lead.reload.name).to eq("Changed")
      expect(lead.lead_localities).to be_empty
    end

    it "still replaces the set on a successful update" do
      typologies = create_list(:typology, 2)
      lead = create(:lead, firm:)
      lead.localities << create(:locality, city: create(:city))
      typologies.each { |t| lead.lead_typologies.create!(typology: t) }

      patch "/api/v1/leads/#{lead.id}",
        params: { typology_ids: [ typologies.first.id ] }, headers: auth(super_admin), as: :json

      expect(response).to have_http_status(:ok)
      expect(lead.reload.typologies.map(&:id)).to eq([ typologies.first.id ])
    end
  end

  describe "PATCH /leads/:id without a locality" do
    let!(:other_agent) { create(:user, firm:, role: :agent) }
    let!(:bare) do
      create(:lead, firm:, lead_status: new_status, assigned_user: agent, budget_max: 16_000_000).tap do |lead|
        lead.typologies << match_typology
      end
    end

    it "reassigns and writes the audit" do
      patch "/api/v1/leads/#{bare.id}", params: { assigned_user_id: other_agent.id },
        headers: auth(super_admin), as: :json

      expect(response).to have_http_status(:ok)
      expect(bare.reload.assigned_user).to eq(other_agent)
      expect(AuditEvent.find_by!(action: "lead.reassigned", subject: bare).metadata["to"]).to eq(other_agent.id)
    end

    it "marks the lead unqualified and then restores matching" do
      patch "/api/v1/leads/#{bare.id}", params: { unqualified: true },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:ok)
      expect(bare.reload).to be_unqualified

      patch "/api/v1/leads/#{bare.id}", params: { unqualified: false },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:ok)
      expect(bare.reload).not_to be_unqualified
    end

    it "saves an EMI" do
      patch "/api/v1/leads/#{bare.id}",
        params: { emi: { loan_amount: 8_000_000, annual_rate: "8.50", tenure_years: 20 } },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:ok)
      expect(bare.reload.emi_loan_amount).to eq(8_000_000)
      expect(bare.emi_saved_at).to be_present
    end

    it "refuses a requirement save that leaves out the locality" do
      patch "/api/v1/leads/#{bare.id}", params: {
        name: "Renamed", budget: 12_000_000, typology_ids: [ match_typology.id ], locality_ids: []
      }, headers: auth(manager), as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "message")).to include("must include a locality")
      bare.reload
      expect(bare.name).not_to eq("Renamed")
      expect(bare.budget_max).to eq(16_000_000)
      expect(bare.lead_localities).to be_empty
    end

    it "saves a locality when one is sent" do
      patch "/api/v1/leads/#{bare.id}", params: { locality_ids: [ match_locality.id ] },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:ok)
      expect(bare.reload.locality_ids).to eq([ match_locality.id ])
    end

    it "refuses a blank budget on a complete lead" do
      complete = create(:lead, :matchable, firm:, lead_status: new_status, budget_max: 16_000_000)

      patch "/api/v1/leads/#{complete.id}", params: { budget: "" },
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(complete.reload.budget_max).to eq(16_000_000)
    end
  end

  describe "PATCH /leads/:id emi" do
    let!(:lead) { create(:lead, :matchable, firm:, lead_status: new_status, assigned_user: agent) }

    def emi_body(overrides = {})
      { emi: { loan_amount: 8_000_000, annual_rate: "8.50", tenure_years: 20 }.merge(overrides) }
    end

    it "ignores emi on create — the calculation is a later save" do
      post "/api/v1/leads",
        params: valid_attributes(emi: { loan_amount: 8_000_000, annual_rate: "8.50", tenure_years: 20 }),
        headers: auth(manager), as: :json

      expect(response).to have_http_status(:created)
      lead = Lead.across_firms.find(response.parsed_body.dig("lead", "id"))
      expect(lead.emi_saved_at).to be_nil
    end

    it "stores the inputs and returns a plain decimal rate" do
      patch "/api/v1/leads/#{lead.id}", params: emi_body, headers: auth(agent), as: :json

      expect(response).to have_http_status(:ok)
      emi = response.parsed_body.dig("lead", "emi")
      expect(emi["loan_amount"]).to eq(8_000_000)
      expect(emi["tenure_years"]).to eq(20)
      expect(emi["annual_rate"]).not_to include("e")
      expect(emi["annual_rate"].to_d).to eq(BigDecimal("8.5"))
      expect(emi["saved_at"]).to be_present
      expect(response.parsed_body["lead"]).not_to have_key("emi_loan_amount")

      lead.reload
      expect(lead.emi_loan_amount).to eq(8_000_000)
      expect(lead.notes).to be_nil
    end

    it "leaves a saved calculation alone when emi is omitted" do
      patch "/api/v1/leads/#{lead.id}", params: emi_body, headers: auth(agent), as: :json
      saved_at = lead.reload.emi_saved_at

      patch "/api/v1/leads/#{lead.id}", params: { notes: "call tomorrow" },
        headers: auth(agent), as: :json

      expect(response).to have_http_status(:ok)
      expect(lead.reload.emi_saved_at).to eq(saved_at)
      expect(lead.emi_loan_amount).to eq(8_000_000)
      expect(lead.notes).to eq("call tomorrow")
    end

    it "does not put emi on the list card" do
      patch "/api/v1/leads/#{lead.id}", params: emi_body, headers: auth(agent), as: :json

      get "/api/v1/leads", headers: auth(agent)

      card = response.parsed_body["leads"].find { |row| row["id"] == lead.id }
      expect(card).not_to have_key("emi")

      get "/api/v1/leads/#{lead.id}", headers: auth(agent)
      expect(response.parsed_body.dig("lead", "emi", "loan_amount")).to eq(8_000_000)
    end

    it "rejects a rate outside the slider" do
      patch "/api/v1/leads/#{lead.id}", params: emi_body(annual_rate: "15"),
        headers: auth(agent), as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(lead.reload.emi_saved_at).to be_nil
    end

    it "rejects an emi object that is missing an input" do
      patch "/api/v1/leads/#{lead.id}", params: { emi: { loan_amount: 8_000_000 } },
        headers: auth(agent), as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("invalid")
      expect(lead.reload.emi_loan_amount).to be_nil
    end

    it "returns 404 for another firm's lead" do
      other = create(:lead, firm: create(:firm), lead_status: new_status)

      patch "/api/v1/leads/#{other.id}", params: emi_body, headers: auth(super_admin), as: :json

      expect(response).to have_http_status(:not_found)
      expect(other.reload.emi_saved_at).to be_nil
    end

    it "returns 404 when an agent saves onto a lead they cannot see" do
      someone_elses = create(:lead, firm:, lead_status: new_status, assigned_user: manager)

      patch "/api/v1/leads/#{someone_elses.id}", params: emi_body, headers: auth(agent), as: :json

      expect(response).to have_http_status(:not_found)
      expect(someone_elses.reload.emi_saved_at).to be_nil
    end
  end
end
