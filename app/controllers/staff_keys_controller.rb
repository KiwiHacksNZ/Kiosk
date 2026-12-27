class StaffKeysController < ApplicationController
  before_action :require_admin
  before_action(only: %i[export destroy]) { @key = StaffKey.find(params[:id]) }

  def index
    @key = StaffKey.new
    load_page
  end

  def create
    values = params.expect(staff_key: %i[name group_id lifetime])
    days = StaffKey::LIFETIMES.values.find { |value| value.to_s == values[:lifetime].to_s }.presence
    @key = StaffKey.new(name: values[:name], group: Group.find_by(id: values[:group_id].presence), expires_at: days&.days&.from_now)
    return redirect_to(staff_keys_path, alert: "That group no longer exists.") if values[:group_id].present? && @key.group.nil?

    unless @key.save
      load_page
      return render :index, status: :unprocessable_content
    end
    audit "staff_key.created", subject: @key.name, group: @key.group
    redirect_to staff_keys_path, notice: "#{@key.name} added. Now write it to a drive."
  end

  def export
    return redirect_to(staff_keys_path, alert: "#{@key.name} has expired.") if @key.expired?

    file = @key.export!
    audit "staff_key.exported", subject: @key.name, group: @key.group
    response.headers["Cache-Control"] = "no-store"
    send_data file, filename: StaffKey::FILENAME, type: "application/octet-stream"
  end

  # The kiosk makes the key on the drive and answers with the public half, so the
  # private half never leaves it. See Command#report!.
  def write
    key = StaffKey.find(params[:staff_key_id])
    kiosk_id, drive = params[:drive].to_s.split("/", 2)
    kiosk = Kiosk.find_by(id: kiosk_id)
    return redirect_to(staff_keys_path, alert: "#{key.name} has expired.") if key.expired?
    return redirect_to(staff_keys_path, alert: "That drive is no longer there. Put it back in and try again.") unless kiosk&.drives&.key?(drive)

    kiosk.commands.create!(kind: "write_key", user: current_user, staff_key: key, drive:)
    audit "staff_key.written", subject: key.name, group: key.group, note: "to a drive in #{kiosk.name}"
    redirect_to staff_keys_path, notice: "Asked #{kiosk.name} to write #{key.name}.", status: :see_other
  end

  def destroy
    audit "staff_key.revoked", subject: @key.name, group: @key.group
    @key.destroy!
    redirect_to staff_keys_path, notice: "#{@key.name} revoked.", status: :see_other
  end

  private

  def load_page
    @keys = StaffKey.includes(:group).ordered
    @drives = Kiosk.order(:name).flat_map { |kiosk| kiosk.drives.map { |id, name| [ "#{kiosk.name}: #{name}", "#{kiosk.id}/#{id}" ] } }
    @writes = Command.where(kind: "write_key", created_at: 1.hour.ago..).includes(:kiosk, :staff_key).order(created_at: :desc).limit(3)
  end
end
