require "rails_helper"

RSpec.describe SettingDefinition do
  it "has every setting explained in the documentation" do
    documented = Rails.root.join("docs/settings.md").read
    missing = described_class::ALL.values.map(&:label).reject { |label| documented.include?("| #{label} |") }
    expect(missing).to be_empty
  end

  it "describes every setting to the kiosk, for its staff menu" do
    preset = Preset.create!(name: "Desk", settings: { "home_url" => "https://example.com" })
    Preset.create!(name: "No page", settings: { "touch_enabled" => false })
    kiosk = Kiosk.create!(name: "A", settings: { "rotation" => "180", "touch_enabled" => false })
    form = kiosk.state_payload[:form].index_by { |entry| entry[:key] }
    expect(form.keys).to eq described_class.keys
    expect(form["rotation"]).to include(value: "180", options: include([ "180", "Upside down" ]))
    expect(form["touch_enabled"]).to include(value: false, section: "Input")
    expect(form["launcher_link_ids"][:options]).to eq [ [ preset.id, "Desk" ] ]
    expect(form["panic_screen_id"][:value]).to eq Screen.built_in("panic").id
    expect(form["volume"]).to include(min: 0, max: 100, unit: "%")
  end

  it "takes wildcards in lists of sites, but not one for everything" do
    sites = described_class.fetch(:blocked_urls)
    expect(sites.cast("*.example.com\nshop-*.example.com/a/*/b\nexample.*")).to eq [ "*.example.com", "shop-*.example.com/a/*/b", "example.*" ]
    [ "*", "*.*", "https://*/x", "exa mple.com/?q" ].each { |entry| expect { sites.cast([ entry ]) }.to raise_error(ArgumentError), entry }
  end

  it "offers the cameras that kiosks have, and keeps one that has gone" do
    group = Group.create!(name: "Foyer")
    kiosk = Kiosk.create!(name: "A", group:, hardware: { "cameras" => [ "Front (1:2)", "Back (1:3)" ] })
    Kiosk.create!(name: "B", hardware: { "cameras" => [ "Other" ] })
    expect(kiosk.cameras).to eq [ "Front (1:2)", "Back (1:3)" ]
    expect(group.cameras).to eq [ "Back (1:3)", "Front (1:2)" ]
    expect(GlobalSetting.instance.cameras).to include "Other", "Back (1:3)"

    expect(kiosk.assign_settings("camera_name" => { "value" => " Back (1:3) " })).to be true
    expect(kiosk.state_payload[:settings]["camera_name"]).to eq "Back (1:3)"
    expect(kiosk.assign_settings("camera_name" => { "value" => "x" * 201 })).to be false

    kiosk = Kiosk.find(kiosk.id)
    expect(kiosk.assign_settings("blocked_cameras" => { "value" => [ "", "Front (1:2)", "Front (1:2)" ] })).to be true
    expect(kiosk.state_payload[:settings]["blocked_cameras"]).to eq [ "Front (1:2)" ]
  end
end
