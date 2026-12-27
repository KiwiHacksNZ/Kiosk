require "rails_helper"

RSpec.describe Shortcut do
  it "spells a combination one way however it is typed" do
    expect([ "ctrl + w", "Shift+Control+w", "alt+f4", "win+l" ].map { |text| described_class.normalize(text) })
      .to eq %w[Ctrl+W Ctrl+Shift+W Alt+F4 Meta+L]
    [ "", "ctrl", "ctrl+", "ctrl+nope", "hyper+w" ].each { |text| expect(described_class.normalize(text)).to be_nil, text }
  end

  it "offers only names the kiosk understands" do
    source = Rails.root.join("device/agent/lib/kiosk/key_filter.rb")
    known = JSON.parse(IO.popen([ "ruby", "-rjson", "-r#{source}", "-e", "puts Kiosk::KeyFilter::KEYS.keys.to_json" ], &:read))
    expect(described_class::KEYS.values.uniq - known).to be_empty
  end

  it "is refused by name when a setting cannot be read" do
    expect { SettingDefinition.fetch("blocked_shortcuts").cast("Ctrl+W\nbanana") }.to raise_error(ArgumentError, /banana/)
  end
end
