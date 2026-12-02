# frozen_string_literal: true

module Api
  module V1
    class PropertiesController < AuthenticatedController
      # `sort=recent` (the default — properties were already newest first, and
      # that stays unchanged) or `sort=name`. A property has no name of its
      # own; brokers know a listing by its building, so `name` means building
      # name. `id` breaks ties for the same reason as in ProjectsController —
      # several flats share a building, and without it pagination is unstable.
      SORTS = {
        "recent" => -> { order(created_at: :desc, id: :desc) },
        "name" => -> { order("properties.building_name ASC", :id) }
      }.freeze
      DEFAULT_SORT = "recent"

      # Drawer fields. `status` is a heading pill and must not drop `q`.
      DRAWER_KEYS = %w[
        city_id locality_id typology_id price_min price_max carpet_min carpet_max
        listing_for
      ].freeze

      include AttachesPhotos

      before_action :set_property, only: %i[show update add_photos remove_photo visitors lead_matches mapped_customers portal_codes]
      before_action :require_super_admin, only: %i[hide unhide]

      def index
        if (message = list_filter_error)
          return render_error("invalid", message, status: :unprocessable_content)
        end

        @pagy, records = pagy(filtered_scope, limit: per_page)

        render json: {
          # list never carries confidential_note — see PropertySerializer.
          properties: records.map { |p| PropertySerializer.list(p) },
          meta: pagination_meta(@pagy)
        }, status: :ok
      end

      def show
        render json: { property: PropertySerializer.detail(@property) }, status: :ok
      end

      def visitors
        render json: Inventory::VisitorList.new(site: @property, user: current_user, page: params[:page]).as_json,
               status: :ok
      end

      def lead_matches
        owner = @property.firm_id == current_firm.id
        render json: {
          matches: Inventory::MatchLeads.new(property: @property, user: current_user).call,
          marketplace_matches: owner ? Inventory::MarketplaceLeadMatches.new(property: @property).call : [],
          marketplace_firms: owner ? Inventory::MarketplaceFirms.new(property: @property).call : []
        }, status: :ok
      end

      # Every other active firm's shared, available listing. Safe cards only.
      def marketplace_index
        if (message = list_filter_error)
          return render_error("invalid", message, status: :unprocessable_content)
        end

        scope = Inventory::MarketplaceListings.new(query: params[:q]).scope
        @pagy, records = pagy(scope, limit: per_page)
        contacts = Firms::PublicContacts.for(records.map(&:firm_id))

        render json: {
          properties: records.map { |property|
            PropertySerializer.marketplace_list(property, contacts[property.firm_id])
          },
          meta: pagination_meta(@pagy)
        }, status: :ok
      end

      # Another firm's view of a shared listing. The owning firm uses #show.
      # Missing, unshared, ineligible, and a block in either direction are the
      # same 404. The one exception is a listing this firm blocked and already
      # has on a lead.
      def marketplace
        property = Property.unscoped.includes(:typology, :firm, :city, :locality).find_by(id: params[:id])
        return property_not_found if property.nil?
        if viewer_blocked_owner?(property) && mapped_to_firm?(property)
          return render_marketplace(property, blocked: true)
        end

        return property_not_found unless shared_listing_for_caller?(property)

        render_marketplace(property, blocked: false)
      end

      def hide
        case Brokers::HideListing.hide(viewer: current_firm, user: current_user, property_id: params[:id])
        when :hidden
          render json: { hidden: true }, status: :ok
        when :invalid
          render_error("invalid_target", "You can't hide this listing.", status: :unprocessable_content)
        else
          render_error("not_found", "This Listing Is Not on the Marketplace", status: :not_found)
        end
      end

      def unhide
        Brokers::HideListing.unhide(viewer: current_firm, user: current_user, property_id: params[:id])
        render json: { hidden: false }, status: :ok
      end

      def mapped_customers
        render json: Inventory::MappedCustomers.new(site: @property, user: current_user, page: params[:page]).as_json,
               status: :ok
      end

      def create
        property = Property.new(property_params)
        property.firm = current_firm
        property.created_by_user = current_user

        return render_validation_errors(property.errors) unless property.save(context: [ :create, :listing_form ])

        render json: { property: PropertySerializer.detail(property) }, status: :created
      end

      def update
        @property.assign_attributes(property_params)
        return render_validation_errors(@property.errors) unless @property.save(context: [ :update, :listing_form ])

        render json: { property: PropertySerializer.detail(@property.reload) }, status: :ok
      end

      def add_photos
        attach_photos(@property, params[:photo_signed_ids] || params[:signed_ids], purpose: "property_photo") do
          render json: { property: PropertySerializer.detail(@property.reload) }, status: :created
        end
      end

      def remove_photo
        detach_photo(@property, params[:photo_id]) do
          render json: { property: PropertySerializer.detail(@property.reload) }, status: :ok
        end
      end

      def portal_codes
        @property.assign_portal_codes(portal_code_params)
        render json: { property: PropertySerializer.detail(@property.reload) }, status: :ok
      rescue ActiveRecord::RecordNotUnique
        render_error("invalid", "That portal code is already saved on another property.",
          status: :unprocessable_content)
      end

      private

      def set_property
        @property = base_scope.find_by(id: params[:id])
        return if @property
        return if action_name == "lead_matches" && assign_shared_listing

        render_error("not_found", "Property not found", status: :not_found)
      end

      # A shared listing belongs to another firm. Exploring matches still scores
      # only this caller's own leads.
      def assign_shared_listing
        record = Property.unscoped.includes(:typology, :city, :locality).find_by(id: params[:id])
        return false unless shared_listing_for_caller?(record)

        @property = record
        true
      end

      # The owner must still be allowed to share, and the review demo is
      # neither a viewer nor a source. A block in either direction is the
      # same miss as a firm that is not eligible.
      def shared_listing_for_caller?(record)
        return false unless record&.listed_on_marketplace? && record.available?

        Firm.marketplace_visible_to(current_firm).exists?(id: record.firm_id)
      end

      def viewer_blocked_owner?(record)
        return false if record.nil? || record.firm_id == current_firm.id

        FirmBlock.outbound_blocked_ids(current_firm.id).include?(record.firm_id)
      end

      def property_not_found
        render_error("not_found", "Property not found", status: :not_found)
      end

      def mapped_to_firm?(record)
        LeadProperty.exists?(property_id: record.id)
      end

      def render_marketplace(property, blocked:)
        contacts = if blocked
          { mobile: nil, whatsapp: nil }
        else
          Firms::PublicContacts.for([ property.firm_id ]).fetch(property.firm_id, {})
        end
        hidden = HiddenListing.exists?(property_id: property.id)
        render json: {
          property: PropertySerializer.marketplace(property, contacts:, hidden:, blocked:)
        }, status: :ok
      end

      def base_scope
        Property.includes(:typology, :created_by_user, :city, :locality).with_attached_photos
      end

      def filtered_scope
        scope = base_scope
          .search(drawer_filters_present? ? nil : params[:q])
          .price_between(params[:price_min], params[:price_max])
          .carpet_between(params[:area_min].presence || params[:carpet_min], params[:area_max].presence || params[:carpet_max])
          .in_city(params[:city_id])
          .in_locality(params[:locality_id])

        scope = scope.where(listing_for: params[:listing_for]) if params[:listing_for].present?
        # Picker filter. Not a drawer key, so it keeps `q`. Anything else is ignored.
        scope = scope.where(listing_for: params[:side]) if %w[sale rent].include?(params[:side].to_s)
        scope = scope.where(typology_id: params[:typology_id]) if params[:typology_id].present?
        if Typology::CATEGORIES.include?(params[:category].to_s)
          scope = scope.joins(:typology).where(typologies: { category: params[:category] })
        end
        scope = scope.where(floor_band: params[:floor_band]) if params[:floor_band].present?
        # `all` is the list chip; omitting status still means available, which is
        # what every existing caller that does not send the param expects.
        scope = scope.where(status: params[:status].presence || "available") unless params[:status].to_s == "all"

        apply_sort(scope)
      end

      def drawer_filters_present?
        DRAWER_KEYS.any? { |key| params[key].present? }
      end

      def apply_sort(scope)
        scope.instance_exec(&SORTS.fetch(params[:sort].to_s, SORTS[DEFAULT_SORT]))
      end

      def render_validation_errors(errors)
        render_error("invalid", errors.full_messages.to_sentence,
                     status: :unprocessable_content, details: errors.to_hash)
      end

      def list_filter_error
        Api::ListParams.error(
          params,
          rupees: %i[price_min price_max],
          areas: %i[carpet_min carpet_max area_min area_max],
          ids: %i[city_id locality_id typology_id],
          enums: {
            listing_for: Property::LISTING_FOR,
            side: Property::LISTING_FOR,
            category: Typology::CATEGORIES,
            floor_band: Property::FLOOR_BANDS,
            status: Property::STATUSES + %w[all],
            sort: SORTS.keys
          },
          per_page: true
        )
      end

      def per_page
        requested = params[:per_page].to_i
        return 25 if requested <= 0

        requested.clamp(1, 50)
      end

      LOCATION_KEYS = %i[
        building_name city_id locality_id address lat lng google_place_id has_pool has_gym
      ].freeze

      def property_params
        permitted = params.permit(*LOCATION_KEYS, :typology_id, :listing_for, :floor_band, :price,
                      :carpet_area_sqft, :area_value, :area_unit, :pre_leased,
                      :available_from, :description,
                      :confidential_note, :status, :listed_on_marketplace, :on_website)
        # DetailSpecs keeps known keys and drops the rest, so the hash is not
        # a list of column names the client is allowed to set.
        permitted[:details] = params[:details].to_unsafe_h if params[:details].respond_to?(:to_unsafe_h)
        permitted
      end

      def portal_code_params
        params.permit("99acres", "magicbricks", "housing").to_h
      end
    end
  end
end
