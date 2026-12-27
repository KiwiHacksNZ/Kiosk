class CreateKioskTables < ActiveRecord::Migration[8.1]
  def change
    enable_extension "pgcrypto"

    create_table :users, id: :uuid do |t|
      t.string :uid, null: false, index: { unique: true }
      t.string :email, null: false
      t.string :name
      t.string :role, null: false, default: "none"
      t.datetime :last_signed_in_at
      t.timestamps
    end

    create_table :groups, id: :uuid do |t|
      t.string :name, null: false
      t.jsonb :settings, null: false, default: {}
      t.timestamps
      t.index "lower(name)", unique: true
    end

    create_table :memberships, id: :uuid do |t|
      t.references :user, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.references :group, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.string :role, null: false
      t.timestamps
      t.index [ :user_id, :group_id ], unique: true
    end

    create_table :global_settings, id: :uuid do |t|
      t.jsonb :settings, null: false, default: {}
      t.timestamps
    end

    create_table :screens, id: :uuid do |t|
      t.string :name, null: false
      t.string :kind, null: false, default: "message"
      t.string :title
      t.text :body
      t.string :url
      t.string :background, null: false, default: "#eae6e2"
      t.string :foreground, null: false, default: "#132f1e"
      t.string :built_in
      t.timestamps
      t.index :built_in, unique: true
    end

    create_table :quick_links, id: :uuid do |t|
      t.string :name, null: false
      t.string :url, null: false
      t.string :allowed_urls, array: true, null: false, default: []
      t.string :color, null: false, default: "#76b070"
      t.integer :position, null: false, default: 0
      t.timestamps
    end

    create_table :kiosks, id: :uuid do |t|
      t.string :name, null: false
      t.references :group, type: :uuid, foreign_key: { on_delete: :nullify }
      t.jsonb :settings, null: false, default: {}
      t.string :mode, null: false, default: "active"
      t.datetime :mode_changed_at

      t.string :pairing_code
      t.datetime :pairing_code_expires_at
      t.string :device_token_digest
      t.datetime :enrolled_at

      # What the device last told us, as opposed to what we asked of it.
      t.datetime :connected_at
      t.datetime :last_seen_at
      t.string :applied_mode
      t.string :applied_revision
      t.string :shutdown_reason
      t.jsonb :telemetry, null: false, default: {}
      t.jsonb :hardware, null: false, default: {}
      t.timestamps
      t.index "lower(name)", unique: true
      t.index :pairing_code, unique: true
      t.index :device_token_digest, unique: true
    end

    create_table :commands, id: :uuid do |t|
      t.references :kiosk, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, type: :uuid, foreign_key: { on_delete: :nullify }
      t.string :kind, null: false
      t.string :status, null: false, default: "pending"
      t.text :output
      t.datetime :expires_at, null: false
      t.datetime :finished_at
      t.timestamps
      t.index [ :kiosk_id, :created_at ]
    end

    create_table :captures, id: :uuid do |t|
      t.references :kiosk, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.string :quality, null: false
      t.binary :image, null: false
      t.datetime :created_at, null: false
      t.index [ :kiosk_id, :quality, :created_at ]
    end

    create_table :audit_events, id: :uuid do |t|
      t.references :user, type: :uuid, foreign_key: { on_delete: :nullify }
      t.references :kiosk, type: :uuid, foreign_key: { on_delete: :nullify }
      t.references :group, type: :uuid, foreign_key: { on_delete: :nullify }
      t.string :actor_name
      t.string :subject_name
      t.string :action, null: false
      t.jsonb :details, null: false, default: {}
      t.datetime :created_at, null: false, index: true
    end
  end
end
