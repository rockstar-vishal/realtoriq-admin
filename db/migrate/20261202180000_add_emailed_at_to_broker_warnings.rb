# frozen_string_literal: true

# Set when the warning or suspension email is queued. Null means ops had no
# address, so the Moderation tab can say the firm was not emailed.
class AddEmailedAtToBrokerWarnings < ActiveRecord::Migration[8.0]
  def change
    add_column :broker_warnings, :emailed_at, :datetime
  end
end
