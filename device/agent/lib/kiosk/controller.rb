# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "monitor"
require "kiosk/log"
require "kiosk/allowlist"
require "kiosk/browser"
require "kiosk/browser_policy"
require "kiosk/inputs"
require "kiosk/key_drive"
require "kiosk/local_server"
require "kiosk/server_link"
require "kiosk/staff_log"
require "kiosk/system"

module Kiosk
  # Makes the device match what the dashboard asked for, and keeps it that way.
  #
  # The dashboard sends a complete description of the wanted state rather than
  # a series of changes. The last one is saved, so a kiosk that starts up with
  # no network comes back exactly as it was, including still being shut down.
  class Controller
    CONFIG = "/etc/kiosk"
    DATA = "/var/lib/kiosk"
    LOCAL = Allowlist::LOCAL
    # In memory, so it is gone after a restart of the machine but not of the agent.
    UPDATE_CHECKED = "/run/kiosk-update-checked"
    RETRY_EVERY = 5
    # Long enough for a cold start on a slow machine.
    STUCK_AFTER = 90
    # How long after the machine starts to go on expecting a network. Wi-Fi often
    # takes longer than the browser does.
    NETWORK_WITHIN = 30
    # A key forgotten in a kiosk should not leave the menu open for the next person.
    STAFF_IDLE = 300
    # What the staff menu can change, with the same limits as the dashboard.
    LEVELS = { "brightness" => 5..100, "volume" => 0..100 }.freeze

    # Settings that can be changed here at once. The rest are lists and addresses
    # that the dashboard checks and works out other things from.
    CHANGED_HERE = %w[boolean integer choice camera cameras].freeze

    attr_reader :state
    # Which page of the staff menu is open, to come back to if the browser restarts.
    attr_accessor :staff_page

    def initialize
      @lock = Monitor.new
      @server = File.read("#{CONFIG}/server").strip
      @state = load_state
      @version = System.read(File.expand_path("../../VERSION", __dir__)) || "development"
      @inputs = Inputs.new
      @browser = Browser.new
      @key_drive = KeyDrive.new
      @staff_log = StaffLog.new("#{DATA}/staff-log.json")
      @commands = Queue.new
      @answers = {}
      @camera_until = @reset_at = @refreshed_at = @previewed_at = @retried_at = 0
      @display_on = true
      @inputs.on_change = method(:report_hardware)
      @browser.on_unreachable = method(:unreachable)
      @browser.on_restarted = lambda do
        @turned = nil
        @needs_showing = true
        apply_hardware # Some of it may not have been there when we started.
      end
    end

    def run
      apply(@state)
      background("local pages") { LocalServer.new(self).run }
      background("input devices") { @inputs.watch }
      background("input activity") { @inputs.listen }
      background("commands") { loop { run_command(@commands.pop) } }
      background("camera") { loop { camera_step } }
      background("staff keys") { watch_for_keys }
      background("reports") { loop { sleep(20) && report } }
      background("dashboard") { stay_linked }
      loop do
        Kiosk.attempt("Housekeeping") { tick }
        sleep(@browser.ready? ? 0.5 : 0.1) # So the first page is not kept waiting.
      end
    end

    # --- wanted state ------------------------------------------------------

    def enrolled? = !@token.nil?

    def mode = enrolled? ? @state.fetch("mode", "active") : "active"

    def settings = @state.fetch("settings", {})

    def open? = mode == "active"

    # What fills the screen when nobody has gone anywhere else.
    def home
      return "#{LOCAL}/staff" if @staff
      return "#{LOCAL}/enroll" unless enrolled?
      return screen["url"] || "#{LOCAL}/screen" unless open?
      return "#{LOCAL}/launcher" if @state.fetch("launcher", []).any?

      settings["home_url"].to_s.empty? ? "#{LOCAL}/welcome" : settings["home_url"]
    end

    def screen = @state.dig("screens", mode) || {}

    # --- for the pages the kiosk serves itself -------------------------------

    # A kiosk that has never reached the dashboard has no keys to check against,
    # and may have been given the wrong Wi-Fi, so it has to be fixable without one.
    def staff_menu_open_to_all? = !enrolled? || !File.exist?("#{DATA}/has-connected")

    def staff_menu? = !@staff.nil? || staff_menu_open_to_all?

    # Done from the staff menu. Written down before it is done, because some of
    # these end the connection or the machine.
    def staff_action(action, detail = nil, **more)
      return unless @staff # A kiosk that is not set up yet has nobody to name.

      @staff_used_at = now
      send_staff_event(@staff_log.add(action, key: @staff, detail:, **more))
    end

    def levels
      { brightness: settings.fetch("brightness", 80), volume: settings.fetch("volume", 70),
        dimmable: System.backlights.any?, muted: settings["speakers_enabled"] == false }
    end

    # Takes effect here at once, network or not. The record of it is also how the
    # dashboard learns the new value and makes it this kiosk's own setting.
    def adjust(name, value)
      return unless LEVELS.key?(name) && value.is_a?(Numeric)

      value = value.round.clamp(LEVELS[name])
      staff_action("#{name}_changed", "#{value}%")
      @lock.synchronize do
        next unless @staff

        @state = with_unsent_changes(@state)
        @applied &&= @applied.merge("settings" => settings)
        save_state
      end
      return System.brightness = value if name == "brightness"

      System.set_sound(speakers: settings.fetch("speakers_enabled", true), microphone: settings.fetch("microphone_enabled", true), volume: value)
    end

    # The dashboard's own list, with what is true here now.
    def settings_form
      cameras = System.cameras
      @state.fetch("form", []).map do |entry|
        value = settings.fetch(entry["key"], entry["value"])
        options = case entry["type"]
        when "camera" then [ [ "", "First one found" ], *(cameras | [ value ]).reject(&:empty?).map { |name| [ name, name ] } ]
        when "cameras" then (cameras | value).map { |name| [ name, name ] }
        else entry["options"]
        end
        entry.merge("value" => value, "options" => options)
      end
    end

    # All of them or none, so that the browser restarts once at most. Returns what
    # went wrong, if anything did: `problems` by setting, or one `error`.
    def change_settings(changes)
      form = @state.fetch("form", []).to_h { |entry| [ entry["key"], entry ] }
      return { error: "This can't be changed here." } unless @staff && changes.is_a?(Hash) && changes.any?

      problems = changes.to_h { |key, value| [ key, problem_with(form[key], value) ] }.compact
      return { problems: } if problems.any?
      return ask_dashboard(changes) unless changes.keys.all? { |key| CHANGED_HERE.include?(form[key]["type"]) }

      staff_action("setting_changed", settings: changes)
      @lock.synchronize { apply(@state) }
      {}
    end

    # Only with a key in: a menu opened from the dashboard is there for whoever
    # is standing at the kiosk.
    def terminal_allowed? = !@staff_drive.nil?

    def open_terminal
      terminal = Object.new
      @lock.synchronize do
        return "Put a staff key in to use the terminal." unless terminal_allowed?
        return if @terminal

        @terminal = terminal
        apply_inputs
      end
      staff_action("terminal_opened")
      Thread.new do
        Kiosk.attempt("The terminal") { System.run_terminal or Kiosk.log("The terminal closed with an error") }
        @lock.synchronize do
          next unless @terminal.equal?(terminal) # Closed by us, and seen to.

          @terminal = nil
          @staff_used_at = now
          apply_inputs
        end
      end
      nil
    end

    def staff_name = @staff&.fetch("name")

    def leave_staff_menu
      @staff_page = nil
      @lock.synchronize { @staff ? close_staff_menu("done") : go_home }
    end

    def diagnostics
      telemetry = System.telemetry
      { connected: connected?, version: @version, browser: @browser.version, mode:,
        address: telemetry[:ip], wifi: telemetry[:wifi_ssid], signal: telemetry[:wifi_signal],
        **telemetry.slice(:battery, :battery_watts, :battery_minutes, :charging), temperature: telemetry[:temperature], uptime: telemetry[:uptime],
        inputs: @inputs.summary, blocked_usb: @inputs.blocked_usb, cameras: System.hardware[:cameras], log: RECENT.last(12) }
    end

    def enroll(code)
      answer = ServerLink.enroll(@server, code)
      return answer["error"] || "That didn't work. Try again." unless answer["token"]

      File.write("#{CONFIG}/token", answer["token"], perm: 0o600)
      @token = answer["token"]
      @linking&.stop
      nil
    end

    def go_home
      @offline = nil
      @needs_showing = true
    end

    def restart_browser = @browser.restart

    def connected? = @link&.connected?

    private

    def background(name)
      Thread.new do
        loop do
          yield
        rescue StandardError => e
          Kiosk.log "#{name}: #{e.class}: #{e.message}\n#{e.backtrace.first(3).join("\n")}"
          sleep 2
        end
      end
    end

    def load_state
      @token = System.read("#{CONFIG}/token")
      @token = nil if @token.to_s.empty?
      JSON.parse(File.read("#{DATA}/state.json"))
    rescue SystemCallError, JSON::ParserError
      {}
    end

    def save_state
      FileUtils.mkdir_p(DATA)
      File.write("#{DATA}/state.json.new", JSON.generate(@state), perm: 0o600)
      File.rename("#{DATA}/state.json.new", "#{DATA}/state.json")
    end

    # Input goes first. When this is a panic, nothing else matters as much, and
    # nothing after it can fail in a way that leaves the screen usable.
    def apply(state)
      @lock.synchronize do
        was_showing = home
        # Being shut down while the menu is open means now, not afterwards.
        close_staff_menu("the kiosk was #{{ 'panic' => 'panicked' }.fetch(state['mode'], state['mode'])}") if @staff && state.fetch("mode", "active") != mode && state["mode"] != "active"
        @state = state = with_unsent_changes(state)
        close_staff_menu("the key was revoked or replaced") if @staff && !staff_key_valid?
        apply_inputs
        save_state

        apply_allowlist
        @browser.allow_popups = settings["allow_popups"]
        @needs_showing = true if @applied.nil? || was_showing != home || @applied["mode"] != mode || @applied["launcher"] != state["launcher"] || @applied["screens"] != state["screens"]
        settle

        policy_changed = BrowserPolicy.write({ "camera_enabled" => true, "microphone_enabled" => true }.merge(settings), site_rules)
        # Also what ends the use of a camera that has just been turned off.
        cameras_changed = block_cameras
        restart_for(policy_changed ? "its rules changed" : "the cameras it may use changed") if (policy_changed || cameras_changed) && @browser.ready?
        Kiosk.attempt("Page tools") do
          @browser.configure_page({ onScreenKeyboard: settings["on_screen_keyboard"] == true, sites: site_rules.to_page },
            camera: settings["camera_name"].to_s, camera_turn: settings.fetch("camera_rotation", "0"))
        end
        apply_hardware if settings != @applied&.fetch("settings", nil)
        @applied = state
      end
    end

    def restart_for(reason)
      Kiosk.log "Restarting the browser: #{reason}"
      @browser.restart
    end

    def block_cameras = System.block_cameras(settings.fetch("blocked_cameras", []))

    # What staff set here stands until the dashboard has heard about it.
    def with_unsent_changes(state)
      changes = {}
      types = state.fetch("form", []).to_h { |entry| entry.values_at("key", "type") }
      @staff_log.each do |event|
        name = event["action_taken"].delete_suffix("_changed")
        changes[name] = event["detail"].to_i if LEVELS.key?(name)
        # Older versions wrote down one at a time.
        set = event["settings"] || { event["setting"] => event["value"] }
        changes.merge!(set.select { |key, _| CHANGED_HERE.include?(types[key]) })
      end
      changes.empty? || !state["settings"] ? state : state.merge("settings" => state["settings"].merge(changes))
    end

    def acceptable?(entry, value)
      case entry["type"]
      when "boolean" then [ true, false ].include?(value)
      when "integer" then value.is_a?(Integer) && value.between?(entry["min"], entry["max"])
      when "choice" then entry["options"].any? { |option, _| option == value }
      when "camera" then value.is_a?(String) && value.length <= 200
      when "cameras" then value.is_a?(Array) && value.size <= 50 && value.all? { |name| name.is_a?(String) && name.length <= 200 }
      end
    end

    def problem_with(entry, value)
      return "This can't be changed here." unless entry
      return ("This one is checked by the dashboard, which can't be reached." unless connected?) unless CHANGED_HERE.include?(entry["type"])

      "That is not something this can be set to." unless acceptable?(entry, value)
    end

    # It sends everything back as one new state, which is when they take effect.
    def ask_dashboard(changes)
      @staff_used_at = now
      event = @staff_log.add("setting_changed", key: @staff, settings: changes)
      answer = @answers[event[:id]] = Queue.new
      send_staff_event(event)
      reply = answer.pop(timeout: 8)
      return { error: "The dashboard has not answered yet. These will change once it does." } unless reply

      { problems: reply["problems"], error: reply["problem"] }.compact
    ensure
      @answers.delete(event[:id]) if event
    end

    def apply_inputs
      # Editors in the terminal need the keys that browsers must not have.
      @inputs.block_shortcuts(@terminal ? [] : settings.fetch("blocked_shortcuts", KeyFilter::DEFAULT))
      # A machine with nothing to protect yet may need one to type its code, and
      # one with only a touchscreen needs one for the terminal.
      @inputs.allow_usb(!enrolled? || !@terminal.nil? || settings["usb_input_enabled"] == true)
      return @inputs.enable(touch: true, keyboard: true, pointer: true) if @staff
      return @inputs.disable_all unless open?

      @inputs.enable(touch: settings.fetch("touch_enabled", true), keyboard: settings.fetch("keyboard_enabled", true),
        pointer: settings.fetch("trackpad_enabled", true))
    end

    # With the staff menu open nothing else can be reached, so that a key does
    # not give anybody the use of a kiosk that is shut down.
    def apply_allowlist
      @browser.allowlist = @staff ? Allowlist.new({}) : site_rules
    end

    def site_rules = Allowlist.new(@state.fetch("allowed", {}).merge("unrestricted" => settings["unrestricted"] == true))

    # --- staff keys ------------------------------------------------------------

    def watch_for_keys
      drives = []
      loop do
        @key_drive.check do |event, id, files|
          @lock.synchronize { event == :inserted ? key_inserted(id, files) : key_removed(id) }
        end
        report_hardware if drives != (drives = @key_drive.list)
        sleep 0.5
      end
    end

    def key_inserted(drive, files)
      return unless enrolled?

      key = KeyDrive.match(files, @state.fetch("staff_keys", []))
      return send_staff_event(@staff_log.add("refused", detail: "not a key for this kiosk")) unless key
      return if @staff

      @staff, @staff_drive, @staff_used_at = key, drive, now
      send_staff_event(@staff_log.add("opened", key:))
      staff_menu_changed
    end

    # Asked for on the dashboard, by somebody it has already checked.
    def open_staff_menu(name)
      @lock.synchronize do
        next if @staff

        @staff, @staff_used_at = { "id" => nil, "name" => name.to_s }, now
        send_staff_event(@staff_log.add("opened", key: @staff, detail: "from the dashboard"))
        staff_menu_changed
      end
      nil
    end

    def key_removed(drive)
      close_staff_menu("key removed") if @staff && drive == @staff_drive
    end

    # Opening it again takes putting the key in again.
    def close_staff_menu(reason)
      stop_terminal
      send_staff_event(@staff_log.add("closed", key: @staff, detail: reason))
      @staff = @staff_drive = @staff_page = nil
      staff_menu_changed
    end

    # Nobody may type in it once the key is out, not even while it closes.
    def stop_terminal
      return unless @terminal

      @terminal = nil
      @inputs.disable_all
      System.close_terminal
    end

    def staff_menu_changed
      apply_inputs
      apply_allowlist
      go_home
      report
    end

    def staff_key_valid?
      return true unless @staff_drive

      current = @state.fetch("staff_keys", []).find { |key| key["id"] == @staff["id"] && key["public_key"] == @staff["public_key"] }
      current && (current["expires_at"].nil? || current["expires_at"] > Time.now.to_i)
    end

    def manage_staff_menu(idle)
      if !staff_key_valid? then close_staff_menu("the key expired")
      elsif idle >= STAFF_IDLE && now - @staff_used_at >= STAFF_IDLE then close_staff_menu("nobody was using it")
      end
    end

    def send_staff_event(event) = @link&.perform("staff_event", event)

    def apply_hardware
      return if settings.empty?

      System.brightness = settings["brightness"]
      System.low_power = settings["power_saving"]
      @sound_pending = true
    end

    # Puts the right thing on screen and, once it is there, says so.
    def settle
      return unless @browser.ready? && @needs_showing
      # Better the boot screen for a moment longer than "no connection".
      return if !home.start_with?(LOCAL) && network_coming?

      @needs_showing = false
      @offline = nil
      @browser.show(home)
      acknowledge
    rescue DevTools::Error => e
      @needs_showing = true
      Kiosk.log "Will try again to show #{home}: #{e.message}"
    end

    # Names can be looked up a moment after there is an address.
    def network_coming?
      return false if now >= NETWORK_WITHIN

      @addressed_at = System.address && (@addressed_at || now)
      @addressed_at.nil? || now - @addressed_at < 1
    end

    def acknowledge
      @lock.synchronize do
        @link&.perform("applied", { mode:, revision: @state["revision"], number: @acknowledged = @acknowledged.to_i + 1 }) if @state["revision"]
      end
    end

    # --- every half second ---------------------------------------------------

    def tick
      @lock.synchronize do
        attached = @browser.ensure_attached
        revive_browser(attached)
        # One may have been plugged in since.
        restart_for("the cameras it may use changed") if block_cameras && attached
        settle
        turn_display if attached
        @browser.forget_past if attached
        @browser.repaint if attached && @inputs.cursor_changed?
        apply_sound if @sound_pending && attached
        next unless attached

        idle = @inputs.idle_seconds
        manage_staff_menu(idle) if @staff
        manage_display(idle)
        retry_offline if @offline
        manage_inactivity(idle) if open? && enrolled? && !@offline && !@staff
      end
      take_preview
    end

    # systemd restarts a browser that exits. This is for one that hangs.
    def revive_browser(attached)
      @attached_at = now if attached || @attached_at.nil?
      return if now - @attached_at < STUCK_AFTER

      Kiosk.log "The browser has not answered for #{STUCK_AFTER} seconds. Restarting it."
      @attached_at = now
      @browser.restart
    end

    # Tried again if it fails, because the display may still be starting.
    def turn_display
      wanted = settings.fetch("rotation", "0")
      return if wanted == @turned || now - (@turn_tried_at || 0) < 3

      @turn_tried_at = now
      return unless System.rotate(wanted)

      @inputs.rotate(wanted)
      @turned = wanted
    end

    # Sound comes up with the kiosk user's session, a little after boot.
    def apply_sound
      return if now - (@sound_tried_at || 0) < 3

      @sound_tried_at = now
      @sound_pending = !System.set_sound(speakers: settings["speakers_enabled"], microphone: settings["microphone_enabled"], volume: settings["volume"])
    end

    def manage_inactivity(idle)
      used_since_reset = now - idle > @reset_at
      if settings["idle_reset"] && used_since_reset && idle >= settings["idle_timeout_seconds"]
        @reset_at = @refreshed_at = now
        settings["clear_data_on_idle"] ? @browser.clear_data : go_home
      elsif settings["refresh_minutes"].to_i.positive? && idle >= 30 && now - @refreshed_at >= settings["refresh_minutes"] * 60
        @refreshed_at = now
        @browser.reload
      end
    end

    # Only when there is something left that could wake it again.
    def manage_display(idle)
      minutes = settings["screen_off_minutes"].to_i
      wakeable = settings.values_at("touch_enabled", "keyboard_enabled", "trackpad_enabled").any?
      wanted = !(open? && !@staff && wakeable && minutes.positive? && idle >= minutes * 60)
      return if wanted == @display_on

      System.display_on = @display_on = wanted
    end

    def take_preview
      seconds = settings["screenshot_seconds"].to_i
      return unless seconds.positive? && connected? && @browser.ready? && @display_on && now - @previewed_at >= seconds

      @previewed_at = now
      @commands << { "kind" => "preview" }
    end

    # --- when a page can't be reached ----------------------------------------

    def unreachable(address)
      return if @offline

      @offline = address
      @retried_at = now
      # A shut-down screen that is itself a web page still has to say something.
      @browser.visit(open? ? "#{LOCAL}/offline" : "#{LOCAL}/screen")
    end

    def retry_offline
      return if now - @retried_at < RETRY_EVERY || @checking

      @retried_at = now
      address = URI(@offline)
      @checking = Thread.new do
        Socket.tcp(address.host, address.port, connect_timeout: 4).close
        go_home
      rescue SystemCallError, SocketError
        nil
      ensure
        @checking = nil
      end
    end

    # --- messages --------------------------------------------------------------

    def stay_linked
      sleep 1 until enrolled?
      sleep 0.2 while network_coming? # Failing first would mean waiting longer to try again.
      @linking = @link = ServerLink.new(server: @server, token: @token)
      @link.run { |message| receive(message) }
      sleep 0.2
    end

    def receive(message)
      case message["type"]
      when "connected"
        FileUtils.touch("#{DATA}/has-connected")
        @lock.synchronize { apply_hardware } # The Wi-Fi is certain to be there now.
        report
        report_hardware
        @staff_log.each { |event| send_staff_event(event) }
        finish_update
      when "state"
        apply(message["state"])
        # Also when nothing changed: the dashboard may have missed the last one.
        acknowledge unless @needs_showing
      when "software" then update_after_start(message["version"])
      when "command" then @commands << message
      when "camera" then @camera_until = now + message["seconds"].to_i.clamp(0, 30)
      when "recorded"
        @staff_log.recorded(message["id"])
        @answers[message["id"]]&.push(message)
      when "removed" then forget
      end
    end

    # Taken off the dashboard. The screen asks for a new code, and nothing from
    # before is kept.
    def forget
      @lock.synchronize do
        FileUtils.rm_f([ "#{CONFIG}/token", "#{DATA}/state.json" ])
        stop_terminal
        @token = @staff = @staff_drive = nil
        @staff_log.clear
        @link&.stop
        apply({})
        @browser.clear_data
      end
    end

    def report
      @link&.perform("heartbeat", { telemetry: System.telemetry.merge(
        url: @browser.url.to_s[0, 500], title: @browser.title.to_s[0, 200], agent_version: @version,
        browser: @browser.version, staff_key: staff_name, display_on: @display_on, idle_seconds: @inputs.idle_seconds.round
      ) })
    end

    def report_hardware
      @link&.perform("hardware", { hardware: System.hardware.merge(inputs: @inputs.summary, blocked_usb: @inputs.blocked_usb, drives: @key_drive.list) })
    end

    # --- commands ----------------------------------------------------------------

    def run_command(command)
      return upload("preview") if command["kind"] == "preview"

      id = command["id"]
      output = case command["kind"]
      when "reload" then @browser.ready? && @browser.reload && nil
      when "clear_data" then @browser.clear_data && nil
      when "restart_browser" then @browser.restart && nil
      when "screenshot" then upload("full")
      when "open_menu" then open_staff_menu(command["by"])
      when "close_menu" then @lock.synchronize { @staff && close_staff_menu("from the dashboard") } && nil
      when "write_key"
        public_key, name = @key_drive.write(command["drive"])
        return result(id, "done", "Saved as #{name}", public_key:)
      when "install_drivers" then return install_drivers(id)
      when "update_agent" then return update_agent(id)
      when "reboot", "poweroff"
        result(id, "done")
        @link.perform("going_down", { reason: command["kind"] })
        sleep 0.5 # Let the goodbye out before the network goes.
        return System.public_send(command["kind"])
      else raise ArgumentError, "This kiosk does not know how to do that. Update its software."
      end
      result(id, "done", output)
    rescue StandardError => e
      Kiosk.log "#{command['kind']} failed: #{e.message}"
      result(id, "failed", e.message) if id
    end

    def result(id, status, output = nil, **more) = id && @link.perform("command_result", { id:, status:, output:, **more })

    def upload(quality)
      response = @link.upload("/device/captures/#{quality}", @browser.screenshot(quality))
      raise "the dashboard refused the picture (#{response.code})" unless response.is_a?(Net::HTTPSuccess)
    end

    def install_drivers(id)
      result(id, "running")
      # As its own unit: installing packages needs more memory than we allow ourselves.
      output, status = Open3.capture2e("systemd-run", "--quiet", "--wait", "--pipe", "--collect", "/opt/kiosk/current/bin/kiosk-drivers")
      @inputs.scan
      report_hardware
      result(id, status.success? ? "done" : "failed", output)
    end

    # Only once each time the machine starts: at any other time somebody may be in
    # the middle of using it, and an update that fails must not be tried for ever.
    def update_after_start(version)
      return if File.exist?(UPDATE_CHECKED)

      FileUtils.touch(UPDATE_CHECKED)
      return if @version == "development" || version == @version

      Kiosk.log "Updating from #{@version} to #{version}"
      @commands << { "kind" => "update_agent" }
    end

    # The installer replaces this very program, so it runs as its own unit and
    # we report how it went after coming back.
    def update_agent(id)
      raise "An update is already running" if update_running?

      @updating = true
      result(id, "running")
      id ? File.write("#{DATA}/update-command", id) : FileUtils.rm_f("#{DATA}/update-command")
      FileUtils.rm_f("#{DATA}/update-failed")
      script = Net::HTTP.get_response(URI("#{@server}/install"))
      raise "could not download the update (#{script.code})" unless script.is_a?(Net::HTTPSuccess)

      File.write("/run/kiosk-update.sh", script.body, perm: 0o700)
      system("systemd-run", "--unit=kiosk-update", "--collect", "/bin/bash", "/run/kiosk-update.sh", "--update") or raise "could not start the update"
    rescue StandardError
      @updating = update_running?
      raise
    end

    def update_running? = system("systemctl", "is-active", "--quiet", "kiosk-update.service")

    # The update ends by restarting this program. Until then, connecting again only
    # means that the network or the dashboard went away for a moment.
    def finish_update
      return if @updating

      id = System.read("#{DATA}/update-command")
      failure = System.read("#{DATA}/update-failed")
      Kiosk.log "The update failed: #{failure}" if failure
      result(id, failure ? "failed" : "done", failure || "Now running #{@version}")
      FileUtils.rm_f([ "#{DATA}/update-command", "#{DATA}/update-failed" ])
    end

    # --- live camera ----------------------------------------------------------------

    def camera_step
      return sleep(0.3) unless now < @camera_until && camera_allowed? && @browser.ready?

      @browser.open_camera
      while now < @camera_until && camera_allowed?
        # Every time round, so it is there whatever page they have moved to.
        @browser.show_camera_notice(true)
        frame = @browser.camera_frame
        @link.upload("/device/camera_frame", frame) if frame
        sleep 0.7
      end
    ensure
      if @browser.camera_open?
        Kiosk.attempt("Closing the camera") { @browser.close_camera }
        Kiosk.attempt("Removing the camera notice") { @browser.show_camera_notice(false) }
        Kiosk.attempt("Forgetting the last frame") { @link.delete("/device/camera_frame") }
      end
    end

    def camera_allowed? = settings["remote_camera"] && settings["camera_enabled"]

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
