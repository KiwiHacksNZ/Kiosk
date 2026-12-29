# A setup shared between kiosks: which sites, what happens when nobody is there,
# and which inputs work. Kiosks and groups follow the one they use, so editing it
# changes all of them. Several can also be offered together as a launcher.
class Preset < ApplicationRecord
  include Configurable

  SECTIONS = %w[browsing inactivity input].freeze
  # Displays and cameras differ between devices, so those stay with the kiosk.
  LEFT_OUT = %w[screen_off_minutes].freeze
  # A home page comes with these. Otherwise a group's launcher would cover it up.
  WITH_HOME = { "launcher_link_ids" => [], "unrestricted" => false }.freeze

  # Left empty, these say nothing, so what the group allows still counts.
  EMPTY_IS_UNSET = %w[home_url allowed_urls].freeze

  has_many :kiosks, dependent: :nullify
  has_many :groups, dependent: :nullify

  normalizes :name, with: ->(name) { name.squish }
  normalizes :settings, with: ->(settings) { settings.reject { |key, value| key.in?(EMPTY_IS_UNSET) && value.blank? && !value.nil? } }

  validates :name, presence: true, length: { maximum: 60 }
  validates :color, format: { with: /\A#\h{6}\z/, message: "must be a colour" }

  scope :ordered, -> { order(:position, :name) }
  scope :with_home_page, -> { where("presets.settings ->> 'home_url' <> ''") }

  after_update_commit { Kiosk.push_all }
  after_destroy_commit { Kiosk.push_all }

  def takes?(definition) = definition.section.in?(SECTIONS) && !definition.key.in?(LEFT_OUT)

  # What it decides for whoever uses it.
  def layer
    own = settings.reject { |key, value| key.in?(EMPTY_IS_UNSET) && value.blank? }
    own.keys.intersect?(%w[home_url launcher_link_ids]) ? WITH_HOME.merge(own) : own
  end

  def effective(key) = settings.fetch(key.to_s) { inherited(key).first }

  def inherited(key) = [ GlobalSetting.instance.effective(key), "Whatever the kiosk has" ]

  # Replaces what the kiosk or group had of its own for the same settings, which
  # would otherwise win and make the preset look broken.
  def apply_to!(target)
    target.update!(preset: self, settings: target.settings.except(*layer.keys))
  end

  # --- as a button in a launcher -----------------------------------------

  def url = settings["home_url"]

  def patterns = WebAddress.patterns_for(url, settings["allowed_urls"] || [])

  def payload = { id:, name:, url:, color: }
end
