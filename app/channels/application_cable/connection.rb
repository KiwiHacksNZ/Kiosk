module ApplicationCable
  # Two kinds of client connect: a dashboard, carrying a signed-in person's
  # session, and a kiosk, carrying its device token.
  class Connection < ActionCable::Connection::Base
    identified_by :current_kiosk, :current_user

    def connect
      if (token = request.authorization.to_s[/\ABearer (.+)\z/, 1])
        self.current_kiosk = Kiosk.authenticate(token)
      else
        self.current_user = User.find_by(id: request.session[:user_id])
      end
      reject_unauthorized_connection unless current_kiosk || current_user&.can_anywhere?(:viewer)
    end
  end
end
