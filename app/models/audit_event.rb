class AuditEvent < ApplicationRecord
  belongs_to :user, optional: true
  belongs_to :kiosk, optional: true
  belongs_to :group, optional: true

  scope :recent, -> { order(created_at: :desc) }

  # Names are copied so the record still reads properly once a person, kiosk or
  # group has been removed.
  def self.record!(action, user:, kiosk: nil, group: nil, subject: nil, **details)
    create!(action:, user:, kiosk:, group: group || kiosk&.group, details:,
      actor_name: user&.display_name, subject_name: subject || kiosk&.name || group&.name)
  end

  # Something done at the kiosk itself with a staff key. It may have happened
  # while the kiosk was offline, so it says when; the kiosk's clock can be wrong.
  def self.record_from_kiosk!(kiosk, id:, action:, at:, key_id: nil, key_name: nil, detail: nil, settings: nil)
    return unless action.in?(StaffKey::ACTIONS) && id.to_s.match?(/\A\h{8}(-\h{4}){3}-\h{12}\z/)
    return if exists?(device_event_id: id)

    key = StaffKey.find_by(id: key_id) if key_id
    happened = Time.zone.at(at.to_i).clamp(1.year.ago, Time.current)
    key&.update_columns(last_used_at: [ key.last_used_at, happened ].compact.max) unless action == "refused"
    create!(action: "staff_menu.#{action}", kiosk:, group: kiosk.group, subject_name: kiosk.name, device_event_id: id,
      actor_name: key&.name || key_name.to_s.first(60).presence, created_at: happened,
      details: { note: detail.to_s.first(100).presence, settings: settings&.first(100)&.map { |key| key.to_s.first(60) } }.compact)
  rescue ActiveRecord::RecordNotUnique
    nil
  end
end
