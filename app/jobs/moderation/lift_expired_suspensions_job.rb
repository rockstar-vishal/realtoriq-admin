# frozen_string_literal: true

module Moderation
  # Lifts moderation suspensions whose end time has passed. Manual suspensions
  # are left alone. Safe to run twice: a firm that is already active is skipped.
  class LiftExpiredSuspensionsJob < ApplicationJob
    queue_as :default

    def perform
      Firm.where(status: "suspended", suspension_kind: "moderation")
        .where(suspended_until: ..Time.current)
        .find_each do |firm|
          LiftSuspension.call(firm:, actor: nil)
        end
    end
  end
end
