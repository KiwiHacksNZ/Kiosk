class ApplicationController < ActionController::Base
  allow_browser versions: :modern
  before_action :require_access

  helper_method :current_user

  class Forbidden < StandardError; end
  rescue_from(Forbidden) { render "errors/forbidden", status: :forbidden, formats: :html }

  private

  def current_user
    @current_user ||= User.find_by(id: session[:user_id]) if session[:user_id]
  end

  def require_access
    if current_user.nil?
      session[:return_to] = request.fullpath if request.get? && request.format.html?
      redirect_to sign_in_path
    elsif !current_user.can_anywhere?(:viewer)
      render "errors/no_access", status: :forbidden, layout: "plain"
    end
  end

  def require_admin
    raise Forbidden unless current_user.admin?
  end

  def authorize!(level, group)
    raise Forbidden unless current_user.can?(level, group)
  end

  def audit(action, **options)
    AuditEvent.record!(action, user: current_user, **options)
  end

  def settings_params
    params.fetch(:settings, {}).permit(
      SettingDefinition::ALL.to_h { |key, definition| [ key, definition.type.in?(%i[links cameras]) ? [ :inherit, { value: [] } ] : %i[inherit value] ] }
    ).to_h
  end

  # Names of the settings that changed, for the activity log.
  def changed_settings(before, after)
    SettingDefinition.keys.select { |key| before[key] != after[key] || before.key?(key) != after.key?(key) }
  end
end
