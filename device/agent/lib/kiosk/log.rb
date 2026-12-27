# frozen_string_literal: true

module Kiosk
  RECENT = [] # For the staff menu.

  # journald adds the time.
  def self.log(message)
    RECENT << "#{Time.now.strftime('%H:%M:%S')} #{message.lines.first&.chomp}"
    RECENT.shift while RECENT.size > 12
    puts(message)
  end

  # Runs the block, logging rather than raising. For work where one failure,
  # such as a missing backlight, must not stop the rest.
  def self.attempt(what)
    yield
  rescue StandardError => e
    log "#{what} failed: #{e.class}: #{e.message}"
    nil
  end
end
