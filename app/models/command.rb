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
    "write_key" => { label: "Write a staff key", ttl: 1.minute },
    "install_drivers" => { label: "Detect and install drivers", ttl: 30.minutes },
    "update_agent" => { label: "Update software", ttl: 30.minutes }
  }.freeze
  # These change what a kiosk is, or let whoever is standing at it do so.
  MANAGER_KINDS = %w[open_menu install_drivers update_agent].freeze
  # Only from the staff keys page, which says which key and which drive.
  ADMIN_KINDS = %w[write_key].freeze
  STATUSES = %w[pending running done failed].freeze

  belongs_to :kiosk
  belongs_to :user, optional: true
  belongs_to :staff_key, optional: true

  validates :kind, inclusion: { in: KINDS.keys }
  validates :staff_key, :drive, presence: true, on: :create, if: -> { kind == "write_key" }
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
  def payload = { type: "command", id:, kind:, by: (user&.display_name if kind == "open_menu"), drive: }.compact

  # The kiosk makes a staff key itself and answers with the public half. The key it
  # is for was settled when an admin asked, so the kiosk has no say in that.
  def report!(status:, output: nil, public_key: nil)
    return unless status.in?(%w[running done failed]) && !finished_at?

    if kind == "write_key" && status == "done" && (problem = refuse_key(public_key))
      status, output = "failed", problem
    end

    update!(status:, output: output.to_s.scrub.last(20_000).presence, finished_at: (Time.current unless status == "running"))
  end

  private

  # Takes the key a kiosk has made, or says why not.
  def refuse_key(public_key)
    return "It took too long, so the key was not accepted." if created_at < 5.minutes.ago
    return "The key was revoked or expired meanwhile." if staff_key.nil? || staff_key.expired?

    "The kiosk did not send a usable key." unless staff_key.accept!(public_key)
  end
end
