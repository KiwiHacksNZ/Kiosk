# A setup shared between kiosks: which sites, what happens when nobody is there,
# and which inputs work. Kiosks and groups follow the one they use, so editing it
# changes all of them. Several can also be offered together as a launcher.
class Preset < ApplicationRecord
  include Configurable

  SECTIONS = %w[browsing inactivity input].freeze
  # Displays and cameras differ between devices, so those stay with the kiosk.
  LEFT_OUT = %w[screen_off_minutes].freeze
  # A home page comes with its own limits. Otherwise a group's launcher would
  # cover it up, or its allowed sites would shut it out.
  WITH_HOME = { "launcher_link_ids" => [], "allowed_urls" => [], "unrestricted" => false }.freeze

  has_many :kiosks, dependent: :nullify
  has_many :groups, dependent: :nullify

  normalizes :name, with: ->(name) { name.squish }
  normalizes :settings, with: ->(settings) { settings["home_url"] == "" ? settings.except("home_url") : settings }

  validates :name, presence: true, length: { maximum: 60 }
  validates :color, format: { with: /\A#\h{6}\z/, message: "must be a colour" }

  scope :ordered, -> { order(:position, :name) }
  scope :with_home_page, -> { where("presets.settings ->> 'home_url' <> ''") }

  after_update_commit { Kiosk.push_all }
  after_destroy_commit { Kiosk.push_all }

  def takes?(definition) = definition.section.in?(SECTIONS) && !definition.key.in?(LEFT_OUT)

  # What it decides for whoever uses it.
  def layer
    settings.keys.intersect?(%w[home_url launcher_link_ids]) ? WITH_HOME.merge(settings) : settings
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

  # The whole site, unless it has been narrowed down.
  def patterns = settings["allowed_urls"].presence || [ WebAddress.site_pattern(url) ]

  def payload = { id:, name:, url:, color: }
end
