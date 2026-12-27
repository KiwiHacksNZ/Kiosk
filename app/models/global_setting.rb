class GlobalSetting < ApplicationRecord
  include Configurable

  after_commit { Kiosk.push_all }

  def self.instance
    first || create!
  end

  def effective(key) = settings.fetch(key.to_s) { SettingDefinition.fetch(key).default }

  def inherited(key) = [ SettingDefinition.fetch(key).default, "Built-in default" ]
end
