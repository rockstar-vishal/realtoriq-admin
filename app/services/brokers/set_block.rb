# frozen_string_literal: true

module Brokers
  # Idempotent block and unblock. A second block does not write another audit
  # row. The unique violation uses a savepoint so a surrounding report
  # transaction is not aborted.
  class SetBlock
    def self.block!(firm:, user:)
      return false if FirmBlock.exists?(blocked_firm_id: firm.id)

      FirmBlock.transaction(requires_new: true) do
        FirmBlock.create!(blocked_firm: firm, created_by_user: user)
      end
      AuditEvent.record!(
        actor: user, firm: user.firm, subject: firm, action: "broker.blocked"
      )
      true
    rescue ActiveRecord::RecordNotUnique
      false
    end

    def self.unblock!(firm:, user:)
      row = FirmBlock.find_by(blocked_firm_id: firm.id)
      return false if row.nil?

      row.destroy!
      AuditEvent.record!(
        actor: user, firm: user.firm, subject: firm, action: "broker.unblocked"
      )
      true
    end
  end
end
