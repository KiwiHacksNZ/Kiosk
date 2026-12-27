class ScreensController < ApplicationController
  before_action :require_admin
  before_action(only: %i[edit update destroy]) { @screen = Screen.find(params[:id]) }

  def index
    Screen::BUILT_IN.each_key { |key| Screen.built_in(key) }
    @screens = Screen.order(Arel.sql("built_in IS NULL"), :name)
  end

  def new = @screen = Screen.new
  def edit; end

  def create
    @screen = Screen.new(screen_params)
    return render :new, status: :unprocessable_entity unless @screen.save

    audit "screen.created", subject: @screen.name
    redirect_to screens_path, notice: "#{@screen.name} added."
  end

  def update
    return render :edit, status: :unprocessable_entity unless @screen.update(screen_params)

    audit "screen.updated", subject: @screen.name
    redirect_to screens_path, notice: "Saved."
  end

  def destroy
    return redirect_to screens_path, alert: "Built-in screens can be edited but not removed.", status: :see_other unless @screen.destroy

    audit "screen.deleted", subject: @screen.name
    redirect_to screens_path, notice: "#{@screen.name} removed.", status: :see_other
  end

  private

  def screen_params = params.expect(screen: %i[name kind title body url background foreground])
end
