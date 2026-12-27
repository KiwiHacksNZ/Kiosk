class Device::CapturesController < Device::BaseController
  def create
    image = jpeg_body(max: 4.megabytes) or return
    current_kiosk.captures.create!(quality: params[:quality], image:)
    current_kiosk.announce
    head :created
  end

  def camera_frame
    return head(:forbidden) unless current_kiosk.effective(:remote_camera)

    image = jpeg_body(max: 1.megabyte) or return
    Rails.cache.write(current_kiosk.camera_cache_key, image, expires_in: 6.seconds)
    head :created
  end

  # Nobody is watching any more, so nothing of what the camera saw is kept.
  def camera_stopped
    Rails.cache.delete(current_kiosk.camera_cache_key)
    head :no_content
  end
end
