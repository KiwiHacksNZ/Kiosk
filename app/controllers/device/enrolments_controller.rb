# Swaps an enrolment code for a device token.
#
# Answers in plain "key=value" lines because the first thing to call it is a
# shell script inside the Debian installer, which has nothing to parse JSON.
class Device::EnrolmentsController < Device::BaseController
  skip_before_action :authenticate_device

  # Codes are 8 characters from 28 and last a day, so guessing is hopeless at
  # these rates. The second limit covers guesses spread over many addresses.
  rate_limit to: 10, within: 1.minute, only: :create, name: "address", with: -> { slow_down }
  rate_limit to: 120, within: 1.minute, only: :create, name: "everyone", by: -> { "all" }, with: -> { slow_down }

  def create
    kiosk, token = Kiosk.enroll!(params[:code])
    return render plain: "error=That code is not valid or has expired\n", status: :unprocessable_entity unless kiosk

    AuditEvent.record!("kiosk.enrolled", user: nil, kiosk:)
    render plain: "token=#{token}\nname=#{kiosk.name.gsub(/[^[:print:]]/, ' ')}\n"
  end

  private

  def slow_down = render(plain: "error=Too many attempts. Wait a minute and try again\n", status: :too_many_requests)
end
