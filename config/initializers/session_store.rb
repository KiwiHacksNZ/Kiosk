Rails.application.config.session_store :cookie_store, key: "_kiosk_session", expire_after: 7.days, same_site: :lax
