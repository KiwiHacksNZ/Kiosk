require "rails_helper"

RSpec.describe SettingDefinition do
  it "has every setting explained in the documentation" do
    documented = Rails.root.join("docs/settings.md").read
    missing = described_class::ALL.values.map(&:label).reject { |label| documented.include?("| #{label} |") }
    expect(missing).to be_empty
  end
end
