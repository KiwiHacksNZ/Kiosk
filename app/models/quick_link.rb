# A site worth one click: assign it to a kiosk or group as the home page, or
# offer several together as a launcher.
class QuickLink < ApplicationRecord
  normalizes :name, with: ->(name) { name.squish }
  normalizes :allowed_urls, with: ->(urls) { urls.map(&:strip).reject(&:empty?).uniq }

  validates :name, presence: true, length: { maximum: 60 }
  validates :color, format: { with: /\A#\h{6}\z/, message: "must be a colour" }
  validate { errors.add(:url, "must be a full web address, like https://example.com") unless WebAddress.valid?(url) }
  validate do
    bad = allowed_urls.reject { |pattern| WebAddress.valid_pattern?(pattern) }
    errors.add(:allowed_urls, "has something that is not a domain or path: #{bad.first}") if bad.any?
  end

  scope :ordered, -> { order(:position, :name) }

  after_update_commit { Kiosk.push_all }
  after_destroy_commit { Kiosk.push_all }

  def allowed_urls_text = allowed_urls.join("\n")

  def allowed_urls_text=(text)
    self.allowed_urls = text.to_s.split(/[\s,]+/)
  end

  # The whole site, unless it has been narrowed down.
  def patterns = allowed_urls.presence || [ WebAddress.site_pattern(url) ]

  # Makes this the home page of a kiosk or group, replacing any launcher.
  def assign_to!(target)
    target.update!(settings: target.settings.merge(
      "home_url" => url, "allowed_urls" => allowed_urls, "launcher_link_ids" => []
    ))
  end

  def payload = { id:, name:, url:, color: }
end
