class InstallerController < ApplicationController
  skip_before_action :require_access, only: %i[script agent]
  skip_before_action :verify_same_origin_request, only: :script, raise: false
  skip_forgery_protection only: %i[script agent]

  def show
    raise Forbidden unless current_user.can_anywhere?(:manager)
  end

  def script
    render plain: DeviceBundle.install_script(app_url)
  end

  def agent
    send_data DeviceBundle.tarball, type: "application/gzip", filename: "kiosk-agent.tar.gz"
  end

  private

  def app_url = Rails.configuration.x.app_url
end
