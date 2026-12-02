# frozen_string_literal: true

module Api
  module V1
    class BrokersController < AuthenticatedController
      LISTINGS_PER_PAGE = 20

      before_action :require_super_admin, only: %i[block unblock reports]

      def show
        state, firm = Brokers::Access.page(viewer: current_firm, firm_id: params[:id])
        return broker_missing if state == :not_found

        render json: { broker: broker_json(firm, state) }, status: :ok
      end

      def listings
        state, firm = Brokers::Access.page(viewer: current_firm, firm_id: params[:id])
        return broker_missing if state == :not_found
        if params[:listing_for].present? && Property::LISTING_FOR.exclude?(params[:listing_for])
          return render_error("invalid", "listing_for must be sale or rent.", status: :unprocessable_content)
        end

        scope = state == :blocked ? Property.unscoped.none : broker_listings(firm)
        @pagy, records = pagy(scope, limit: LISTINGS_PER_PAGE)
        contacts = Firms::PublicContacts.for(records.map(&:firm_id))

        render json: {
          properties: records.map { |property|
            PropertySerializer.marketplace_list(property, contacts[property.firm_id])
          },
          pagination: pagination_meta(@pagy)
        }, status: :ok
      end

      def block
        state, firm = Brokers::Access.action(viewer: current_firm, firm_id: params[:id])
        return render_access(state) unless state == :ok

        Brokers::SetBlock.block!(firm:, user: current_user)
        render json: { broker: broker_json(firm, :blocked) }, status: :ok
      end

      def unblock
        firm = Firm.includes(:city, :locality).find_by(id: params[:id])
        return broker_missing if firm.nil?
        if firm.id == current_firm.id || current_firm.review_demo? || firm.review_demo?
          return render_error("invalid_target", "You can't moderate this broker.", status: :unprocessable_content)
        end

        Brokers::SetBlock.unblock!(firm:, user: current_user)
        state, visible = Brokers::Access.page(viewer: current_firm, firm_id: firm.id)
        broker = state == :not_found ? nil : broker_json(visible, state)
        render json: { broker: broker }, status: :ok
      end

      def reports
        result = Brokers::FileReport.call(
          viewer: current_firm, user: current_user, firm_id: params[:id],
          attributes: report_attributes
        )
        unless result.ok?
          return render_error(result.error_code, result.error_message, status: result.status)
        end

        state = result.report.also_blocked? ? :blocked : Brokers::Access.page(viewer: current_firm, firm_id: result.firm.id).first
        render json: {
          report: { id: result.report.id, reason: result.report.reason, created_at: result.report.created_at },
          broker: broker_json(result.firm, state)
        }, status: :created
      end

      private

      def broker_json(firm, state)
        BrokerSerializer.call(viewer: current_firm, user: current_user, firm:, state:)
      end

      def broker_listings(firm)
        scope = BrokerSerializer.listing_scope(current_firm, firm)
          .includes(:typology, :firm, :locality, :city)
          .order(created_at: :desc, id: :desc)
        scope = scope.where(listing_for: params[:listing_for]) if params[:listing_for].present?
        scope
      end

      def report_attributes
        source = params[:report]
        return {} unless source.respond_to?(:permit)

        source.permit(:reason, :body, :property_id, :also_block).to_h
      end

      def render_access(state)
        if state == :invalid_target
          return render_error("invalid_target", "You can't moderate this broker.", status: :unprocessable_content)
        end

        broker_missing
      end

      def broker_missing
        render_error("not_found", "This Broker Isn't on the Marketplace", status: :not_found)
      end
    end
  end
end
