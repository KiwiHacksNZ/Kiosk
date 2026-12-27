# One instruction to one device. The list is fixed on both ends: there is no
# way to send a kiosk an arbitrary shell command.
#
# Commands expire. A kiosk that was offline when somebody pressed "Power off"
# must not switch itself off when it comes back the next morning.
class Command < ApplicationRecord
  KINDS = {
    "reload" => { label: "Reload", ttl: 2.minutes },
    "clear_data" => { label: "Clear cookies and reload", ttl: 2.minutes },
    "restart_browser" => { label: "Restart browser", ttl: 2.minutes },
    "screenshot" => { label: "Take screenshot", ttl: 1.minute },
    "reboot" => { label: "Restart device", ttl: 2.minutes },
    "poweroff" => { label: "Power off", ttl: 2.minutes },
    "open_menu" => { label: "Open staff menu", ttl: 1.minute },
    "close_menu" => { label: "Close staff menu", ttl: 1.minute },
    "install_drivers" => { label: "Detect and install drivers", ttl: 30.minutes },
    "update_agent" => { label: "Update kiosk software", ttl: 30.minutes }
  }.freeze
  # These change what a kiosk is, or let whoever is standing at it do so.
  MANAGER_KINDS = %w[open_menu install_drivers update_agent].freeze
  STATUSES = %w[pending running done failed].freeze

  belongs_to :kiosk
  belongs_to :user, optional: true

  validates :kind, inclusion: { in: KINDS.keys }
  validates :status, inclusion: { in: STATUSES }

  before_validation(on: :create) { self.expires_at ||= KINDS.dig(kind, :ttl)&.from_now }
  after_create_commit { DeviceChannel.broadcast_to(kiosk, payload) }
  after_update_commit { kiosk.announce }

  scope :deliverable, -> { where(status: "pending", expires_at: Time.current..).order(:created_at) }

  def expired? = status == "pending" && expires_at.past?

  def label = KINDS.dig(kind, :label)

  def status_label
    return "Expired, kiosk was offline" if expired?

    { "pending" => "Waiting", "running" => "Running", "done" => "Done", "failed" => "Failed" }.fetch(status)
  end

  # The kiosk is told who asked, to put their name on what is done in the menu.
  def payload = { type: "command", id:, kind:, by: (user&.display_name if kind == "open_menu") }.compact

  def report!(status:, output: nil)
    return unless status.in?(%w[running done failed]) && !finished_at?

    update!(status:, output: output.to_s.scrub.last(20_000).presence, finished_at: (Time.current unless status == "running"))
  end
end
