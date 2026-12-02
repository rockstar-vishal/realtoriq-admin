# frozen_string_literal: true

# The tenant: a brokerage / channel-partner firm.
#
# Firm itself is not FirmScoped — it *is* the scope. Everything that hangs off
# it is.
class Firm < ApplicationRecord
  class ActivationRefused < StandardError; end

  STATUSES = %w[pending active suspended churned].freeze

  enum :status, STATUSES.index_by(&:itself), validate: true

  belongs_to :city, optional: true
  belongs_to :locality, optional: true

  # Facebook rows before users. The connecting user and the attempt's user are
  # ON DELETE CASCADE, so destroying a user first would delete the connection
  # out from under its pages. delete_all skips callbacks; declaration order is
  # what keeps the foreign keys happy. Imports and forms go before the pages
  # and connections they point at.
  has_many :facebook_lead_imports, dependent: :delete_all
  has_many :facebook_lead_forms, dependent: :delete_all
  has_many :facebook_pages, dependent: :delete_all
  has_many :facebook_connections, dependent: :delete_all
  has_many :facebook_oauth_attempts, dependent: :delete_all
  has_many :facebook_import_alert_states, dependent: :delete_all

  # These name a user, so they go before users. The lambda puts firm_id back
  # after unscope: unscope alone would also drop the association key and
  # delete every tenant's rows. blocks_received and reports_received are the
  # other firm's rows that point at this firm.
  has_many :firm_blocks, ->(firm) { unscope(where: :firm_id).where(firm_id: firm.id) },
    dependent: :delete_all
  has_many :blocks_received, -> { unscope(where: :firm_id) },
    class_name: "FirmBlock", foreign_key: :blocked_firm_id, dependent: :delete_all,
    inverse_of: :blocked_firm
  has_many :hidden_listings, ->(firm) { unscope(where: :firm_id).where(firm_id: firm.id) },
    dependent: :delete_all
  # Warnings before the reports that point at them. delete_all skips the
  # nullify callback, so the foreign key is ON DELETE SET NULL.
  has_many :broker_warnings, ->(firm) { unscope(where: :firm_id).where(firm_id: firm.id) },
    dependent: :delete_all
  has_many :broker_reports, ->(firm) { unscope(where: :firm_id).where(firm_id: firm.id) },
    dependent: :delete_all
  has_many :reports_received, -> { unscope(where: :firm_id) },
    class_name: "BrokerReport", foreign_key: :reported_firm_id, dependent: :delete_all,
    inverse_of: :reported_firm

  # Join rows first: a user destroy would otherwise hit RESTRICT on this table
  # if the association order ran the other way.
  has_many :user_managers, dependent: :destroy
  has_many :users, dependent: :destroy
  has_many :contact_channels, dependent: :destroy
  has_many :firm_bank_accounts, dependent: :destroy
  # Extras only. The primary pin stays on locality_id so firm codes and the
  # address keep a single city. Destroy these before the firm row goes.
  has_many :firm_localities, dependent: :destroy
  # Prospects point at leads. Delete the calling list first so firm teardown
  # does not depend on the lead nullify. Follow-ups cascade from the prospect.
  has_many :prospect_followups, dependent: :delete_all
  has_many :prospects, dependent: :delete_all
  # Join rows before the records they point at, so firm delete does not hit
  # restrict on lead_projects.project_id / lead_properties.property_id.
  has_many :lead_projects, dependent: :destroy
  has_many :lead_properties, dependent: :destroy
  has_many :leads, dependent: :destroy
  has_many :bookings, dependent: :destroy
  has_many :projects, dependent: :destroy
  has_many :properties, dependent: :destroy
  # Builders a broker added inline. The platform's global list has no firm and
  # is untouched by this.
  has_many :builders, dependent: :destroy
  # Same reasoning as Lead#lead_status_changes — AuditEvent is readonly, and
  # readonly blocks destroy too.
  has_many :audit_events, dependent: :delete_all
  has_many :subscriptions, dependent: :destroy
  # The curated match list. Nothing else points at it, so it can go with the firm.
  has_many :match_digests, dependent: :delete_all

  has_one :super_admin, -> { where(role: :super_admin) }, class_name: "User", inverse_of: :firm
  has_one :primary_bank_account, -> { where(primary: true) },
    class_name: "FirmBankAccount", inverse_of: :firm

  has_one :current_subscription, -> { live.order(current_period_start: :desc) },
    class_name: "Subscription", inverse_of: :firm

  # The application is FirmScoped. Drop the current-tenant clause, then put
  # this firm's id back: unscope(where: :firm_id) alone also drops the has_one
  # key, so the association would attach itself to some other application.
  has_one :onboarding_application, ->(firm) {
    unscope(where: :firm_id).where(firm_id: firm.id)
  }, inverse_of: :firm

  has_one_attached :logo do |attachable|
    attachable.variant :thumb, resize_to_limit: [ 96, 96 ], preprocessed: true
    attachable.variant :card, resize_to_limit: [ 192, 192 ]
  end

  validates :name, presence: true, length: { maximum: 160 }
  validates :slug, presence: true, uniqueness: { case_sensitive: false },
    length: { maximum: 60 },
    format: { with: /\A[a-z0-9\-]+\z/, message: "may only contain lowercase letters, numbers and hyphens" }
  validates :about, length: { maximum: 2_000 }, allow_blank: true
  validates :website_phone, format: { with: /\A\+91[6-9]\d{9}\z/ }, allow_blank: true
  validates :lat, numericality: { in: -90..90 }, allow_nil: true
  validates :lng, numericality: { in: -180..180 }, allow_nil: true
  validate :website_pin_is_a_pair
  validates :code, presence: true, uniqueness: { case_sensitive: false }
  validates :pincode, format: { with: /\A\d{6}\z/ }, allow_blank: true
  validates :pan, format: { with: /\A[A-Z]{5}\d{4}[A-Z]\z/, message: "is not a valid PAN" }, allow_blank: true
  validates :suspension_reason, presence: true, if: :suspended?
  validates :suspension_kind, inclusion: { in: %w[manual moderation] }, allow_nil: true

  validate :logo_is_a_reasonable_image

  before_validation :normalise_identifiers
  before_validation :assign_slug, on: :create
  before_validation :assign_code, on: :create
  before_destroy :release_registration_records

  scope :kept, -> { where(discarded_at: nil) }

  # Other firms' marketplace. The review demo firm is public, so it is neither
  # a source nor a viewer. Active firms only — a suspended firm is already out.
  scope :marketplace_eligible, -> { active.where(review_demo: false) }

  # Firms this viewer may see on the marketplace. Excludes itself, the review
  # demo, anyone not eligible, and a block in either direction. One place, so
  # a block cannot be forgotten on a single screen.
  def self.marketplace_visible_to(viewer)
    return none if viewer.nil? || viewer.review_demo? || !viewer.active?

    marketplace_eligible.where.not(id: viewer.id)
      .where.not(id: FirmBlock.hidden_firm_ids_for(viewer.id).select(:id))
  end

  # An EXISTS subquery rather than a join onto :users. A join would inherit
  # User's FirmScoped default scope and match nothing whenever the caller
  # hasn't set a tenant — which is exactly the admin panel's situation. Raw SQL
  # here sidesteps that entirely, and skips the DISTINCT a join would need.
  scope :search, ->(term) {
    relation = kept
    next relation if term.blank?

    pattern = "%#{sanitize_sql_like(term.to_s.strip)}%"

    relation.where(
      "firms.name ILIKE :q OR firms.legal_name ILIKE :q OR firms.code ILIKE :q OR EXISTS (" \
      "  SELECT 1 FROM users" \
      "  WHERE users.firm_id = firms.id AND (users.mobile ILIKE :q OR users.email ILIKE :q)" \
      ")",
      q: pattern
    )
  }

  def to_param = slug

  def display_name = name.presence || legal_name

  # Form 6 is a Maharashtra return. The firm's city is the only signal —
  # a firm with no city, or a city in another state, does not file it.
  def form6_available?
    city&.state.to_s.strip.casecmp("maharashtra").zero?
  end

  # The public site. Inactive, suspended, and lapsed firms are the same 404.
  def website_public?
    !discarded? && active? && website_enabled? && current_subscription&.entitled?
  end

  def discarded? = discarded_at.present?

  def public_logo?
    logo.attached? && logo.blob.content_type.in?(Sites::Catalog::RASTER)
  end

  # How many devices one user may stay signed in on. Comes from the plan;
  # a firm with no live subscription still gets a floor so support can get in.
  def device_limit = current_subscription&.plan&.max_devices || 2

  # A firm counts as verified only when all three channels are. The admin index
  # shows the three individually, but gates and filters use this.
  def fully_verified?
    ContactChannel::KINDS.all? { |kind| contact_channels.any? { |c| c.kind == kind && c.verified? } }
  end

  def activate!(actor: nil)
    raise ActivationRefused, Onboarding::DISCARDED_FIRM if discarded?

    registration = OnboardingApplication.across_firms.find_by(firm_id: id)
    if registration && !current_subscription&.entitled?
      raise ActivationRefused, Onboarding::PLAN_REQUIRED
    end

    was_pending = pending?
    # Activate is the other way a moderation suspension ends. Reset the count
    # the same way Lift Now does, or the firm stays at 3 of 3 for a year.
    resetting_warnings = suspension_kind == "moderation"
    transaction do
      changes = {
        status: :active, activated_at: Time.current,
        suspended_at: nil, suspended_until: nil, suspension_reason: nil, suspension_kind: nil
      }
      changes[:warnings_reset_at] = Time.current if resetting_warnings
      update!(changes)
      AuditEvent.record!(actor:, subject: self, action: "firm.activated")
    end
    OnboardingMailer.approved(registration.id).deliver_later if was_pending && registration
  end

  def suspend!(reason:, actor: nil)
    transaction do
      update!(
        status: :suspended, suspended_at: Time.current, suspension_reason: reason,
        suspension_kind: "manual", suspended_until: nil
      )
      AuditEvent.record!(actor:, subject: self, action: "firm.suspended", metadata: { reason:, kind: "manual" })
    end
  end

  # Not withdrawn, inside the last 12 months, and after the last moderation
  # suspension ended. That end resets the count.
  def counting_warnings
    since = [ 12.months.ago, warnings_reset_at ].compact.max
    broker_warnings.where(withdrawn_at: nil).where(created_at: since..)
  end

  # Sign-in and every authenticated request. Manual suspensions keep the
  # message they already had. `manual_message` differs on refresh.
  def account_suspended_payload(manual_message:)
    kind = suspension_kind == "moderation" ? "moderation" : "manual"
    message = if kind == "moderation" && suspended_until.present?
      "This account is suspended until #{Moderation::Clock.stamp(suspended_until)}. " \
        "Your super admin has the details by email."
    else
      manual_message
    end
    { message:, details: { kind:, until: suspended_until&.iso8601 } }
  end

  private

  def normalise_identifiers
    self.slug = slug.to_s.downcase.strip.presence
    self.code = code.to_s.upcase.strip.presence
    self.pan = pan.to_s.upcase.strip.presence
    self.gst_number = gst_number.to_s.upcase.strip.presence
  end

  def assign_slug
    return if slug.present?

    base = name.to_s.parameterize.presence || "firm"
    base = base[0, 50].sub(/-\z/, "").presence || "firm"
    self.slug = uniquify(base) { |candidate| self.class.exists?(slug: candidate) }
  end

  # CP-MH-04218 in the design: a fixed prefix, the state the firm operates in,
  # and a five-digit serial. Random rather than sequential so the code doesn't
  # leak how many firms are on the platform.
  def assign_code
    return if code.present?

    region = city&.state_code.presence || "IN"

    found = 12.times do
      candidate = format("CP-%s-%05d", region, SecureRandom.random_number(100_000))
      break candidate unless self.class.exists?(code: candidate)
    end

    # Integer#times returns the count when no break fires — twelve collisions in
    # a 100k space means the space is genuinely crowded, so widen it rather than
    # looping forever.
    self.code = found.is_a?(String) ? found : "CP-#{region}-#{SecureRandom.alphanumeric(6).upcase}"
  end

  def uniquify(base)
    return base unless yield(base)

    2.upto(50) do |n|
      candidate = "#{base}-#{n}"
      return candidate unless yield(candidate)
    end

    "#{base}-#{SecureRandom.alphanumeric(6).downcase}"
  end

  def website_pin_is_a_pair
    return if lat.blank? == lng.blank?

    errors.add(:lat, "and longitude are set together")
  end

  # An activated firm's acceptance is kept for three years. Anything else that
  # came in through registration goes with the firm, before the restrict
  # foreign key can stop the delete.
  def release_registration_records
    application = OnboardingApplication.across_firms.find_by(firm_id: id)
    return if application.nil?

    contact_channels.update_all(verified_by_user_id: nil)
    OneTimeCode.where(user_id: users.select(:id)).update_all(user_id: nil)

    acceptance = LegalAcceptance.across_firms.find_by(onboarding_application_id: application.id)
    if activated_at.present?
      # update! still hits the required-firm validator FirmScoped installed.
      # Redeclaring the association optional does not remove it, and the
      # database allows the null. Skip validations for this retention write.
      acceptance&.update_columns(
        retain_until: Date.current + 3.years,
        firm_id: nil,
        onboarding_application_id: nil,
        updated_at: Time.current
      )
    else
      acceptance&.destroy!
    end
    application.destroy!
    association(:onboarding_application).reset
  end

  def logo_is_a_reasonable_image
    return unless logo.attached?

    unless logo.blob.content_type.in?(%w[image/png image/jpeg image/svg+xml image/webp])
      errors.add(:logo, "must be a PNG, JPG, SVG or WebP")
    end

    errors.add(:logo, "must be smaller than 1 MB") if logo.blob.byte_size > 1.megabyte
  end
end
