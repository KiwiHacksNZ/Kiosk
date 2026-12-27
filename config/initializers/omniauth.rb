require Rails.root.join("lib/omniauth/strategies/kiwihacks")

OmniAuth.config.logger = Rails.logger
OmniAuth.config.on_failure = proc { |env| SessionsController.action(:failure).call(env) }

Rails.application.config.middleware.use OmniAuth::Builder do
  provider :kiwihacks, ENV["KIWIHACKS_CLIENT_ID"], ENV["KIWIHACKS_CLIENT_SECRET"], scope: "openid profile email"
end
