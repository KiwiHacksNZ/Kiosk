Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src :self
    policy.img_src :self, :data, :blob
    policy.style_src :self, :unsafe_inline
    policy.script_src :self
    policy.connect_src :self
    policy.object_src :none
    policy.frame_ancestors :none
    policy.base_uri :self
  end
  config.content_security_policy_nonce_generator = ->(_request) { SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w[script-src]
end
