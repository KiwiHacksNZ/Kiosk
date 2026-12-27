module SignIn
  # Takes a role, or { group => role } for access to one group only.
  def sign_in_as(access)
    access = { nil => access } if access.is_a?(String)
    uid = SecureRandom.hex(4)
    user = User.create!(uid:, email: "#{uid}@example.com", name: "Person #{uid}", role: access[nil] || "none")
    access.except(nil).each { |group, role| user.memberships.create!(group:, role:) }
    OmniAuth.config.test_mode = true
    OmniAuth.config.mock_auth[:kiwihacks] = OmniAuth::AuthHash.new(uid:, info: { email: user.email, name: user.name })
    get "/auth/kiwihacks/callback"
    user
  end
end

RSpec.configure do |config|
  config.include SignIn, type: :request
  config.include ActiveSupport::Testing::TimeHelpers
  config.before { Rails.cache.clear }
end
