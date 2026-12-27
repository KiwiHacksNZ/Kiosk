require "rails_helper"

RSpec.describe SettingDefinition do
  it "has every setting explained in the documentation" do
    documented = Rails.root.join("docs/settings.md").read
    missing = described_class::ALL.values.map(&:label).reject { |label| documented.include?("| #{label} |") }
    expect(missing).to be_empty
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
