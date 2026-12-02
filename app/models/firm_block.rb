# frozen_string_literal: true

# A firm hiding another firm. Visibility is two-way: one row is enough for
# neither side to see the other's marketplace. The blocked firm is not told.
class FirmBlock < ApplicationRecord
  include FirmScoped

  belongs_to :blocked_firm, class_name: "Firm", inverse_of: :blocks_received
  belongs_to :created_by_user, -> { unscope(where: :firm_id) }, class_name: "User"
  belongs_to_same_firm :created_by_user

  validates :blocked_firm_id, uniqueness: { scope: :firm_id }
  validate :not_own_firm

  # Firms this firm blocked. Not the firms that blocked this firm: that side
  # must not be able to tell. Filtering still uses hidden_firm_ids_for.
  def self.outbound_blocked_ids(firm_id)
    return Set.new if firm_id.blank?

    across_firms.where(firm_id: firm_id).pluck(:blocked_firm_id).to_set
  end

  # Ids this firm blocked, plus ids that blocked this firm. One statement.
  def self.hidden_firm_ids_for(firm_id)
    return Firm.none if firm_id.blank?

    blocked = across_firms.where(firm_id: firm_id).select(:blocked_firm_id)
    blockers = across_firms.where(blocked_firm_id: firm_id).select(:firm_id)
    Firm.where(id: blocked).or(Firm.where(id: blockers))
  end

  def self.blocking?(left_id, right_id)
    return false if left_id.blank? || right_id.blank? || left_id == right_id

    across_firms.where(
      "(firm_id = :left AND blocked_firm_id = :right) OR (firm_id = :right AND blocked_firm_id = :left)",
      left: left_id, right: right_id
    ).exists?
  end

  # The other firm filed the block. The viewer must get the same 404 as a
  # firm that is not on the marketplace.
  def self.blocked_viewer?(firm_id:, viewer_id:)
    return false if firm_id.blank? || viewer_id.blank? || firm_id == viewer_id

    across_firms.exists?(firm_id: firm_id, blocked_firm_id: viewer_id)
  end

  private

  def not_own_firm
    return if blocked_firm_id.blank? || blocked_firm_id != firm_id

    errors.add(:blocked_firm_id, "can't be your own firm")
  end
end
