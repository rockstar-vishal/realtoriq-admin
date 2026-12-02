# frozen_string_literal: true

# A super admin's report about another firm, optionally about one listing.
# Ops reviews it in BM2. broker_warning_id stays a bare uuid until that
# table exists.
class BrokerReport < ApplicationRecord
  include FirmScoped

  REASONS = %w[spam_listings fake_or_wrong_details duplicate_listings abusive_behaviour other].freeze
  STATUSES = %w[new in_review warned dismissed].freeze
  OPEN_STATUSES = %w[new in_review].freeze
  BODY_MIN = 200
  BODY_MAX = 2_000
  DAILY_LIMIT = 5
  # Control characters except newline and carriage return. The app counts
  # Array.from(text.trim()).length, which is Ruby's String#length.
  CONTROL = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/

  enum :reason, REASONS.index_by(&:itself), validate: true
  enum :status, STATUSES.index_by(&:itself), validate: true, prefix: :status

  belongs_to :reporter_user, -> { unscope(where: :firm_id) }, class_name: "User"
  belongs_to :reported_firm, class_name: "Firm", inverse_of: :reports_received
  belongs_to :property, -> { unscope(where: :firm_id) }, optional: true
  belongs_to :reviewed_by_admin, class_name: "AdminUser", optional: true
  belongs_to_same_firm :reporter_user

  validates :body, presence: true
  validate :body_length
  validate :not_own_firm

  before_validation :assign_clean_body

  def self.clean_body(text)
    text.to_s.gsub(CONTROL, "").strip
  end

  private

  def assign_clean_body
    self.body = self.class.clean_body(body)
  end

  def body_length
    length = body.to_s.length
    if length < BODY_MIN
      errors.add(:body, "is too short (minimum is #{BODY_MIN} characters)")
    elsif length > BODY_MAX
      errors.add(:body, "is too long (maximum is #{BODY_MAX} characters)")
    end
  end

  def not_own_firm
    return if reported_firm_id.blank? || reported_firm_id != firm_id

    errors.add(:reported_firm_id, "can't be your own firm")
  end
end
