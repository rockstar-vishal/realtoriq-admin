# frozen_string_literal: true

module Notifications
  # Writes one inbox row, then pushes it. A duplicate dedupe_key is a no-op:
  # the existing row stays, and we do not push again.
  class Record
    Result = Struct.new(:ok?, :notification, :created, :deliveries, :skipped, keyword_init: true)

    def self.call(...)
      new(...).call
    end

    def initialize(user:, kind:, title:, body:, dedupe_key:, data: {}, force: false, subscriptions: nil)
      @user = user
      @kind = kind
      @title = title
      @body = body
      @dedupe_key = dedupe_key
      @data = data
      @force = force
      @subscriptions = subscriptions
    end

    def call
      # Nothing goes out to a suspended firm: no inbox row and no push.
      # The reporter of a review note is a different firm, so that still sends.
      if user.firm&.suspended?
        return Result.new(ok?: true, created: false, skipped: true, deliveries: [])
      end

      if !force && user.notification_mode == "none"
        return Result.new(ok?: true, created: false, skipped: true, deliveries: [])
      end

      notification = insert
      if notification.nil?
        return Result.new(ok?: true, created: false, skipped: false, deliveries: [])
      end

      deliveries = DeliverPush.call(notification:, subscriptions: target_subscriptions, ttl: push_ttl)
      Result.new(ok?: true, notification:, created: true, skipped: false, deliveries:)
    end

    private

    attr_reader :user, :kind, :title, :body, :dedupe_key, :data, :force, :subscriptions

    # nil means this dedupe_key was already written. Callers must not push again.
    # The savepoint is the whole point: Postgres aborts the surrounding
    # transaction on a unique violation, and rescuing in Ruby does not
    # reopen it. A duplicate must not take the caller's commit with it.
    def insert
      Notification.transaction(requires_new: true) do
        user.notifications.create!(
          firm_id: user.firm_id,
          kind:,
          title:,
          body:,
          dedupe_key:,
          data:
        )
      end
    rescue ActiveRecord::RecordNotUnique
      nil
    end

    def push_ttl
      kind == "match_digest" ? 12.hours.to_i : DeliverPush::DEFAULT_TTL
    end

    def target_subscriptions
      return subscriptions if subscriptions

      PushSubscription.where(user_id: user.id)
    end
  end
end
