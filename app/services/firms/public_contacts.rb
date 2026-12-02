# frozen_string_literal: true

module Firms
  # Phone lines another firm may see. Unverified numbers stay nil, and a firm
  # the viewer cannot see (blocked, suspended, review demo, or itself except
  # when the caller asked for their own firm) contributes nil lines.
  class PublicContacts
    EMPTY = { mobile: nil, whatsapp: nil }.freeze

    def self.for(firm_ids, viewer: Current.firm)
      ids = Array(firm_ids).compact.uniq
      result = ids.index_with { EMPTY.dup }
      return result if ids.empty? || viewer.nil?

      visible = Firm.marketplace_visible_to(viewer).where(id: ids).pluck(:id)
      visible << viewer.id if ids.include?(viewer.id)
      return result if visible.empty?

      ContactChannel.across_firms.verification_verified
        .where(firm_id: visible, kind: %w[mobile whatsapp])
        .each do |channel|
          slot = result[channel.firm_id]
          next if slot.nil?

          slot[channel.kind.to_sym] = channel.value
        end
      result
    end
  end
end
