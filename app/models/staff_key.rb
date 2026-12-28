# A USB drive that opens the staff menu on a kiosk.
#
# The drive carries a private key. Kiosks are sent only the public keys that may
# open them, which lets them check a drive with no network, and means nothing
# stored on a kiosk or here could be used to make one.
class StaffKey < ApplicationRecord
  FILENAME = "kiosk.key"
  LIFETIMES = { "Never" => "", "1 day" => 1, "1 week" => 7, "1 month" => 30, "6 months" => 182, "1 year" => 365 }.freeze
  # What a kiosk may say was done with one.
  ACTIONS = %w[opened closed refused wifi_joined browser_restarted device_restarted powered_off
    brightness_changed volume_changed setting_changed terminal_opened].freeze

  belongs_to :group, optional: true
  has_many :commands, dependent: nil

  normalizes :name, with: ->(name) { name.squish }
  validates :name, presence: true, length: { maximum: 60 }, uniqueness: { case_sensitive: false }

  scope :ordered, -> { order(Arel.sql("lower(name)")) }
  scope :usable, -> { where.not(public_key: nil).where("expires_at IS NULL OR expires_at > ?", Time.current) }
  scope :opening, ->(kiosk) { usable.where(group_id: [ nil, kiosk.group_id ]) }

  after_commit { Kiosk.push_all(group_id ? Kiosk.where(group_id:) : Kiosk.all) }

  # A new key each time. Copies of an earlier file stop working.
  def export!
    pair = OpenSSL::PKey.generate_key("ED25519")
    update!(public_key: pair.public_to_pem, exported_at: Time.current)
    pair.private_to_pem
  end

  # The public half of one that a kiosk made on a drive. As with an export, it
  # takes the place of any before it.
  def accept!(pem)
    key = OpenSSL::PKey.read(pem.to_s, "")
    return false unless key.oid == "ED25519"

    update!(public_key: key.public_to_pem, exported_at: Time.current)
  rescue OpenSSL::PKey::PKeyError
    false
  end

  def expired? = expires_at.present? && expires_at.past?

  def payload = { id:, name:, public_key:, expires_at: expires_at&.to_i }
end
