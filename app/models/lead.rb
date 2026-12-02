# frozen_string_literal: true

# A prospective buyer or tenant. The core CRM object.
class Lead < ApplicationRecord
  include FirmScoped

  TRANSACTION_TYPES = %w[sale rent].freeze
  # The category index is the only duplicate index. The old firm-and-type
  # index is gone, so there is no deploy where both exist.
  DUPLICATE_INDEXES = %w[
    index_leads_on_firm_type_category_open_identity
  ].freeze
  # Convenience for the Hot / Negotiation card. Same as status[]=hot&status[]=negotiation.
  DERIVED_STATUS_HOT_NEGOTIATION = "hot_negotiation"
  HOT_NEGOTIATION_CODES = %w[hot negotiation].freeze
  NCD_ZONE = "Asia/Kolkata"

  enum :transaction_type, TRANSACTION_TYPES.index_by(&:itself), validate: true

  belongs_to :lead_status
  belongs_to :lead_source, optional: true
  belongs_to :property_type, optional: true

  # Unscoped, like every other association into a firm-scoped model reached
  # through an already-scoped parent (see User#auth_sessions). Reaching a lead
  # at all means the tenant check has happened, so its owner and its history are
  # necessarily in the same firm — while leaving them scoped makes them resolve
  # to nil or empty whenever Current.firm isn't set, silently.
  belongs_to :assigned_user, -> { unscope(where: :firm_id) },
    class_name: "User", optional: true
  # Create and PATCH both resolve assigned_user_id through User.assignable_scope_for.
  # This covers console / future write paths that skip that resolver.
  belongs_to_same_firm :assigned_user

  has_many :lead_typologies, dependent: :destroy
  has_many :typologies, through: :lead_typologies
  has_many :lead_localities, dependent: :destroy
  has_many :localities, through: :lead_localities
  has_many :lead_projects, -> { unscope(where: :firm_id) }, dependent: :destroy
  has_many :lead_properties, -> { unscope(where: :firm_id) }, dependent: :destroy
  # A booking requires a lead (NOT NULL), so the lead cannot outlive it. Declared
  # here rather than relying on Firm's association order, which would make firm
  # deletion depend on where a line happens to sit.
  has_many :bookings, -> { unscope(where: :firm_id) }, dependent: :destroy
  has_many :lead_activities, -> { unscope(where: :firm_id) }, dependent: :destroy
  has_many :lead_followups, -> { unscope(where: :firm_id) }, dependent: :destroy
  has_many :lead_visit_passes, -> { unscope(where: :firm_id) }, dependent: :destroy
  has_many :lead_visits, -> { unscope(where: :firm_id) }, dependent: :destroy
  # delete_all, not destroy: LeadStatusChange is readonly at the application
  # layer, and readonly blocks destroy as well as update — so instantiating
  # these to cascade would raise. A direct DELETE is also what we want, since
  # they have no dependents and no callbacks worth running.
  has_many :lead_status_changes, -> { unscope(where: :firm_id) }, dependent: :delete_all

  MOBILE_FORMAT = /\A\+\d{10,15}\z/

  validates :mobile, presence: true, format: {
    with: MOBILE_FORMAT,
    message: "must be in international format, e.g. +919820144210"
  }
  validates :email, allow_blank: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :budget_min, :budget_max,
    numericality: { greater_than: 0, only_integer: true }, allow_nil: true
  # Slider bounds. A stored calculation outside them cannot be shown on the control.
  validates :emi_loan_amount,
    numericality: { only_integer: true, greater_than_or_equal_to: 500_000, less_than_or_equal_to: 50_000_000 },
    allow_nil: true
  validates :emi_annual_rate,
    numericality: { greater_than_or_equal_to: 6, less_than_or_equal_to: 14 },
    allow_nil: true
  validates :emi_tenure_years,
    numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 30 },
    allow_nil: true
  validates :dead_reason, presence: true, if: -> { lead_status&.is_dead? }

  validate :budget_range_is_ordered
  validate :property_type_matches_transaction_type
  validate :mobile_unique_per_transaction_type
  validate :configurations_match_category
  validate :land_is_for_sale
  validate :area_is_ordered
  validate :near_coordinates_are_a_pair
  validate :near_place_is_inside_india
  validate :near_label_present_with_pin

  validates :category, inclusion: { in: Typology::CATEGORIES }
  validates :area_unit, inclusion: { in: AreaUnits::CODES }
  validates :area_min_value, :area_max_value, numericality: { greater_than: 0 }, allow_nil: true
  validates :near_label, length: { maximum: 40 }, allow_nil: true
  validates :near_address, length: { maximum: 255 }, allow_nil: true

  before_validation :normalise_contact_details
  before_validation :strip_near_place
  before_validation :normalise_requirement
  before_validation :sync_open_identity
  before_validation :assign_code, on: :create
  after_update :record_category_switch

  attr_accessor :skip_category_switch_note, :category_from_client

  # — visibility —
  #
  # Agents see only what is assigned to them; managers and the super admin see
  # the whole firm's pipeline. Unassigned leads are therefore invisible to
  # agents, which is why Leads::Create assigns an agent's own leads to them.
  scope :visible_to, ->(user) {
    user.super_admin? || user.manager? ? all : where(assigned_user_id: user.id)
  }

  # — filtering —
  #
  # Name, mobile and email are contains-matches. A lead number is exact:
  # "l - 0001" is the stored code L-0001, and "2291" is the lead numbered
  # 2291, not L-12291 or L-22910. "L-1" is not L-0001. Digits are compared as
  # text, with leading zeros stripped, and only for a 1–9 digit query, so a
  # longer code cannot overflow a cast. rank: true (the default list sort)
  # orders that hit first. Every other sort leaves the order alone.
  scope :search, ->(term, rank: false) {
    next all if term.blank?

    raw = term.to_s.strip
    pattern = "%#{sanitize_sql_like(raw)}%"
    clauses = [
      "leads.name ILIKE :q",
      "leads.mobile ILIKE :q",
      "leads.email ILIKE :q"
    ]
    binds = { q: pattern }
    scope = all
    target = code_search_target(raw)

    if target
      kind, value = target
      if kind == :exact
        clauses << "leads.code = :code"
        binds[:code] = value
        if rank
          scope = scope.order(Arel.sql(sanitize_sql_array(
            [ "CASE WHEN leads.code = ? THEN 0 ELSE 1 END", value ]
          )))
        end
      else
        clauses << "ltrim(regexp_replace(leads.code, '\\D', '', 'g'), '0') = ltrim(:digits, '0')"
        binds[:digits] = value
        if rank
          scope = scope.order(Arel.sql(sanitize_sql_array([
            "CASE WHEN ltrim(regexp_replace(leads.code, '\\D', '', 'g'), '0') = ltrim(?, '0') THEN 0 ELSE 1 END",
            value
          ])))
        end
      end
    end

    scope.where(clauses.join(" OR "), binds)
  }

  # Compact form of a lead-number query. Exact codes keep their stored
  # spelling, including the leading zeros. A bare integer of at most 9 digits
  # is the lead's number. Anything else (a phone with a plus, "lead 2291",
  # "L-1", or 10 or more digits) is not a code query.
  def self.code_search_target(raw)
    compact = raw.to_s.strip.upcase.gsub(/[[:space:]]+/, "")
    return if compact.blank?

    if compact.match?(/\AL-\d+\z/)
      [ :exact, compact ]
    elsif compact.match?(/\A\d{1,9}\z/)
      [ :number, compact ]
    end
  end

  # Matching ignores an unqualified lead and a booked lead. Dead stays eligible.
  scope :matchable, -> {
    where(unqualified: false).where.not(lead_status_id: LeadStatus.booked.select(:id))
  }

  # Overdue NCD on a lead that is still in play, or a Visit Planned visit
  # whose time has passed. Not a status — the tab strip shows it next to
  # real pipeline stages. Subquery rather than a join so it composes with
  # `with_status` (which already joins lead_statuses).
  scope :missed_followup, -> {
    now = Time.current
    ncd_due = where(next_action_at: ..now)
      .where(lead_status_id: LeadStatus.where(is_terminal: false).select(:id))
    visit_due = where(visit_planned_at: ..now)
      .where(lead_status_id: LeadStatus.where(code: "visit_planned").select(:id))
    ncd_due.or(visit_due)
  }

  # Card / drawer boolean, same shape as `visited`. `true` is the missed
  # strip; `false` is everything that is not overdue.
  scope :with_missed_followup, ->(flag) {
    next all if flag.nil? || flag.to_s.strip == ""

    if ActiveModel::Type::Boolean.new.cast(flag)
      missed_followup
    else
      where.not(id: missed_followup.select(:id))
    end
  }

  scope :with_status, ->(code) {
    codes = Array(code).flatten.map { |value| value.to_s.strip }.compact_blank
    next all if codes.empty?

    codes.concat(HOT_NEGOTIATION_CODES) if codes.delete(DERIVED_STATUS_HOT_NEGOTIATION)
    codes.uniq!

    joins(:lead_status).where(lead_statuses: { code: codes })
  }

  # A single stored amount (budget_max, falling back to leftover budget_min)
  # inside the filter window. Query params keep the names budget_min / budget_max
  # because that is the window, not a range overlap on the lead.
  scope :budget_between, ->(min, max) {
    min = Api::ListParams.whole_rupees(min)
    max = Api::ListParams.whole_rupees(max)
    next all if min.nil? && max.nil?

    amount = "COALESCE(leads.budget_max, leads.budget_min)"
    scope = all
    scope = scope.where("#{amount} >= ?", min) unless min.nil?
    scope = scope.where("#{amount} <= ?", max) unless max.nil?
    scope
  }

  scope :named_like, ->(term) {
    next all if term.blank?

    pattern = "%#{sanitize_sql_like(term.to_s.strip)}%"
    where("leads.name ILIKE ?", pattern)
  }

  scope :email_like, ->(term) {
    next all if term.blank?

    pattern = "%#{sanitize_sql_like(term.to_s.strip)}%"
    where("leads.email ILIKE ?", pattern)
  }

  # Digits only, so "98201 44210" matches the stored E.164 +919820144210.
  scope :mobile_like, ->(term) {
    next all if term.blank?

    digits = term.to_s.gsub(/\D/, "")
    next all if digits.blank?

    where("leads.mobile LIKE ?", "%#{sanitize_sql_like(digits)}%")
  }

  scope :with_visited, ->(flag) {
    next all if flag.nil? || flag.to_s.strip == ""

    visited_leads = LeadVisit.select(:lead_id)
    if ActiveModel::Type::Boolean.new.cast(flag)
      where(id: visited_leads)
    else
      where.not(id: visited_leads)
    end
  }

  # `true` is unqualified only, `false` is qualified only. Blank does nothing.
  scope :with_unqualified, ->(flag) {
    next all if flag.nil? || flag.to_s.strip == ""

    where(unqualified: ActiveModel::Type::Boolean.new.cast(flag))
  }

  # The Leads page opens here: still in play, and not set aside as unqualified.
  # Dead and Booked are the terminal statuses.
  scope :worklist, -> {
    where(unqualified: false)
      .where(lead_status_id: LeadStatus.where(is_terminal: false).select(:id))
  }

  # Inclusive IST calendar days: ncd_from at 00:00 through ncd_upto at 23:59:59.
  scope :ncd_between, ->(from, to) {
    zone = Time.find_zone(NCD_ZONE)
    scope = all
    if from.present?
      start_at = zone.parse(from.to_s)&.beginning_of_day
      scope = scope.where(next_action_at: start_at..) if start_at
    end
    if to.present?
      end_at = zone.parse(to.to_s)&.end_of_day
      scope = scope.where(next_action_at: ..end_at) if end_at
    end
    scope
  }

  scope :possession_between, ->(from, to) {
    scope = all
    scope = scope.where(possession_by: from..) if from.present?
    scope = scope.where(possession_by: ..to) if to.present?
    scope
  }

  # Inclusive IST calendar days on created_at. A blank side is open.
  scope :created_between, ->(from, upto) {
    range = Reports::Window.time_range(from, upto)
    next all if range.nil?

    where(created_at: range)
  }

  # A lead that entered a dead status during the IST range, even if it was
  # revived afterwards. dead_at is cleared on revive, so it cannot answer this.
  scope :died_between, ->(from, upto) {
    range = Reports::Window.time_range(from, upto)
    next all if range.nil?

    where(id: LeadStatusChange.into_dead.where(changed_at: range).select(:lead_id))
  }

  # ids and missing are OR'd: "these sources, or no source at all".
  # `where(column: [id, nil])` is the IN-or-NULL form, so the ids stay typed
  # as uuids instead of being interpolated into SQL.
  scope :with_sources, ->(ids, missing: false) {
    list = Array(ids).flatten.flat_map { |value| value.to_s.split(",") }.map(&:strip).compact_blank
    if list.any? && missing
      where(lead_source_id: list + [ nil ])
    elsif missing
      where(lead_source_id: nil)
    elsif list.any?
      where(lead_source_id: list)
    else
      all
    end
  }

  # No `.distinct`: the subquery filters on the primary key, so a lead can match
  # at most once and it was never needed. It was also actively harmful — combined
  # with `as_worklist`, Postgres rejects the query ("for SELECT DISTINCT, ORDER BY
  # expressions must appear in select list"), so this documented filter returned
  # a 500 on the default sort and worked on every other one.
  scope :for_typologies, ->(ids) {
    next all if ids.blank?

    where(id: LeadTypology.where(typology_id: ids).select(:lead_id))
  }

  # Default GET /leads: next action soonest, with no date at all sitting above
  # overdue — a new lead with nothing scheduled is the thing to pick up first.
  scope :as_ncd, -> {
    order(Arel.sql("leads.next_action_at ASC NULLS FIRST, leads.created_at DESC"))
  }

  # Booked pill: latest booking first. A lead with no booked_at sits last.
  scope :as_booked, -> {
    order(Arel.sql("leads.booked_at DESC NULLS LAST, leads.created_at DESC"))
  }

  # Visited pill: the lead's latest visit first. A subquery, not a join, so a
  # lead with several visits is one row and paging stays correct.
  scope :as_visited, -> {
    order(Arel.sql(<<~SQL.squish))
      (SELECT MAX(lead_visits.visited_at) FROM lead_visits WHERE lead_visits.lead_id = leads.id)
      DESC NULLS LAST,
      leads.created_at DESC
    SQL
  }

  # GET /leads?sort=worklist: overdue followups first (a missed call or a
  # visit that came due), then by when the next action is due, then newest.
  # The home strip no longer uses this — it is missed followups only.
  scope :as_worklist, -> {
    order(Arel.sql(<<~SQL.squish))
      CASE WHEN
        (leads.next_action_at IS NOT NULL AND leads.next_action_at <= NOW())
        OR (
          leads.visit_planned_at IS NOT NULL AND leads.visit_planned_at <= NOW()
          AND leads.lead_status_id IN (SELECT id FROM lead_statuses WHERE code = 'visit_planned')
        )
      THEN 0 ELSE 1 END,
      leads.next_action_at ASC NULLS LAST,
      leads.created_at DESC
    SQL
  }

  def overdue?
    return false if lead_status&.is_terminal?

    (next_action_at.present? && next_action_at <= Time.current) || visit_due?
  end

  # Visit Planned, with a time that has passed. Logging the outing does not
  # clear it — only leaving Visit Planned, or planning a new visit, does.
  def visit_due?
    lead_status&.code == "visit_planned" && visit_planned_at.present? && visit_planned_at <= Time.current
  end

  def visited? = visit_count.positive?

  # One query per side for the detail screen's visited / not visited flags.
  def project_visit_stats
    @project_visit_stats ||= site_visit_stats(LeadVisitProject, :project_id)
  end

  def property_visit_stats
    @property_visit_stats ||= site_visit_stats(LeadVisitProperty, :property_id)
  end

  # List-card extras. `visit_count` is LeadVisit rows. `visited` is the same
  # fact (count > 0), not a stored timestamp. `last_followup_comment` is the
  # latest followup row — not an activity body and not Detailed Client
  # Requirements (`notes`).
  def visit_count
    return @visit_count if defined?(@visit_count)

    @visit_count = lead_visits.count
  end

  def last_followup_comment
    return @last_followup_comment if defined?(@last_followup_comment)

    @last_followup_comment = lead_followups.recent_first.pick(:comment)
  end

  def assign_card_extras(visit_count:, last_followup_comment:)
    @visit_count = visit_count
    @last_followup_comment = last_followup_comment
    self
  end

  # Two queries for a page of leads, so the list card does not N+1.
  def self.preload_card_extras(leads)
    records = Array(leads)
    ids = records.map(&:id)
    return records if ids.empty?

    visit_counts = LeadVisit.where(lead_id: ids).group(:lead_id).count
    comments = LeadFollowup
      .where(lead_id: ids)
      .select("DISTINCT ON (lead_followups.lead_id) lead_followups.lead_id, lead_followups.comment")
      .order(Arel.sql("lead_followups.lead_id, lead_followups.created_at DESC, lead_followups.id DESC"))
      .each_with_object({}) { |row, hash| hash[row.lead_id] = row.comment }

    records.each do |lead|
      lead.assign_card_extras(
        visit_count: visit_counts.fetch(lead.id, 0),
        last_followup_comment: comments[lead.id]
      )
    end
  end

  # Display / filter amount. Writes store only budget_max; leftover rows may
  # still have a min and a null max.
  def budget_amount = budget_max.presence || budget_min

  # Possession is a sale question, and plot leads do not ask it.
  def possession_applies?
    sale? && category != "land"
  end

  def ready_possession?
    possession_applies? && property_type&.code == "ready_possession"
  end

  def category_label
    Typology.label_for(category)
  end

  def area_payload
    {
      min: AreaUnits.display_quantity(area_min_value),
      max: AreaUnits.display_quantity(area_max_value),
      unit: area_unit,
      min_sqft: area_min_sqft,
      max_sqft: area_max_sqft
    }
  end

  def site_visit_stats(join_model, site_key)
    join_model
      .joins(:lead_visit)
      .where(lead_visits: { lead_id: id })
      .group(site_key)
      .pluck(site_key, Arel.sql("COUNT(*)"), Arel.sql("MAX(lead_visits.visited_at)"))
      .to_h do |site_id, count, last_at|
        [ site_id.to_s, { visit_count: count.to_i, last_visited_at: last_at } ]
      end
  end
  private :site_visit_stats

  # Shared with Prospects::MoveToFollowing. Call this inside the transaction
  # that records a follow-up, visit, visit pass, booking, or an enquiry on
  # this lead. The move takes the same lock before it will delete an unworked
  # lead, so a row saved in that moment is still there when the move looks.
  def lock_for_activity!
    lock!
  end

  def display_name = name.presence || Phone.format_for_display(mobile)

  # Same number, the other transaction type — sale and rent may coexist. Same
  # type is refused (see #duplicate_open_lead); this is informational.
  def possible_duplicates
    return self.class.none if mobile.blank?

    self.class.where(mobile:).where.not(id:).order(created_at: :desc)
  end

  # The other live lead on this mobile, transaction type and category.
  # A dead lead does not count.
  def duplicate_open_lead
    return if mobile.blank? || transaction_type.blank? || firm_id.blank? || category.blank?

    self.class.unscoped.where(firm_id:, transaction_type:, category:, open_identity: mobile).where.not(id:).first
  end

  def self.duplicate_index_violation?(error)
    message = error.respond_to?(:message) ? error.message : error.to_s
    DUPLICATE_INDEXES.any? { |name| message.include?(name) }
  end

  def open_duplicate_message
    "A #{transaction_type} #{category_label} lead already exists for this number."
  end

  def open_duplicate_details(existing)
    return if existing.nil?

    { lead_id: existing.id, transaction_type:, category: }
  end

  # One rule for the backfill and for a merge. A single category is adopted.
  # A mix that includes Residential keeps those configurations and notes the
  # rest. Any other mix is left for someone to split by hand.
  def adopt_category_from_configurations!
    lead_typologies.reset
    association(:typologies).reset
    types = typologies.to_a
    categories = types.map(&:category).uniq
    if categories.many? && categories.include?("residential")
      remove_non_residential_configurations(types)
      :trimmed
    elsif categories.one?
      return :unchanged if category == categories.first

      self.skip_category_switch_note = true
      update!(category: categories.first)
      :recategorised
    elsif categories.many?
      :unresolved
    else
      :unchanged
    end
  end

  private

  def normalise_contact_details
    self.mobile = Phone.normalise(mobile)
    self.alt_mobile = Phone.normalise(alt_mobile) if alt_mobile.present?
    self.email = email.to_s.downcase.strip.presence
  end

  def strip_near_place
    self.near_label = near_label.strip.presence if near_label.is_a?(String)
    self.near_address = near_address.strip.presence if near_address.is_a?(String)
  end

  def near_coordinates_are_a_pair
    return if near_lat.blank? == near_lng.blank?

    errors.add(:base, "Latitude and longitude are set together")
  end

  def near_place_is_inside_india
    return if near_lat.blank? && near_lng.blank?
    return if IndiaPin.pin_inside_india?(near_lat, near_lng)

    errors.add(:base, "The place must be inside India.")
  end

  def near_label_present_with_pin
    return if near_lat.blank? && near_lng.blank?
    return if near_label.present?

    errors.add(:near_label, "is required")
  end

  # One live sale (or rent) lead per mobile per firm. Dead leads leave the
  # slot so a later enquiry can create a fresh lead. The partial unique index
  # is the real guarantee; this column is what it indexes.
  def sync_open_identity
    self.open_identity = lead_status&.is_dead? ? nil : mobile
  end

  # Sequential per firm. Two concurrent creates can pick the same number, so the
  # unique index is the real guarantee and Leads::Create retries on collision.
  def assign_code
    return if code.present? || firm_id.blank?

    # Compare the numeric part, not the string: MAX('L-9999') beats MAX('L-10000')
    # lexically, so a string max would start reissuing codes at five digits.
    highest = self.class.unscoped.where(firm_id:).maximum(
      Arel.sql("NULLIF(regexp_replace(code, '\\D', '', 'g'), '')::bigint")
    ).to_i

    self.code = format("L-%04d", highest + 1)
  end

  def budget_range_is_ordered
    return if budget_min.blank? || budget_max.blank? || budget_max >= budget_min

    errors.add(:budget_max, "must be greater than or equal to the minimum budget")
  end

  def mobile_unique_per_transaction_type
    return if duplicate_open_lead.nil?

    errors.add(:mobile, "already has an open #{transaction_type} #{category_label} lead")
  end

  # Plot leads do not ask possession. A rental still must not carry one.
  def property_type_matches_transaction_type
    return if category == "land"

    if sale? && property_type.blank?
      errors.add(:property_type_id, "is required for a sale lead")
    elsif rent? && property_type.present?
      errors.add(:property_type_id, "is not asked for a rental lead")
    end
  end

  def normalise_requirement
    self.category = "residential" if category.blank?
    if category == "land"
      self.property_type = nil
      self.possession_by = nil
    end
    if category == "residential"
      self.area_min_value = nil
      self.area_max_value = nil
      self.area_min_sqft = nil
      self.area_max_sqft = nil
    end
    self.prefers_pre_leased = false unless category == "commercial" && sale?
    write_area_sqft
  end

  def write_area_sqft
    self.area_unit = "sqft" if area_unit.blank?
    if category == "commercial" && area_unit != "sqft" && (area_min_value.present? || area_max_value.present?)
      errors.add(:area_unit, "must be sq ft for a commercial lead")
      return
    end
    return unless AreaUnits::CODES.include?(area_unit)

    self.area_min_sqft = area_min_value.present? ? AreaUnits.to_sqft(area_min_value, area_unit) : nil
    self.area_max_sqft = area_max_value.present? ? AreaUnits.to_sqft(area_max_value, area_unit) : nil
  end

  def area_is_ordered
    return if area_min_value.blank? || area_max_value.blank?
    return if area_min_value.to_d <= area_max_value.to_d

    errors.add(:area_max_value, "must be greater than or equal to the minimum")
  end

  def land_is_for_sale
    return unless category == "land" && rent?

    errors.add(:base, "Plot & Land can only be listed for sale.")
  end

  def configurations_match_category
    rows = lead_typologies.reject(&:marked_for_destruction?)
    types = rows.filter_map(&:typology)
    return if types.empty?
    return if types.all? { |typology| typology.category == category }

    if category_from_client
      errors.add(:base, "Pick configurations from one category.")
    else
      errors.add(:base, "Configurations must all be #{category_label}")
    end
  end

  def record_category_switch
    return unless saved_change_to_category?
    return if skip_category_switch_note

    from, to = saved_change_to_category
    names = lead_typologies.filter_map { |row| row.typology&.name }
    suffix = names.any? ? " (#{names.join(', ')})" : ""
    lead_activities.create!(
      kind: "note", firm_id:, user: Current.user,
      body: "Requirement changed from #{Typology.label_for(from)} to #{Typology.label_for(to)}#{suffix}."
    )
    AuditEvent.record!(
      subject: self, action: "lead.category_changed", actor: Current.user, firm:,
      metadata: { from:, to: }
    )
  end

  def remove_non_residential_configurations(types)
    dropped = types.reject(&:residential?)
    lead_typologies.where(typology_id: dropped.map(&:id)).delete_all
    lead_typologies.reset
    association(:typologies).reset
    labels = dropped.map(&:category_label).uniq
    lead_activities.create!(
      kind: "note", firm_id:,
      body: "Removed #{labels.join(' and ')} configurations when this enquiry was filed as Residential."
    )
    return if category == "residential"

    self.skip_category_switch_note = true
    update!(category: "residential")
  end
end
