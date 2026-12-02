# frozen_string_literal: true

module Moderation
  # The warned firm's super admin, by email. Their user email wins; the firm's
  # verified email channel is the fallback. No SMS and no in-app banner.
  module Recipient
    Result = Struct.new(:user, :email, :name, keyword_init: true)

    module_function

    def for(firm)
      user = User.across_firms
        .where(firm_id: firm.id, role: "super_admin", status: "active")
        .order(:created_at, :id)
        .first
      email = user&.email.presence
      email ||= ContactChannel.across_firms.verification_verified
        .where(firm_id: firm.id, kind: "email").pick(:value)
      Result.new(user:, email:, name: greeting(user))
    end

    def greeting(user)
      user&.name.to_s.split.first.presence || "there"
    end
  end
end
