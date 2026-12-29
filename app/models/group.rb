class Group < ApplicationRecord
  include Configurable

  belongs_to :preset, optional: true
  has_many :kiosks, dependent: :nullify
  has_many :memberships, dependent: :delete_all

  normalizes :name, with: ->(name) { name.squish }
  validates :name, presence: true, length: { maximum: 80 }, uniqueness: { case_sensitive: false }

  after_update_commit { Kiosk.push_all(kiosks) if saved_change_to_settings? || saved_change_to_preset_id? || saved_change_to_name? }

  # Every camera its kiosks have, to choose from.
  def cameras = kiosks.flat_map(&:cameras).uniq.sort

  # What it decides for its kiosks: its own settings, then its preset's.
  def layer = (preset&.layer || {}).merge(settings)

  def effective(key) = settings.fetch(key.to_s) { inherited(key).first }

  def inherited(key)
    return [ preset.layer[key.to_s], "Preset: #{preset.name}" ] if preset&.layer&.key?(key.to_s)

    [ GlobalSetting.instance.effective(key), "Global default" ]
  end
end
