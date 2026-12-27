require "rails_helper"

RSpec.describe "Devices", type: :request do
  let(:kiosk) { Kiosk.create!(name: "Desk").tap(&:issue_code!) }
  let(:token) { Kiosk.enroll!(kiosk.pairing_code).last }
  let(:headers) { { "Authorization" => "Bearer #{token}", "Content-Type" => "image/jpeg" } }
  let(:jpeg) { "\xFF\xD8\xFF\xE0rest".b }

  it "enrol with plain lines a shell script can read" do
    post "/device/enroll", params: { code: kiosk.pairing_code }
    expect(response.body).to match(/\Atoken=kiosk_[\w-]{40,}\nname=Desk\n\z/)
    post "/device/enroll", params: { code: "WRONGONE" }
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.body).to eq "error=That code is not valid or has expired\n"
  end

  it "keep one preview and the last few full pictures" do
    2.times { post "/device/captures/preview", params: jpeg, headers: }
    7.times { post "/device/captures/full", params: jpeg, headers: }
    expect(kiosk.captures.group(:quality).count).to eq("preview" => 1, "full" => 5)
  end

  it "may only send pictures" do
    post "/device/captures/full", params: "<script>", headers: headers
    expect(response).to have_http_status(:unsupported_media_type)
  end

  it "are refused without a token, or with an old one" do
    post "/device/captures/full", params: jpeg, headers: { "Content-Type" => "image/jpeg" }
    expect(response).to have_http_status(:unauthorized)
    headers
    kiosk.reload.unenroll!
    post "/device/captures/full", params: jpeg, headers: headers
    expect(response).to have_http_status(:unauthorized)
  end

  it "may not send camera frames once that is turned off" do
    kiosk.update!(settings: { "remote_camera" => false })
    post "/device/camera_frame", params: jpeg, headers: headers
    expect(response).to have_http_status(:forbidden)
  end

  it "download an installer pointing at this dashboard" do
    get "/install"
    expect(response.body).to include("SERVER=\"#{Rails.configuration.x.app_url}\"")
    expect(response.body).not_to include("__KIOSK_SERVER__")
    get "/install/agent.tar.gz"
    names = Gem::Package::TarReader.new(Zlib::GzipReader.new(StringIO.new(response.body))).map(&:full_name)
    expect(names).to include("VERSION", "bin/kiosk-agent", "lib/kiosk/controller.rb", "firmware/lenovo-82gk/touchpad.aml")
  end
end

RSpec.describe DeviceChannel, type: :channel do
  let(:kiosk) { Kiosk.create!(name: "Desk", device_token_digest: "x") }

  it "delivers what is wanted, and skips commands that have gone stale" do
    kiosk.commands.create!(kind: "poweroff", expires_at: 1.minute.ago)
    fresh = kiosk.commands.create!(kind: "reload")
    stub_connection current_kiosk: kiosk, current_user: nil
    subscribe
    expect(transmissions.map { |message| message["type"] }).to eq %w[state software command]
    expect(transmissions.last["id"]).to eq fresh.id
    expect(kiosk.reload).to be_online
  end

  it "is closed to people" do
    stub_connection current_kiosk: nil, current_user: User.new
    subscribe
    expect(subscription).to be_rejected
  end

  it "ignores results for another kiosk's commands" do
    other = Kiosk.create!(name: "Other").commands.create!(kind: "reload")
    stub_connection current_kiosk: kiosk, current_user: nil
    subscribe
    perform :command_result, "id" => other.id, "status" => "done"
    expect(other.reload.status).to eq "pending"
  end
end
