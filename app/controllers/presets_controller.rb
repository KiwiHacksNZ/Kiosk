class PresetsController < ApplicationController
  before_action :require_admin, except: :index
  before_action(only: %i[edit update destroy]) { @preset = Preset.find(params[:id]) }

  def index = @presets = Preset.ordered.includes(:kiosks, :groups)

  # Most presets are for a site, so those two start open.
  def new = @preset = Preset.new(settings: { "home_url" => nil, "allowed_urls" => [] })

  def edit; end

  def create
    @preset = Preset.new
    return render :new, status: :unprocessable_entity unless save_preset

    audit "preset.created", subject: @preset.name
    redirect_to presets_path, notice: "#{@preset.name} added."
  end

  def update
    before = @preset.settings
    return render :edit, status: :unprocessable_entity unless save_preset

    audit "preset.updated", subject: @preset.name, settings: changed_settings(before, @preset.settings)
    redirect_to presets_path, notice: "Saved."
  end

  def destroy
    audit "preset.deleted", subject: @preset.name
    @preset.destroy!
    redirect_to presets_path, notice: "#{@preset.name} removed.", status: :see_other
  end

  private

  def save_preset
    @preset.assign_attributes(params.expect(preset: %i[name color position]))
    @preset.assign_settings(settings_params) && @preset.save
  end
end
