class SessionsController < ApplicationController
  skip_before_action :require_access
  layout "plain"

  def new
    redirect_to root_path if current_user
  end

  def create
    start_session User.from_omniauth(request.env.fetch("omniauth.auth"))
  end

  def failure
    Rails.logger.warn "Sign-in failed: #{request.env['omniauth.error.type']} #{request.env['omniauth.error']&.message}"
    redirect_to sign_in_path, alert: "Sign-in didn't work. Please try again."
  end

  def destroy
    reset_session
    redirect_to sign_in_path, notice: "Signed out."
  end

  # Development and test only; the route does not exist in production.
  def development
    user = User.find_or_create_by!(uid: "development") do |new_user|
      new_user.assign_attributes(email: "admin@kiosk.test", name: "Dev Admin", role: "admin")
    end
    start_session user
  end

  private

  def start_session(user)
    return_to = session[:return_to]
    reset_session
    session[:user_id] = user.id
    redirect_to return_to.presence || root_path
  end
end
