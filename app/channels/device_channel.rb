# The line to one kiosk. Everything the dashboard asks of a device goes down
# it, and everything the device reports, apart from pictures, comes back up.
class DeviceChannel < ApplicationCable::Channel
  def subscribed
    return reject unless current_kiosk

    @sending = Mutex.new
    stream_for(current_kiosk, coder: ActiveSupport::JSON) { |message| deliver(message) }
    current_kiosk.connected!
    send_state
    # A kiosk compares this with its own the first time it connects after starting.
    transmit({ type: "software", version: DeviceBundle.version })
    current_kiosk.commands.deliverable.each { |command| transmit(command.payload) }
  end

  def unsubscribed
    # A device that drops and reconnects can open its new line before the old
    # one is noticed to be dead; heartbeats put this right within seconds.
    Kiosk.find_by(id: current_kiosk&.id)&.disconnected!
  end

  def heartbeat(data)
    with_kiosk do |kiosk|
      kiosk.heartbeat!(data.fetch("telemetry", {}).to_h.slice(*TELEMETRY))
      # Whatever went wrong on the way, a kiosk is put right within 20 seconds.
      send_state unless kiosk.up_to_date?
    end
  end

  # Numbered by the kiosk, because these too can be handled out of order.
  def applied(data)
    @sending.synchronize do
      next if data["number"].to_i < @last_applied.to_i

      @last_applied = data["number"].to_i
      with_kiosk { |kiosk| kiosk.applied!(mode: data["mode"], revision: data["revision"]) }
    end
  end

  def hardware(data)
    with_kiosk { |kiosk| kiosk.update!(hardware: data.fetch("hardware", {}).to_h) }
  end

  def command_result(data)
    with_kiosk do |kiosk|
      kiosk.commands.find_by(id: data["id"])&.report!(status: data["status"], output: data["output"], public_key: data["public_key"])
    end
  end

  # Answered, because the kiosk keeps these until it knows they are recorded.
  def staff_event(data)
    with_kiosk do |kiosk|
      # Older kiosks send one setting at a time.
      changes = data["settings"].is_a?(Hash) ? data["settings"] : { data["setting"] => data["value"] } if data["action_taken"] == "setting_changed"
      recorded = AuditEvent.record_from_kiosk!(kiosk, settings: changes&.keys, **data.slice("id", "action_taken", "at", "key_id", "key_name", "detail")
        .transform_keys { |key| key == "action_taken" ? :action : key.to_sym })
      kiosk.adjusted_there!(data["action_taken"].delete_suffix("_changed"), data["detail"].to_s.delete_suffix("%")) if recorded
      problems = kiosk.set_there!(changes).presence if recorded && changes
      recorded.destroy! if problems # They were not changed after all.
      transmit({ type: "recorded", id: data["id"], problems:, problem: (problems.values.first if problems && !data["settings"]) }.compact)
    end
  end

  def going_down(data)
    with_kiosk { |kiosk| kiosk.update!(shutdown_reason: data["reason"].to_s.first(20), connected_at: nil) }
  end

  TELEMETRY = %w[battery battery_watts battery_minutes charging temperature uptime memory_used disk_used wifi_ssid wifi_signal ip url title agent_version
    display_on idle_seconds browser staff_key].freeze

  private

  def deliver(message)
    transmit(message) if message["type"] == "removed"
    # Checked each time, because a device that has been disconnected or
    # replaced may choose not to hang up.
    with_kiosk { message["type"] == "state" ? send_state : transmit(message) }
  end

  # Messages are handled by several threads, so two changes made in the same
  # instant can arrive here in either order. Reading the kiosk afresh, one at a
  # time, means the last thing sent is always what is wanted now.
  def send_state
    @sending.synchronize do
      kiosk = Kiosk.uncached { Kiosk.enrolled.find_by(id: current_kiosk.id) }
      transmit({ type: "state", state: kiosk.state_payload }) if kiosk
    end
  end

  # The kiosk may have been unenrolled since this connection opened.
  def with_kiosk
    kiosk = Kiosk.enrolled.find_by(id: current_kiosk.id)
    kiosk&.device_token_digest == current_kiosk.device_token_digest ? yield(kiosk) : connection.close(reconnect: false)
  end
end
