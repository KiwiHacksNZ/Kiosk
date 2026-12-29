require "rails_helper"

RSpec.describe Kiosk do
  let(:group) { Group.create!(name: "Foyer") }
  let(:kiosk) { described_class.create!(name: "Desk", group:) }

  describe "settings" do
    it "come from the kiosk, then its group, then the global defaults" do
      GlobalSetting.instance.update!(settings: { "volume" => 10 })
      expect(kiosk.effective(:volume)).to eq 10
      group.update!(settings: { "volume" => 20 })
      expect(kiosk.reload.effective(:volume)).to eq 20
      kiosk.update!(settings: { "volume" => 30 })
      expect(kiosk.effective(:volume)).to eq 30
      expect(kiosk.effective_settings["volume"]).to eq 30
    end

    it "treat an override of false or zero as a real value" do
      group.update!(settings: { "touch_enabled" => true, "volume" => 50 })
      kiosk.update!(settings: { "touch_enabled" => false, "volume" => 0 })
      expect(kiosk.effective(:touch_enabled)).to be false
      expect(kiosk.effective(:volume)).to eq 0
    end

    it "are refused as a whole when one is unacceptable" do
      expect(kiosk.assign_settings("volume" => { "value" => "20" }, "home_url" => { "value" => "javascript:alert(1)" })).to be false
      expect(kiosk.settings).to eq({})
      expect(kiosk.setting_errors.first).to include("full web address")
    end

    it "keep people signed in by default" do
      expect(kiosk.effective(:clear_data_on_idle)).to be false
    end
  end

  describe "enrolment" do
    before { kiosk.issue_code! }

    it "works once, however the code is typed" do
      code = kiosk.display_code.downcase
      enrolled, token = described_class.enroll!(code)
      expect(enrolled).to eq kiosk
      expect(described_class.authenticate(token)).to eq kiosk
      expect(described_class.enroll!(code)).to be_nil
    end

    it "refuses an expired code" do
      travel_to(25.hours.from_now) { expect(described_class.enroll!(kiosk.pairing_code)).to be_nil }
    end

    it "never matches a blank code against kiosks that have none" do
      described_class.create!(name: "No code")
      expect(described_class.enroll!("")).to be_nil
      expect(described_class.enroll!("--")).to be_nil
    end

    it "replaces the previous device" do
      _, old = described_class.enroll!(kiosk.pairing_code)
      kiosk.reload.issue_code!
      _, new = described_class.enroll!(kiosk.pairing_code)
      expect(described_class.authenticate(old)).to be_nil
      expect(described_class.authenticate(new)).to eq kiosk
    end
  end

  describe "status" do
    before { kiosk.update!(device_token_digest: "x", connected_at: Time.current, last_seen_at: Time.current, applied_mode: "active") }

    it "does not claim a panic has happened until the device says so" do
      kiosk.update!(mode: "panic")
      expect(kiosk.status).to eq "pending_panic"
      kiosk.applied!(mode: "panic", revision: "r")
      expect(kiosk.status).to eq "panic"
    end

    it "tells powered off from offline" do
      kiosk.update!(connected_at: nil)
      expect(kiosk.status).to eq "offline"
      kiosk.update!(shutdown_reason: "poweroff")
      expect(kiosk.status).to eq "powered_off"
    end
  end

  describe "what the device is told to allow" do
    def allowed = kiosk.state_payload[:allowed]

    it "is the home page's site when nothing else is listed" do
      kiosk.update!(settings: { "home_url" => "https://app.example.com/start" })
      expect(allowed[:patterns]).to eq [ "app.example.com" ]
    end

    it "is only the listed paths when some are, plus the home page itself" do
      kiosk.update!(settings: { "home_url" => "https://example.com/start", "allowed_urls" => [ "example.com/check-in/" ] })
      expect(allowed).to include(patterns: [ "example.com/check-in" ], pages: [ "https://example.com/start" ])
    end

    it "keeps to a preset's own paths in a launcher, and still opens its page" do
      preset = Preset.create!(name: "Desk", settings: { "home_url" => "https://example.com/start", "allowed_urls" => [ "example.com/check-in" ] })
      kiosk.update!(settings: { "launcher_link_ids" => [ preset.id ] })
      expect(allowed).to include(patterns: [ "example.com/check-in" ], pages: [ "https://example.com/start" ])
    end

    it "keeps the home page's own site open when others are listed" do
      kiosk.update!(settings: { "home_url" => "https://www.example.com/start", "allowed_urls" => [ "www.other.nz", "maps.example.com" ] })
      expect(allowed[:patterns]).to contain_exactly("other.nz", "maps.example.com", "example.com")
      kiosk.update!(settings: { "home_url" => "https://a.example.com/start", "allowed_urls" => [ "*.example.com/check-in" ] })
      expect(allowed[:patterns]).to eq [ "example.com/check-in" ]
    end

    it "passes on wildcards and blocked sites" do
      kiosk.update!(settings: { "allowed_urls" => [ "*.Example.com/*", "shop-*.example.com/in/*" ], "blocked_urls" => [ "https://*.evil.net/" ], "unrestricted" => true })
      expect(allowed).to include(patterns: [ "example.com", "shop-*.example.com/in" ], blocked: [ "evil.net" ])
      expect(kiosk.state_payload[:settings]).to include("unrestricted" => true)
    end

    it "covers every preset in a launcher" do
      ids = %w[one two].map { |name| Preset.create!(name:, settings: { "home_url" => "https://#{name}.example.com" }).id }
      kiosk.update!(settings: { "launcher_link_ids" => ids })
      expect(allowed[:patterns]).to contain_exactly("one.example.com", "two.example.com")
    end
  end
end
