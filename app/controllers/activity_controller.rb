class ActivityController < ApplicationController
  before_action :require_admin

  def index
    @events = AuditEvent.recent.limit(200)
  end
end
