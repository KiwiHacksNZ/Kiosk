class Membership < ApplicationRecord
  ROLES = %w[viewer operator manager].freeze

  belongs_to :user
  belongs_to :group

  validates :role, inclusion: { in: ROLES }
  validates :group_id, uniqueness: { scope: :user_id }
end
