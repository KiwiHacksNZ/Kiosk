class StaffKeysController < ApplicationController
  before_action :require_admin
  before_action(only: %i[export destroy]) { @key = StaffKey.find(params[:id]) }

  def index
    @keys = StaffKey.includes(:group).ordered
    @key = StaffKey.new
  end

  def create
    values = params.expect(staff_key: %i[name group_id lifetime])
    days = StaffKey::LIFETIMES.values.find { |value| value.to_s == values[:lifetime].to_s }.presence
    @key = StaffKey.new(name: values[:name], group: Group.find_by(id: values[:group_id].presence), expires_at: days&.days&.from_now)
    return redirect_to(staff_keys_path, alert: "That group no longer exists.") if values[:group_id].present? && @key.group.nil?

    unless @key.save
      @keys = StaffKey.includes(:group).ordered
      return render :index, status: :unprocessable_content
    end
    audit "staff_key.created", subject: @key.name, group: @key.group
    redirect_to staff_keys_path, notice: "#{@key.name} added. Export it to put it on a drive."
  end

  def export
    return redirect_to(staff_keys_path, alert: "#{@key.name} has expired.") if @key.expired?

    file = @key.export!
    audit "staff_key.exported", subject: @key.name, group: @key.group
    response.headers["Cache-Control"] = "no-store"
    send_data file, filename: StaffKey::FILENAME, type: "application/octet-stream"
  end

  def destroy
    audit "staff_key.revoked", subject: @key.name, group: @key.group
    @key.destroy!
    redirect_to staff_keys_path, notice: "#{@key.name} revoked.", status: :see_other
  end
end
