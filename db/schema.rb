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

ActiveRecord::Schema[8.1].define(version: 2026_12_29_000001) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pgcrypto"

  create_table "audit_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id"
    t.uuid "kiosk_id"
    t.uuid "group_id"
    t.string "actor_name"
    t.string "subject_name"
    t.string "action", null: false
    t.jsonb "details", default: {}, null: false
    t.datetime "created_at", null: false
    t.uuid "device_event_id"
    t.index ["created_at"], name: "index_audit_events_on_created_at"
    t.index ["device_event_id"], name: "index_audit_events_on_device_event_id", unique: true
    t.index ["group_id"], name: "index_audit_events_on_group_id"
    t.index ["kiosk_id"], name: "index_audit_events_on_kiosk_id"
    t.index ["user_id"], name: "index_audit_events_on_user_id"
  end

  create_table "captures", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "kiosk_id", null: false
    t.string "quality", null: false
    t.binary "image", null: false
    t.datetime "created_at", null: false
    t.index ["kiosk_id", "quality", "created_at"], name: "index_captures_on_kiosk_id_and_quality_and_created_at"
    t.index ["kiosk_id"], name: "index_captures_on_kiosk_id"
  end

  create_table "commands", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "kiosk_id", null: false
    t.uuid "user_id"
    t.string "kind", null: false
    t.string "status", default: "pending", null: false
    t.text "output"
    t.datetime "expires_at", null: false
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "staff_key_id"
    t.string "drive"
    t.index ["kiosk_id", "created_at"], name: "index_commands_on_kiosk_id_and_created_at"
    t.index ["kiosk_id"], name: "index_commands_on_kiosk_id"
    t.index ["staff_key_id"], name: "index_commands_on_staff_key_id"
    t.index ["user_id"], name: "index_commands_on_user_id"
  end

  create_table "global_settings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.jsonb "settings", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "groups", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.jsonb "settings", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "preset_id"
    t.index "lower((name)::text)", name: "index_groups_on_lower_name", unique: true
    t.index ["preset_id"], name: "index_groups_on_preset_id"
  end

  create_table "kiosks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.uuid "group_id"
    t.jsonb "settings", default: {}, null: false
    t.string "mode", default: "active", null: false
    t.datetime "mode_changed_at"
    t.string "pairing_code"
    t.datetime "pairing_code_expires_at"
    t.string "device_token_digest"
    t.datetime "enrolled_at"
    t.datetime "connected_at"
    t.datetime "last_seen_at"
    t.string "applied_mode"
    t.string "applied_revision"
    t.string "shutdown_reason"
    t.jsonb "telemetry", default: {}, null: false
    t.jsonb "hardware", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "preset_id"
    t.index "lower((name)::text)", name: "index_kiosks_on_lower_name", unique: true
    t.index ["device_token_digest"], name: "index_kiosks_on_device_token_digest", unique: true
    t.index ["group_id"], name: "index_kiosks_on_group_id"
    t.index ["pairing_code"], name: "index_kiosks_on_pairing_code", unique: true
    t.index ["preset_id"], name: "index_kiosks_on_preset_id"
  end

  create_table "memberships", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.uuid "group_id", null: false
    t.string "role", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["group_id"], name: "index_memberships_on_group_id"
    t.index ["user_id", "group_id"], name: "index_memberships_on_user_id_and_group_id", unique: true
    t.index ["user_id"], name: "index_memberships_on_user_id"
  end

  create_table "presets", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "color", default: "#76b070", null: false
    t.integer "position", default: 0, null: false
    t.jsonb "settings", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "screens", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "kind", default: "message", null: false
    t.string "title"
    t.text "body"
    t.string "url"
    t.string "background", default: "#eae6e2", null: false
    t.string "foreground", default: "#132f1e", null: false
    t.string "built_in"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["built_in"], name: "index_screens_on_built_in", unique: true
  end

  create_table "solid_cable_messages", force: :cascade do |t|
    t.binary "channel", null: false
    t.binary "payload", null: false
    t.datetime "created_at", null: false
    t.bigint "channel_hash", null: false
    t.index ["channel_hash"], name: "index_solid_cable_messages_on_channel_hash"
    t.index ["created_at"], name: "index_solid_cable_messages_on_created_at"
  end

  create_table "solid_cache_entries", force: :cascade do |t|
    t.binary "key", null: false
    t.binary "value", null: false
    t.datetime "created_at", null: false
    t.bigint "key_hash", null: false
    t.integer "byte_size", null: false
    t.index ["byte_size"], name: "index_solid_cache_entries_on_byte_size"
    t.index ["key_hash", "byte_size"], name: "index_solid_cache_entries_on_key_hash_and_byte_size"
    t.index ["key_hash"], name: "index_solid_cache_entries_on_key_hash", unique: true
  end

  create_table "staff_keys", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.uuid "group_id"
    t.text "public_key"
    t.datetime "exported_at"
    t.datetime "expires_at"
    t.datetime "last_used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_staff_keys_on_lower_name", unique: true
    t.index ["group_id"], name: "index_staff_keys_on_group_id"
  end

  create_table "users", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "uid", null: false
    t.string "email", null: false
    t.string "name"
    t.string "role", default: "none", null: false
    t.datetime "last_signed_in_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["uid"], name: "index_users_on_uid", unique: true
  end

  add_foreign_key "audit_events", "groups", on_delete: :nullify
  add_foreign_key "audit_events", "kiosks", on_delete: :nullify
  add_foreign_key "audit_events", "users", on_delete: :nullify
  add_foreign_key "captures", "kiosks", on_delete: :cascade
  add_foreign_key "commands", "kiosks", on_delete: :cascade
  add_foreign_key "commands", "staff_keys", on_delete: :nullify
  add_foreign_key "commands", "users", on_delete: :nullify
  add_foreign_key "groups", "presets", on_delete: :nullify
  add_foreign_key "kiosks", "groups", on_delete: :nullify
  add_foreign_key "kiosks", "presets", on_delete: :nullify
  add_foreign_key "memberships", "groups", on_delete: :cascade
  add_foreign_key "memberships", "users", on_delete: :cascade
  add_foreign_key "staff_keys", "groups", on_delete: :cascade
end
