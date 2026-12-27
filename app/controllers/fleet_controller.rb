# Actions on many kiosks at once: the whole fleet, or one group.
class FleetController < ApplicationController
  before_action :find_scope

  def mode
    raise ActionController::BadRequest unless params[:mode].in?(Kiosk::MODES)

    changed = @kiosks.where.not(mode: params[:mode]).to_a
    changed.each { |kiosk| kiosk.update!(mode: params[:mode], mode_changed_at: Time.current) }
    audit "fleet.#{params[:mode]}", group: @group, subject: scope_name, kiosks: changed.map(&:name)
    redirect_back_or_to root_path, notice: mode_notice(changed.size), status: :see_other
  end

  def command
    kind = params[:kind].to_s
    raise ActionController::BadRequest unless kind.in?(%w[reload clear_data reboot poweroff update_agent])

    authorize!(:manager, @group) if kind == "update_agent"
    kiosks = @kiosks.enrolled.to_a
    kiosks.each { |kiosk| kiosk.commands.create!(kind:, user: current_user) }
    audit "fleet.command", group: @group, subject: scope_name, command: kind, kiosks: kiosks.map(&:name)
    redirect_back_or_to root_path, notice: "#{Command::KINDS.dig(kind, :label)}: sent to #{helpers.pluralize(kiosks.size, 'kiosk')}.", status: :see_other
  end

  private

  def find_scope
    raise Forbidden unless current_user.can_anywhere?(:operator)

    @group = current_user.groups_at(:operator).find(params[:group_id]) if params[:group_id].present?
    @kiosks = @group ? @group.kiosks : current_user.kiosks_at(:operator)
  end

  def scope_name = @group&.name || "All kiosks"

  def mode_notice(count)
    kiosks = helpers.pluralize(count, "kiosk")
    case params[:mode]
    when "panic" then "Panic sent to #{kiosks}. Each one shows \"Shut down\" here once its screen has changed."
    when "active" then "#{kiosks} reopening."
    else "#{kiosks} set to #{params[:mode]}."
    end
  end
end
