class ReplaceQuickLinksWithPresets < ActiveRecord::Migration[8.1]
  def up
    create_table :presets, id: :uuid do |t|
      t.string :name, null: false
      t.string :color, null: false, default: "#76b070"
      t.integer :position, null: false, default: 0
      t.jsonb :settings, null: false, default: {}
      t.timestamps
    end
    # The ids stay the same, because launchers refer to them.
    execute <<~SQL
      INSERT INTO presets (id, name, color, position, settings, created_at, updated_at)
      SELECT id, name, color, position, jsonb_build_object('home_url', url, 'allowed_urls', to_jsonb(allowed_urls)), created_at, updated_at
      FROM quick_links
    SQL
    drop_table :quick_links

    add_reference :kiosks, :preset, type: :uuid, foreign_key: { on_delete: :nullify }
    add_reference :groups, :preset, type: :uuid, foreign_key: { on_delete: :nullify }
  end

  def down
    remove_reference :groups, :preset, foreign_key: true
    remove_reference :kiosks, :preset, foreign_key: true

    create_table :quick_links, id: :uuid do |t|
      t.string :name, null: false
      t.string :url, null: false
      t.string :allowed_urls, array: true, null: false, default: []
      t.string :color, null: false, default: "#76b070"
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    execute <<~SQL
      INSERT INTO quick_links (id, name, url, allowed_urls, color, position, created_at, updated_at)
      SELECT id, name, settings ->> 'home_url',
        ARRAY(SELECT jsonb_array_elements_text(COALESCE(settings -> 'allowed_urls', '[]'))), color, position, created_at, updated_at
      FROM presets WHERE settings ->> 'home_url' <> ''
    SQL
    drop_table :presets
  end
end
