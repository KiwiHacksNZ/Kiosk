require "rails_helper"

RSpec.describe "What a stranger can reach", type: :request do
  # Everything here is meant to be open. Think hard before adding to it.
  open_to_all = {
    "GET /sign-in" => "how people sign in",
    "GET|POST /auth/kiwihacks/callback" => "KiwiHacks sends people back here, with proof",
    "DELETE /sign-out" => "ends only your own session",
    "POST /dev-sign-in" => "does not exist in production",
    "GET /install" => "the installer, which holds no secrets",
    "GET /install/agent.tar.gz" => "the kiosk software, which is public",
    "POST /device/enroll" => "does nothing without a code from the dashboard",
    "GET /up" => "says only that the server is running"
  }

  addresses = Rails.application.routes.routes.filter_map do |route|
    path = route.path.spec.to_s.delete_suffix("(.:format)")
    next if route.internal || path.start_with?("/rails/", "/cable") || path.match?(/_historical_location\z/)

    [ route.verb, path ]
  end
  addresses = addresses.uniq.reject { |verb, path| open_to_all.key?("#{verb} #{path}") }

  let(:kiosk) { Kiosk.create!(name: "Secret name", device_token_digest: "x") }

  def try(verb, path)
    address = path.gsub(":quality", "preview").gsub(/:\w+/, kiosk.id)
    process(verb.downcase.to_sym, address)
  end

  it "covers the whole dashboard" do
    expect(addresses.size).to be > 50
  end

  addresses.each do |verb, path|
    it "refuses #{verb} #{path}" do
      try(verb, path)
      path.start_with?("/device/") ? expect(response).to(have_http_status(:unauthorized)) : expect(response).to(redirect_to("/sign-in"))
      expect(response.body).not_to include("Secret name")
    end
  end

  it "gives an account with no role nothing either" do
    sign_in_as "none"
    addresses.each do |verb, path|
      next if path.start_with?("/device/")

      try(verb, path)
      expect(response).to have_http_status(:forbidden), "#{verb} #{path} answered #{response.status}"
    end
    expect(Kiosk.find(kiosk.id)).to have_attributes(name: "Secret name", mode: "active", device_token_digest: "x")
  end

  it "makes a first admin only of a proven address" do
    allow(User).to receive(:first_admin_emails).and_return([ "boss@example.com" ])
    [ false, true ].each do |verified|
      auth = OmniAuth::AuthHash.new(uid: "u#{verified}", info: { email: "boss@example.com" }, extra: { email_verified: verified })
      expect(User.from_omniauth(auth).admin?).to be verified
    end
  end
end
