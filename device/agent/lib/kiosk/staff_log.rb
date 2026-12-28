# frozen_string_literal: true

require "fileutils"
require "json"
require "securerandom"
require "kiosk/system"

module Kiosk
  # What staff did at the kiosk. Kept on disk until the dashboard has it, since
  # the menu is often used precisely because there is no connection.
  class StaffLog
    LIMIT = 500

    def initialize(path)
      @path = path
      @lock = Mutex.new
      @events = JSON.parse(System.read(path) || "[]")
    rescue JSON::ParserError
      @events = []
    end

    def add(action, key: nil, detail: nil, **more)
      event = { id: SecureRandom.uuid, action_taken: action, at: Time.now.to_i, key_id: key&.fetch("id"), key_name: key&.fetch("name"), detail:, **more }
      change { @events = [ *@events, JSON.parse(JSON.generate(event)) ].last(LIMIT) }
      event
    end

    def recorded(id) = change { @events.reject! { |event| event["id"] == id } }

    def clear = change { @events = [] }

    def each(&) = @lock.synchronize { @events.dup }.each(&)

    private

    def change
      @lock.synchronize do
        yield
        FileUtils.mkdir_p(File.dirname(@path))
        File.open("#{@path}.new", "w", 0o600) { |file| file.write(JSON.generate(@events)) && file.fsync }
        File.rename("#{@path}.new", @path)
      end
    end
  end
end
