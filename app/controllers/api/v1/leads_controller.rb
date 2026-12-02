# frozen_string_literal: true

module Api
  module V1
    class LeadsController < AuthenticatedController
      before_action :set_lead, only: %i[show update status matches]

      SORTS = {
        "ncd" => :as_ncd,
        "worklist" => :as_worklist,
        "recent" => -> { order(created_at: :desc) },
        "updated" => -> { order(updated_at: :desc) },
        "booked" => :as_booked,
        "visited" => :as_visited
      }.freeze
      DEFAULT_SORT = "ncd"

      # Drawer fields. They AND with `q`. Heading-card params (`status`,
      # `visited`, `missed_followup`) and `side` are not in this list; they
      # AND with `q` too.
      DRAWER_KEYS = %w[
        name mobile email ncd_from ncd_upto budget_min budget_max
        typology_ids transaction_type property_type_id possession_from possession_to
        source_id source_missing assigned_user_id
        created_from created_upto died_from died_upto
      ].freeze

      def index
        if (message = list_filter_error)
          return render_error("invalid", message, status: :unprocessable_content)
        end

        leads = filtered_scope
        @pagy, records = pagy(leads, limit: per_page)
        Lead.preload_card_extras(records)

        render json: {
          leads: records.map { |lead| LeadSerializer.list(lead) },
          counts: card_counts,
          meta: pagination_meta(@pagy)
        }, status: :ok
      end

      def show
        render json: { lead: detail_payload(@lead) }, status: :ok
      end

      def create
        if mark_unqualified? && !manager_or_super_admin?
          return render_error("forbidden_role", "Only a manager can mark a lead unqualified.",
                              status: :forbidden)
        end

        result = ::Leads::Create.new(
          firm: current_firm, actor: current_user,
          attributes: lead_write_attributes, typology_ids: params[:typology_ids],
          copy_project_typologies: !params.key?(:typology_ids),
          locality_ids: params[:locality_ids],
          copy_project_localities: !params.key?(:locality_ids),
          project_id: params[:project_id],
          followup: followup_params,
          near_place: near_place_value,
          near_place_supplied: params.key?(:near_place)
        ).call

        unless result.ok?
          if result.error_code
            return render_error(result.error_code, result.error_message,
                                status: :unprocessable_content, details: result.error_details)
          end

          return render_validation_errors(result.errors)
        end

        lead = result.lead

        render json: {
          lead: detail_payload(lead),
          # The other transaction type on this number, if any — same type is
          # refused with duplicate_lead. Visibility-filtered so an agent does
          # not learn about a lead they cannot open.
          possible_duplicates: Lead.preload_card_extras(
            lead.possible_duplicates.visible_to(current_user).limit(5)
          ).map { |d| LeadSerializer.list(d) }
        }, status: :created
      end

      def update
        return if forbid_unqualified_change?

        saved = false
        assignment_error = nil

        # The whole update in one transaction. `replace_typologies` deletes the
        # join rows immediately, so before this a rejected save left the lead
        # with its preferred configurations already gone — a 422 that silently
        # destroyed data the caller never asked to change.
        @lead.transaction do
          assignment_error = apply_assignment
          raise ActiveRecord::Rollback if assignment_error

          @lead.assign_attributes(update_params)
          apply_area
          @lead.category_from_client = params.key?(:category)
          apply_budget_write
          apply_emi
          raise ActiveRecord::Rollback if @emi_rejected

          replace_typologies if params.key?(:typology_ids)
          apply_category_from_configurations
          replace_localities if params.key?(:locality_ids)
          apply_near_place if params.key?(:near_place)
          ensure_match_fields
          saved = @lead.errors.empty? && @lead.save
          raise ActiveRecord::Rollback unless saved

          record_reassignment_audit if @assignment_changed
          record_unqualified_audit if @lead.saved_change_to_unqualified?
        end

        return render_assignment_error(assignment_error) if assignment_error
        return render_validation_errors(@lead.errors) if @emi_rejected
        return render_lead_save_failure(@lead) unless saved

        render json: { lead: detail_payload(@lead.reload) }, status: :ok
      end

      def matches
        render json: Inventory::MatchInventory.new(lead: @lead).result(query: params[:q]), status: :ok
      end

      def status
        if params[:status].to_s == "visit_planned"
          return render_error("visit_needs_date", "Plan a visit with a date.",
                              status: :unprocessable_content)
        end

        result = ::Leads::TransitionStatus.new(
          lead: @lead,
          to_status: LeadStatus.find_by(code: params.require(:status)),
          actor: current_user,
          reason: params[:reason],
          note: params[:note]
        ).call

        unless result.ok?
          return render_error(result.error_code, result.error_message,
                              status: :unprocessable_content, details: result.error_details)
        end

        render json: { lead: detail_payload(@lead.reload) }, status: :ok
      end

      private

      # Superadmin: any active user in the firm. Anyone else: active manageables
      # (always includes themselves). `null` unassigns and is manager-role+ only
      # — an agent unassigning would hide the lead from every agent, including
      # themselves.
      def apply_assignment
        return unless params.key?(:assigned_user_id)

        raw = params[:assigned_user_id]
        if raw.blank?
          unless current_user.super_admin? || current_user.manager?
            return { code: "forbidden_role", message: "Only a manager can unassign a lead.",
                     status: :forbidden }
          end

          @assignment_changed = @lead.assigned_user_id.present?
          @lead.assigned_user = nil
          return
        end

        assignee = User.assignable_scope_for(current_user).find_by(id: raw)
        if assignee.nil?
          return { code: "unknown_user", message: "That user isn't in this firm.", status: :not_found }
        end

        @assignment_changed = @lead.assigned_user_id != assignee.id
        @lead.assigned_user = assignee
        nil
      end

      def render_assignment_error(error)
        render_error(error[:code], error[:message], status: error[:status])
      end

      def render_lead_save_failure(lead)
        existing = lead.duplicate_open_lead
        if existing
          return render_error(
            "duplicate_lead",
            lead.open_duplicate_message,
            status: :unprocessable_content,
            details: lead.open_duplicate_details(existing)
          )
        end

        render_validation_errors(lead.errors)
      end

      def record_reassignment_audit
        AuditEvent.record!(subject: @lead, firm: current_firm, actor: current_user,
                           action: "lead.reassigned",
                           metadata: { to: @lead.assigned_user_id })
      end

      def manager_or_super_admin?
        current_user.super_admin? || current_user.manager?
      end

      def mark_unqualified?
        ActiveModel::Type::Boolean.new.cast(params[:unqualified])
      end

      # An agent may still edit the lead. They may not turn this flag on or off.
      def forbid_unqualified_change?
        return false unless params.key?(:unqualified)
        return false if manager_or_super_admin?
        return false if mark_unqualified? == @lead.unqualified

        render_error("forbidden_role", "Only a manager can change whether a lead is unqualified.",
                     status: :forbidden)
        true
      end

      def record_unqualified_audit
        AuditEvent.record!(subject: @lead, firm: current_firm, actor: current_user,
                           action: "lead.unqualified",
                           metadata: { unqualified: @lead.unqualified })
      end

      # Scoped twice on purpose: FirmScoped keeps other tenants out, visible_to
      # keeps other agents' pipelines out.
      def visible_leads
        Lead.visible_to(current_user)
      end

      def set_lead
        @lead = visible_leads.find_by(id: params[:id])
        return if @lead

        # Not found rather than forbidden, for another firm's lead *and* another
        # agent's: a 403 would confirm the record exists.
        render_error("not_found", "Lead not found", status: :not_found)
      end

      def filtered_scope
        scope = visible_leads
          .includes(:lead_status, :property_type, :lead_source, :assigned_user, :typologies, localities: :city)
          .search(params[:q], rank: params[:sort].blank? || params[:sort] == DEFAULT_SORT)
          .named_like(params[:name])
          .mobile_like(params[:mobile])
          .email_like(params[:email])
          .ncd_between(params[:ncd_from], params[:ncd_upto])
          .with_status(params[:status])
          .with_visited(params[:visited])
          .with_unqualified(params[:unqualified])
          .with_missed_followup(params[:missed_followup])
          .budget_between(params[:budget_min], params[:budget_max])
          .possession_between(params[:possession_from], params[:possession_to])
          .for_typologies(params[:typology_ids])
          .created_between(params[:created_from], params[:created_upto])
          .died_between(params[:died_from], params[:died_upto])
          .with_sources(params[:source_id], missing: ActiveModel::Type::Boolean.new.cast(params[:source_missing]))

        scope = scope.where(transaction_type: params[:transaction_type]) if params[:transaction_type].present?
        # Picker filter. Anything other than sale or rent is ignored. ANDs with `q`.
        scope = scope.where(transaction_type: params[:side]) if %w[sale rent].include?(params[:side].to_s)
        if Typology::CATEGORIES.include?(params[:category].to_s)
          scope = scope.where(category: params[:category])
        end
        scope = scope.worklist if params[:view].to_s == "worklist"
        property_types = ::Reports::Filters.list(params[:property_type_id])
        scope = scope.where(property_type_id: property_types) if property_types.any?
        # Agents are already narrowed to themselves; for them this can only
        # filter further, never widen.
        assignees = ::Reports::Filters.list(params[:assigned_user_id])
        scope = scope.where(assigned_user_id: assignees) if assignees.any?

        apply_sort(scope)
      end

      def list_filter_error
        Api::ListParams.error(
          params,
          rupees: %i[budget_min budget_max],
          date_pairs: [
            %i[ncd_from ncd_upto], %i[possession_from possession_to],
            %i[created_from created_upto], %i[died_from died_upto]
          ],
          ids: %i[typology_ids property_type_id source_id assigned_user_id],
          booleans: %i[visited unqualified missed_followup source_missing],
          enums: {
            transaction_type: Lead::TRANSACTION_TYPES,
            side: Lead::TRANSACTION_TYPES,
            category: Typology::CATEGORIES,
            view: %w[worklist],
            sort: SORTS.keys,
            status: {
              values: -> { LeadStatus.distinct.pluck(:code) + [ Lead::DERIVED_STATUS_HOT_NEGOTIATION ] },
              many: true,
              message: "status must be a lead status code."
            }
          },
          per_page: true
        )
      end

      def apply_sort(scope)
        sort = SORTS.fetch(params[:sort].to_s, SORTS[DEFAULT_SORT])
        sort.is_a?(Symbol) ? scope.public_send(sort) : scope.instance_exec(&sort)
      end

      # Pipeline totals for the pills, visibility-scoped. Independent of the
      # list's filters and search, except `category`, which narrows them the
      # same way it narrows the list. Cards overlap, so these will not sum to
      # meta.total_count.
      def card_counts
        now = Time.current
        sql = <<~SQL.squish
          COUNT(*) FILTER (WHERE lead_statuses.code = 'new'),
          COUNT(*) FILTER (WHERE (leads.next_action_at <= :now AND lead_statuses.is_terminal = FALSE) OR (lead_statuses.code = 'visit_planned' AND leads.visit_planned_at <= :now)),
          COUNT(*) FILTER (WHERE lead_statuses.code = 'visit_planned'),
          COUNT(*) FILTER (WHERE EXISTS (SELECT 1 FROM lead_visits WHERE lead_visits.lead_id = leads.id)),
          COUNT(*) FILTER (WHERE lead_statuses.code IN ('hot', 'negotiation')),
          COUNT(*) FILTER (WHERE lead_statuses.code = 'booked'),
          COUNT(*) FILTER (WHERE leads.unqualified = FALSE AND lead_statuses.is_terminal = FALSE),
          COUNT(*) FILTER (WHERE leads.next_action_at BETWEEN :day_start AND :day_end)
        SQL
        scope = visible_leads.joins(:lead_status)
        if Typology::CATEGORIES.include?(params[:category].to_s)
          scope = scope.where(category: params[:category])
        end
        row = scope.pick(Arel.sql(Lead.sanitize_sql_array([
          sql, { now:, day_start: now.beginning_of_day, day_end: now.end_of_day }
        ])))
        new_count, missed, visit_planned, visited, hot_negotiation, booked, worklist, todays_calls = Array(row)

        {
          new: new_count.to_i,
          missed_followup: missed.to_i,
          visit_planned: visit_planned.to_i,
          visited: visited.to_i,
          hot_negotiation: hot_negotiation.to_i,
          booked: booked.to_i,
          worklist: worklist.to_i,
          todays_calls: todays_calls.to_i
        }
      end

      def apply_budget_write
        return unless params.key?(:budget)

        @lead.budget_min = nil
        @lead.budget_max = params[:budget].presence
      end

      # Nested on purpose. These are not lead_params, and assign_attributes
      # would 500 on an `emi` key that is not a column. Omitting the key leaves
      # a saved calculation alone. A present object must carry all three inputs.
      def apply_emi
        return unless params.key?(:emi)

        raw = params[:emi]
        data = raw.respond_to?(:permit) ? raw.permit(:loan_amount, :annual_rate, :tenure_years) : {}
        amount = whole_number(data[:loan_amount])
        tenure = whole_number(data[:tenure_years])
        rate = decimal_rate(data[:annual_rate])

        if amount.nil? || tenure.nil? || rate.nil?
          @lead.errors.add(:base, "EMI needs a loan amount, rate, and tenure")
          @emi_rejected = true
          return
        end

        @lead.emi_loan_amount = amount
        @lead.emi_annual_rate = rate.round(2, :half_up)
        @lead.emi_tenure_years = tenure
        @lead.emi_saved_at = Time.current
      end

      def whole_number(value)
        string = value.to_s.strip
        return nil unless string.match?(/\A\d+\z/)

        string.to_i
      end

      def decimal_rate(value)
        string = value.to_s.strip
        return nil unless string.match?(/\A\d+(\.\d+)?\z/)

        string.to_d
      end

      def detail_payload(lead) = LeadSerializer.full_detail(lead)

      def replace_typologies
        @lead.lead_typologies.destroy_all
        Array(params[:typology_ids]).compact_blank.each do |id|
          @lead.lead_typologies.build(typology_id: id)
        end
      end

      # The configurations pick the category. An explicit category that
      # disagrees is refused, and the switch rules on Lead then clear the
      # fields that no longer apply.
      def apply_category_from_configurations
        return unless params.key?(:typology_ids)

        categories = Typology.where(id: Array(params[:typology_ids]).compact_blank).distinct.pluck(:category)
        if categories.many?
          @lead.errors.add(:base, "Pick configurations from one category.")
          return
        end
        return if categories.empty?

        chosen = categories.first
        if params.key?(:category) && params[:category].to_s != chosen
          @lead.errors.add(:base, "Pick configurations from one category.")
          return
        end

        @lead.category = chosen
      end

      def replace_localities
        @lead.lead_localities.destroy_all
        # Stale ids from a cached reference list are dropped rather than failing the save.
        Locality.where(id: Array(params[:locality_ids]).compact_blank.uniq).pluck(:id).each do |id|
          @lead.lead_localities.build(locality_id: id)
        end
      end

      # Runs only when the request sends budget, typology_ids, or locality_ids.
      # The lead form always sends all three, so that save is checked as before.
      # A reassignment, an unqualified flag, or an EMI save sends none of them
      # and is not checked. The check looks at the lead as it will be saved.
      # Follow-ups and status changes use other endpoints and do not come here.
      def ensure_match_fields
        return unless params.key?(:budget) || params.key?(:typology_ids) || params.key?(:locality_ids)

        @lead.errors.add(:budget, "is required") if @lead.budget_amount.blank?
        @lead.errors.add(:typology_ids, "must include a configuration") if @lead.lead_typologies.empty?
        @lead.errors.add(:locality_ids, "must include a locality") if @lead.lead_localities.empty?
      end

      def apply_near_place
        assign_near_place(@lead, near_place_value)
      end

      # A place change is read on the next match and the next digest, the same
      # way a preferred-locality change is. Neither enqueues a scan by itself.
      def near_place_value
        raw = params[:near_place]
        return nil if raw.nil?

        raw.permit(:label, :address, :lat, :lng, :google_place_id)
      end

      def assign_near_place(lead, place)
        if place.nil?
          lead.assign_attributes(
            near_label: nil, near_address: nil, near_lat: nil, near_lng: nil, near_place_id: nil
          )
          return
        end

        lead.near_label = place[:label]
        lead.near_address = place[:address]
        lead.near_lat = place[:lat]
        lead.near_lng = place[:lng]
        lead.near_place_id = place[:google_place_id]
      end

      def render_validation_errors(errors)
        render_error("invalid", errors.full_messages.to_sentence,
                     status: :unprocessable_content, details: errors.to_hash)
      end

      def per_page
        requested = params[:per_page].to_i
        # An absent param is 0, and clamping that would silently page by one.
        return 25 if requested <= 0

        requested.clamp(1, 50)
      end

      # Create may set an owner — an agent's own lead is auto-assigned to them,
      # and a manager can assign at creation.
      def lead_params
        params.permit(
          :name, :mobile, :alt_mobile, :email, :transaction_type, :property_type_id,
          :budget, :possession_by, :lead_source_id, :source_detail,
          :assigned_user_id, :notes, :unqualified,
          :category, :area_unit, :prefers_pre_leased,
          emi: %i[loan_amount annual_rate tenure_years]
        )
      end

      def followup_params
        raw = params[:followup]
        return if raw.blank?
        return unless raw.respond_to?(:permit)

        raw.permit(:comment, :next_action_at)
      end
      # project_id is create-only (copy + map). It is not a lead column.
      # `budget` is the single stored amount (written to budget_max). Query
      # budget_min / budget_max on GET are a filter window, not write fields.

      # Reassignment is applied in #apply_assignment, which checks the
      # assignable pool — not via assign_attributes, which used to write the
      # column with neither a role check nor a firm check.
      # `budget` is not a column; #apply_budget_write maps it onto budget_max.
      # `emi` is permitted so the development log does not call it unpermitted,
      # then stripped: it is not a column, and assign_attributes would 500.
      def update_params = lead_params.except(:assigned_user_id, :budget, :emi)

      # area_min and area_max are the API names. The columns are area_min_value
      # and area_max_value, so they never go through assign_attributes under
      # the public names.
      def lead_write_attributes
        attrs = lead_params.to_h
        attrs["area_min_value"] = params[:area_min] if params.key?(:area_min)
        attrs["area_max_value"] = params[:area_max] if params.key?(:area_max)
        attrs
      end

      def apply_area
        @lead.area_min_value = params[:area_min] if params.key?(:area_min)
        @lead.area_max_value = params[:area_max] if params.key?(:area_max)
      end
    end
  end
end
