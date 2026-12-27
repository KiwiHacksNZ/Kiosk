class GroupsController < ApplicationController
  before_action :find_group, except: %i[index create]

  def index
    @groups = current_user.groups_at(:viewer).order(:name).includes(:kiosks)
    @group = Group.new
  end

  def create
    require_admin
    @group = Group.new(group_params)
    if @group.save
      audit "group.created", group: @group
      redirect_to @group
    else
      @groups = Group.order(:name).includes(:kiosks)
      render :index, status: :unprocessable_entity
    end
  end

  def show
    @kiosks = @group.kiosks.ordered
    @links = QuickLink.ordered
  end

  def update
    authorize! :manager, @group
    if @group.update(group_params)
      redirect_to @group, notice: "Saved."
    else
      redirect_to @group, alert: @group.errors.full_messages.to_sentence
    end
  end

  def destroy
    require_admin
    audit "group.deleted", subject: @group.name
    kiosks = @group.kiosks.to_a
    @group.destroy!
    Kiosk.push_all(Kiosk.where(id: kiosks))
    redirect_to groups_path, notice: "#{@group.name} was removed. Its kiosks now use the global defaults.", status: :see_other
  end

  def update_settings
    authorize! :manager, @group
    before = @group.settings
    if @group.assign_settings(settings_params)
      @group.save!
      audit "group.settings_changed", group: @group, settings: changed_settings(before, @group.settings)
      redirect_to group_path(@group), notice: "Settings saved."
    else
      show
      render :show, status: :unprocessable_entity
    end
  end

  # Clears the settings of every kiosk in the group so that all of them follow
  # it again. The group's own settings stay.
  def reset_overrides
    authorize! :manager, @group
    changed = @group.kiosks.where.not(settings: {}).to_a
    changed.each { |kiosk| kiosk.update!(settings: {}) }
    audit "group.kiosks_reset", group: @group, kiosks: changed.map(&:name)
    redirect_to @group, notice: "#{helpers.pluralize(changed.size, 'kiosk')} reset to this group's settings.", status: :see_other
  end

  def assign_link
    authorize! :manager, @group
    link = QuickLink.find(params[:quick_link_id])
    link.assign_to!(@group)
    audit "group.link_assigned", group: @group, link: link.name
    redirect_to @group, notice: "#{@group.name} is opening #{link.name}.", status: :see_other
  end

  private

  def find_group
    @group = current_user.groups_at(:viewer).find(params[:id])
  end

  def group_params = params.expect(group: [ :name ])
end
