require "omniauth-oauth2"

module OmniAuth
  module Strategies
    # Sign-in with a KiwiHacks Account.
    class Kiwihacks < OmniAuth::Strategies::OAuth2
      option :name, "kiwihacks"
      option :pkce, true
      option :client_options, {
        site: ENV.fetch("KIWIHACKS_ACCOUNT_URL", "https://account.kiwihacks.com"),
        authorize_url: "/oauth/authorize",
        token_url: "/oauth/token"
      }

      uid { raw_info.dig("identity", "id") }

      info do
        identity = raw_info["identity"] || {}
        { email: raw_info["email"].presence || identity["primary_email"], name: raw_info["name"].presence }
      end

      extra { { email_verified: raw_info["email_verified"] == true } }

      # The identity id comes from one endpoint and the person's name from the
      # other. A missing name should not stop anyone signing in.
      def raw_info
        @raw_info ||= begin
          identity = access_token.get("/api/v1/me").parsed || {}
          profile = begin
            access_token.get("/oauth/userinfo").parsed
          rescue StandardError
            nil
          end
          profile.is_a?(Hash) ? identity.merge(profile) : identity
        end
      end

      def callback_url = full_host + callback_path
    end
  end
end
