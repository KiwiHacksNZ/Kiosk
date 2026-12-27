# Requests made by kiosks rather than people. Authenticated by device token.
class Device::BaseController < ActionController::API
  before_action :authenticate_device

  private

  attr_reader :current_kiosk

  def authenticate_device
    @current_kiosk = Kiosk.authenticate(request.authorization.to_s[/\ABearer (.+)\z/, 1])
    head :unauthorized unless @current_kiosk
  end

  # Reads a JPEG body, refusing anything else or anything oversized.
  def jpeg_body(max:)
    return head(:content_too_large) && nil if request.content_length.to_i > max

    image = request.body.read(max + 1).to_s.b
    return head(:content_too_large) && nil if image.bytesize > max
    return head(:unsupported_media_type) && nil unless image.start_with?("\xFF\xD8\xFF".b)

    image
  end
end
