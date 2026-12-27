class QuickLinksController < ApplicationController
  before_action :require_admin, except: :index
  before_action(only: %i[edit update destroy]) { @link = QuickLink.find(params[:id]) }

  def index = @links = QuickLink.ordered
  def new = @link = QuickLink.new
  def edit; end

  def create
    @link = QuickLink.new(link_params)
    return render :new, status: :unprocessable_entity unless @link.save

    audit "link.created", subject: @link.name
    redirect_to quick_links_path, notice: "#{@link.name} added."
  end

  def update
    return render :edit, status: :unprocessable_entity unless @link.update(link_params)

    audit "link.updated", subject: @link.name
    redirect_to quick_links_path, notice: "Saved."
  end

  def destroy
    audit "link.deleted", subject: @link.name
    @link.destroy!
    redirect_to quick_links_path, notice: "#{@link.name} removed.", status: :see_other
  end

  private

  def link_params = params.expect(quick_link: %i[name url allowed_urls_text color position])
end
