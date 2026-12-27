class GlobalSetting < ApplicationRecord
  include Configurable

  after_commit { Kiosk.push_all }

  def self.instance
    first || create!
  end

  # Every camera any kiosk has, to choose from.
  def cameras = Kiosk.all.flat_map(&:cameras).uniq.sort

  def effective(key) = settings.fetch(key.to_s) { SettingDefinition.fetch(key).default }

  def inherited(key) = [ SettingDefinition.fetch(key).default, "Built-in default" ]
end
