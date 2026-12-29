require "rails_helper"

# Every page, for each kind of person, with a fleet in a mix of states.
RSpec.describe "Pages", type: :request do
  let!(:group) { Group.create!(name: "Foyer") }
  let!(:preset) { Preset.create!(name: "Check-in", settings: { "home_url" => "https://example.com/in" }) }
  let!(:waiting) { Kiosk.create!(name: "Waiting", group:).tap(&:issue_code!) }
  let!(:online) do
    Kiosk.create!(name: "Online", group:, mode: "panic", applied_mode: "panic", device_token_digest: "x", connected_at: Time.current,
      last_seen_at: Time.current, telemetry: { "battery" => 12, "charging" => false, "uptime" => 400, "url" => "https://example.com" },
      hardware: { "model" => "LENOVO 300e", "inputs" => [ { "name" => "a", "kind" => "touch" } ], "drivers" => { "notes" => [ "Restart needed." ] } })
  end
  let!(:unreached) do
    Kiosk.create!(name: "Unreached", mode: "panic", applied_mode: "active", device_token_digest: "y", last_seen_at: 1.hour.ago)
  end

  def paths
    screen = Screen.built_in("panic")
    [ root_path, new_kiosk_path, groups_path, group_path(group), presets_path, new_preset_path, edit_preset_path(preset),
      screens_path, new_screen_path, edit_screen_path(screen), defaults_path, users_path, activity_path, installer_path ] +
      [ waiting, online, unreached ].flat_map do |kiosk|
        [ kiosk_path(kiosk), settings_kiosk_path(kiosk), edit_kiosk_path(kiosk), live_kiosk_path(kiosk), camera_kiosk_path(kiosk) ]
      end
  end

  it "lets a manager pick from the kiosk's cameras" do
    sign_in_as "admin"
    online.update!(hardware: { "cameras" => [ "Front (1:2)", "Back (1:3)" ] }, settings: { "camera_name" => "Gone (9:9)" })
    get settings_kiosk_path(online)
    options = Nokogiri::HTML(response.body).css("#setting-camera_name option")
    expect(options.map(&:text)).to eq [ "First one found", "Front (1:2)", "Back (1:3)", "Gone (9:9)" ]
    expect(options.find { |option| option["selected"] }.text).to eq "Gone (9:9)"

    patch settings_kiosk_path(online), params: { settings: { blocked_cameras: { inherit: "0", value: [ "", "Back (1:3)" ] } } }
    expect(online.reload.settings["blocked_cameras"]).to eq [ "Back (1:3)" ]
    get settings_kiosk_path(online)
    boxes = Nokogiri::HTML(response.body).css("#setting-blocked_cameras input[type=checkbox]")
    expect(boxes.to_h { |box| [ box["value"], box.key?("checked") ] }).to eq("Front (1:2)" => false, "Back (1:3)" => true)
    get kiosk_path(online)
    expect(response.body).to include("Back (1:3), turned off")
  end

  it "shows on and off settings as switches, which save both ways" do
    sign_in_as "admin"
    { [ "0" ] => false, [ "0", "1" ] => true }.each do |sent, saved|
      # As a browser sends it: the box itself is left out when it is off.
      body = [ [ "settings[touch_enabled][inherit]", "0" ], *sent.map { |value| [ "settings[touch_enabled][value]", value ] } ]
      patch settings_kiosk_path(online), params: URI.encode_www_form(body)
      expect(online.reload.settings["touch_enabled"]).to be saved
      get settings_kiosk_path(online)
      expect(Nokogiri::HTML(response.body).at_css("#setting-touch_enabled[role=switch]").key?("checked")).to be saved
    end
  end

  it "turns a camera on, and notes it, only once somebody asks to view it" do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    allow(DeviceChannel).to receive(:broadcast_to)
    viewings = -> { AuditEvent.where(action: "kiosk.camera_viewed", kiosk: online).count }
    sign_in_as "admin"

    get camera_kiosk_path(online)
    expect(response.body).to include("View camera")
    expect(DeviceChannel).not_to have_received(:broadcast_to).with(online, hash_including(type: "camera"))
    expect(viewings.call).to eq 0

    3.times { get camera_frame_kiosk_path(online) }
    expect(DeviceChannel).to have_received(:broadcast_to).with(online, { type: "camera", seconds: 8 }).exactly(3).times
    expect(viewings.call).to eq 1

    travel(20.seconds) { get camera_frame_kiosk_path(online) }
    expect(viewings.call).to eq 2
  end

  it "can always update a kiosk, and says when there is something new" do
    sign_in_as "admin"
    online.update!(telemetry: { "agent_version" => DeviceBundle.version })
    get kiosk_path(online)
    expect(response.body).to include("Update software")
    expect(response.body).not_to include("New kiosk software is ready")
    online.update!(telemetry: { "agent_version" => "old" })
    get kiosk_path(online)
    expect(response.body).to include("Update software", "New kiosk software is ready")
  end

  it "all render for an admin" do
    sign_in_as "admin"
    Command.create!(kiosk: online, kind: "reload", status: "failed", output: "why")
    paths.each { |path| get(path) and expect(response).to have_http_status(:ok), "#{path}: #{response.status}" }
  end

  it "never error for people with less access" do
    [ "operator", "viewer", { group => "manager" }, { group => "viewer" } ].each do |access|
      sign_in_as access
      paths.each { |path| get(path) and expect(response.status).to be_in([ 200, 403, 404 ]), "#{access} #{path}: #{response.status}" }
    end
  end

  it "send signed-out people to sign in" do
    paths.each { |path| get(path) and expect(response).to redirect_to(sign_in_path) }
  end

  it "say plainly that a panic has not reached an offline kiosk" do
    sign_in_as "admin"
    get root_path
    expect(response.body).to include("Not yet shut down: will be when it reconnects")
  end
end
