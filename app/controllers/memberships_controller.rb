class MembershipsController < ApplicationController
  before_action :require_admin
  before_action { @user = User.find(params[:user_id]) }

  def create
    attributes = params.expect(membership: %i[group_id role])
    membership = @user.memberships.find_or_initialize_by(group: Group.find(attributes[:group_id]))
    membership.update!(role: attributes[:role])
    audit "user.group_access", subject: @user.email, group: membership.group, role: membership.role
    redirect_to users_path, status: :see_other
  end

  def destroy
    membership = @user.memberships.find(params[:id])
    membership.destroy!
    audit "user.group_access_removed", subject: @user.email, group: membership.group
    redirect_to users_path, status: :see_other
  end
end
