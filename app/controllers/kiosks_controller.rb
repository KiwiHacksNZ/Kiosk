class KiosksController < ApplicationController
  before_action :find_kiosk, except: %i[index new create]

  def index
    @kiosks = current_user.kiosks_at(:viewer).includes(:preset, group: :preset).ordered.to_a
    @groups = current_user.groups_at(:viewer).order(:name)
  end

  def new
    raise Forbidden unless current_user.can_anywhere?(:manager)

    @kiosk = Kiosk.new(group_id: params[:group_id])
  end

  def create
    @kiosk = Kiosk.new(kiosk_params)
    authorize! :manager, @kiosk.group
    if @kiosk.save
      @kiosk.issue_code!
      audit "kiosk.created", kiosk: @kiosk
      redirect_to @kiosk
    else
      render :new, status: :unprocessable_entity
    end
  end

  def show
    @presets = Preset.ordered
    @commands = @kiosk.commands.order(created_at: :desc).limit(8)
    @events = @kiosk.audit_events.recent.limit(8)
  end

  # A full-size picture, refreshed on request.
  def live
    authorize! :operator, @kiosk.group
  end

  def edit
    authorize! :manager, @kiosk.group
  end

  def update
    authorize! :manager, @kiosk.group
    @kiosk.assign_attributes(kiosk_params)
    # Moving a kiosk hands it to another group's people, so you need both.
    authorize! :manager, @kiosk.group
    if @kiosk.save
      audit "kiosk.updated", kiosk: @kiosk
      redirect_to @kiosk, notice: "Saved."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    authorize! :manager, @kiosk.group
    audit "kiosk.deleted", group: @kiosk.group, subject: @kiosk.name
    @kiosk.destroy!
    redirect_to root_path, notice: "#{@kiosk.name} was removed.", status: :see_other
  end

  def edit_settings
    authorize! :manager, @kiosk.group
  end

  def update_settings
    authorize! :manager, @kiosk.group
    before = @kiosk.settings
    if @kiosk.assign_settings(settings_params)
      @kiosk.save!
      audit "kiosk.settings_changed", kiosk: @kiosk, settings: changed_settings(before, @kiosk.settings)
      redirect_to settings_kiosk_path(@kiosk), notice: "Settings saved."
    else
      render :edit_settings, status: :unprocessable_entity
    end
  end

  def reset_overrides
    authorize! :manager, @kiosk.group
    @kiosk.update!(settings: {}, preset: nil)
    audit "kiosk.settings_reset", kiosk: @kiosk
    redirect_to settings_kiosk_path(@kiosk), notice: "#{@kiosk.name} now follows its group and the global defaults.", status: :see_other
  end

  def mode
    authorize! :operator, @kiosk.group
    raise ActionController::BadRequest unless params[:mode].in?(Kiosk::MODES)

    @kiosk.update!(mode: params[:mode], mode_changed_at: Time.current)
    audit "kiosk.#{params[:mode]}", kiosk: @kiosk
    redirect_back_or_to @kiosk, status: :see_other
  end

  # The brightness and volume sliders. Setting them here gives this kiosk its own value.
  def level
    authorize! :operator, @kiosk.group
    raise ActionController::BadRequest unless params[:level].in?(Kiosk::LEVELS)

    if @kiosk.assign_settings(params[:level] => { "value" => params[:value].to_s })
      @kiosk.save!
      audit "kiosk.settings_changed", kiosk: @kiosk, settings: [ params[:level] ]
      redirect_to @kiosk, status: :see_other
    else
      redirect_to @kiosk, alert: @kiosk.setting_errors.to_sentence, status: :see_other
    end
  end

  def assign_preset
    authorize! :operator, @kiosk.group
    preset = Preset.find(params[:preset_id]) if params[:preset_id].present?
    preset ? preset.apply_to!(@kiosk) : @kiosk.update!(preset: nil)
    audit "kiosk.preset_changed", kiosk: @kiosk, preset: preset&.name
    redirect_back_or_to @kiosk, notice: preset ? "#{@kiosk.name} is using #{preset.name}." : "#{@kiosk.name} no longer uses a preset.", status: :see_other
  end

  def code
    authorize! :manager, @kiosk.group
    @kiosk.issue_code!
    audit "kiosk.code_issued", kiosk: @kiosk
    redirect_to @kiosk, status: :see_other
  end

  def unenroll
    authorize! :manager, @kiosk.group
    @kiosk.unenroll!
    audit "kiosk.unenrolled", kiosk: @kiosk
    redirect_to @kiosk, notice: "This device can no longer connect.", status: :see_other
  end

  def command
    kind = params[:kind].to_s
    raise ActionController::BadRequest unless Command::KINDS.key?(kind) && !kind.in?(Command::ADMIN_KINDS)

    authorize! kind.in?(Command::MANAGER_KINDS) ? :manager : :operator, @kiosk.group
    @kiosk.commands.create!(kind:, user: current_user)
    audit "kiosk.command", kiosk: @kiosk, command: kind
    redirect_back_or_to @kiosk, notice: "#{Command::KINDS.dig(kind, :label)}: sent to #{@kiosk.name}.", status: :see_other
  end

  def capture
    authorize! :operator, @kiosk.group if params[:quality] == "full"
    capture = @kiosk.captures.where(quality: params[:quality]).order(created_at: :desc).first
    return head :not_found unless capture

    expires_now
    send_data capture.image, type: "image/jpeg", disposition: "inline"
  end

  def camera
    authorize! :operator, @kiosk.group
    raise Forbidden unless @kiosk.effective(:remote_camera)
  end

  # The viewer asks for a frame about once a second. Each request also keeps
  # the camera on for a few more seconds, so closing the page turns it off.
  def camera_frame
    authorize! :operator, @kiosk.group
    raise Forbidden unless @kiosk.effective(:remote_camera)

    audit_camera_viewing
    DeviceChannel.broadcast_to(@kiosk, { type: "camera", seconds: 8 })
    frame = Rails.cache.read(@kiosk.camera_cache_key)
    expires_now
    frame ? send_data(frame, type: "image/jpeg", disposition: "inline") : head(:no_content)
  end

  private

  # Noted here rather than when the page opens, because this is what turns the
  # camera on. Requests close together are one viewing.
  def audit_camera_viewing
    viewing = "camera-viewing/#{@kiosk.id}/#{current_user.id}"
    audit "kiosk.camera_viewed", kiosk: @kiosk unless Rails.cache.exist?(viewing)
    Rails.cache.write(viewing, true, expires_in: 15.seconds)
  end

  def find_kiosk
    @kiosk = current_user.kiosks_at(:viewer).find(params[:id])
  end

  def kiosk_params
    params.expect(kiosk: %i[name group_id])
  end
end
