# A picture of a kiosk's screen. Previews replace each other; full-quality ones
# are taken on request and only the last few are kept.
class Capture < ApplicationRecord
  KEEP = { "preview" => 1, "full" => 5 }.freeze

  belongs_to :kiosk

  validates :quality, inclusion: { in: KEEP.keys }

  after_create do
    stale = kiosk.captures.where(quality:).order(created_at: :desc).offset(KEEP.fetch(quality)).ids
    Capture.where(id: stale).delete_all
  end
end
