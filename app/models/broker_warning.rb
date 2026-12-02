# frozen_string_literal: true

# A warning ops sent to a firm. Only the last 12 months count, and a
# moderation suspension resets that window. Withdrawn rows stay for the record.
class BrokerWarning < ApplicationRecord
  include FirmScoped

  belongs_to :admin_user
  belongs_to :withdrawn_by_admin, class_name: "AdminUser", optional: true
  has_many :broker_reports, -> { unscope(where: :firm_id) }, dependent: :nullify

  validates :message, presence: true
  validates :sequence, inclusion: { in: 1..3 }

  def withdrawn? = withdrawn_at.present?
end
