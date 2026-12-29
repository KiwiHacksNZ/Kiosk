require "rails_helper"

RSpec.describe DeviceChannel, type: :channel do
  let(:kiosk) { Kiosk.create!(name: "Front desk", device_token_digest: Kiosk.digest("kiosk_x"), enrolled_at: Time.current) }

  before { stub_connection(current_kiosk: kiosk, current_user: nil) }

  def states = transmissions.select { |message| message["type"] == "state" }.map { |message| message.dig("state", "mode") }

  it "sends what is wanted now when a kiosk connects" do
    kiosk.update!(mode: "panic")
    subscribe
    expect(states).to eq([ "panic" ])
  end

  it "says which software it carries when a kiosk connects" do
    subscribe
    expect(transmissions).to include("type" => "software", "version" => DeviceBundle.version)
  end

  it "takes the public half of a staff key only for a command that asked for one" do
    key = StaffKey.create!(name: "Jo")
    pem = OpenSSL::PKey.generate_key("ED25519").public_to_pem
    reload = kiosk.commands.create!(kind: "reload", staff_key: key)
    write = kiosk.commands.create!(kind: "write_key", staff_key: key, drive: "sda1-12")
    subscribe
    perform :command_result, id: reload.id, status: "done", public_key: pem
    expect(key.reload.public_key).to be_nil
    perform :command_result, id: write.id, status: "done", public_key: pem
    expect(key.reload.public_key).to eq pem
  end

  it "corrects a kiosk that missed a change at its next heartbeat" do
    subscribe
    Kiosk.find(kiosk.id).update_columns(mode: "panic")
    perform :heartbeat, telemetry: {}
    expect(states.last).to eq("panic")
  end

  it "leaves a kiosk alone when it is already right" do
    subscribe
    perform :applied, mode: "active", revision: kiosk.state_payload[:revision], number: 1
    expect { perform :heartbeat, telemetry: {} }.not_to change { states.size }
  end

  it "ignores an acknowledgement that arrives late" do
    subscribe
    perform :applied, mode: "panic", revision: "new", number: 2
    perform :applied, mode: "paused", revision: "old", number: 1
    expect(kiosk.reload).to have_attributes(applied_mode: "panic", applied_revision: "new")
  end

  it "tells a replaced device nothing more, even if it stays connected" do
    subscribe
    Kiosk.find(kiosk.id).update_columns(device_token_digest: Kiosk.digest("kiosk_y"))
    hung_up = 0
    connection.define_singleton_method(:close) { |**| hung_up += 1 }
    expect do
      Kiosk.find(kiosk.id).update!(mode: "locked")
      Kiosk.find(kiosk.id).commands.create!(kind: "reload")
      subscription.send(:deliver, { "type" => "state" })
      subscription.send(:deliver, { "type" => "command" })
    end.not_to change(transmissions, :size)
    expect(hung_up).to eq 2
  end

  describe "what staff did at the kiosk" do
    let(:key) { StaffKey.create!(name: "Jo's drive") }
    let(:event) { { id: SecureRandom.uuid, action_taken: "wifi_joined", at: 1.hour.ago.to_i, key_id: key.id, key_name: "x", detail: "Hall" } }

    before { subscribe }

    it "is recorded once, when it happened, under the key's name" do
      2.times { perform :staff_event, **event }
      expect(AuditEvent.where(kiosk:).sole).to have_attributes(action: "staff_menu.wifi_joined", actor_name: "Jo's drive",
        subject_name: "Front desk", created_at: be_within(2).of(1.hour.ago))
      expect(transmissions.last).to eq("type" => "recorded", "id" => event[:id])
      expect(key.reload.last_used_at).to be_present
    end

    it "makes a level set there the kiosk's own, once" do
      volume = event.merge(action_taken: "volume_changed", detail: "35%")
      perform :staff_event, **volume
      expect(kiosk.reload.settings).to include("volume" => 35)
      kiosk.update!(settings: { "volume" => 60 })
      perform :staff_event, **volume
      expect(kiosk.reload.settings).to eq("volume" => 60)

      [ "900%", "loud", nil ].each { |detail| perform :staff_event, **volume, id: SecureRandom.uuid, detail: }
      perform :staff_event, **event, id: SecureRandom.uuid, detail: "5%"
      expect(kiosk.reload.settings).to eq("volume" => 60)
    end

    it "makes settings saved there the kiosk's own together, or not at all" do
      change = event.merge(action_taken: "setting_changed", detail: nil, settings: { "touch_enabled" => false, "allowed_urls" => "example.com" })
      expect { perform :staff_event, **change }.to have_broadcasted_to(kiosk).with { |sent| expect(sent["type"]).to eq "state" }.once
      expect(kiosk.reload.settings).to eq("touch_enabled" => false, "allowed_urls" => [ "example.com" ])
      expect(AuditEvent.sole.details).to eq("settings" => %w[touch_enabled allowed_urls])

      perform :staff_event, **change, id: SecureRandom.uuid, settings: { "touch_enabled" => true, "volume" => 900, "nonsense" => 1 }
      expect(transmissions.last["problems"].keys).to eq %w[volume nonsense]
      expect(kiosk.reload.settings["touch_enabled"]).to be false
      expect(AuditEvent.count).to eq 1
    end

    it "still takes one setting at a time from an older kiosk" do
      change = event.merge(action_taken: "setting_changed", setting: "touch_enabled", value: false, detail: nil)
      perform :staff_event, **change
      expect(kiosk.reload.settings).to eq("touch_enabled" => false)
      expect(AuditEvent.sole).to have_attributes(action: "staff_menu.setting_changed", details: { "settings" => [ "touch_enabled" ] })
    end

    it "says why a setting was refused, and does not record it as changed" do
      { "allowed_urls" => "not/a domain!", "volume" => 900, "rotation" => "45", "nonsense" => 1 }.each do |setting, value|
        perform :staff_event, **event, id: SecureRandom.uuid, action_taken: "setting_changed", setting:, value:, detail: nil
        expect(transmissions.last["problem"]).to be_present, setting
      end
      expect(kiosk.reload.settings).to eq({})
      expect(AuditEvent.count).to eq 0
    end

    it "cannot be used to write other kinds of entry" do
      perform :staff_event, **event, action_taken: "user.role_changed"
      expect(AuditEvent.count).to eq 0
    end
  end
end
