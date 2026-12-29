# Something that can hold setting values: the global defaults, a group, a preset
# or a single kiosk. Only values set at this level are stored; an absent key means
# "inherit".
module Configurable
  extend ActiveSupport::Concern

  # Takes { key => { "inherit" => "1" } or { "value" => ... } } from a settings
  # form. Returns false, with errors, if any value is unacceptable.
  def assign_settings(input)
    updated = settings.dup
    input.to_h.each do |key, entry|
      definition = SettingDefinition::ALL[key.to_s]
      next unless definition && takes?(definition)

      if ActiveModel::Type::Boolean.new.cast(entry["inherit"])
        updated.delete(definition.key)
      else
        updated[definition.key] = definition.cast(entry["value"])
      end
    rescue ArgumentError => e
      setting_errors << e.message
    end
    self.settings = updated if setting_errors.empty?
    setting_errors.empty?
  end

  def setting_errors = @setting_errors ||= []

  # Whether this can hold a value for it at all.
  def takes?(_definition) = true

  def overrides?(key) = settings.key?(key.to_s)
end
