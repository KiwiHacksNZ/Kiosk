# Somebody who has signed in with a KiwiHacks Account.
#
# Signing in proves who you are and grants nothing. Access comes from a role:
# either one that covers every kiosk, or a membership covering one group.
class User < ApplicationRecord
  ROLES = %w[none viewer operator admin].freeze

  has_many :memberships, dependent: :delete_all
  has_many :groups, through: :memberships

  validates :uid, :email, presence: true
  validates :role, inclusion: { in: ROLES }

  def self.from_omniauth(auth)
    email = auth.info.email.to_s.downcase
    user = find_or_initialize_by(uid: auth.uid.to_s)
    user.assign_attributes(email:, name: auth.info.name.presence || user.name, last_signed_in_at: Time.current)
    user.role = "admin" if auth.extra&.email_verified && first_admin_emails.include?(email)
    user.save!
    user
  end

  # Who can get in before anyone has been given access.
  def self.first_admin_emails
    ENV.fetch("ADMIN_EMAILS", "").downcase.split(/[\s,]+/).reject(&:empty?)
  end

  def admin? = role == "admin"

  def display_name = name.presence || email

  # viewer:   see kiosks, their status and their previews
  # operator: run them — pause, lock, panic, reload, assign links, view camera
  # manager:  change their settings and add or remove kiosks
  # admin:    everything, including people and global defaults
  LEVELS = { "none" => 0, "viewer" => 1, "operator" => 2, "manager" => 3, "admin" => 4 }.freeze

  def level_for(group)
    [ LEVELS.fetch(role), (LEVELS.fetch(group_roles[group.id], 0) if group) ].compact.max
  end

  def can?(level, group) = level_for(group) >= LEVELS.fetch(level.to_s)

  # Is there anywhere at all this person has this level of access?
  def can_anywhere?(level)
    ([ role ] + group_roles.values).any? { |held| LEVELS.fetch(held) >= LEVELS.fetch(level.to_s) }
  end

  def groups_at(level)
    return Group.all if LEVELS.fetch(role) >= LEVELS.fetch(level.to_s)

    Group.where(id: group_roles.select { |_, held| LEVELS.fetch(held) >= LEVELS.fetch(level.to_s) }.keys)
  end

  def kiosks_at(level)
    return Kiosk.all if LEVELS.fetch(role) >= LEVELS.fetch(level.to_s)

    Kiosk.where(group_id: groups_at(level).select(:id))
  end

  private

  def group_roles = @group_roles ||= memberships.pluck(:group_id, :role).to_h
end
