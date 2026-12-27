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
    expect(response.body).to include("Sam", "Hall", "Not made yet")
    post staff_keys_path, params: { staff_key: { name: "", group_id: "", lifetime: "" } }
    expect(response).to have_http_status(:unprocessable_content)
  end

  describe "writing one to a drive in a kiosk" do
    let(:drive) { "sda1-12" }
    let(:pair) { OpenSSL::PKey.generate_key("ED25519") }
    let(:write) { Command.find_by!(kind: "write_key") }

    before do
      inside.update!(device_token_digest: "x", connected_at: Time.current, last_seen_at: Time.current,
        hardware: { "drives" => [ { "id" => drive, "name" => "SanDisk <b>Ultra</b>, 32 GB" } ] })
    end

    def ask = post(write_staff_keys_path, params: { staff_key_id: key.id, drive: "#{inside.id}/#{drive}" })

    it "sends the kiosk only which drive, and takes back only the public half" do
      sign_in_as "admin"
      key.export!
      before = key.reload.public_key
      get staff_keys_path
      expect(response.body).to include("Inside: SanDisk &lt;b&gt;Ultra&lt;/b&gt;, 32 GB")
      ask
      expect(write.payload).to eq(type: "command", id: write.id, kind: "write_key", drive:)
      expect(AuditEvent.last).to have_attributes(action: "staff_key.written", subject_name: "Jo")
      expect(key.reload.public_key).to eq before

      write.report!(status: "done", output: "Saved as kiosk.key", public_key: pair.public_to_pem)
      expect(ids(inside)).to eq [ key.id ]
      expect(inside.state_payload[:staff_keys].sole[:public_key]).to eq pair.public_to_pem
      get staff_keys_path
      expect(response.body).to include("Take the drive out")
    end

    it "keeps the key as it was when the kiosk could not write it, or its answer is no good" do
      sign_in_as "admin"
      key.export!
      before = key.reload.public_key
      [ { status: "failed", output: "The drive is locked" }, { status: "done" }, { status: "done", public_key: "rubbish" },
        { status: "done", public_key: OpenSSL::PKey::RSA.new(2048).public_to_pem } ].each do |answer|
        ask
        Command.order(:created_at).last.report!(**answer)
        expect(Command.order(:created_at).last.status).to eq "failed"
      end
      ask
      late = Command.order(:created_at).last
      travel_to(6.minutes.from_now) { late.report!(status: "done", public_key: pair.public_to_pem) }
      expect(late.status).to eq "failed"
      expect(key.reload.public_key).to eq before
    end

    it "never stores a private half, even if it is sent one" do
      sign_in_as "admin"
      ask
      write.report!(status: "done", public_key: pair.private_to_pem)
      expect(key.reload.public_key.to_s).not_to include "PRIVATE"
      expect(write.reload.attributes.to_s).not_to include "PRIVATE"
    end

    it "does not bring back a key that was revoked meanwhile" do
      sign_in_as "admin"
      ask
      delete staff_key_path(key)
      write.report!(status: "done", public_key: pair.public_to_pem)
      expect(write.status).to eq "failed"
      expect(StaffKey.count).to eq 0
      get staff_keys_path
      expect(response).to have_http_status(:ok)
    end

    it "needs a drive that is there now, and a key that has not expired" do
      sign_in_as "admin"
      post write_staff_keys_path, params: { staff_key_id: key.id, drive: "#{inside.id}/sdb1-13" }
      post write_staff_keys_path, params: { staff_key_id: key.id, drive: "nonsense" }
      key.update!(expires_at: 1.minute.ago)
      ask
      key.update!(expires_at: nil)
      inside.update!(connected_at: nil)
      ask
      expect(flash[:alert]).to include "no longer there"
      expect(Command.count).to eq 0
    end

    it "is for admins only, and not an ordinary command" do
      sign_in_as group => "manager"
      ask
      expect(response).to have_http_status(:forbidden)
      sign_in_as "admin"
      post command_kiosk_path(inside), params: { kind: "write_key" }
      expect(response).to have_http_status(:bad_request)
      expect(Command.count).to eq 0
    end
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
