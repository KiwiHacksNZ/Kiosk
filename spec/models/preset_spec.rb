require "rails_helper"

RSpec.describe Preset do
  let(:group) { Group.create!(name: "Foyer", settings: { "allowed_urls" => [ "group.example" ], "keyboard_enabled" => false }) }
  let(:kiosk) { Kiosk.create!(name: "Front", group:) }
  let(:preset) { described_class.create!(name: "Desk", settings: { "home_url" => "https://example.com/in", "touch_enabled" => false }) }

  def reloaded = Kiosk.find(kiosk.id)

  it "decides its own settings and leaves the rest to the group" do
    preset.apply_to!(kiosk)
    expect(reloaded.effective_settings).to include("home_url" => "https://example.com/in", "touch_enabled" => false, "keyboard_enabled" => false)
    expect(reloaded.inherited("touch_enabled")).to eq [ false, "Preset: Desk" ]
    expect(described_class.new.effective("volume")).to eq 70
  end

  it "is not covered up by a launcher from above, and adds its site to what is allowed there" do
    group.update!(settings: group.settings.merge("launcher_link_ids" => [ preset.id ], "unrestricted" => true))
    preset.apply_to!(kiosk)
    state = reloaded.state_payload
    expect(state[:launcher]).to be_empty
    expect(state[:settings]["unrestricted"]).to be false
    expect(state[:allowed][:patterns]).to contain_exactly("group.example", "example.com")
  end

  it "says nothing about allowed sites when they are left empty" do
    preset.update!(settings: preset.settings.merge("allowed_urls" => []))
    expect(preset.settings).not_to have_key("allowed_urls")
    preset.update_columns(settings: preset.settings.merge("allowed_urls" => [])) # As those made from quick links are.
    preset.apply_to!(kiosk)
    expect(reloaded.effective("allowed_urls")).to eq [ "group.example" ]
  end

  it "replaces what was there for the same settings, and nothing else" do
    kiosk.update!(settings: { "home_url" => "https://old.example", "touch_enabled" => true, "volume" => 30 })
    preset.apply_to!(kiosk)
    expect(reloaded.settings).to eq("volume" => 30)
    kiosk.update!(settings: { "touch_enabled" => true })
    expect(reloaded.effective("touch_enabled")).to be true
  end

  it "can be shared by a group, and changes everything using it" do
    preset.apply_to!(group)
    expect(reloaded.effective("home_url")).to eq "https://example.com/in"
    expect(reloaded.inherited("home_url").last).to eq "Group: Foyer"
    before = reloaded.state_payload[:revision]
    kiosk.update!(device_token_digest: "x")
    expect(DeviceChannel).to receive(:broadcast_to).with(kiosk, { type: "state" })
    preset.update!(settings: preset.settings.merge("home_url" => "https://new.example"))
    expect(reloaded.effective("home_url")).to eq "https://new.example"
    expect(reloaded.state_payload[:revision]).not_to eq before
  end

  it "lets go of its kiosks when removed" do
    preset.apply_to!(kiosk)
    preset.destroy!
    expect(reloaded).to have_attributes(preset_id: nil)
    expect(reloaded.effective("home_url")).to eq ""
  end

  it "never holds screens, displays or cameras" do
    other = described_class.new(name: "A")
    other.assign_settings({ "camera_enabled" => "0", "panic_screen_id" => "", "screen_off_minutes" => "5", "volume" => "1", "keyboard_enabled" => "0", "home_url" => "" }
      .transform_values { |value| { "inherit" => "0", "value" => value } })
    expect(other.settings).to eq("keyboard_enabled" => false)
  end
end
