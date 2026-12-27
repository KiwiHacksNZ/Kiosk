require_relative "boot"

require "rails"
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
require "action_controller/railtie"
require "action_view/railtie"
require "action_cable/engine"

Bundler.require(*Rails.groups)

module KioskFleet
  class Application < Rails::Application
    config.load_defaults 8.1
    config.autoload_lib(ignore: %w[assets tasks omniauth])
    config.generators.system_tests = nil

    # The address people and devices reach this app at. Install commands are
    # built from it, and WebSocket connections are only accepted from it.
    config.x.app_url = ENV.fetch("APP_URL", "http://localhost:3000").chomp("/")
    config.action_cable.allowed_request_origins = [ config.x.app_url ]
  end
end
