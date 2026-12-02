# frozen_string_literal: true

# Firm-against-firm blocks, per-listing hides, and broker reports.
# broker_warning_id is a bare uuid until BM2 adds the warnings table.
class CreateBrokerModeration < ActiveRecord::Migration[8.0]
  KINDS_NEXT = "kind IN ('followup_due', 'test', 'training_published', 'marketplace_enquiry', " \
    "'inbound_enquiry', 'facebook', 'match_digest', 'website_enquiry', " \
    "'broker_report_received', 'broker_report_reviewed')"
  KINDS_BEFORE = "kind IN ('followup_due', 'test', 'training_published', 'marketplace_enquiry', " \
    "'inbound_enquiry', 'facebook', 'match_digest', 'website_enquiry')"
  REASONS = "reason IN ('spam_listings', 'fake_or_wrong_details', 'duplicate_listings', " \
    "'abusive_behaviour', 'other')"
  STATUSES = "status IN ('new', 'in_review', 'warned', 'dismissed')"

  def up
    create_table :firm_blocks, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
      t.references :firm, null: false, foreign_key: true, type: :uuid, index: false
      t.references :blocked_firm, null: false, foreign_key: { to_table: :firms }, type: :uuid
      t.references :created_by_user, null: false, foreign_key: { to_table: :users }, type: :uuid
      t.timestamps
    end
    add_index :firm_blocks, %i[firm_id blocked_firm_id], unique: true
    add_check_constraint :firm_blocks, "firm_id <> blocked_firm_id", name: "firm_blocks_not_self"

    create_table :hidden_listings, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
      t.references :firm, null: false, foreign_key: true, type: :uuid
      t.references :property, null: false, foreign_key: true, type: :uuid
      t.references :created_by_user, null: false, foreign_key: { to_table: :users }, type: :uuid
      t.timestamps
    end
    add_index :hidden_listings, %i[firm_id property_id], unique: true

    create_table :broker_reports, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
      t.references :firm, null: false, foreign_key: true, type: :uuid, index: false
      t.references :reporter_user, null: false, foreign_key: { to_table: :users }, type: :uuid
      t.references :reported_firm, null: false, foreign_key: { to_table: :firms }, type: :uuid, index: false
      t.references :property, foreign_key: { on_delete: :nullify }, type: :uuid
      t.string :reason, null: false
      t.text :body, null: false
      t.boolean :also_blocked, null: false, default: false
      t.string :status, null: false, default: "new"
      t.references :reviewed_by_admin, foreign_key: { to_table: :admin_users }, type: :uuid
      t.datetime :reviewed_at
      t.text :resolution_note
      t.uuid :broker_warning_id
      t.timestamps
    end
    add_index :broker_reports, %i[reported_firm_id status]
    add_index :broker_reports, %i[firm_id created_at]
    add_check_constraint :broker_reports, REASONS, name: "broker_reports_reason_check"
    add_check_constraint :broker_reports, STATUSES, name: "broker_reports_status_check"
    add_check_constraint :broker_reports, "firm_id <> reported_firm_id", name: "broker_reports_not_self"

    remove_check_constraint :notifications, name: "notifications_kind_check"
    add_check_constraint :notifications, KINDS_NEXT, name: "notifications_kind_check"
  end

  def down
    remove_check_constraint :notifications, name: "notifications_kind_check"
    add_check_constraint :notifications, KINDS_BEFORE, name: "notifications_kind_check"

    drop_table :broker_reports
    drop_table :hidden_listings
    drop_table :firm_blocks
  end
end
