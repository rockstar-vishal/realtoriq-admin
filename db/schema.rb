# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_02_180000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pg_trgm"

  create_table "active_storage_attachments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.uuid "record_id", null: false
    t.uuid "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "admin_sessions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "admin_user_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "last_seen_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["admin_user_id"], name: "index_admin_sessions_on_admin_user_id"
  end

  create_table "admin_users", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "email", null: false
    t.string "password_digest", null: false
    t.datetime "last_login_at"
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_admin_users_on_email", unique: true
  end

  create_table "anchor_matchings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "enabled_at", null: false
    t.integer "radius_m", default: 6000, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.check_constraint "radius_m >= 1000 AND radius_m <= 6000", name: "anchor_matchings_radius_m_check"
  end

  create_table "audit_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "actor_type"
    t.uuid "actor_id"
    t.string "subject_type", null: false
    t.uuid "subject_id", null: false
    t.uuid "firm_id"
    t.string "action", null: false
    t.jsonb "metadata", default: {}, null: false
    t.string "ip"
    t.datetime "created_at", null: false
    t.index ["actor_type", "actor_id"], name: "index_audit_events_on_actor"
    t.index ["firm_id", "created_at"], name: "index_audit_events_on_firm_id_and_created_at"
    t.index ["firm_id"], name: "index_audit_events_on_firm_id"
    t.index ["subject_type", "subject_id", "created_at"], name: "index_audit_events_on_subject_and_time"
    t.index ["subject_type", "subject_id"], name: "index_audit_events_on_subject"
  end

  create_table "auth_sessions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.uuid "firm_id", null: false
    t.string "refresh_token_digest", null: false
    t.string "device_id"
    t.string "device_name"
    t.string "platform"
    t.string "app_version"
    t.string "user_agent"
    t.string "ip"
    t.datetime "last_used_at"
    t.datetime "expires_at", null: false
    t.datetime "revoked_at"
    t.string "revoked_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id"], name: "index_auth_sessions_on_firm_id"
    t.index ["refresh_token_digest"], name: "index_auth_sessions_on_refresh_token_digest", unique: true
    t.index ["user_id", "device_id"], name: "index_auth_sessions_one_live_per_device", unique: true, where: "((revoked_at IS NULL) AND (device_id IS NOT NULL))"
    t.index ["user_id", "revoked_at"], name: "index_auth_sessions_on_user_id_and_revoked_at"
    t.index ["user_id"], name: "index_auth_sessions_on_user_id"
  end

  create_table "booking_documents", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "booking_id", null: false
    t.uuid "uploaded_by_user_id"
    t.string "slot", null: false
    t.string "label"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["booking_id", "slot"], name: "index_booking_documents_one_per_named_slot", unique: true, where: "((slot)::text <> 'other'::text)"
    t.index ["booking_id"], name: "index_booking_documents_on_booking_id"
    t.index ["firm_id"], name: "index_booking_documents_on_firm_id"
    t.index ["uploaded_by_user_id"], name: "index_booking_documents_on_uploaded_by_user_id"
    t.check_constraint "slot::text = ANY (ARRAY['application_form'::character varying::text, 'tagging_confirmation'::character varying::text, 'lead_source_proof'::character varying::text, 'other'::character varying::text])", name: "booking_documents_slot_check"
  end

  create_table "bookings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "lead_id", null: false
    t.uuid "project_id"
    t.uuid "created_by_user_id"
    t.string "code", null: false
    t.string "builder_ref_no"
    t.string "unit_no"
    t.integer "carpet_area_sqft"
    t.string "customer_name"
    t.string "customer_mobile"
    t.date "booked_on", null: false
    t.bigint "agreement_value", null: false
    t.decimal "commission_percent", precision: 5, scale: 2, null: false
    t.bigint "kicker", default: 0, null: false
    t.bigint "passback", default: 0, null: false
    t.bigint "net_income", default: 0, null: false
    t.text "other_details"
    t.string "status", default: "live", null: false
    t.datetime "cancelled_at"
    t.text "cancellation_reason"
    t.date "registration_done_on"
    t.integer "client_paid_percent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "invoiced_amount", default: 0, null: false
    t.bigint "collected_amount", default: 0, null: false
    t.uuid "project_typology_id"
    t.uuid "typology_id"
    t.string "configuration_label"
    t.uuid "property_id"
    t.index ["created_by_user_id"], name: "index_bookings_on_created_by_user_id"
    t.index ["firm_id", "booked_on"], name: "index_bookings_on_firm_id_and_booked_on"
    t.index ["firm_id", "code"], name: "index_bookings_on_firm_id_and_code", unique: true
    t.index ["firm_id", "property_id"], name: "index_bookings_on_live_firm_property", unique: true, where: "(((status)::text = 'live'::text) AND (property_id IS NOT NULL))"
    t.index ["firm_id", "status"], name: "index_bookings_on_firm_id_and_status"
    t.index ["firm_id"], name: "index_bookings_on_firm_id"
    t.index ["lead_id"], name: "index_bookings_on_lead_id"
    t.index ["project_id", "unit_no"], name: "index_bookings_on_live_project_unit", unique: true, where: "(((status)::text = 'live'::text) AND (project_id IS NOT NULL) AND (unit_no IS NOT NULL))"
    t.index ["project_id"], name: "index_bookings_on_project_id"
    t.index ["project_typology_id"], name: "index_bookings_on_project_typology_id"
    t.index ["property_id"], name: "index_bookings_on_property_id"
    t.index ["typology_id"], name: "index_bookings_on_typology_id"
    t.check_constraint "agreement_value >= 0", name: "bookings_agreement_value_check"
    t.check_constraint "client_paid_percent IS NULL OR client_paid_percent >= 0 AND client_paid_percent <= 100", name: "bookings_client_paid_percent_check"
    t.check_constraint "collected_amount >= 0", name: "bookings_collected_amount_nonnegative"
    t.check_constraint "commission_percent >= 0::numeric AND commission_percent <= 100::numeric", name: "bookings_commission_percent_check"
    t.check_constraint "invoiced_amount >= 0", name: "bookings_invoiced_amount_nonnegative"
    t.check_constraint "status::text = ANY (ARRAY['live'::character varying::text, 'cancelled'::character varying::text])", name: "bookings_status_check"
  end

  create_table "broker_reports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "reporter_user_id", null: false
    t.uuid "reported_firm_id", null: false
    t.uuid "property_id"
    t.string "reason", null: false
    t.text "body", null: false
    t.boolean "also_blocked", default: false, null: false
    t.string "status", default: "new", null: false
    t.uuid "reviewed_by_admin_id"
    t.datetime "reviewed_at"
    t.text "resolution_note"
    t.uuid "broker_warning_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["broker_warning_id"], name: "index_broker_reports_on_broker_warning_id"
    t.index ["firm_id", "created_at"], name: "index_broker_reports_on_firm_id_and_created_at"
    t.index ["property_id"], name: "index_broker_reports_on_property_id"
    t.index ["reported_firm_id", "status"], name: "index_broker_reports_on_reported_firm_id_and_status"
    t.index ["reporter_user_id"], name: "index_broker_reports_on_reporter_user_id"
    t.index ["reviewed_by_admin_id"], name: "index_broker_reports_on_reviewed_by_admin_id"
    t.check_constraint "firm_id <> reported_firm_id", name: "broker_reports_not_self"
    t.check_constraint "reason::text = ANY (ARRAY['spam_listings'::character varying, 'fake_or_wrong_details'::character varying, 'duplicate_listings'::character varying, 'abusive_behaviour'::character varying, 'other'::character varying]::text[])", name: "broker_reports_reason_check"
    t.check_constraint "status::text = ANY (ARRAY['new'::character varying, 'in_review'::character varying, 'warned'::character varying, 'dismissed'::character varying]::text[])", name: "broker_reports_status_check"
  end

  create_table "broker_warnings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "admin_user_id", null: false
    t.text "message", null: false
    t.integer "sequence", null: false
    t.boolean "suspends", default: false, null: false
    t.datetime "withdrawn_at"
    t.uuid "withdrawn_by_admin_id"
    t.text "withdraw_note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "emailed_at"
    t.index ["admin_user_id"], name: "index_broker_warnings_on_admin_user_id"
    t.index ["firm_id", "created_at"], name: "index_broker_warnings_on_firm_id_and_created_at"
    t.index ["firm_id"], name: "index_broker_warnings_on_firm_id"
    t.index ["withdrawn_by_admin_id"], name: "index_broker_warnings_on_withdrawn_by_admin_id"
    t.check_constraint "sequence >= 1 AND sequence <= 3", name: "broker_warnings_sequence_check"
  end

  create_table "builders", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.string "website"
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "firm_id"
    t.index ["firm_id", "name"], name: "index_builders_on_firm_and_name", unique: true, where: "(firm_id IS NOT NULL)"
    t.index ["firm_id", "slug"], name: "index_builders_on_firm_and_slug", unique: true, where: "(firm_id IS NOT NULL)"
    t.index ["firm_id"], name: "index_builders_on_firm_id"
    t.index ["name"], name: "index_builders_on_name_global", unique: true, where: "(firm_id IS NULL)"
    t.index ["slug"], name: "index_builders_on_slug_global", unique: true, where: "(firm_id IS NULL)"
  end

  create_table "cities", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "state", null: false
    t.string "country_code", default: "IN", null: false
    t.string "slug", null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "state_code", null: false
    t.index ["name", "state"], name: "index_cities_on_name_and_state", unique: true
    t.index ["slug"], name: "index_cities_on_slug", unique: true
  end

  create_table "collections", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "booking_id", null: false
    t.uuid "invoice_id"
    t.date "received_on", null: false
    t.bigint "amount", null: false
    t.string "transaction_no"
    t.string "mode", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["booking_id"], name: "index_collections_on_booking_id"
    t.index ["firm_id", "received_on"], name: "index_collections_on_firm_id_and_received_on"
    t.index ["firm_id"], name: "index_collections_on_firm_id"
    t.index ["invoice_id"], name: "index_collections_on_invoice_id"
    t.check_constraint "amount > 0", name: "collections_amount_check"
    t.check_constraint "mode::text = ANY (ARRAY['neft_rtgs'::character varying::text, 'upi'::character varying::text, 'cheque'::character varying::text, 'cash'::character varying::text])", name: "collections_mode_check"
  end

  create_table "configuration_aliases", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "key", null: false
    t.uuid "typology_id", null: false
    t.string "source", null: false
    t.uuid "created_by_admin_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_admin_id"], name: "index_configuration_aliases_on_created_by_admin_id"
    t.index ["key"], name: "index_configuration_aliases_on_key", unique: true
    t.index ["typology_id"], name: "index_configuration_aliases_on_typology_id"
    t.check_constraint "source::text = ANY (ARRAY['merge'::character varying::text, 'review'::character varying::text, 'seed'::character varying::text])", name: "configuration_aliases_source_check"
  end

  create_table "contact_channels", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.string "kind", null: false
    t.string "value", null: false
    t.string "verification_state", default: "unverified", null: false
    t.datetime "verified_at"
    t.uuid "verified_by_user_id"
    t.integer "verification_attempts", default: 0, null: false
    t.datetime "last_code_sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id", "kind"], name: "index_contact_channels_on_firm_id_and_kind", unique: true
    t.index ["firm_id"], name: "index_contact_channels_on_firm_id"
    t.index ["verified_by_user_id"], name: "index_contact_channels_on_verified_by_user_id"
    t.check_constraint "kind::text = ANY (ARRAY['email'::character varying::text, 'mobile'::character varying::text, 'whatsapp'::character varying::text])", name: "contact_channels_kind_check"
    t.check_constraint "verification_state::text = ANY (ARRAY['unverified'::character varying::text, 'pending'::character varying::text, 'verified'::character varying::text, 'failed'::character varying::text])", name: "contact_channels_verification_state_check"
  end

  create_table "facebook_connections", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "connected_by_user_id", null: false
    t.string "fb_user_id", null: false
    t.string "fb_user_name"
    t.string "token_kind", default: "user_access", null: false
    t.string "client_business_id"
    t.text "access_token"
    t.datetime "token_expires_at"
    t.datetime "token_obtained_at"
    t.datetime "last_health_check_at"
    t.string "status", default: "active", null: false
    t.string "error_code"
    t.jsonb "error_details", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["connected_by_user_id"], name: "index_facebook_connections_on_connected_by_user_id"
    t.index ["firm_id", "status"], name: "index_facebook_connections_on_firm_id_and_status"
    t.index ["firm_id"], name: "index_facebook_connections_on_firm_id"
    t.index ["firm_id"], name: "index_facebook_connections_one_active_per_firm", unique: true, where: "((status)::text = 'active'::text)"
    t.check_constraint "status::text = ANY (ARRAY['active'::character varying::text, 'invalid'::character varying::text, 'disconnected'::character varying::text])", name: "facebook_connections_status_check"
    t.check_constraint "token_kind::text = ANY (ARRAY['user_access'::character varying::text, 'system_access'::character varying::text])", name: "facebook_connections_token_kind_check"
  end

  create_table "facebook_import_alert_states", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.datetime "last_failure_emailed_at"
    t.datetime "last_duplicate_notified_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id"], name: "index_facebook_import_alert_states_on_firm_id", unique: true
  end

  create_table "facebook_lead_forms", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "facebook_page_id", null: false
    t.string "form_id", null: false
    t.string "form_name", null: false
    t.string "meta_status"
    t.boolean "active", default: true, null: false
    t.jsonb "questions", default: [], null: false
    t.jsonb "field_mappings", default: {}, null: false
    t.uuid "project_id"
    t.uuid "property_id"
    t.uuid "assigned_user_id"
    t.uuid "lead_source_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "category"
    t.index ["assigned_user_id"], name: "index_facebook_lead_forms_on_assigned_user_id"
    t.index ["facebook_page_id"], name: "index_facebook_lead_forms_on_facebook_page_id"
    t.index ["firm_id"], name: "index_facebook_lead_forms_on_firm_id"
    t.index ["form_id"], name: "index_facebook_lead_forms_on_form_id", unique: true
    t.index ["lead_source_id"], name: "index_facebook_lead_forms_on_lead_source_id"
    t.index ["project_id"], name: "index_facebook_lead_forms_on_project_id"
    t.index ["property_id"], name: "index_facebook_lead_forms_on_property_id"
    t.check_constraint "category IS NULL OR (category::text = ANY (ARRAY['residential'::character varying::text, 'commercial'::character varying::text, 'land'::character varying::text]))", name: "facebook_lead_forms_category_check"
    t.check_constraint "project_id IS NULL OR property_id IS NULL", name: "facebook_lead_forms_one_listing"
  end

  create_table "facebook_lead_imports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "facebook_page_id", null: false
    t.uuid "facebook_lead_form_id"
    t.uuid "lead_id"
    t.string "leadgen_id", null: false
    t.string "status", default: "pending", null: false
    t.jsonb "raw_payload", default: {}, null: false
    t.jsonb "fetched_payload", default: {}, null: false
    t.text "error_message"
    t.jsonb "error_details", default: {}, null: false
    t.integer "retry_count", default: 0, null: false
    t.datetime "next_attempt_at"
    t.datetime "processing_started_at"
    t.datetime "processed_at"
    t.datetime "failure_alert_pending_at"
    t.datetime "failure_alerted_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["facebook_lead_form_id"], name: "index_facebook_lead_imports_on_facebook_lead_form_id"
    t.index ["facebook_page_id"], name: "index_facebook_lead_imports_on_facebook_page_id"
    t.index ["failure_alert_pending_at"], name: "index_facebook_lead_imports_on_failure_alert_pending", where: "(failure_alert_pending_at IS NOT NULL)"
    t.index ["firm_id", "created_at"], name: "index_facebook_lead_imports_on_firm_id_and_created_at"
    t.index ["firm_id", "status"], name: "index_facebook_lead_imports_on_firm_id_and_status"
    t.index ["firm_id"], name: "index_facebook_lead_imports_on_firm_id"
    t.index ["lead_id"], name: "index_facebook_lead_imports_on_lead_id"
    t.index ["leadgen_id"], name: "index_facebook_lead_imports_on_leadgen_id", unique: true
    t.check_constraint "status::text = ANY (ARRAY['pending'::character varying::text, 'processing'::character varying::text, 'created'::character varying::text, 'failed'::character varying::text, 'dead'::character varying::text, 'duplicate'::character varying::text])", name: "facebook_lead_imports_status_check"
  end

  create_table "facebook_oauth_attempts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "user_id", null: false
    t.string "nonce_digest", null: false
    t.string "status", default: "started", null: false
    t.text "result"
    t.string "error_code"
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "handoff", default: false, null: false
    t.string "handoff_ticket_digest"
    t.datetime "handoff_expires_at"
    t.datetime "handoff_used_at"
    t.index ["firm_id"], name: "index_facebook_oauth_attempts_on_firm_id"
    t.index ["handoff_ticket_digest"], name: "index_facebook_oauth_attempts_on_handoff_ticket_digest"
    t.index ["user_id"], name: "index_facebook_oauth_attempts_on_user_id"
    t.check_constraint "status::text = ANY (ARRAY['started'::character varying::text, 'completed'::character varying::text, 'failed'::character varying::text, 'consumed'::character varying::text])", name: "facebook_oauth_attempts_status_check"
  end

  create_table "facebook_pages", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "facebook_connection_id", null: false
    t.string "page_id", null: false
    t.string "page_name", null: false
    t.text "page_access_token"
    t.boolean "subscribed", default: false, null: false
    t.datetime "subscribed_at"
    t.string "status", default: "unsubscribed", null: false
    t.string "status_message"
    t.jsonb "form_catalog", default: [], null: false
    t.datetime "forms_synced_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["facebook_connection_id"], name: "index_facebook_pages_on_facebook_connection_id"
    t.index ["firm_id"], name: "index_facebook_pages_on_firm_id"
    t.index ["page_id"], name: "index_facebook_pages_on_page_id", unique: true
    t.check_constraint "status::text = ANY (ARRAY['active'::character varying::text, 'unsubscribed'::character varying::text, 'error'::character varying::text])", name: "facebook_pages_status_check"
  end

  create_table "firm_bank_accounts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.string "account_number", null: false
    t.string "ifsc", null: false
    t.string "bank_name", null: false
    t.string "holder_name", null: false
    t.boolean "primary", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id"], name: "index_firm_bank_accounts_on_firm_id"
    t.index ["firm_id"], name: "index_firm_bank_accounts_one_primary_per_firm", unique: true, where: "(\"primary\" = true)"
  end

  create_table "firm_blocks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "blocked_firm_id", null: false
    t.uuid "created_by_user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["blocked_firm_id"], name: "index_firm_blocks_on_blocked_firm_id"
    t.index ["created_by_user_id"], name: "index_firm_blocks_on_created_by_user_id"
    t.index ["firm_id", "blocked_firm_id"], name: "index_firm_blocks_on_firm_id_and_blocked_firm_id", unique: true
    t.check_constraint "firm_id <> blocked_firm_id", name: "firm_blocks_not_self"
  end

  create_table "firm_localities", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "locality_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id", "locality_id"], name: "index_firm_localities_on_firm_id_and_locality_id", unique: true
    t.index ["firm_id"], name: "index_firm_localities_on_firm_id"
    t.index ["locality_id"], name: "index_firm_localities_on_locality_id"
  end

  create_table "firms", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "legal_name"
    t.string "slug", null: false
    t.string "code", null: false
    t.string "status", default: "pending", null: false
    t.string "primary_contact_name"
    t.string "rera_number"
    t.date "rera_valid_till"
    t.string "pan"
    t.string "gst_number"
    t.string "address_line1"
    t.string "address_line2"
    t.uuid "city_id"
    t.uuid "locality_id"
    t.string "pincode"
    t.string "timezone", default: "Asia/Kolkata", null: false
    t.string "currency", default: "INR", null: false
    t.jsonb "settings", default: {}, null: false
    t.text "internal_notes"
    t.datetime "activated_at"
    t.datetime "suspended_at"
    t.text "suspension_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "review_demo", default: false, null: false
    t.boolean "field_demo", default: false, null: false
    t.text "about"
    t.boolean "website_enabled", default: true, null: false
    t.string "website_phone"
    t.decimal "lat", precision: 10, scale: 7
    t.decimal "lng", precision: 10, scale: 7
    t.string "google_place_id"
    t.datetime "discarded_at"
    t.jsonb "form6", default: {}, null: false
    t.datetime "suspended_until"
    t.string "suspension_kind"
    t.datetime "warnings_reset_at"
    t.index ["city_id"], name: "index_firms_on_city_id"
    t.index ["code"], name: "index_firms_on_code", unique: true
    t.index ["discarded_at"], name: "index_firms_on_discarded_at"
    t.index ["locality_id"], name: "index_firms_on_locality_id"
    t.index ["review_demo"], name: "index_firms_one_review_demo", unique: true, where: "review_demo"
    t.index ["slug"], name: "index_firms_on_slug", unique: true
    t.index ["status"], name: "index_firms_on_status"
    t.index ["suspended_until"], name: "index_firms_on_moderation_suspensions", where: "(((suspension_kind)::text = 'moderation'::text) AND ((status)::text = 'suspended'::text))"
    t.check_constraint "lat IS NULL AND lng IS NULL OR lat IS NOT NULL AND lng IS NOT NULL", name: "firms_pin_pair"
    t.check_constraint "status::text = ANY (ARRAY['pending'::character varying::text, 'active'::character varying::text, 'suspended'::character varying::text, 'churned'::character varying::text])", name: "firms_status_check"
    t.check_constraint "suspension_kind IS NULL OR (suspension_kind::text = ANY (ARRAY['manual'::character varying, 'moderation'::character varying]::text[]))", name: "firms_suspension_kind_check"
  end

  create_table "hidden_listings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "property_id", null: false
    t.uuid "created_by_user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_user_id"], name: "index_hidden_listings_on_created_by_user_id"
    t.index ["firm_id", "property_id"], name: "index_hidden_listings_on_firm_id_and_property_id", unique: true
    t.index ["firm_id"], name: "index_hidden_listings_on_firm_id"
    t.index ["property_id"], name: "index_hidden_listings_on_property_id"
  end

  create_table "inbound_credentials", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.string "token_digest", null: false
    t.text "token", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id"], name: "index_inbound_credentials_on_firm_id", unique: true
    t.index ["token_digest"], name: "index_inbound_credentials_on_token_digest", unique: true
  end

  create_table "inbound_enquiries", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.string "channel", null: false
    t.string "external_id", null: false
    t.uuid "lead_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id", "channel", "external_id"], name: "index_inbound_enquiries_on_firm_channel_and_external_id", unique: true
    t.index ["firm_id"], name: "index_inbound_enquiries_on_firm_id"
    t.index ["lead_id"], name: "index_inbound_enquiries_on_lead_id"
    t.check_constraint "channel::text = ANY (ARRAY['99acres'::character varying::text, 'magicbricks'::character varying::text, 'housing'::character varying::text, 'general'::character varying::text])", name: "inbound_enquiries_channel_check"
  end

  create_table "invoices", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "booking_id", null: false
    t.string "number", null: false
    t.date "issued_on", null: false
    t.bigint "amount", null: false
    t.string "comment"
    t.string "status", default: "raised", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["booking_id"], name: "index_invoices_on_booking_id"
    t.index ["firm_id", "number"], name: "index_invoices_on_firm_id_and_number", unique: true
    t.index ["firm_id"], name: "index_invoices_on_firm_id"
    t.check_constraint "amount > 0", name: "invoices_amount_check"
    t.check_constraint "status::text = ANY (ARRAY['raised'::character varying::text, 'cancelled'::character varying::text])", name: "invoices_status_check"
  end

  create_table "lead_activities", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "lead_id", null: false
    t.uuid "user_id"
    t.string "kind", null: false
    t.text "body"
    t.string "outcome"
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id", "occurred_at"], name: "index_lead_activities_on_firm_id_and_occurred_at"
    t.index ["firm_id"], name: "index_lead_activities_on_firm_id"
    t.index ["lead_id", "occurred_at"], name: "index_lead_activities_on_lead_id_and_occurred_at"
    t.index ["lead_id"], name: "index_lead_activities_on_lead_id"
    t.index ["user_id"], name: "index_lead_activities_on_user_id"
    t.check_constraint "kind::text = ANY (ARRAY['call'::character varying::text, 'whatsapp'::character varying::text, 'visit'::character varying::text, 'note'::character varying::text, 'status_change'::character varying::text])", name: "lead_activities_kind_check"
  end

  create_table "lead_followups", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "lead_id", null: false
    t.uuid "user_id"
    t.text "comment", null: false
    t.datetime "next_action_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id"], name: "index_lead_followups_on_firm_id"
    t.index ["lead_id", "created_at"], name: "index_lead_followups_on_lead_id_and_created_at"
    t.index ["lead_id"], name: "index_lead_followups_on_lead_id"
    t.index ["user_id"], name: "index_lead_followups_on_user_id"
  end

  create_table "lead_localities", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "lead_id", null: false
    t.uuid "locality_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["lead_id", "locality_id"], name: "index_lead_localities_on_lead_id_and_locality_id", unique: true
    t.index ["lead_id"], name: "index_lead_localities_on_lead_id"
    t.index ["locality_id"], name: "index_lead_localities_on_locality_id"
  end

  create_table "lead_projects", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "lead_id", null: false
    t.uuid "project_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "withdrawn_at"
    t.index ["firm_id"], name: "index_lead_projects_on_firm_id"
    t.index ["lead_id", "project_id"], name: "index_lead_projects_on_lead_id_and_project_id", unique: true
    t.index ["lead_id"], name: "index_lead_projects_on_lead_id"
    t.index ["project_id"], name: "index_lead_projects_on_project_id"
  end

  create_table "lead_properties", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "lead_id", null: false
    t.uuid "property_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id"], name: "index_lead_properties_on_firm_id"
    t.index ["lead_id", "property_id"], name: "index_lead_properties_on_lead_id_and_property_id", unique: true
    t.index ["lead_id"], name: "index_lead_properties_on_lead_id"
    t.index ["property_id"], name: "index_lead_properties_on_property_id"
  end

  create_table "lead_sources", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "code", null: false
    t.string "category", default: "other", null: false
    t.integer "sort_order", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_lead_sources_on_code", unique: true
  end

  create_table "lead_status_changes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "lead_id", null: false
    t.uuid "from_status_id"
    t.uuid "to_status_id", null: false
    t.uuid "user_id"
    t.datetime "changed_at", null: false
    t.datetime "created_at", null: false
    t.index ["firm_id", "changed_at"], name: "index_lead_status_changes_on_firm_id_and_changed_at"
    t.index ["firm_id"], name: "index_lead_status_changes_on_firm_id"
    t.index ["from_status_id"], name: "index_lead_status_changes_on_from_status_id"
    t.index ["lead_id", "changed_at"], name: "index_lead_status_changes_on_lead_id_and_changed_at"
    t.index ["lead_id"], name: "index_lead_status_changes_on_lead_id"
    t.index ["to_status_id"], name: "index_lead_status_changes_on_to_status_id"
    t.index ["user_id"], name: "index_lead_status_changes_on_user_id"
  end

  create_table "lead_statuses", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "code", null: false
    t.string "color"
    t.integer "sort_order", default: 0, null: false
    t.boolean "is_dead", default: false, null: false
    t.boolean "is_booked", default: false, null: false
    t.boolean "is_terminal", default: false, null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_lead_statuses_on_code", unique: true
  end

  create_table "lead_typologies", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "lead_id", null: false
    t.uuid "typology_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["lead_id", "typology_id"], name: "index_lead_typologies_on_lead_id_and_typology_id", unique: true
    t.index ["lead_id"], name: "index_lead_typologies_on_lead_id"
    t.index ["typology_id"], name: "index_lead_typologies_on_typology_id"
  end

  create_table "lead_visit_passes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "lead_id", null: false
    t.uuid "project_id", null: false
    t.uuid "user_id", null: false
    t.string "pass_code"
    t.string "phone_suffix", null: false
    t.datetime "tentative_visit_planned", null: false
    t.string "turbo_status", default: "unused", null: false
    t.string "turbo_lead_code"
    t.string "turbo_status_name"
    t.jsonb "status_detail", default: {}, null: false
    t.datetime "last_followup_at"
    t.text "last_followup_comment"
    t.datetime "next_followup_at"
    t.datetime "last_fetched_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "pass_url"
    t.string "address"
    t.string "rm_name"
    t.string "rm_contact"
    t.text "status_message"
    t.index ["firm_id"], name: "index_lead_visit_passes_on_firm_id"
    t.index ["lead_id", "project_id"], name: "index_lead_visit_passes_on_lead_id_and_project_id"
    t.index ["lead_id", "project_id"], name: "index_lead_visit_passes_on_open_lead_and_project", unique: true, where: "((turbo_status)::text = ANY (ARRAY[('pending'::character varying)::text, ('unused'::character varying)::text, ('used'::character varying)::text]))"
    t.index ["lead_id"], name: "index_lead_visit_passes_on_lead_id"
    t.index ["pass_code"], name: "index_lead_visit_passes_on_pass_code", unique: true, where: "(pass_code IS NOT NULL)"
    t.index ["project_id"], name: "index_lead_visit_passes_on_project_id"
    t.index ["user_id"], name: "index_lead_visit_passes_on_user_id"
  end

  create_table "lead_visit_projects", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "lead_visit_id", null: false
    t.uuid "project_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id"], name: "index_lead_visit_projects_on_firm_id"
    t.index ["lead_visit_id", "project_id"], name: "index_lead_visit_projects_on_lead_visit_id_and_project_id", unique: true
    t.index ["lead_visit_id"], name: "index_lead_visit_projects_on_lead_visit_id"
    t.index ["project_id"], name: "index_lead_visit_projects_on_project_id"
  end

  create_table "lead_visit_properties", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "lead_visit_id", null: false
    t.uuid "property_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id"], name: "index_lead_visit_properties_on_firm_id"
    t.index ["lead_visit_id", "property_id"], name: "index_lead_visit_properties_on_lead_visit_id_and_property_id", unique: true
    t.index ["lead_visit_id"], name: "index_lead_visit_properties_on_lead_visit_id"
    t.index ["property_id"], name: "index_lead_visit_properties_on_property_id"
  end

  create_table "lead_visits", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "lead_id", null: false
    t.uuid "user_id"
    t.datetime "visited_at", null: false
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id"], name: "index_lead_visits_on_firm_id"
    t.index ["lead_id", "visited_at"], name: "index_lead_visits_on_lead_id_and_visited_at"
    t.index ["lead_id"], name: "index_lead_visits_on_lead_id"
    t.index ["user_id"], name: "index_lead_visits_on_user_id"
  end

  create_table "leads", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.string "code", null: false
    t.string "name"
    t.string "mobile", null: false
    t.string "alt_mobile"
    t.string "email"
    t.string "transaction_type", null: false
    t.uuid "property_type_id"
    t.bigint "budget_min"
    t.bigint "budget_max"
    t.date "possession_by"
    t.uuid "lead_source_id"
    t.string "source_detail"
    t.uuid "lead_status_id", null: false
    t.uuid "assigned_user_id"
    t.datetime "next_action_at"
    t.string "dead_reason"
    t.datetime "dead_at"
    t.datetime "booked_at"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "emi_loan_amount"
    t.decimal "emi_annual_rate", precision: 5, scale: 2
    t.integer "emi_tenure_years"
    t.datetime "emi_saved_at"
    t.string "open_identity"
    t.boolean "unqualified", default: false, null: false
    t.string "category", default: "residential", null: false
    t.decimal "area_min_value", precision: 14, scale: 4
    t.decimal "area_max_value", precision: 14, scale: 4
    t.string "area_unit", default: "sqft", null: false
    t.integer "area_min_sqft"
    t.integer "area_max_sqft"
    t.boolean "prefers_pre_leased", default: false, null: false
    t.string "near_label"
    t.string "near_address"
    t.decimal "near_lat", precision: 10, scale: 7
    t.decimal "near_lng", precision: 10, scale: 7
    t.string "near_place_id"
    t.datetime "visit_planned_at"
    t.jsonb "web_enquiry", default: {}, null: false
    t.index ["assigned_user_id"], name: "index_leads_on_assigned_user_id"
    t.index ["firm_id", "assigned_user_id"], name: "index_leads_on_firm_id_and_assigned_user_id"
    t.index ["firm_id", "booked_at", "created_at"], name: "index_leads_on_firm_id_and_booked_at", order: { booked_at: "DESC NULLS LAST", created_at: :desc }
    t.index ["firm_id", "code"], name: "index_leads_on_firm_id_and_code", unique: true
    t.index ["firm_id", "lead_status_id"], name: "index_leads_on_firm_id_and_lead_status_id"
    t.index ["firm_id", "next_action_at"], name: "index_leads_on_firm_id_and_next_action_at"
    t.index ["firm_id", "transaction_type", "category", "open_identity"], name: "index_leads_on_firm_type_category_open_identity", unique: true, where: "(open_identity IS NOT NULL)"
    t.index ["firm_id"], name: "index_leads_on_firm_id"
    t.index ["lead_source_id"], name: "index_leads_on_lead_source_id"
    t.index ["lead_status_id"], name: "index_leads_on_lead_status_id"
    t.index ["near_lat", "near_lng"], name: "index_leads_on_near_pin", where: "((near_lat IS NOT NULL) AND (near_lng IS NOT NULL))"
    t.index ["next_action_at"], name: "index_leads_on_next_action_at"
    t.index ["property_type_id"], name: "index_leads_on_property_type_id"
    t.check_constraint "area_max_sqft IS NULL OR area_min_sqft IS NULL OR area_max_sqft >= area_min_sqft", name: "leads_area_range_check"
    t.check_constraint "area_unit::text = ANY (ARRAY['sqft'::character varying::text, 'sqyd'::character varying::text, 'sqm'::character varying::text, 'guntha'::character varying::text, 'acre'::character varying::text, 'hectare'::character varying::text])", name: "leads_area_unit_check"
    t.check_constraint "budget_max IS NULL OR budget_min IS NULL OR budget_max >= budget_min", name: "leads_budget_range_check"
    t.check_constraint "category::text = ANY (ARRAY['residential'::character varying::text, 'commercial'::character varying::text, 'land'::character varying::text])", name: "leads_category_check"
    t.check_constraint "emi_annual_rate IS NULL OR emi_annual_rate >= 6::numeric AND emi_annual_rate <= 14::numeric", name: "leads_emi_annual_rate_check"
    t.check_constraint "emi_loan_amount IS NULL AND emi_annual_rate IS NULL AND emi_tenure_years IS NULL AND emi_saved_at IS NULL OR emi_loan_amount IS NOT NULL AND emi_annual_rate IS NOT NULL AND emi_tenure_years IS NOT NULL AND emi_saved_at IS NOT NULL", name: "leads_emi_all_or_nothing_check"
    t.check_constraint "emi_loan_amount IS NULL OR emi_loan_amount >= 500000 AND emi_loan_amount <= 50000000", name: "leads_emi_loan_amount_check"
    t.check_constraint "emi_tenure_years IS NULL OR emi_tenure_years >= 1 AND emi_tenure_years <= 30", name: "leads_emi_tenure_years_check"
    t.check_constraint "transaction_type::text = ANY (ARRAY['sale'::character varying::text, 'rent'::character varying::text])", name: "leads_transaction_type_check"
  end

  create_table "legal_acceptances", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "onboarding_application_id"
    t.uuid "firm_id"
    t.string "terms_version", null: false
    t.string "terms_sha256", null: false
    t.string "privacy_version", null: false
    t.string "privacy_sha256", null: false
    t.text "statement", null: false
    t.datetime "accepted_at", null: false
    t.string "ip"
    t.string "user_agent", limit: 300
    t.jsonb "evidence", default: {}, null: false
    t.string "pdf_sha256"
    t.datetime "pdf_generated_at"
    t.datetime "emailed_at"
    t.date "retain_until"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id"], name: "index_legal_acceptances_on_firm_id"
    t.index ["onboarding_application_id"], name: "index_legal_acceptances_on_onboarding_application_id"
    t.index ["retain_until"], name: "index_legal_acceptances_on_retain_until"
  end

  create_table "localities", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "city_id", null: false
    t.string "name", null: false
    t.string "pincode"
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "lat", precision: 10, scale: 7
    t.decimal "lng", precision: 10, scale: 7
    t.index ["city_id", "name"], name: "index_localities_on_city_id_and_name", unique: true
    t.index ["city_id"], name: "index_localities_on_city_id"
  end

  create_table "locality_neighbors", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "locality_id", null: false
    t.uuid "neighbor_locality_id", null: false
    t.integer "distance_m", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["locality_id", "neighbor_locality_id"], name: "index_locality_neighbors_on_pair", unique: true
    t.index ["locality_id"], name: "index_locality_neighbors_on_locality_id"
    t.index ["neighbor_locality_id"], name: "index_locality_neighbors_on_neighbor_locality_id"
  end

  create_table "marketplace_enquiries", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "project_share_link_id", null: false
    t.uuid "lead_id"
    t.string "enquiry_id", null: false
    t.string "outcome"
    t.datetime "submitted_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["enquiry_id"], name: "index_marketplace_enquiries_on_enquiry_id", unique: true
    t.index ["firm_id"], name: "index_marketplace_enquiries_on_firm_id"
    t.index ["lead_id"], name: "index_marketplace_enquiries_on_lead_id"
    t.index ["project_share_link_id"], name: "index_marketplace_enquiries_on_project_share_link_id"
  end

  create_table "match_digests", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.datetime "generated_at", null: false
    t.string "fingerprint", null: false
    t.jsonb "lead_items", default: [], null: false
    t.jsonb "listing_items", default: [], null: false
    t.boolean "notification_pending", default: false, null: false
    t.string "notified_fingerprint"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id"], name: "index_match_digests_on_firm_id", unique: true
    t.index ["generated_at"], name: "index_match_digests_on_generated_at"
    t.index ["notification_pending"], name: "index_match_digests_on_notification_pending", where: "notification_pending"
  end

  create_table "microsite_kits", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "project_id", null: false
    t.string "fingerprint", null: false
    t.string "status", default: "preparing", null: false
    t.text "error_message"
    t.date "prepared_on"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id", "project_id", "created_at"], name: "index_microsite_kits_on_firm_id_and_project_id_and_created_at"
    t.index ["firm_id"], name: "index_microsite_kits_on_firm_id"
    t.index ["project_id"], name: "index_microsite_kits_on_project_id"
  end

  create_table "nearby_matchings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "enabled_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "notification_dispatch_states", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "key", null: false
    t.datetime "last_dispatched_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_notification_dispatch_states_on_key", unique: true
  end

  create_table "notifications", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "user_id", null: false
    t.string "kind", null: false
    t.string "title", null: false
    t.text "body", null: false
    t.datetime "read_at"
    t.jsonb "data", default: {}, null: false
    t.string "dedupe_key", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id"], name: "index_notifications_on_firm_id"
    t.index ["user_id", "dedupe_key"], name: "index_notifications_on_user_id_and_dedupe_key", unique: true
    t.index ["user_id", "read_at"], name: "index_notifications_on_user_id_and_read_at"
    t.index ["user_id"], name: "index_notifications_on_user_id"
    t.check_constraint "kind::text = ANY (ARRAY['followup_due'::character varying::text, 'test'::character varying::text, 'training_published'::character varying::text, 'marketplace_enquiry'::character varying::text, 'inbound_enquiry'::character varying::text, 'facebook'::character varying::text, 'match_digest'::character varying::text, 'website_enquiry'::character varying::text, 'broker_report_received'::character varying::text, 'broker_report_reviewed'::character varying::text])", name: "notifications_kind_check"
  end

  create_table "onboarding_applications", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.string "reference", null: false
    t.string "status", default: "submitted", null: false
    t.string "applicant_name", null: false
    t.string "applicant_designation", null: false
    t.string "mobile", null: false
    t.string "whatsapp", null: false
    t.string "email", null: false
    t.datetime "mobile_verified_at", null: false
    t.datetime "whatsapp_verified_at"
    t.datetime "email_verified_at", null: false
    t.string "entity_type", null: false
    t.string "firm_name", null: false
    t.string "legal_name"
    t.string "pan"
    t.string "gst_number"
    t.string "team_size"
    t.boolean "rera_registered", null: false
    t.string "rera_number"
    t.date "rera_valid_till"
    t.datetime "rera_declared_at"
    t.string "address_line1", null: false
    t.string "address_line2"
    t.uuid "city_id", null: false
    t.uuid "locality_id", null: false
    t.string "pincode", null: false
    t.uuid "extra_locality_ids", default: [], null: false, array: true
    t.datetime "submitted_at", null: false
    t.string "submit_ip"
    t.string "submit_user_agent"
    t.string "created_ip"
    t.datetime "captcha_verified_at", null: false
    t.datetime "reviewed_at"
    t.uuid "reviewed_by_admin_id"
    t.text "rejection_reason"
    t.text "internal_notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((email)::text)", name: "index_onboarding_applications_one_submitted_email", unique: true, where: "((status)::text = 'submitted'::text)"
    t.index ["city_id"], name: "index_onboarding_applications_on_city_id"
    t.index ["firm_id"], name: "index_onboarding_applications_on_firm_id", unique: true
    t.index ["gst_number"], name: "index_onboarding_applications_on_gst_number"
    t.index ["locality_id"], name: "index_onboarding_applications_on_locality_id"
    t.index ["mobile"], name: "index_onboarding_applications_one_submitted_mobile", unique: true, where: "((status)::text = 'submitted'::text)"
    t.index ["pan"], name: "index_onboarding_applications_on_pan"
    t.index ["reference"], name: "index_onboarding_applications_on_reference", unique: true
    t.index ["rera_number"], name: "index_onboarding_applications_on_rera_number"
    t.index ["reviewed_by_admin_id"], name: "index_onboarding_applications_on_reviewed_by_admin_id"
    t.index ["status"], name: "index_onboarding_applications_on_status"
    t.check_constraint "entity_type::text = ANY (ARRAY['individual'::character varying::text, 'proprietorship'::character varying::text, 'partnership'::character varying::text, 'llp'::character varying::text, 'private_limited'::character varying::text, 'public_limited'::character varying::text, 'other'::character varying::text])", name: "onboarding_applications_entity_type_check"
    t.check_constraint "status::text = ANY (ARRAY['submitted'::character varying::text, 'rejected'::character varying::text, 'lapsed'::character varying::text])", name: "onboarding_applications_status_check"
    t.check_constraint "team_size IS NULL OR (team_size::text = ANY (ARRAY['just_me'::character varying::text, '2_5'::character varying::text, '6_20'::character varying::text, '21_plus'::character varying::text]))", name: "onboarding_applications_team_size_check"
  end

  create_table "one_time_codes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "purpose", null: false
    t.string "destination", null: false
    t.uuid "user_id"
    t.uuid "contact_channel_id"
    t.string "code_digest", null: false
    t.datetime "expires_at", null: false
    t.datetime "consumed_at"
    t.integer "attempts", default: 0, null: false
    t.integer "max_attempts", default: 5, null: false
    t.string "request_ip"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["contact_channel_id"], name: "index_one_time_codes_on_contact_channel_id"
    t.index ["expires_at"], name: "index_one_time_codes_on_expires_at"
    t.index ["purpose", "destination", "created_at"], name: "index_one_time_codes_on_purpose_and_destination_and_created_at"
    t.index ["user_id"], name: "index_one_time_codes_on_user_id"
    t.check_constraint "purpose::text = ANY (ARRAY['login'::character varying::text, 'verify_email'::character varying::text, 'verify_mobile'::character varying::text, 'verify_whatsapp'::character varying::text])", name: "one_time_codes_purpose_check"
  end

  create_table "ops_alert_marks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.datetime "last_reported_at"
    t.datetime "last_emailed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_ops_alert_marks_on_name", unique: true
  end

  create_table "personalised_creatives", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "project_creative_id", null: false
    t.string "fingerprint", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id", "project_creative_id", "fingerprint"], name: "index_personalised_creatives_on_firm_creative_fingerprint", unique: true
    t.index ["firm_id"], name: "index_personalised_creatives_on_firm_id"
    t.index ["project_creative_id"], name: "index_personalised_creatives_on_project_creative_id"
  end

  create_table "plans", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "code", null: false
    t.bigint "price", default: 0, null: false
    t.string "interval", default: "month", null: false
    t.integer "max_users"
    t.integer "max_devices", default: 3, null: false
    t.jsonb "features", default: {}, null: false
    t.boolean "active", default: true, null: false
    t.integer "sort_order", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_plans_on_code", unique: true
    t.check_constraint "\"interval\"::text = ANY (ARRAY['month'::character varying::text, 'year'::character varying::text])", name: "plans_interval_check"
    t.check_constraint "price >= 0", name: "plans_price_check"
  end

  create_table "project_creatives", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "project_id", null: false
    t.string "external_id", null: false
    t.string "title", null: false
    t.string "kind", null: false
    t.integer "position", default: 0, null: false
    t.string "registration_numbers", default: [], null: false, array: true
    t.string "checksum"
    t.integer "page_count"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.date "valid_until"
    t.string "video_url", limit: 2048
    t.string "video_provider"
    t.index ["project_id", "external_id"], name: "index_project_creatives_on_project_id_and_external_id", unique: true
    t.index ["project_id", "position"], name: "index_project_creatives_on_project_id_and_position"
    t.index ["project_id"], name: "index_project_creatives_on_project_id"
  end

  create_table "project_share_links", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "user_id", null: false
    t.uuid "project_id", null: false
    t.string "token", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id", "user_id", "project_id"], name: "index_project_share_links_on_firm_user_and_project", unique: true
    t.index ["firm_id"], name: "index_project_share_links_on_firm_id"
    t.index ["project_id"], name: "index_project_share_links_on_project_id"
    t.index ["token"], name: "index_project_share_links_on_token", unique: true
    t.index ["user_id"], name: "index_project_share_links_on_user_id"
  end

  create_table "project_typologies", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "project_id", null: false
    t.uuid "typology_id", null: false
    t.bigint "starting_price"
    t.integer "starting_carpet_sqft"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "label", limit: 60
    t.decimal "area_value", precision: 14, scale: 4
    t.string "area_unit", default: "sqft", null: false
    t.boolean "needs_review", default: false, null: false
    t.string "review_note", limit: 255
    t.index "project_id, typology_id, lower((COALESCE(label, ''::character varying))::text)", name: "index_project_typologies_on_project_typology_and_label", unique: true
    t.index ["project_id"], name: "index_project_typologies_on_project_id"
    t.index ["typology_id"], name: "index_project_typologies_on_typology_id"
    t.check_constraint "area_unit::text = ANY (ARRAY['sqft'::character varying::text, 'sqyd'::character varying::text, 'sqm'::character varying::text, 'guntha'::character varying::text, 'acre'::character varying::text, 'hectare'::character varying::text])", name: "project_typologies_area_unit_check"
  end

  create_table "projects", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id"
    t.string "name", null: false
    t.uuid "builder_id", null: false
    t.uuid "city_id", null: false
    t.uuid "locality_id"
    t.string "address"
    t.decimal "lat", precision: 10, scale: 7
    t.decimal "lng", precision: 10, scale: 7
    t.string "google_place_id"
    t.bigint "starting_budget", null: false
    t.date "possession_on"
    t.string "possession_label"
    t.string "rera_number"
    t.decimal "brokerage_percent", precision: 5, scale: 2
    t.string "promo_text"
    t.date "promo_ends_on"
    t.string "status", default: "active", null: false
    t.string "source", default: "own", null: false
    t.string "external_ref"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "rm_name"
    t.string "rm_contact"
    t.string "company_code"
    t.datetime "turbo_pushed_at"
    t.text "brochure_source_url"
    t.string "code", null: false
    t.string "portal_99acres_code"
    t.string "portal_magicbricks_code"
    t.string "portal_housing_code"
    t.string "slug"
    t.boolean "on_website", default: true, null: false
    t.boolean "pin_approximate", default: false, null: false
    t.jsonb "rera_registrations", default: [], null: false
    t.index "firm_id, lower((name)::text)", name: "index_projects_on_firm_catalog_lower_name", unique: true, where: "((source)::text = 'catalog'::text)"
    t.index "firm_id, lower((name)::text)", name: "index_projects_on_firm_own_lower_name", unique: true, where: "((source)::text = 'own'::text)"
    t.index "firm_id, lower((portal_99acres_code)::text)", name: "index_projects_firm_portal_99acres_code", unique: true, where: "((portal_99acres_code IS NOT NULL) AND (firm_id IS NOT NULL))"
    t.index "firm_id, lower((portal_housing_code)::text)", name: "index_projects_firm_portal_housing_code", unique: true, where: "((portal_housing_code IS NOT NULL) AND (firm_id IS NOT NULL))"
    t.index "firm_id, lower((portal_magicbricks_code)::text)", name: "index_projects_firm_portal_magicbricks_code", unique: true, where: "((portal_magicbricks_code IS NOT NULL) AND (firm_id IS NOT NULL))"
    t.index ["builder_id"], name: "index_projects_on_builder_id"
    t.index ["city_id", "lat", "lng"], name: "index_projects_on_city_and_pin", where: "((lat IS NOT NULL) AND (lng IS NOT NULL))"
    t.index ["city_id"], name: "index_projects_on_city_id"
    t.index ["code"], name: "index_projects_on_code", unique: true
    t.index ["external_ref"], name: "index_projects_on_global_catalog_external_ref", unique: true, where: "(((source)::text = 'catalog'::text) AND (firm_id IS NULL) AND (external_ref IS NOT NULL))"
    t.index ["firm_id", "builder_id"], name: "index_projects_on_firm_id_and_builder_id"
    t.index ["firm_id", "city_id"], name: "index_projects_on_firm_id_and_city_id"
    t.index ["firm_id", "slug"], name: "index_projects_on_firm_id_and_slug", unique: true, where: "((firm_id IS NOT NULL) AND (slug IS NOT NULL))"
    t.index ["firm_id", "source", "external_ref"], name: "index_projects_on_firm_source_and_external_ref", unique: true, where: "(external_ref IS NOT NULL)"
    t.index ["firm_id", "status"], name: "index_projects_on_firm_id_and_status"
    t.index ["firm_id"], name: "index_projects_on_firm_id"
    t.index ["lat", "lng"], name: "index_projects_on_pin", where: "((lat IS NOT NULL) AND (lng IS NOT NULL))"
    t.index ["locality_id"], name: "index_projects_on_locality_id"
    t.index ["name"], name: "index_projects_on_name_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["rera_number"], name: "index_projects_on_rera_number_trgm", opclass: :gin_trgm_ops, using: :gin
    t.check_constraint "code::text ~ '^P-[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{6}$'::text", name: "projects_code_format"
    t.check_constraint "firm_id IS NOT NULL OR source::text = 'catalog'::text", name: "projects_firm_required_unless_catalog"
    t.check_constraint "source::text = ANY (ARRAY['own'::character varying::text, 'catalog'::character varying::text])", name: "projects_source_check"
    t.check_constraint "starting_budget >= 0", name: "projects_starting_budget_check"
    t.check_constraint "status::text = ANY (ARRAY['active'::character varying::text, 'archived'::character varying::text])", name: "projects_status_check"
  end

  create_table "properties", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "typology_id", null: false
    t.string "listing_for", null: false
    t.string "floor_band"
    t.bigint "price", null: false
    t.integer "carpet_area_sqft"
    t.date "available_from"
    t.text "description"
    t.text "confidential_note"
    t.string "status", default: "available", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "created_by_user_id"
    t.boolean "listed_on_marketplace", default: true, null: false
    t.string "code", null: false
    t.string "portal_99acres_code"
    t.string "portal_magicbricks_code"
    t.string "portal_housing_code"
    t.string "slug", null: false
    t.boolean "on_website", default: true, null: false
    t.decimal "area_value", precision: 14, scale: 4
    t.string "area_unit", default: "sqft", null: false
    t.jsonb "details", default: {}, null: false
    t.boolean "pre_leased", default: false, null: false
    t.string "building_name", null: false
    t.uuid "city_id", null: false
    t.uuid "locality_id", null: false
    t.string "address"
    t.decimal "lat", precision: 10, scale: 7
    t.decimal "lng", precision: 10, scale: 7
    t.string "google_place_id"
    t.boolean "has_pool", default: false, null: false
    t.boolean "has_gym", default: false, null: false
    t.boolean "pin_approximate", default: false, null: false
    t.index "firm_id, lower((portal_99acres_code)::text)", name: "index_properties_firm_portal_99acres_code", unique: true, where: "(portal_99acres_code IS NOT NULL)"
    t.index "firm_id, lower((portal_housing_code)::text)", name: "index_properties_firm_portal_housing_code", unique: true, where: "(portal_housing_code IS NOT NULL)"
    t.index "firm_id, lower((portal_magicbricks_code)::text)", name: "index_properties_firm_portal_magicbricks_code", unique: true, where: "(portal_magicbricks_code IS NOT NULL)"
    t.index ["city_id", "lat", "lng"], name: "index_properties_on_city_and_pin", where: "((lat IS NOT NULL) AND (lng IS NOT NULL))"
    t.index ["code"], name: "index_properties_on_code", unique: true
    t.index ["created_by_user_id"], name: "index_properties_on_created_by_user_id"
    t.index ["firm_id", "listing_for"], name: "index_properties_on_firm_id_and_listing_for"
    t.index ["firm_id", "locality_id"], name: "index_properties_on_firm_id_and_locality_id"
    t.index ["firm_id", "slug"], name: "index_properties_on_firm_id_and_slug", unique: true
    t.index ["firm_id", "status"], name: "index_properties_on_firm_id_and_status"
    t.index ["firm_id"], name: "index_properties_on_firm_id"
    t.index ["lat", "lng"], name: "index_properties_on_pin", where: "((lat IS NOT NULL) AND (lng IS NOT NULL))"
    t.index ["listed_on_marketplace"], name: "index_properties_on_available_marketplace", where: "((listed_on_marketplace = true) AND ((status)::text = 'available'::text))"
    t.index ["locality_id"], name: "index_properties_on_locality_id"
    t.index ["typology_id"], name: "index_properties_on_typology_id"
    t.check_constraint "area_unit::text = ANY (ARRAY['sqft'::character varying::text, 'sqyd'::character varying::text, 'sqm'::character varying::text, 'guntha'::character varying::text, 'acre'::character varying::text, 'hectare'::character varying::text])", name: "properties_area_unit_check"
    t.check_constraint "code::text ~ '^H-[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{6}$'::text", name: "properties_code_format"
    t.check_constraint "floor_band IS NULL OR (floor_band::text = ANY (ARRAY['lower'::character varying::text, 'middle'::character varying::text, 'higher'::character varying::text]))", name: "properties_floor_band_check"
    t.check_constraint "listing_for::text = ANY (ARRAY['sale'::character varying::text, 'rent'::character varying::text])", name: "properties_listing_for_check"
    t.check_constraint "price >= 0", name: "properties_price_check"
    t.check_constraint "status::text = ANY (ARRAY['available'::character varying::text, 'booked'::character varying::text, 'sold_out'::character varying::text])", name: "properties_status_check"
  end

  create_table "property_types", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "code", null: false
    t.integer "sort_order", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_property_types_on_code", unique: true
  end

  create_table "prospect_followups", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "prospect_id", null: false
    t.uuid "user_id"
    t.boolean "connected", null: false
    t.text "notes", null: false
    t.datetime "next_action_at"
    t.string "outcome", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id"], name: "index_prospect_followups_on_firm_id"
    t.index ["prospect_id", "created_at"], name: "index_prospect_followups_on_prospect_id_and_created_at"
    t.index ["prospect_id"], name: "index_prospect_followups_on_prospect_id"
    t.index ["user_id"], name: "index_prospect_followups_on_user_id"
    t.check_constraint "outcome::text = ANY (ARRAY['retry'::character varying::text, 'not_sure'::character varying::text, 'interested'::character varying::text, 'not_interested'::character varying::text])", name: "prospect_followups_outcome_check"
  end

  create_table "prospects", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.string "name"
    t.string "mobile", null: false
    t.text "comment"
    t.string "status", default: "new", null: false
    t.uuid "project_id"
    t.uuid "property_id"
    t.uuid "lead_id"
    t.uuid "created_by_id"
    t.datetime "next_action_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "regexp_replace((mobile)::text, '\\D'::text, ''::text, 'g'::text) gin_trgm_ops", name: "index_prospects_on_mobile_digits_trgm", using: :gin
    t.index ["created_by_id"], name: "index_prospects_on_created_by_id"
    t.index ["firm_id", "created_at"], name: "index_prospects_on_firm_id_and_created_at"
    t.index ["firm_id", "mobile"], name: "index_prospects_on_firm_id_and_mobile", unique: true
    t.index ["firm_id", "next_action_at"], name: "index_prospects_on_firm_id_and_next_action_at"
    t.index ["firm_id", "status"], name: "index_prospects_on_firm_id_and_status"
    t.index ["firm_id"], name: "index_prospects_on_firm_id"
    t.index ["lead_id"], name: "index_prospects_on_lead_id", unique: true
    t.index ["name"], name: "index_prospects_on_name_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["project_id"], name: "index_prospects_on_project_id"
    t.index ["property_id"], name: "index_prospects_on_property_id"
    t.check_constraint "mobile::text ~ '^\\+91[6-9][0-9]{9}$'::text", name: "prospects_mobile_check"
    t.check_constraint "project_id IS NULL OR property_id IS NULL", name: "prospects_one_inventory_check"
    t.check_constraint "status::text = ANY (ARRAY['new'::character varying::text, 'following'::character varying::text, 'interested'::character varying::text, 'not_interested'::character varying::text])", name: "prospects_status_check"
  end

  create_table "push_subscriptions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "user_id", null: false
    t.uuid "auth_session_id", null: false
    t.text "endpoint", null: false
    t.text "p256dh", null: false
    t.text "auth_key", null: false
    t.string "content_encoding", default: "aes128gcm", null: false
    t.string "user_agent"
    t.datetime "last_success_at"
    t.integer "failure_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["auth_session_id"], name: "index_push_subscriptions_on_auth_session_id"
    t.index ["endpoint"], name: "index_push_subscriptions_on_endpoint", unique: true
    t.index ["firm_id"], name: "index_push_subscriptions_on_firm_id"
    t.index ["user_id"], name: "index_push_subscriptions_on_user_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.text "error"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "queue_name", null: false
    t.string "class_name", null: false
    t.text "arguments"
    t.integer "priority", default: 0, null: false
    t.string "active_job_id"
    t.datetime "scheduled_at"
    t.datetime "finished_at"
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "subscriptions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "plan_id", null: false
    t.string "status", default: "active", null: false
    t.date "current_period_start", null: false
    t.date "current_period_end", null: false
    t.bigint "amount", default: 0, null: false
    t.datetime "trial_ends_at"
    t.datetime "cancelled_at"
    t.string "cancel_reason"
    t.uuid "created_by_admin_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_admin_id"], name: "index_subscriptions_on_created_by_admin_id"
    t.index ["firm_id"], name: "index_subscriptions_on_firm_id"
    t.index ["firm_id"], name: "index_subscriptions_one_live_per_firm", unique: true, where: "((status)::text = ANY (ARRAY[('trialing'::character varying)::text, ('active'::character varying)::text]))"
    t.index ["plan_id"], name: "index_subscriptions_on_plan_id"
    t.index ["status", "current_period_end"], name: "index_subscriptions_on_status_and_current_period_end"
    t.check_constraint "current_period_end >= current_period_start", name: "subscriptions_period_check"
    t.check_constraint "status::text = ANY (ARRAY['trialing'::character varying::text, 'active'::character varying::text, 'past_due'::character varying::text, 'lapsed'::character varying::text, 'cancelled'::character varying::text])", name: "subscriptions_status_check"
  end

  create_table "training_notes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "user_id", null: false
    t.uuid "training_id", null: false
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id"], name: "index_training_notes_on_firm_id"
    t.index ["training_id"], name: "index_training_notes_on_training_id"
    t.index ["user_id", "training_id"], name: "index_training_notes_on_user_id_and_training_id", unique: true
    t.index ["user_id"], name: "index_training_notes_on_user_id"
  end

  create_table "trainings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "title", null: false
    t.text "description", null: false
    t.text "intro_text", null: false
    t.text "instructions_text"
    t.string "language", default: "hinglish", null: false
    t.string "status", default: "draft", null: false
    t.date "valid_upto"
    t.string "podcast_url"
    t.integer "podcast_duration_seconds"
    t.uuid "created_by_admin_user_id"
    t.datetime "published_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_admin_user_id"], name: "index_trainings_on_created_by_admin_user_id"
    t.index ["language"], name: "index_trainings_on_language"
    t.index ["status", "published_at"], name: "index_trainings_on_status_and_published_at", order: { published_at: :desc }
    t.check_constraint "language::text = ANY (ARRAY['hinglish'::character varying::text, 'en'::character varying::text, 'mr'::character varying::text])", name: "trainings_language_check"
    t.check_constraint "podcast_duration_seconds IS NULL OR podcast_duration_seconds > 0", name: "trainings_podcast_duration_check"
    t.check_constraint "status::text = ANY (ARRAY['draft'::character varying::text, 'active'::character varying::text, 'archived'::character varying::text])", name: "trainings_status_check"
  end

  create_table "typologies", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "code", null: false
    t.decimal "bedrooms", precision: 3, scale: 1
    t.integer "sort_order", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "category", default: "residential", null: false
    t.boolean "needs_review", default: false, null: false
    t.datetime "category_confirmed_at"
    t.uuid "merged_into_id"
    t.index ["category", "sort_order"], name: "index_typologies_on_category_and_sort_order"
    t.index ["code"], name: "index_typologies_on_code", unique: true
    t.index ["merged_into_id"], name: "index_typologies_on_merged_into_id"
    t.check_constraint "category::text = ANY (ARRAY['residential'::character varying::text, 'commercial'::character varying::text, 'land'::character varying::text])", name: "typologies_category_check"
  end

  create_table "user_managers", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.uuid "user_id", null: false
    t.uuid "manager_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["firm_id", "manager_id"], name: "index_user_managers_on_firm_and_manager"
    t.index ["firm_id"], name: "index_user_managers_on_firm_id"
    t.index ["manager_id"], name: "index_user_managers_on_manager_id"
    t.index ["user_id", "manager_id"], name: "index_user_managers_on_user_and_manager", unique: true
    t.index ["user_id"], name: "index_user_managers_on_user_id"
    t.check_constraint "user_id <> manager_id", name: "user_managers_no_self"
  end

  create_table "users", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "firm_id", null: false
    t.string "name", null: false
    t.string "email"
    t.string "mobile", null: false
    t.string "role", default: "agent", null: false
    t.string "status", default: "active", null: false
    t.string "rera_number"
    t.string "notification_mode", default: "all", null: false
    t.datetime "last_seen_at"
    t.integer "failed_otp_attempts", default: 0, null: false
    t.datetime "otp_locked_until"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_users_on_email", unique: true, where: "(email IS NOT NULL)"
    t.index ["firm_id", "status"], name: "index_users_on_firm_id_and_status"
    t.index ["firm_id"], name: "index_users_on_firm_id"
    t.index ["firm_id"], name: "index_users_one_super_admin_per_firm", unique: true, where: "((role)::text = 'super_admin'::text)"
    t.index ["mobile"], name: "index_users_on_mobile", unique: true
    t.check_constraint "role::text = ANY (ARRAY['super_admin'::character varying::text, 'manager'::character varying::text, 'agent'::character varying::text])", name: "users_role_check"
    t.check_constraint "status::text = ANY (ARRAY['active'::character varying::text, 'disabled'::character varying::text])", name: "users_status_check"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "admin_sessions", "admin_users"
  add_foreign_key "audit_events", "firms"
  add_foreign_key "auth_sessions", "firms"
  add_foreign_key "auth_sessions", "users"
  add_foreign_key "booking_documents", "bookings"
  add_foreign_key "booking_documents", "firms"
  add_foreign_key "booking_documents", "users", column: "uploaded_by_user_id", on_delete: :nullify
  add_foreign_key "bookings", "firms"
  add_foreign_key "bookings", "leads"
  add_foreign_key "bookings", "project_typologies", on_delete: :nullify
  add_foreign_key "bookings", "projects"
  add_foreign_key "bookings", "properties", on_delete: :nullify
  add_foreign_key "bookings", "typologies"
  add_foreign_key "bookings", "users", column: "created_by_user_id", on_delete: :nullify
  add_foreign_key "broker_reports", "admin_users", column: "reviewed_by_admin_id"
  add_foreign_key "broker_reports", "broker_warnings", on_delete: :nullify
  add_foreign_key "broker_reports", "firms"
  add_foreign_key "broker_reports", "firms", column: "reported_firm_id"
  add_foreign_key "broker_reports", "properties", on_delete: :nullify
  add_foreign_key "broker_reports", "users", column: "reporter_user_id"
  add_foreign_key "broker_warnings", "admin_users"
  add_foreign_key "broker_warnings", "admin_users", column: "withdrawn_by_admin_id"
  add_foreign_key "broker_warnings", "firms"
  add_foreign_key "builders", "firms"
  add_foreign_key "collections", "bookings"
  add_foreign_key "collections", "firms"
  add_foreign_key "collections", "invoices"
  add_foreign_key "configuration_aliases", "admin_users", column: "created_by_admin_id"
  add_foreign_key "configuration_aliases", "typologies"
  add_foreign_key "contact_channels", "firms"
  add_foreign_key "contact_channels", "users", column: "verified_by_user_id"
  add_foreign_key "facebook_connections", "firms"
  add_foreign_key "facebook_connections", "users", column: "connected_by_user_id", on_delete: :cascade
  add_foreign_key "facebook_import_alert_states", "firms"
  add_foreign_key "facebook_lead_forms", "facebook_pages", on_delete: :cascade
  add_foreign_key "facebook_lead_forms", "firms"
  add_foreign_key "facebook_lead_forms", "lead_sources", on_delete: :nullify
  add_foreign_key "facebook_lead_forms", "projects", on_delete: :nullify
  add_foreign_key "facebook_lead_forms", "properties", on_delete: :nullify
  add_foreign_key "facebook_lead_forms", "users", column: "assigned_user_id", on_delete: :nullify
  add_foreign_key "facebook_lead_imports", "facebook_lead_forms", on_delete: :nullify
  add_foreign_key "facebook_lead_imports", "facebook_pages", on_delete: :cascade
  add_foreign_key "facebook_lead_imports", "firms"
  add_foreign_key "facebook_lead_imports", "leads", on_delete: :nullify
  add_foreign_key "facebook_oauth_attempts", "firms", on_delete: :cascade
  add_foreign_key "facebook_oauth_attempts", "users", on_delete: :cascade
  add_foreign_key "facebook_pages", "facebook_connections", on_delete: :cascade
  add_foreign_key "facebook_pages", "firms"
  add_foreign_key "firm_bank_accounts", "firms"
  add_foreign_key "firm_blocks", "firms"
  add_foreign_key "firm_blocks", "firms", column: "blocked_firm_id"
  add_foreign_key "firm_blocks", "users", column: "created_by_user_id"
  add_foreign_key "firm_localities", "firms"
  add_foreign_key "firm_localities", "localities"
  add_foreign_key "firms", "cities"
  add_foreign_key "firms", "localities"
  add_foreign_key "hidden_listings", "firms"
  add_foreign_key "hidden_listings", "properties"
  add_foreign_key "hidden_listings", "users", column: "created_by_user_id"
  add_foreign_key "inbound_credentials", "firms"
  add_foreign_key "inbound_enquiries", "firms"
  add_foreign_key "inbound_enquiries", "leads"
  add_foreign_key "invoices", "bookings"
  add_foreign_key "invoices", "firms"
  add_foreign_key "lead_activities", "firms"
  add_foreign_key "lead_activities", "leads"
  add_foreign_key "lead_activities", "users", on_delete: :nullify
  add_foreign_key "lead_followups", "firms"
  add_foreign_key "lead_followups", "leads"
  add_foreign_key "lead_followups", "users", on_delete: :nullify
  add_foreign_key "lead_localities", "leads"
  add_foreign_key "lead_localities", "localities"
  add_foreign_key "lead_projects", "firms"
  add_foreign_key "lead_projects", "leads"
  add_foreign_key "lead_projects", "projects"
  add_foreign_key "lead_properties", "firms"
  add_foreign_key "lead_properties", "leads"
  add_foreign_key "lead_properties", "properties"
  add_foreign_key "lead_status_changes", "firms"
  add_foreign_key "lead_status_changes", "lead_statuses", column: "from_status_id"
  add_foreign_key "lead_status_changes", "lead_statuses", column: "to_status_id"
  add_foreign_key "lead_status_changes", "leads"
  add_foreign_key "lead_status_changes", "users", on_delete: :nullify
  add_foreign_key "lead_typologies", "leads"
  add_foreign_key "lead_typologies", "typologies"
  add_foreign_key "lead_visit_passes", "firms"
  add_foreign_key "lead_visit_passes", "leads"
  add_foreign_key "lead_visit_passes", "projects"
  add_foreign_key "lead_visit_passes", "users"
  add_foreign_key "lead_visit_projects", "firms"
  add_foreign_key "lead_visit_projects", "lead_visits", on_delete: :restrict
  add_foreign_key "lead_visit_projects", "projects", on_delete: :restrict
  add_foreign_key "lead_visit_properties", "firms"
  add_foreign_key "lead_visit_properties", "lead_visits", on_delete: :restrict
  add_foreign_key "lead_visit_properties", "properties", on_delete: :restrict
  add_foreign_key "lead_visits", "firms"
  add_foreign_key "lead_visits", "leads", on_delete: :restrict
  add_foreign_key "lead_visits", "users", on_delete: :nullify
  add_foreign_key "leads", "firms"
  add_foreign_key "leads", "lead_sources"
  add_foreign_key "leads", "lead_statuses"
  add_foreign_key "leads", "property_types"
  add_foreign_key "leads", "users", column: "assigned_user_id", on_delete: :nullify
  add_foreign_key "legal_acceptances", "firms", on_delete: :nullify
  add_foreign_key "legal_acceptances", "onboarding_applications", on_delete: :nullify
  add_foreign_key "localities", "cities"
  add_foreign_key "locality_neighbors", "localities"
  add_foreign_key "locality_neighbors", "localities", column: "neighbor_locality_id"
  add_foreign_key "marketplace_enquiries", "firms"
  add_foreign_key "marketplace_enquiries", "leads"
  add_foreign_key "marketplace_enquiries", "project_share_links"
  add_foreign_key "match_digests", "firms"
  add_foreign_key "microsite_kits", "firms"
  add_foreign_key "microsite_kits", "projects"
  add_foreign_key "notifications", "firms"
  add_foreign_key "notifications", "users", on_delete: :cascade
  add_foreign_key "onboarding_applications", "admin_users", column: "reviewed_by_admin_id"
  add_foreign_key "onboarding_applications", "cities"
  add_foreign_key "onboarding_applications", "firms", on_delete: :restrict
  add_foreign_key "onboarding_applications", "localities"
  add_foreign_key "one_time_codes", "contact_channels"
  add_foreign_key "one_time_codes", "users"
  add_foreign_key "personalised_creatives", "firms"
  add_foreign_key "personalised_creatives", "project_creatives"
  add_foreign_key "project_creatives", "projects"
  add_foreign_key "project_share_links", "firms"
  add_foreign_key "project_share_links", "projects"
  add_foreign_key "project_share_links", "users"
  add_foreign_key "project_typologies", "projects"
  add_foreign_key "project_typologies", "typologies"
  add_foreign_key "projects", "builders"
  add_foreign_key "projects", "cities"
  add_foreign_key "projects", "firms"
  add_foreign_key "projects", "localities"
  add_foreign_key "properties", "cities"
  add_foreign_key "properties", "firms"
  add_foreign_key "properties", "localities"
  add_foreign_key "properties", "typologies"
  add_foreign_key "properties", "users", column: "created_by_user_id", on_delete: :nullify
  add_foreign_key "prospect_followups", "firms"
  add_foreign_key "prospect_followups", "prospects", on_delete: :cascade
  add_foreign_key "prospect_followups", "users", on_delete: :nullify
  add_foreign_key "prospects", "firms"
  add_foreign_key "prospects", "leads", on_delete: :nullify
  add_foreign_key "prospects", "projects"
  add_foreign_key "prospects", "properties"
  add_foreign_key "prospects", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "push_subscriptions", "auth_sessions", on_delete: :cascade
  add_foreign_key "push_subscriptions", "firms"
  add_foreign_key "push_subscriptions", "users", on_delete: :cascade
  add_foreign_key "subscriptions", "admin_users", column: "created_by_admin_id"
  add_foreign_key "subscriptions", "firms"
  add_foreign_key "subscriptions", "plans"
  add_foreign_key "training_notes", "firms"
  add_foreign_key "training_notes", "trainings", on_delete: :cascade
  add_foreign_key "training_notes", "users", on_delete: :cascade
  add_foreign_key "trainings", "admin_users", column: "created_by_admin_user_id", on_delete: :nullify
  add_foreign_key "typologies", "typologies", column: "merged_into_id"
  add_foreign_key "user_managers", "firms", on_delete: :cascade
  add_foreign_key "user_managers", "users", column: "manager_id", on_delete: :cascade
  add_foreign_key "user_managers", "users", on_delete: :cascade
  add_foreign_key "users", "firms"
end
