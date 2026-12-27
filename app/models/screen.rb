# What a kiosk shows instead of its page: a message drawn by the kiosk itself,
# which works with no network, or a web page.
class Screen < ApplicationRecord
  KINDS = %w[message page].freeze
  # One for each mode that needs a screen before anybody has designed one.
  BUILT_IN = {
    "pause" => { name: "Paused", title: "Back in a moment", body: "This kiosk is paused." },
    "lock" => { name: "Locked", title: "This kiosk is locked", body: "Please find a member of staff." },
    "panic" => { name: "Shut down", title: "This kiosk has been shut down", body: "Please find a member of staff.",
                 background: "#132f1e", foreground: "#ffffff" }
  }.freeze

  validates :name, presence: true, length: { maximum: 80 }
  validates :kind, inclusion: { in: KINDS }
  validates :title, presence: true, length: { maximum: 120 }, if: -> { kind == "message" }
  validates :body, length: { maximum: 600 }
  validates :background, :foreground, format: { with: /\A#\h{6}\z/, message: "must be a colour" }
  validate { errors.add(:url, "must be a full web address") if kind == "page" && !WebAddress.valid?(url) }

  after_update_commit { Kiosk.push_all }
  after_destroy_commit { Kiosk.push_all }
  before_destroy { throw :abort if built_in? }

  def self.built_in(key)
    find_by(built_in: key) || create!(BUILT_IN.fetch(key).merge(built_in: key))
  rescue ActiveRecord::RecordNotUnique
    find_by!(built_in: key)
  end

  def built_in? = built_in.present?

  def payload
    { kind:, title: title.to_s, body: body.to_s, url: (url if kind == "page"), background:, foreground: }
  end
end
