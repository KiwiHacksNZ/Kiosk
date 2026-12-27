class Group < ApplicationRecord
  include Configurable

  has_many :kiosks, dependent: :nullify
  has_many :memberships, dependent: :delete_all

  normalizes :name, with: ->(name) { name.squish }
  validates :name, presence: true, length: { maximum: 80 }, uniqueness: { case_sensitive: false }

  after_update_commit { Kiosk.push_all(kiosks) if saved_change_to_settings? || saved_change_to_name? }

  # Every camera its kiosks have, to choose from.
  def cameras = kiosks.flat_map(&:cameras).uniq.sort

  def effective(key) = settings.fetch(key.to_s) { GlobalSetting.instance.effective(key) }

  def inherited(key) = [ GlobalSetting.instance.effective(key), "Global default" ]
end
