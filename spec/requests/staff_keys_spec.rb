require "rails_helper"

RSpec.describe "Staff keys", type: :request do
  let(:group) { Group.create!(name: "Hall") }
  let(:inside) { Kiosk.create!(name: "Inside", group:) }
  let(:outside) { Kiosk.create!(name: "Outside") }
  let(:key) { StaffKey.create!(name: "Jo", group:) }

  def ids(kiosk) = kiosk.state_payload[:staff_keys].pluck(:id)

  it "gives the private half once and kiosks only the public half" do
    sign_in_as "admin"
    post export_staff_key_path(key)
    expect(response.headers["Content-Disposition"]).to include('filename="kiosk.key"')
    private_key = OpenSSL::PKey.read(response.body, "")
    sent = inside.state_payload[:staff_keys].sole
    expect(sent[:public_key]).to eq private_key.public_to_pem
    expect(key.reload.attributes.to_s).not_to include("PRIVATE")
    expect(ids(outside)).to be_empty
    expect(AuditEvent.last).to have_attributes(action: "staff_key.exported", subject_name: "Jo")

    post export_staff_key_path(key)
    expect(inside.state_payload[:staff_keys].sole[:public_key]).not_to eq private_key.public_to_pem
  end

  it "stops sending a key once it is revoked or has expired" do
    key.export!
    key.update!(expires_at: 1.day.from_now)
    expect(ids(inside)).to eq [ key.id ]
    travel_to(2.days.from_now) { expect(ids(inside)).to be_empty }
    sign_in_as "admin"
    delete staff_key_path(key)
    expect(ids(inside)).to be_empty
  end

  it "is for admins only" do
    sign_in_as group => "manager"
    get staff_keys_path
    expect(response).to have_http_status(:forbidden)
    post export_staff_key_path(key)
    expect(response).to have_http_status(:forbidden)
    expect(key.reload.public_key).to be_nil
  end

  it "adds one from the form" do
    sign_in_as "admin"
    post staff_keys_path, params: { staff_key: { name: "Sam", group_id: group.id, lifetime: "7" } }
    expect(StaffKey.last).to have_attributes(name: "Sam", group:, expires_at: be_within(5.seconds).of(7.days.from_now))
    follow_redirect!
    expect(response.body).to include("Sam", "Hall", "Not exported")
    post staff_keys_path, params: { staff_key: { name: "", group_id: "", lifetime: "" } }
    expect(response).to have_http_status(:unprocessable_content)
  end

  describe "opening the menu from the dashboard" do
    it "is for managers, and tells the kiosk who asked" do
      user = sign_in_as group => "manager"
      post command_kiosk_path(inside), params: { kind: "open_menu" }
      expect(Command.last.payload).to include(kind: "open_menu", by: user.display_name)
      expect(AuditEvent.last).to have_attributes(action: "kiosk.command", actor_name: user.display_name)

      sign_in_as group => "operator"
      post command_kiosk_path(inside), params: { kind: "open_menu" }
      expect(response).to have_http_status(:forbidden)
      post command_kiosk_path(inside), params: { kind: "close_menu" }
      expect(Command.last.payload.keys).to eq %i[type id kind]
    end

    it "shows whether it is open" do
      sign_in_as "admin"
      inside.update!(device_token_digest: "x", connected_at: Time.current, last_seen_at: Time.current)
      get kiosk_path(inside)
      expect(response.body).to include("Open staff menu")
      expect { inside.heartbeat!({ "staff_key" => "Jo" }) }.to have_broadcasted_to("kiosks").from_channel(Turbo::StreamsChannel)
      get kiosk_path(inside)
      expect(response.body).to include("opened by Jo", "Close staff menu")
    end
  end
end
