class UsersController < ApplicationController
  before_action :require_admin

  def index
    @users = User.includes(memberships: :group).order(Arel.sql("lower(email)"))
    @groups = Group.order(:name)
  end

  def update
    user = User.find(params[:id])
    return refuse_own if user == current_user

    user.update!(params.expect(user: [ :role ]))
    audit "user.role_changed", subject: user.email, role: user.role
    redirect_to users_path, notice: "#{user.display_name} updated.", status: :see_other
  end

  def destroy
    user = User.find(params[:id])
    return refuse_own if user == current_user

    audit "user.removed", subject: user.email
    user.destroy!
    redirect_to users_path, notice: "#{user.display_name} removed.", status: :see_other
  end

  private

  # Otherwise the last admin can lock everybody out in one click.
  def refuse_own = redirect_to(users_path, alert: "You can't change your own access.", status: :see_other)
end
