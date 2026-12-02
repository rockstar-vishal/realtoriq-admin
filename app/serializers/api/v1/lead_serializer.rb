# frozen_string_literal: true

module Api
  module V1
    # Money is emitted as raw integer rupees; the client formats lakh and crore.
    # Timestamps are ISO 8601 UTC — the firm's timezone is on /me, and rendering
    # is the client's job.
    module LeadSerializer
      class << self
        # The list card: name, status, sale · property type, visit count,
        # configuration · budget, source, last followup comment, NCD, created.
        def list(lead)
          {
            id: lead.id,
            code: lead.code,
            name: lead.name,
            display_name: lead.display_name,
            mobile: lead.mobile,
            email: lead.email,
            transaction_type: lead.transaction_type,
            category: lead.category,
            area: lead.area_payload,
            prefers_pre_leased: lead.prefers_pre_leased,
            budget: lead.budget_amount,
            budget_min: lead.budget_min,
            budget_max: lead.budget_max,
            possession_by: lead.possession_by,
            status: status(lead.lead_status),
            property_type: named(lead.property_type),
            typologies: lead.typologies.map { |t| named(t) },
            localities: lead.localities.map { |locality| locality_payload(locality) },
            assigned_user: named(lead.assigned_user),
            source: named(lead.lead_source),
            next_action_at: lead.next_action_at,
            visit_planned_at: lead.visit_planned_at,
            visit_due: lead.visit_due?,
            last_followup_comment: lead.last_followup_comment,
            overdue: lead.overdue?,
            visited: lead.visited?,
            visit_count: lead.visit_count,
            unqualified: lead.unqualified,
            created_at: lead.created_at,
            updated_at: lead.updated_at
          }
        end

        # The lead detail screen was never designed — this is inferred from the
        # list card and the new-lead form, and should be revisited when it is.
        def detail(lead, activities: [], status_history: [])
          channels = listing_channels(lead)
          blocked_firms = FirmBlock.outbound_blocked_ids(lead.firm_id)
          list(lead).merge(
            alt_mobile: lead.alt_mobile,
            source_detail: lead.source_detail,
            dead_reason: lead.dead_reason,
            dead_at: lead.dead_at,
            booked_at: lead.booked_at,
            notes: lead.notes,
            web_enquiry: lead.web_enquiry || {},
            mapped_projects: lead.lead_projects.map { |mapping| mapped_project(lead, mapping) },
            mapped_properties: lead.lead_properties.map { |mapping|
              mapped_property(lead, mapping, channels, blocked_firms)
            },
            activities: activities.map { |a| LeadActivitySerializer.call(a) },
            status_history: status_history.map { |change| history_entry(change) },
            visit_passes: lead.lead_visit_passes.sort_by { |pass| pass.created_at || Time.current }.reverse.map { |pass|
              LeadVisitPassSerializer.call(pass)
            },
            emi: emi(lead),
            near_place: near_place(lead)
          )
        end

        def full_detail(lead)
          lead.localities.includes(:city).load
          lead.lead_visit_passes.includes(:project).load
          lead.lead_projects.includes(project: %i[builder city locality]).load
          lead.lead_properties.includes(property: %i[typology city locality firm]).load

          detail(
            lead,
            activities: lead.lead_activities.includes(:user).recent_first.limit(20),
            status_history: lead.lead_status_changes.includes(:from_status, :to_status, :user).recent_first
          )
        end

        private

        # annual_rate is a decimal. BigDecimal#as_json uses engineering notation
        # ("0.85e1"), which the slider cannot read. "F" is a plain decimal string.
        def locality_payload(locality)
          {
            id: locality.id,
            name: locality.name,
            city_id: locality.city_id,
            city: locality.city&.name
          }
        end

        def emi(lead)
          return nil if lead.emi_saved_at.nil?

          {
            loan_amount: lead.emi_loan_amount,
            annual_rate: lead.emi_annual_rate.to_s("F"),
            tenure_years: lead.emi_tenure_years,
            saved_at: lead.emi_saved_at
          }
        end

        def near_place(lead)
          return nil if lead.near_lat.blank? || lead.near_lng.blank?

          {
            label: lead.near_label,
            address: lead.near_address,
            lat: lead.near_lat.to_f,
            lng: lead.near_lng.to_f,
            google_place_id: lead.near_place_id
          }
        end

        def status(record)
          return nil if record.nil?

          {
            id: record.id,
            code: record.code,
            name: record.name,
            color: record.color,
            is_dead: record.is_dead,
            is_booked: record.is_booked,
            is_terminal: record.is_terminal
          }
        end

        def named(record)
          return nil if record.nil?

          { id: record.id, name: record.name }
        end

        def mapped_project(lead, mapping)
          project = mapping.project
          stats = lead.project_visit_stats[project.id.to_s] || EMPTY_SITE_STATS
          {
            id: mapping.id,
            withdrawn: mapping.withdrawn_at.present?,
            visited: stats[:visit_count].positive?,
            visit_count: stats[:visit_count],
            last_visited_on: ist_date(stats[:last_visited_at]),
            project: {
              id: project.id,
              name: project.name,
              source: project.source,
              builder: project.builder && { id: project.builder_id, name: project.builder.name },
              city: project.city&.name,
              city_id: project.city_id,
              locality: project.locality&.name,
              locality_id: project.locality_id,
              starting_budget: project.starting_budget,
              external_ref: project.external_ref
            }
          }
        end

        def mapped_property(lead, mapping, channels = {}, blocked_firms = Set.new)
          property = mapping.property
          stats = lead.property_visit_stats[property.id.to_s] || EMPTY_SITE_STATS
          shared = property.firm_id != lead.firm_id
          card = shared ? Inventory::PropertyCard.for(property) : nil
          blocked = shared && blocked_firms.include?(property.firm_id)
          firm_channels = shared && !blocked ? channels[property.firm_id] || {} : {}
          {
            id: mapping.id,
            visited: stats[:visit_count].positive?,
            visit_count: stats[:visit_count],
            last_visited_on: ist_date(stats[:last_visited_at]),
            property: if shared
                        {
                          id: property.id,
                          title: card[:title],
                          listing_for: property.listing_for,
                          status: property.status,
                          price: property.price,
                          carpet_area_sqft: property.carpet_area_sqft,
                          locality: card[:locality],
                          city: card[:city],
                          marketplace: true,
                          listed_by: card[:firm_name],
                          listed_by_firm_id: property.firm_id,
                          blocked:,
                          listed_mobile: firm_channels[:mobile],
                          listed_whatsapp: firm_channels[:whatsapp]
                        }
                      else
                        {
                          id: property.id,
                          title: property.title,
                          listing_for: property.listing_for,
                          status: property.status,
                          price: property.price,
                          building_name: property.building_name.presence
                        }
                      end
          }
        end

        # Verified lines only, and nil when that firm is not visible. The
        # listing firm is not the tenant reading this lead.
        def listing_channels(lead)
          firm_ids = lead.lead_properties.filter_map { |mapping|
            property = mapping.property
            next if property.nil? || property.firm_id == lead.firm_id

            property.firm_id
          }.uniq
          Firms::PublicContacts.for(firm_ids, viewer: lead.firm)
        end

        EMPTY_SITE_STATS = { visit_count: 0, last_visited_at: nil }.freeze

        def ist_date(time)
          return nil if time.nil?

          time.in_time_zone(Lead::NCD_ZONE).to_date.iso8601
        end

        def history_entry(change)
          {
            id: change.id,
            from_status: named(change.from_status),
            to_status: named(change.to_status),
            changed_at: change.changed_at,
            user: named(change.user)
          }
        end
      end
    end
  end
end
