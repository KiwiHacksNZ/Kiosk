class CreateStaffKeys < ActiveRecord::Migration[8.1]
  def change
    create_table :staff_keys, id: :uuid do |t|
      t.string :name, null: false
      # Only for this group's kiosks. Empty means every kiosk.
      t.references :group, type: :uuid, foreign_key: { on_delete: :cascade }
      # The private half goes into the file and is never kept.
      t.text :public_key
      t.datetime :exported_at
      t.datetime :expires_at
      t.datetime :last_used_at
      t.timestamps
      t.index "lower(name)", unique: true
    end

    # Set by a kiosk on what it reports, so that sending twice records once.
    add_column :audit_events, :device_event_id, :uuid
    add_index :audit_events, :device_event_id, unique: true
  end
end
