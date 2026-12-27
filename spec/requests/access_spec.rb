require "rails_helper"

RSpec.describe "Access", type: :request do
  let(:mine) { Group.create!(name: "Mine") }
  let(:theirs) { Group.create!(name: "Theirs") }
  let!(:my_kiosk) { Kiosk.create!(name: "My kiosk", group: mine) }
  let!(:their_kiosk) { Kiosk.create!(name: "Their kiosk", group: theirs) }

  it "gives a new account nothing" do
    sign_in_as "none"
    get root_path
    expect(response).to have_http_status(:forbidden)
    expect(response.body).not_to include("My kiosk")
  end

  it "keeps group roles inside their group" do
    sign_in_as mine => "manager"
    get root_path
    expect(response.body).to include("My kiosk")
    expect(response.body).not_to include("Their kiosk")
    get kiosk_path(their_kiosk)
    expect(response).to have_http_status(:not_found)
    patch mode_kiosk_path(their_kiosk), params: { mode: "panic" }
    expect(their_kiosk.reload.mode).to eq "active"
  end

  it "limits a panic on everything to what the person operates" do
    sign_in_as mine => "operator"
    patch fleet_mode_path, params: { mode: "panic" }
    expect(my_kiosk.reload.mode).to eq "panic"
    expect(their_kiosk.reload.mode).to eq "active"
  end

  it "lets viewers look but not touch" do
    sign_in_as "viewer"
    [ -> { patch mode_kiosk_path(my_kiosk), params: { mode: "panic" } }, -> { post command_kiosk_path(my_kiosk), params: { kind: "poweroff" } },
      -> { patch fleet_mode_path, params: { mode: "panic" } }, -> { get camera_frame_kiosk_path(my_kiosk) },
      -> { patch settings_kiosk_path(my_kiosk), params: { settings: { volume: { value: "1" } } } } ].each do |attempt|
      attempt.call
      expect(response).to have_http_status(:forbidden)
    end
    expect(my_kiosk.reload).to have_attributes(mode: "active", settings: {})
    expect(Command.count).to eq 0
  end

  it "lets operators set the brightness and volume, and nothing else that way" do
    sign_in_as mine => "operator"
    patch level_kiosk_path(my_kiosk), params: { level: "volume", value: "35" }
    expect(my_kiosk.reload.settings).to eq("volume" => 35)
    expect(AuditEvent.last).to have_attributes(action: "kiosk.settings_changed", details: { "settings" => [ "volume" ] })
    patch level_kiosk_path(my_kiosk), params: { level: "brightness", value: "0" }
    patch level_kiosk_path(my_kiosk), params: { level: "home_url", value: "https://evil.example" }
    expect(response).to have_http_status(:bad_request)
    patch level_kiosk_path(their_kiosk), params: { level: "volume", value: "35" }
    expect(response).to have_http_status(:not_found)
    expect([ my_kiosk, their_kiosk ].map { |kiosk| kiosk.reload.settings }).to eq [ { "volume" => 35 }, {} ]

    sign_in_as "viewer"
    patch level_kiosk_path(my_kiosk), params: { level: "volume", value: "1" }
    expect(response).to have_http_status(:forbidden)
  end

  it "stops a manager moving a kiosk into a group they don't manage" do
    sign_in_as mine => "manager"
    patch kiosk_path(my_kiosk), params: { kiosk: { name: "My kiosk", group_id: theirs.id } }
    expect(response).to have_http_status(:forbidden)
    expect(my_kiosk.reload.group).to eq mine
  end

  it "reserves people and global defaults for admins" do
    sign_in_as "operator"
    [ users_path, defaults_path, screens_path, activity_path ].each { |path| get(path) and expect(response).to have_http_status(:forbidden) }
  end

  it "stops admins locking themselves out" do
    admin = sign_in_as "admin"
    patch user_path(admin), params: { user: { role: "none" } }
    delete user_path(admin)
    expect(admin.reload.role).to eq "admin"
  end

  it "saves settings, and only those switched on" do
    sign_in_as "admin"
    patch settings_kiosk_path(my_kiosk), params: { settings: { volume: { inherit: "0", value: "35" }, brightness: { inherit: "1", value: "9" } } }
    expect(my_kiosk.reload.settings).to eq("volume" => 35)
    expect(AuditEvent.recent.first.details).to eq("settings" => [ "volume" ])
  end

  it "clears a group's kiosks without touching the group" do
    sign_in_as mine => "manager"
    mine.update!(settings: { "volume" => 5 })
    my_kiosk.update!(settings: { "volume" => 90 })
    delete overrides_group_path(mine)
    expect(my_kiosk.reload.effective(:volume)).to eq 5
  end
end
