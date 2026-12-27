require "rails_helper"

RSpec.describe ApplicationCable::Connection, type: :channel do
  let(:kiosk) { Kiosk.create!(name: "Desk").tap(&:issue_code!) }

  it "refuses strangers, made-up tokens and accounts with no role" do
    expect { connect "/cable" }.to have_rejected_connection
    [ "Bearer kiosk_made-up", "Bearer ", "Bearer x" ].each do |header|
      expect { connect "/cable", headers: { "Authorization" => header } }.to have_rejected_connection
    end
    nobody = User.create!(uid: "1", email: "a@example.com")
    expect { connect "/cable", session: { user_id: nobody.id } }.to have_rejected_connection
  end

  it "refuses a kiosk that has been disconnected" do
    _, token = Kiosk.enroll!(kiosk.pairing_code)
    connect "/cable", headers: { "Authorization" => "Bearer #{token}" }
    expect(connection.current_kiosk).to eq kiosk
    kiosk.reload.unenroll!
    expect { connect "/cable", headers: { "Authorization" => "Bearer #{token}" } }.to have_rejected_connection
  end
end
