class AddStaffKeyToCommands < ActiveRecord::Migration[8.1]
  def change
    # For writing a key to a USB drive that is in a kiosk.
    add_reference :commands, :staff_key, type: :uuid, foreign_key: { on_delete: :nullify }
    add_column :commands, :drive, :string
  end
end
