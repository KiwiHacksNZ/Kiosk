# Every setting a kiosk understands, with its type and built-in default.
#
# A setting can be given a value globally, on a group, or on a kiosk, and the
# most specific one wins. Forms, validation and the payload sent to devices are
# all generated from this list, so adding a setting here adds it everywhere on
# the dashboard; the device agent then has to act on it.
class SettingDefinition
  Definition = Struct.new(:key, :type, :default, :section, :label, :help, :range, :unit, :choices, keyword_init: true) do
    # Turns form input into the value to store. Raises ArgumentError with a
    # message fit to show the person who typed it.
    def cast(value)
      case type
      when :boolean
        ActiveModel::Type::Boolean.new.cast(value) || false
      when :integer
        number = Integer(value.to_s.strip, 10, exception: false)
        raise ArgumentError, "#{label} must be a whole number" if number.nil?
        raise ArgumentError, "#{label} must be between #{range.min} and #{range.max}" unless range.cover?(number)

        number
      when :url
        url = value.to_s.strip
        raise ArgumentError, "#{label} must be a full web address, like https://example.com" unless url.empty? || WebAddress.valid?(url)

        url
      when :url_list
        patterns = (value.is_a?(Array) ? value : value.to_s.split(/[\s,]+/)).map { |entry| entry.to_s.strip }.reject(&:empty?).uniq
        bad = patterns.reject { |pattern| WebAddress.valid_pattern?(pattern) }
        raise ArgumentError, "#{label}: #{bad.first} is not a domain or path" if bad.any?

        patterns
      when :shortcuts
        shortcuts = (value.is_a?(Array) ? value : value.to_s.split(/[\r\n,]+/)).map { |entry| entry.to_s.strip }.reject(&:empty?)
        shortcuts.map { |entry| Shortcut.normalize(entry) or raise ArgumentError, "#{label}: #{entry} is not a shortcut, like Ctrl+W" }.uniq
      when :camera
        name = value.to_s.squish
        raise ArgumentError, "#{label} is too long" if name.length > 200

        name
      when :cameras
        names = Array(value).map { |name| name.to_s.squish }.reject(&:empty?).uniq
        raise ArgumentError, "#{label}: too many" if names.size > 50 || names.any? { |name| name.length > 200 }

        names
      when :choice
        raise ArgumentError, "#{label} can't be that" unless choices.key?(value.to_s)

        value.to_s
      when :links
        Preset.with_home_page.where(id: Array(value).reject(&:blank?)).order(:position, :name).ids
      when :screen
        value.present? && Screen.exists?(id: value) ? value : nil
      end
    end
  end

  def self.define(key, type, default, section, label, help = nil, range: nil, unit: nil, choices: nil)
    ALL[key.to_s] = Definition.new(key: key.to_s, type:, default:, section:, label:, help:, range:, unit:, choices:)
  end

  ALL = {}
  SECTIONS = {
    "browsing" => "Browsing",
    "inactivity" => "Inactivity",
    "input" => "Input",
    "devices" => "Camera, sound and display",
    "screens" => "Screens",
    "monitoring" => "Monitoring"
  }.freeze

  define :home_url, :url, "", "browsing", "Home page", "Where the kiosk starts, and where it returns after inactivity."
  define :allowed_urls, :url_list, [], "browsing", "Allowed sites",
    "One per line. A domain such as example.com includes its subdomains; example.com/check-in allows only that path. * stands for any part of a name, as in shop-*.example.com or example.com/*/check-in. The home page's own domain is allowed too, unless you list only parts of it. Anything embedded from another site, such as a map or video, needs listing too."
  define :unrestricted, :boolean, false, "browsing", "Allow any site",
    "People can go anywhere except the blocked sites. Allowed sites then only decides who gets the camera and other permissions."
  define :blocked_urls, :url_list, [], "browsing", "Blocked sites",
    "One per line, written like allowed sites. These never open, even if they are also allowed. The home page and the launcher's own pages still do."
  define :launcher_link_ids, :links, [], "browsing", "Launcher",
    "Choose presets to show as buttons on the home screen. Each opens its home page and allows its sites; its other settings are not used. With none chosen, the kiosk opens its home page."
  define :allow_popups, :boolean, false, "browsing", "Allow pop-up windows",
    "Some sign-in pages need one. When off, pop-ups open in the main window instead."

  define :idle_reset, :boolean, true, "inactivity", "Return home when nobody is using it"
  define :idle_timeout_seconds, :integer, 120, "inactivity", "After", nil, range: 10..86_400, unit: "seconds"
  define :clear_data_on_idle, :boolean, false, "inactivity", "Clear cookies and logins too",
    "Signs people out of every site when the kiosk returns home."
  define :refresh_minutes, :integer, 0, "inactivity", "Reload while idle every",
    "Keeps an unattended display fresh. 0 turns it off.", range: 0..1440, unit: "minutes"
  define :screen_off_minutes, :integer, 0, "inactivity", "Turn the display off after",
    "Any touch or key wakes it. 0 keeps it on.", range: 0..1440, unit: "minutes"

  define :touch_enabled, :boolean, true, "input", "Touchscreen"
  define :keyboard_enabled, :boolean, true, "input", "Keyboard"
  define :trackpad_enabled, :boolean, true, "input", "Trackpad and mouse"
  define :usb_input_enabled, :boolean, false, "input", "USB keyboards and mice",
    "When off, anything plugged in that types or points is ignored, including devices that only pretend to be keyboards. Built-in ones keep working."
  define :blocked_shortcuts, :shortcuts, Shortcut::DEFAULTS, "input", "Blocked shortcuts",
    "One per line, such as Ctrl+W. These never reach the browser."
  define :on_screen_keyboard, :boolean, false, "input", "On-screen keyboard", "Appears when a text field is tapped."

  define :camera_enabled, :boolean, true, "devices", "Camera"
  define :camera_name, :camera, "", "devices", "Which camera",
    "For kiosks with more than one. Websites, live viewing and the staff menu's test use it. A kiosk without the chosen camera uses its first one."
  # Counted the same way as `rotation`.
  define :camera_rotation, :choice, "0", "devices", "Turn the camera",
    "For a camera whose picture is upside down, sideways or back to front. Websites, live viewing and the staff menu's test all see it turned. Applies to every camera on the kiosk.",
    choices: { "0" => "Normal", "180" => "Upside down", "270" => "Quarter turn clockwise", "90" => "Quarter turn anticlockwise", "mirror" => "Mirrored" }.freeze
  define :blocked_cameras, :cameras, [], "devices", "Cameras to turn off",
    "Nothing on the kiosk can use or see these, and they can't be viewed from here either."
  define :microphone_enabled, :boolean, true, "devices", "Microphone"
  define :speakers_enabled, :boolean, true, "devices", "Speakers"
  define :auto_grant_permissions, :boolean, true, "devices", "Grant site permissions automatically",
    "Allowed sites can use the camera, microphone, location and notifications without asking. Sites that are only open because any site is do not get this."
  define :volume, :integer, 70, "devices", "Volume", nil, range: 0..100, unit: "%"
  define :brightness, :integer, 80, "devices", "Brightness", nil, range: 5..100, unit: "%"
  # How far the display turns the picture, anticlockwise.
  define :rotation, :choice, "0", "devices", "Turn the picture",
    "For a device that is mounted upside down or on its side, or folded over. Touch turns with it.",
    choices: { "0" => "Normal", "180" => "Upside down", "270" => "Quarter turn clockwise", "90" => "Quarter turn anticlockwise" }.freeze
  define :power_saving, :boolean, true, "devices", "Low power mode"

  define :pause_screen_id, :screen, nil, "screens", "When paused"
  define :lock_screen_id, :screen, nil, "screens", "When locked"
  define :panic_screen_id, :screen, nil, "screens", "On panic"

  define :screenshot_seconds, :integer, 60, "monitoring", "Take a preview every",
    "A small, low-quality picture for the dashboard. 0 turns it off.", range: 0..3600, unit: "seconds"
  define :remote_camera, :boolean, true, "monitoring", "Allow live camera viewing",
    "The kiosk shows a notice on its own screen while someone is watching."

  ALL.freeze

  class << self
    def fetch(key) = ALL.fetch(key.to_s)
    def keys = ALL.keys
    def defaults = ALL.transform_values(&:default)
    def in_section(section) = ALL.values.select { |definition| definition.section == section }
  end
end
