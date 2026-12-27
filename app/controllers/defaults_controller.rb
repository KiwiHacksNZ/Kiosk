class DefaultsController < ApplicationController
  before_action :require_admin
  before_action { @defaults = GlobalSetting.instance }

  def show; end

  def update
    before = @defaults.settings
    if @defaults.assign_settings(settings_params)
      @defaults.save!
      audit "defaults.changed", subject: "Global defaults", settings: changed_settings(before, @defaults.settings)
      redirect_to defaults_path, notice: "Settings saved."
    else
      render :show, status: :unprocessable_entity
    end
  end
end
