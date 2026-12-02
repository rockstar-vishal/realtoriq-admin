# frozen_string_literal: true

# Ops review of broker reports: warnings, and a 30-day moderation suspension
# that lifts itself. Manual suspensions stay manual and never auto-lift.
class AddBrokerModerationOps < ActiveRecord::Migration[8.0]
  def up
    create_table :broker_warnings, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
      t.references :firm, null: false, foreign_key: true, type: :uuid
      t.references :admin_user, null: false, foreign_key: true, type: :uuid
      t.text :message, null: false
      t.integer :sequence, null: false
      t.boolean :suspends, null: false, default: false
      t.datetime :withdrawn_at
      t.references :withdrawn_by_admin, foreign_key: { to_table: :admin_users }, type: :uuid
      t.text :withdraw_note
      t.timestamps
    end
    add_index :broker_warnings, %i[firm_id created_at]
    add_check_constraint :broker_warnings, "sequence BETWEEN 1 AND 3", name: "broker_warnings_sequence_check"

    add_foreign_key :broker_reports, :broker_warnings, on_delete: :nullify
    add_index :broker_reports, :broker_warning_id

    add_column :firms, :suspended_until, :datetime
    add_column :firms, :suspension_kind, :string
    add_column :firms, :warnings_reset_at, :datetime
    add_check_constraint :firms,
      "suspension_kind IS NULL OR suspension_kind IN ('manual', 'moderation')",
      name: "firms_suspension_kind_check"
    add_index :firms, :suspended_until,
      where: "suspension_kind = 'moderation' AND status = 'suspended'",
      name: "index_firms_on_moderation_suspensions"

    execute <<~SQL.squish
      UPDATE firms
      SET suspension_kind = 'manual'
      WHERE status = 'suspended' AND suspension_kind IS NULL
    SQL
  end

  def down
    remove_index :firms, name: "index_firms_on_moderation_suspensions"
    remove_check_constraint :firms, name: "firms_suspension_kind_check"
    remove_column :firms, :warnings_reset_at
    remove_column :firms, :suspension_kind
    remove_column :firms, :suspended_until

    remove_foreign_key :broker_reports, :broker_warnings
    remove_index :broker_reports, :broker_warning_id

    drop_table :broker_warnings
  end
end
