# One device.
#
# `mode` is what we want of it and `applied_mode` is what it last confirmed.
# They are separate on purpose: after a panic, somebody needs to know which
# screens have really gone dark and which have merely been asked to.
class Kiosk < ApplicationRecord
  include Configurable

  MODES = %w[active paused locked panic].freeze
  SCREENS = { "paused" => "pause", "locked" => "lock", "panic" => "panic" }.freeze

  # Unambiguous when read off one screen and typed on another: no O/0, I/1, S/5, B/8.
  CODE_ALPHABET = "ACDEFGHJKLMNPQRTUVWXYZ234679".chars.freeze
  CODE_LENGTH = 8
  CODE_TTL = 24.hours
  TOKEN_PREFIX = "kiosk_"
  # Devices check in every 20 seconds.
  OFFLINE_AFTER = 50.seconds

  belongs_to :group, optional: true
  belongs_to :preset, optional: true
  has_many :commands, dependent: :delete_all
  has_many :captures, dependent: :delete_all
  has_many :audit_events, dependent: :nullify

  normalizes :name, with: ->(name) { name.squish }
  validates :name, presence: true, length: { maximum: 80 }, uniqueness: { case_sensitive: false }
  validates :mode, inclusion: { in: MODES }

  after_update_commit :push_state, if: -> { saved_changes.keys.intersect?(%w[name group_id preset_id settings mode]) }
  after_commit :announce, unless: -> { saved_changes.keys.difference(%w[last_seen_at updated_at telemetry]).empty? }
  after_destroy_commit { DeviceChannel.broadcast_to(self, { type: "removed" }) }

  scope :enrolled, -> { where.not(device_token_digest: nil) }
  scope :ordered, -> { order(Arel.sql("lower(kiosks.name)")) }

  # --- enrolment ---------------------------------------------------------

  def issue_code!
    update!(pairing_code: Array.new(CODE_LENGTH) { CODE_ALPHABET.sample(random: SecureRandom) }.join,
      pairing_code_expires_at: CODE_TTL.from_now)
  rescue ActiveRecord::RecordNotUnique
    retry
  end

  def code_valid? = pairing_code.present? && pairing_code_expires_at.future?

  def display_code = pairing_code&.scan(/.{1,4}/)&.join("-")

  # Swaps a code for a device token. The code is spent under a row lock, so two
  # devices racing with the same code cannot both win.
  def self.enroll!(code, hardware: {})
    normalized = code.to_s.upcase.gsub(/[^A-Z0-9]/, "")
    return if normalized.empty?

    transaction do
      kiosk = lock.find_by(pairing_code: normalized)
      next unless kiosk&.code_valid?

      token = TOKEN_PREFIX + SecureRandom.urlsafe_base64(32)
      kiosk.update!(device_token_digest: digest(token), enrolled_at: Time.current, pairing_code: nil,
        pairing_code_expires_at: nil, connected_at: nil, last_seen_at: nil, applied_mode: nil,
        applied_revision: nil, shutdown_reason: nil, telemetry: {}, hardware:)
      [ kiosk, token ]
    end
  end

  def self.authenticate(token)
    find_by(device_token_digest: digest(token)) if token.to_s.start_with?(TOKEN_PREFIX)
  end

  def self.digest(token) = Digest::SHA256.hexdigest(token)

  def enrolled? = device_token_digest.present?

  def unenroll!
    update!(device_token_digest: nil, enrolled_at: nil, connected_at: nil, last_seen_at: nil,
      applied_mode: nil, applied_revision: nil)
    DeviceChannel.broadcast_to(self, { type: "removed" })
  end

  # --- settings ----------------------------------------------------------

  def effective(key) = settings.fetch(key.to_s) { inherited(key).first }

  def inherited(key)
    if preset&.layer&.key?(key.to_s)
      [ preset.layer[key.to_s], "Preset: #{preset.name}" ]
    elsif group&.layer&.key?(key.to_s)
      [ group.layer[key.to_s], "Group: #{group.name}" ]
    else
      [ GlobalSetting.instance.effective(key), "Global default" ]
    end
  end

  def effective_settings
    SettingDefinition.defaults.merge(GlobalSetting.instance.settings, group&.layer || {}, preset&.layer || {}, settings)
      .slice(*SettingDefinition.keys)
  end

  # These two are changed in the room as well as here.
  LEVELS = %w[brightness volume].freeze

  # Set with the sliders in the staff menu.
  def adjusted_there!(level, value)
    return unless level.in?(LEVELS)

    with_lock { update!(settings: settings.merge(level => SettingDefinition.fetch(level).cast(value))) }
  rescue ArgumentError
    nil # Not a value we would have accepted from a person either.
  end

  # Any other settings changed in the staff menu: all of them, or none. Returns
  # what was wrong, by setting.
  def set_there!(changes)
    problems = {}
    values = changes.filter_map do |key, value|
      definition = SettingDefinition::ALL[key.to_s] or raise ArgumentError, "This dashboard does not have that setting."
      [ definition.key, definition.cast(value) ]
    rescue ArgumentError => e
      problems[key] = e.message
      nil
    end
    with_lock { update!(settings: settings.merge(values.to_h)) } if problems.empty?
    problems
  end

  # --- what the device is told -------------------------------------------

  def state_payload
    values = effective_settings
    links = Preset.with_home_page.where(id: values["launcher_link_ids"]).ordered.to_a
    screens = SCREENS.to_h { |mode, name| [ mode, screen_for(name, values) ] }

    state = {
      name:, group: group&.name, mode:,
      settings: values.except("allowed_urls", "blocked_urls", "launcher_link_ids", *SCREENS.values.map { |name| "#{name}_screen_id" }),
      allowed: allowed_patterns(values, links, screens.values),
      launcher: links.map(&:payload),
      staff_keys: StaffKey.opening(self).order(:id).map(&:payload),
      screens: screens.transform_values(&:payload),
      form: settings_form(values)
    }
    state.merge(revision: Digest::SHA256.hexdigest(state.to_json).first(16))
  end

  # Only a nudge. The channel works out what to send when it arrives.
  def push_state = DeviceChannel.broadcast_to(self, { type: "state" })

  def self.push_all(scope = all)
    scope.enrolled.includes(:preset, group: :preset).find_each(&:push_state)
  end

  def up_to_date? = applied_revision.present? && applied_revision == state_payload[:revision]

  # --- what the device tells us ------------------------------------------

  def online? = connected_at.present? && last_seen_at.present? && last_seen_at > OFFLINE_AFTER.ago

  def status
    return "waiting" unless enrolled?
    return online_status if online?
    return "powered_off" if shutdown_reason == "poweroff"

    last_seen_at ? "offline" : "installing"
  end

  def connected!
    update!(connected_at: Time.current, last_seen_at: Time.current, shutdown_reason: nil)
  end

  def disconnected!
    update!(connected_at: nil)
  end

  def heartbeat!(telemetry)
    before = [ online?, self.telemetry["staff_key"] ]
    update_columns(last_seen_at: Time.current, connected_at: connected_at || Time.current, telemetry: telemetry.to_h)
    announce unless before == [ true, telemetry["staff_key"] ]
  end

  def applied!(mode:, revision:)
    return unless mode.in?(MODES)

    update!(applied_mode: mode, applied_revision: revision.to_s.first(16))
  end

  def cameras = Array(hardware["cameras"]).grep(String)

  # USB drives in it now that a staff key could be written to, by id.
  def drives
    return {} unless online?

    Array(hardware["drives"]).grep(Hash).to_h { |drive| [ drive["id"].to_s, drive["name"].to_s.first(80) ] }
  end

  # Live camera frames pass through the cache and are never saved.
  def camera_cache_key = "camera-frame/#{id}"

  # Tells open dashboards to refresh. Carries no data: each viewer re-requests
  # the page and sees only what they are allowed to.
  def announce
    Turbo::StreamsChannel.broadcast_refresh_to("kiosks")
  end

  private

  def online_status
    return "active" if mode == "active" && applied_mode.in?([ nil, "active" ])

    mode == applied_mode ? mode : "pending_#{mode}"
  end

  # Every setting as the staff menu shows it, so that it matches the pages here.
  def settings_form(values)
    SettingDefinition::ALL.values.map do |definition|
      value = values[definition.key]
      value ||= Screen.built_in(definition.key.delete_suffix("_screen_id")).id if definition.type == :screen
      { key: definition.key, type: definition.type, section: SettingDefinition::SECTIONS[definition.section], label: definition.label,
        help: definition.help, min: definition.range&.min, max: definition.range&.max, unit: definition.unit,
        value:, options: form_options(definition) }.compact
    end
  end

  def form_options(definition)
    case definition.type
    when :choice then definition.choices.to_a
    when :links then Preset.with_home_page.ordered.pluck(:id, :name)
    when :screen then Screen.order(:name).pluck(:id, :name)
    end
  end

  def screen_for(name, values)
    Screen.find_by(id: values["#{name}_screen_id"]) || Screen.built_in(name)
  end

  def allowed_patterns(values, links, screens)
    patterns = values["allowed_urls"].dup
    if links.any?
      patterns.concat(links.flat_map(&:patterns))
    elsif values["home_url"].present? && patterns.empty?
      patterns << WebAddress.site_pattern(values["home_url"])
    end
    normalize = ->(list) { list.map { |pattern| WebAddress.normalize_pattern(pattern) }.uniq }
    { patterns: normalize.(patterns), blocked: normalize.(values["blocked_urls"]),
      pages: [ values["home_url"].presence, *links.map(&:url), *screens.filter_map { |screen| screen.payload[:url] } ].compact.uniq }
  end
end
