module ApplicationHelper
  # The outline icons Nest uses (Heroicons, MIT).
  ICONS = {
    menu: "M4 6h16M4 12h16M4 18h16",
    close: "M6 18L18 6M6 6l12 12",
    kiosks: "M9.75 17h4.5m-6.75 4h9a2 2 0 002-2V5a2 2 0 00-2-2h-9a2 2 0 00-2 2v14a2 2 0 002 2z",
    groups: "M17 20h5v-2a3 3 0 00-5.356-1.857M17 20H7m10 0v-2c0-.656-.126-1.283-.356-1.857M7 20H2v-2a3 3 0 015.356-1.857M7 20v-2c0-.656.126-1.283.356-1.857m0 0a5.002 5.002 0 019.288 0M15 7a3 3 0 11-6 0 3 3 0 016 0zm6 3a2 2 0 11-4 0 2 2 0 014 0zM7 10a2 2 0 11-4 0 2 2 0 014 0z",
    presets: "M13.828 10.172a4 4 0 00-5.656 0l-4 4a4 4 0 105.656 5.656l1.102-1.101m-.758-4.899a4 4 0 005.656 0l4-4a4 4 0 00-5.656-5.656l-1.1 1.1",
    installer: "M12 4v16m8-8H4",
    screens: "M9.75 17L9 20l-1 1h8l-1-1-.75-3M3 13h18M5 17h14a2 2 0 002-2V5a2 2 0 00-2-2H5a2 2 0 00-2 2v10a2 2 0 002 2z",
    defaults: "M12 6V4m0 2a2 2 0 100 4m0-4a2 2 0 110 4m-6 8a2 2 0 100-4m0 4a2 2 0 110-4m0 4v2m0-6V4m6 6v10m6-2a2 2 0 100-4m0 4a2 2 0 110-4m0 4v2m0-6V4",
    staff_keys: "M15 7a2 2 0 012 2m4 0a6 6 0 01-7.743 5.743L11 17H9v2H7v2H4a1 1 0 01-1-1v-2.586a1 1 0 01.293-.707l5.964-5.964A6 6 0 1121 9z",
    users: "M16 7a4 4 0 11-8 0 4 4 0 018 0zM12 14a7 7 0 00-7 7h14a7 7 0 00-7-7z",
    activity: "M12 8v4l3 3m6-3a9 9 0 11-18 0 9 9 0 0118 0z"
  }.freeze

  def icon(name)
    tag.svg(tag.path(d: ICONS.fetch(name.to_sym)), class: "icon", viewBox: "0 0 24 24", fill: "none", stroke: "currentColor",
      "stroke-width": 2, "stroke-linecap": "round", "stroke-linejoin": "round", "aria-hidden": true)
  end

  def nav_link(label, path, on:)
    link_to safe_join([ icon(on.first), tag.span(label) ]), path, "aria-current": ("page" if controller_name.in?(on))
  end

  STATUSES = {
    "active" => [ "Online", "success" ],
    "paused" => [ "Paused", "info" ],
    "locked" => [ "Locked", "warning" ],
    "panic" => [ "Shut down", "danger" ],
    "pending_active" => [ "Reopening…", "info" ],
    "pending_paused" => [ "Pausing…", "info" ],
    "pending_locked" => [ "Locking…", "warning" ],
    "pending_panic" => [ "Shutting down…", "danger" ],
    "offline" => [ "Offline", "" ],
    "powered_off" => [ "Powered off", "" ],
    "installing" => [ "Installing", "info" ],
    "waiting" => [ "Not set up", "" ]
  }.freeze

  def status_badge(kiosk)
    label, tone = STATUSES.fetch(kiosk.status)
    tag.span(label, class: [ "badge", tone ])
  end

  MODE_NAMES = { "paused" => "paused", "locked" => "locked", "panic" => "shut down" }.freeze

  # An unreachable kiosk keeps doing whatever it last heard. Say so, rather
  # than letting anyone believe a panic reached it.
  def unreached_mode(kiosk)
    return if kiosk.online? || !kiosk.enrolled? || kiosk.mode == kiosk.applied_mode || kiosk.last_seen_at.nil?

    kiosk.mode == "active" ? "Will reopen when it reconnects" : "Not yet #{MODE_NAMES[kiosk.mode]}: will be when it reconnects"
  end

  def ago(time) = time ? tag.time("#{time_ago_in_words(time)} ago", datetime: time.iso8601, title: time.to_fs(:long)) : "never"

  def battery(telemetry)
    level = telemetry["battery"] or return
    tag.span("Battery #{level}%#{' (charging)' if telemetry['charging']}", class: ("low" if level <= 20 && !telemetry["charging"]))
  end

  # What it draws from the battery, or puts into it, and how long that can go on.
  def battery_details(telemetry)
    level, watts, minutes, charging = telemetry.values_at("battery", "battery_watts", "battery_minutes", "charging")
    return unless level

    time = "#{minutes.to_i / 60} h #{minutes.to_i % 60} min" if minutes
    [ "#{level}%", (charging ? "plugged in" : nil), (watts.to_f.positive? ? "#{charging ? 'charging at' : 'using'} #{watts} W" : nil),
      (time && (charging ? "full in #{time}" : "#{time} left")) ].compact.join(", ")
  end

  def opens(target)
    links = Preset.with_home_page.where(id: target.effective(:launcher_link_ids)).ordered.pluck(:name)
    return "Launcher: #{links.to_sentence}" if links.any?

    target.effective(:home_url).presence&.sub(%r{\Ahttps?://}, "")&.chomp("/") || "No home page yet"
  end

  ACTIVITY = {
    "staff_key.created" => "added the staff key", "staff_key.exported" => "exported the staff key", "staff_key.written" => "sent the staff key", "staff_key.revoked" => "revoked the staff key",
    "staff_menu.opened" => "opened the staff menu on", "staff_menu.closed" => "closed the staff menu on", "staff_menu.refused" => "was refused by",
    "staff_menu.wifi_joined" => "changed the Wi-Fi of", "staff_menu.browser_restarted" => "restarted the browser of",
    "staff_menu.brightness_changed" => "changed the brightness of", "staff_menu.volume_changed" => "changed the volume of",
    "staff_menu.setting_changed" => "changed settings on", "staff_menu.terminal_opened" => "opened a terminal on",
    "staff_menu.device_restarted" => "restarted", "staff_menu.powered_off" => "powered off",
    "kiosk.created" => "added", "kiosk.updated" => "renamed or moved", "kiosk.deleted" => "removed",
    "kiosk.enrolled" => "was set up on a device", "kiosk.unenrolled" => "disconnected the device from",
    "kiosk.code_issued" => "made a new setup code for", "kiosk.settings_changed" => "changed settings on",
    "kiosk.settings_reset" => "reset settings on", "kiosk.active" => "reopened", "kiosk.paused" => "paused",
    "kiosk.locked" => "locked", "kiosk.panic" => "panicked", "kiosk.link_assigned" => "changed the home page of", "kiosk.preset_changed" => "changed the preset of",
    "kiosk.camera_viewed" => "viewed the camera on", "fleet.active" => "reopened", "fleet.paused" => "paused",
    "fleet.locked" => "locked", "fleet.panic" => "panicked", "group.created" => "added group", "group.deleted" => "removed group",
    "group.settings_changed" => "changed settings on", "group.kiosks_reset" => "reset every kiosk in",
    "group.link_assigned" => "changed the home page of", "group.preset_changed" => "changed the preset of", "defaults.changed" => "changed",
    "preset.created" => "added preset", "preset.updated" => "edited preset", "preset.deleted" => "removed preset",
    "link.created" => "added link", "link.updated" => "edited link", "link.deleted" => "removed link",
    "screen.created" => "added screen", "screen.updated" => "edited screen", "screen.deleted" => "removed screen",
    "user.role_changed" => "changed the role of", "user.removed" => "removed", "user.group_access" => "gave group access to",
    "user.group_access_removed" => "removed group access from"
  }.freeze

  def describe_activity(event)
    return "#{event.subject_name} was set up on a device" if event.action == "kiosk.enrolled"

    what = if event.action.end_with?(".command")
      "sent “#{Command::KINDS.dig(event.details['command'], :label)}” to"
    else
      ACTIVITY.fetch(event.action, event.action)
    end
    link, settings, role, note = event.details.values_at("link", "settings", "role", "note")
    link ||= event.details["preset"] || ("none" if event.action.end_with?(".preset_changed"))
    detail = if note then " (#{note})"
    elsif link then " to #{link}"
    elsif settings.present? then ": #{settings.map { |key| SettingDefinition::ALL[key]&.label || key }.to_sentence}"
    elsif role then " to #{role}"
    end
    "#{event.actor_name || (event.action.start_with?('staff_menu.') ? 'An unknown USB key' : 'Someone')} #{what} #{event.subject_name}#{detail}"
  end
end
