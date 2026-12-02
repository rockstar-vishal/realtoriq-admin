# frozen_string_literal: true

module Brokers
  # Who may open a broker page, and who may act on it. A firm that blocked
  # the viewer is indistinguishable from one that is not on the marketplace.
  class Access
    def self.page(viewer:, firm_id:)
      firm = load(firm_id)
      return [ :not_found, nil ] if firm.nil?
      return [ :own, firm ] if firm.id == viewer.id
      return [ :not_found, nil ] unless visible_target?(viewer, firm)
      return [ :blocked, firm ] if FirmBlock.across_firms.exists?(firm_id: viewer.id, blocked_firm_id: firm.id)

      [ :open, firm ]
    end

    def self.action(viewer:, firm_id:)
      firm = load(firm_id)
      return [ :not_found, nil ] if firm.nil?
      if firm.id == viewer.id || viewer.review_demo? || firm.review_demo?
        return [ :invalid_target, nil ]
      end
      return [ :not_found, nil ] unless visible_target?(viewer, firm)

      [ :ok, firm ]
    end

    def self.load(firm_id)
      Firm.includes(:city, :locality).find_by(id: firm_id)
    end

    def self.visible_target?(viewer, firm)
      return false if viewer.review_demo? || firm.review_demo? || !firm.active?
      return false if FirmBlock.blocked_viewer?(firm_id: firm.id, viewer_id: viewer.id)

      true
    end
    private_class_method :load, :visible_target?
  end
end
