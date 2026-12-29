# frozen_string_literal: true

require "fileutils"
require "json"
require "kiosk/allowlist"

module Kiosk
  # Chromium's managed policy: what the browser itself refuses to do, whatever
  # is pressed on the keyboard.
  module BrowserPolicy
    PATH = "/etc/chromium/policies/managed/kiosk.json"

    FIXED = {
      "BrowserSignin" => 0, "SyncDisabled" => true, "PasswordManagerEnabled" => false,
      "AutofillAddressEnabled" => false, "AutofillCreditCardEnabled" => false,
      "IncognitoModeAvailability" => 1, "BrowserGuestModeEnabled" => false, "BrowserAddPersonEnabled" => false,
      "BookmarkBarEnabled" => false, "EditBookmarksEnabled" => false, "TranslateEnabled" => false,
      "DownloadRestrictions" => 3, "PrintingEnabled" => false, "AllowFileSelectionDialogs" => false,
      "ExtensionInstallBlocklist" => [ "*" ], "TaskManagerEndProcessEnabled" => false,
      "BackgroundModeEnabled" => false, "DefaultBrowserSettingEnabled" => false, "PromotionsEnabled" => false,
      "MetricsReportingEnabled" => false, "SpellCheckServiceEnabled" => false, "SearchSuggestEnabled" => false,
      "NetworkPredictionOptions" => 2, "SafeBrowsingProtectionLevel" => 1
    }.freeze

    module_function

    def build(settings, allowlist)
      origins = allowlist.origins
      grant = settings["auto_grant_permissions"]
      # Where only allowed sites can be opened, these can apply to every site.
      everywhere = grant && !allowlist.unrestricted? ? 1 : 2
      policy = FIXED.merge(
        "URLBlocklist" => allowlist.to_blocklist,
        "URLAllowlist" => allowlist.to_policy,
        "VideoCaptureAllowed" => settings["camera_enabled"],
        "AudioCaptureAllowed" => settings["microphone_enabled"],
        "DefaultPopupsSetting" => settings["allow_popups"] ? 1 : 2,
        "DefaultGeolocationSetting" => everywhere,
        "DefaultNotificationsSetting" => everywhere,
        "DefaultSensorsSetting" => everywhere
      )
      if grant && allowlist.unrestricted?
        %w[Geolocation Notifications Sensors].each { |name| policy["#{name}AllowedForUrls"] = origins }
      end
      # The agent's own page is always listed: it is how a dashboard admin views
      # the camera. These lists override the switches above, so a device that is
      # turned off must not have one.
      if settings["camera_enabled"]
        policy["VideoCaptureAllowedUrls"] = [ Allowlist::LOCAL, *(origins if grant) ]
      end
      policy["AudioCaptureAllowedUrls"] = origins if settings["microphone_enabled"] && grant
      policy["ClipboardAllowedForUrls"] = origins if grant
      # Browsers keep the camera and microphone from plain http pages. A home
      # page on the local network is often exactly that.
      policy["OverrideSecurityRestrictionsOnInsecureOrigin"] = allowlist.insecure_origins if grant
      policy
    end

    # Returns whether anything changed, in which case the browser must restart.
    def write(settings, allowlist)
      content = JSON.pretty_generate(build(settings, allowlist))
      return false if File.exist?(PATH) && File.read(PATH) == content

      FileUtils.mkdir_p(File.dirname(PATH))
      File.write("#{PATH}.new", content)
      File.rename("#{PATH}.new", PATH)
      true
    end
  end
end
