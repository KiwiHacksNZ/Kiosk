# The agent runs without Rails, so its specs do too: bundle exec rspec device/spec
$LOAD_PATH.unshift File.expand_path("../agent/lib", __dir__)
require "kiosk/allowlist"
require "kiosk/browser_policy"
require "kiosk/inputs"
require "kiosk/web_socket"
require "kiosk/key_drive"
require "kiosk/staff_log"
require "kiosk/system"
require "kiosk/controller"
require "tmpdir"
require "zlib"

RSpec.describe Kiosk::Allowlist do
  def list(*patterns, pages: []) = described_class.new("patterns" => patterns, "pages" => pages)

  it "locks to a domain and its subdomains" do
    rules = list("example.com")
    expect(%w[https://example.com/ http://example.com/x https://a.b.example.com/?q=1]).to all(satisfy { |url| rules.allowed?(url) })
    %w[https://example.com.evil.net/ https://badexample.com/ https://evil.net/example.com https://evil.net/?example.com
       https://example.com@evil.net/ https://example.com:8443/ file:///etc/passwd chrome://settings javascript:1 data:text/html,x].each do |url|
      expect(rules.allowed?(url)).to be(false), url
    end
  end

  it "locks to a path, and is not fooled by lookalikes" do
    rules = list("example.com/check-in")
    expect(%w[https://example.com/check-in https://example.com/check-in/desk?a=1 https://example.com/check-in#x]).to all(satisfy { |url| rules.allowed?(url) })
    %w[https://example.com/ https://example.com/check-in-admin https://example.com/check-in/../admin https://example.com/check-in/%2e%2e/admin].each do |url|
      expect(rules.allowed?(url)).to be(false), url
    end
  end

  it "allows a named page without opening the rest of its site" do
    rules = list("other.com", pages: [ "https://example.com/start" ])
    expect(rules.allowed?("https://example.com/start?again=1")).to be true
    expect(rules.allowed?("https://example.com/admin")).to be false
  end

  it "copes with addresses Ruby finds malformed" do
    expect(list("example.com").allowed?("https://example.com/search?q=a|b")).to be true
    expect(list("example.com").allowed?("https://evil.net/search?q=a|b")).to be false
    expect(list("example.com").allowed?("https://example.com/a|b/50%/[x]")).to be true
    expect(list("example.com/in").allowed?("https://example.com/in/%00")).to be false
  end

  it "takes * for any part of a name" do
    rules = list("shop-*.example.com", "kiwi.*", "example.org/*/check-in", "192.168.1.*")
    expect(%w[https://shop-1.example.com/ https://a.shop-1.example.com/ https://kiwi.nz/ https://www.kiwi.com/
              https://example.org/desk/check-in/2 http://192.168.1.20/]).to all(satisfy { |url| rules.allowed?(url) })
    %w[https://example.com/ https://shop-1.example.com.evil.net/ https://kiwi.com.evil.net/ https://shop-1.evil.example.com/
       https://example.org/check-in https://example.org/a/b/check-in https://example.org/desk/check-in-admin http://192.168.2.20/].each do |url|
      expect(rules.allowed?(url)).to be(false), url
    end
  end

  it "tells Chromium no less than a wildcard covers" do
    expect(list("shop-*.example.com:8080/in", "example.org/in/*/desk").to_policy).to eq %w[127.0.0.1:7070 example.com:8080/in example.org/in/]
    expect(list("kiwi.*").to_policy).to eq %w[127.0.0.1:7070 http://* https://*]
    expect(list("shop-*.example.com", "example.org").origins).to eq [ "[*.]example.org" ]
  end

  it "gives the page the same rules, to stop links with" do
    rules = described_class.new("patterns" => [ "shop-*.example.com:8080/in" ], "blocked" => [ "evil.net" ], "pages" => [ "https://example.org/start/?a=1" ])
    expect(rules.to_page).to eq(unrestricted: false, pages: [ "https://example.org/start" ], blocked: [ [ "(?:.+\\.)?evil\\.net", nil, nil ] ],
      allowed: [ [ "(?:.+\\.)?shop\\-[^.]*\\.example\\.com", "8080", "/in(?:/.*)?" ] ])
  end

  it "never opens a blocked site, except for a page that was chosen" do
    rules = described_class.new("patterns" => [ "example.com" ], "blocked" => [ "example.com/admin", "private-*.example.com" ],
      "pages" => [ "https://example.com/admin/welcome" ])
    expect(%w[https://example.com/ https://example.com/administer https://example.com/admin/welcome]).to all(satisfy { |url| rules.allowed?(url) })
    %w[https://example.com/admin https://example.com/x/../admin/users https://private-1.example.com/].each { |url| expect(rules.allowed?(url)).to be(false), url }
    expect(rules.to_blocklist).to include("*", "example.com/admin/")
    expect(rules.to_blocklist.grep(/private/)).to be_empty
  end

  describe "with any site allowed" do
    let(:rules) { described_class.new("patterns" => [ "example.com" ], "blocked" => [ "evil.net", "casino*.*" ], "unrestricted" => true) }

    it "opens everything but the blocked sites" do
      expect(%w[https://example.com/ https://anything.nz/a?b=1 http://10.0.0.1:8080/]).to all(satisfy { |url| rules.allowed?(url) })
      %w[https://evil.net/ https://www.evil.net./x https://evil.net:8443/ https://casino-royale.com/ file:///etc/passwd chrome://settings].each do |url|
        expect(rules.allowed?(url)).to be(false), url
      end
      expect(rules.to_policy).to include("http://*", "https://*")
      expect(rules.to_blocklist).to include("*", "evil.net")
    end

    it "keeps the kiosk's own ports closed" do
      %w[http://127.0.0.1:9222/json http://localhost:9222/ http://x.localhost/ http://127.1.2.3/ http://0.0.0.0:9222/ http://[::1]:9222/
         http://[::ffff:7f00:1]:9222/].each { |url| expect(rules.allowed?(url)).to be(false), url }
      expect(list("127.0.0.*", "*host").allowed?("http://127.0.0.1/")).to be false
      expect(rules.to_blocklist).to include("127.0.0.1", "localhost")
    end
  end
end

RSpec.describe Kiosk::BrowserPolicy do
  let(:rules) { Kiosk::Allowlist.new("patterns" => [ "example.com/in" ]) }
  let(:settings) { { "camera_enabled" => true, "microphone_enabled" => true, "auto_grant_permissions" => true } }

  it "grants devices to allowed sites only" do
    policy = described_class.build(settings, rules)
    expect(policy["URLBlocklist"]).to include "*"
    expect(policy["VideoCaptureAllowedUrls"]).to eq [ "http://127.0.0.1:7070", "[*.]example.com" ]
  end

  it "gives permissions only to listed sites when any site can open" do
    policy = described_class.build(settings, Kiosk::Allowlist.new("patterns" => [ "example.com" ], "unrestricted" => true))
    expect(policy).to include("DefaultGeolocationSetting" => 2, "GeolocationAllowedForUrls" => [ "[*.]example.com" ],
      "VideoCaptureAllowedUrls" => [ "http://127.0.0.1:7070", "[*.]example.com" ])
  end

  it "leaves no way round a device that is switched off" do
    policy = described_class.build(settings.merge("camera_enabled" => false, "microphone_enabled" => false), rules)
    expect(policy).to include("VideoCaptureAllowed" => false, "AudioCaptureAllowed" => false)
    expect(policy.keys).not_to include("VideoCaptureAllowedUrls", "AudioCaptureAllowedUrls")
  end
end

RSpec.describe Kiosk::Inputs do
  it "tells devices apart by what udev says" do
    expect(described_class.classify("ID_INPUT_TOUCHSCREEN" => "1")).to eq :touch
    expect(described_class.classify("ID_INPUT_TOUCHPAD" => "1", "ID_INPUT_MOUSE" => "1")).to eq :pointer
    expect(described_class.classify("ID_INPUT_KEY" => "1", "ID_INPUT_KEYBOARD" => "1")).to eq :keyboard
    expect(described_class.classify("ID_INPUT" => "1")).to be_nil
  end
end

RSpec.describe Kiosk::WebSocket do
  # Sends back whatever it is sent, one connection only.
  def echo_server
    server = TCPServer.new("127.0.0.1", 0)
    Thread.new do
      client = server.accept
      key = nil
      while (line = client.gets) != "\r\n"
        key = line[/^Sec-WebSocket-Key: (\S+)/, 1] || key
      end
      accept = [ OpenSSL::Digest::SHA1.digest(key + described_class::GUID) ].pack("m0")
      client.write("HTTP/1.1 101 Switching Protocols\r\nSec-WebSocket-Accept: #{accept}\r\n\r\n")
      loop do
        _, second = client.read(2).unpack("CC")
        length = { 126 => [ 2, "n" ], 127 => [ 8, "Q>" ] }[second & 127].then { |size, format| size ? client.read(size).unpack1(format) : second & 127 }
        mask = client.read(4).bytes
        payload = client.read(length).bytes.each_with_index.map { |byte, index| byte ^ mask[index % 4] }.pack("C*")
        header = length < 126 ? [ length ].pack("C") : (length < 65_536 ? [ 126, length ].pack("Cn") : [ 127, length ].pack("CQ>"))
        client.write("\x81".b + header + payload)
      end
    rescue NoMethodError
      client.close
    end
    server.addr[1]
  end

  it "carries messages of every awkward size" do
    socket = described_class.new("ws://127.0.0.1:#{echo_server}/")
    [ 1, 125, 126, 127, 128, 65_535, 65_536 ].each do |size|
      socket.send_text("x" * size)
      expect(socket.receive(timeout: 5).bytesize).to eq(size)
    end
  ensure
    socket&.close
  end
end

RSpec.describe Kiosk::KeyFilter do
  subject(:filter) { described_class.new }

  ctrl, alt, w, c, f4 = 29, 56, 17, 46, 62

  def keys(*events) = events.flat_map { |code, down| filter.handle("a", code, down) }

  it "passes ordinary typing and copying" do
    expect(keys([ w, true ], [ w, false ], [ ctrl, true ], [ c, true ], [ c, false ], [ ctrl, false ]))
      .to eq [ [ w, 1 ], [ w, 0 ], [ ctrl, 1 ], [ c, 1 ], [ c, 0 ], [ ctrl, 0 ] ]
  end

  it "drops blocked shortcuts, and only those" do
    expect(keys([ ctrl, true ], [ w, true ], [ w, false ], [ ctrl, false ])).to eq [ [ ctrl, 1 ], [ ctrl, 0 ] ]
    expect(keys([ alt, true ], [ f4, true ], [ f4, false ], [ alt, false ])).to eq [ [ alt, 1 ], [ alt, 0 ] ]
  end

  it "lets go of a held key that a modifier would turn into a shortcut" do
    expect(keys([ w, true ], [ ctrl, true ])).to eq [ [ w, 1 ], [ w, 0 ], [ ctrl, 1 ] ]
  end

  it "sees a shortcut split over two keyboards" do
    filter.handle("a", ctrl, true)
    expect(filter.handle("b", w, true)).to be_empty
  end

  it "releases what an unplugged keyboard was holding" do
    keys([ w, true ])
    expect(filter.forget("a")).to eq [ [ w, 0 ] ]
  end

  it "never passes keys that act by themselves, like Power and Close" do
    expect(keys([ 116, true ], [ 206, true ])).to be_empty
  end
end

RSpec.describe Kiosk::UsbGuard do
  around { |example| Dir.mktmpdir { |root| (@root = "#{root}/devices") && FileUtils.mkdir_p(@root) && example.run } }

  def plug(name, removable:, classes:)
    FileUtils.mkdir_p("#{@root}/#{name}")
    { idVendor: "1234", idProduct: "5678", product: name, removable: }.each { |key, value| File.write("#{@root}/#{name}/#{key}", value) }
    classes.each_with_index do |number, index|
      FileUtils.mkdir_p("#{@root}/#{name}/#{name}:1.#{index}")
      File.write("#{@root}/#{name}/#{name}:1.#{index}/bInterfaceClass", number)
      File.write("#{@root}/#{name}/#{name}:1.#{index}/authorized", "0")
      File.symlink("#{@root}/#{name}/#{name}:1.#{index}", "#{@root}/#{name}:1.#{index}")
    end
  end

  def authorized(name) = Dir["#{@root}/#{name}/*:*/authorized"].sort.map { |path| File.read(path) }

  it "approves everything but plugged-in input devices" do
    plug("camera", removable: "removable", classes: %w[0e 0e])
    plug("built-in", removable: "fixed", classes: %w[03])
    plug("ducky", removable: "removable", classes: %w[08 03])
    plug("shy", removable: "unknown", classes: %w[03])
    guard = described_class.new(root: @root)
    guard.sweep
    expect(%w[camera built-in ducky shy].map { |name| authorized(name) }).to eq [ %w[1 1], %w[1], %w[1 0], %w[0] ]
    expect(guard.blocked).to contain_exactly("ducky", "shy")

    guard.allow(true)
    expect(authorized("ducky")).to eq %w[1 1]
    guard.allow(false)
    expect(authorized("ducky")).to eq %w[1 0]
  end
end

RSpec.describe Kiosk::KeyDrive do
  let(:pair) { OpenSSL::PKey.generate_key("ED25519") }
  let(:other) { OpenSSL::PKey.generate_key("ED25519") }

  def entry(pair, **more) = { "id" => "1", "name" => "Jo", "public_key" => pair.public_to_pem, "expires_at" => nil }.merge(more.transform_keys(&:to_s))

  it "opens for a private key whose public half the kiosk has, and nothing else" do
    keys = [ entry(other, id: "2"), entry(pair) ]
    expect(described_class.match([ "rubbish", pair.private_to_pem ], keys)).to include("id" => "1")
    expect(described_class.match([ OpenSSL::PKey.generate_key("ED25519").private_to_pem ], keys)).to be_nil
    expect(described_class.match([ pair.private_to_pem ], [])).to be_nil
  end

  it "does not open for the public half, which is on every kiosk" do
    expect(described_class.match([ pair.public_to_pem ], [ entry(pair) ])).to be_nil
  end

  it "does not open for an expired key, nor ask for a password" do
    expect(described_class.match([ pair.private_to_pem ], [ entry(pair, expires_at: Time.now.to_i - 1) ])).to be_nil
    locked = pair.private_to_pem(OpenSSL::Cipher.new("aes-256-cbc"), "secret")
    expect(described_class.match([ locked ], [ entry(pair) ])).to be_nil
  end

  # The script itself, on a folder in place of a drive.
  it "adds a key beside what is on a drive, and never replaces anything" do
    Dir.mktmpdir do |folder|
      script = described_class::WRITE.gsub("/mnt", folder).gsub(/^\s*u?mount [^|]*/, "true ")
      add = lambda do |text|
        name, status = Open3.capture2("sh", "-c", script, "sh", "/dev/null", stdin_data: text, err: File::NULL)
        [ name.strip, status.exitstatus ]
      end
      File.write("#{folder}/kiosk.key", "mine")
      File.write("#{folder}/photo.jpg", "a photo")
      expect(add.call("first")).to eq [ "kiosk-2.key", 0 ]
      expect(add.call("second")).to eq [ "kiosk-3.key", 0 ]
      2.times { add.call("more") }
      expect(add.call("too many")).to eq [ "", 4 ]
      expect(%w[kiosk.key kiosk-2.key kiosk-3.key photo.jpg].map { |name| File.read("#{folder}/#{name}") }).to eq [ "mine", "first", "second", "a photo" ]
      expect(Dir.children(folder).size).to eq 6
    end
  end

  it "says why a key could not be written" do
    Dir.mktmpdir do |folder|
      FileUtils.chmod(0o500, folder)
      script = described_class::WRITE.gsub("/mnt", folder).gsub(/^\s*u?mount [^|]*/, "true ")
      _, status = Open3.capture2("sh", "-c", script, "sh", "/dev/null", stdin_data: "key", err: File::NULL)
      expect(status.exitstatus).to eq 5
    end
    expect { described_class.new.write("sda1-12") }.to raise_error(/taken out/)
  end
end

RSpec.describe Kiosk::StaffLog do
  it "keeps events over a restart until they are recorded" do
    Dir.mktmpdir do |folder|
      event = described_class.new("#{folder}/log").add("opened", key: { "id" => "1", "name" => "Jo" })
      expect(described_class.new("#{folder}/log").each.map { |saved| saved["id"] }).to eq [ event[:id] ]
      described_class.new("#{folder}/log").recorded(event[:id])
      expect(described_class.new("#{folder}/log").each.to_a).to be_empty
    end
  end
end

RSpec.describe Kiosk::System do
  it "names cameras as the browser does, once each" do
    Dir.mktmpdir do |root|
      { "video0" => "b6d9", "video1" => "b6d9", "video2" => "b6da" }.each do |node, product|
        usb = "#{root}/usb/#{product}"
        FileUtils.mkdir_p([ "#{usb}/interface", "#{root}/v4l/#{node}" ])
        File.write("#{usb}/idVendor", "04f2\n")
        File.write("#{usb}/idProduct", "#{product}\n")
        File.write("#{root}/v4l/#{node}/name", "Integrated Camera\n")
        File.symlink("#{usb}/interface", "#{root}/v4l/#{node}/device")
      end
      FileUtils.mkdir_p("#{root}/v4l/video3")
      File.write("#{root}/v4l/video3/name", "Built in\n")
      expect(described_class.cameras("#{root}/v4l")).to eq [ "Integrated Camera (04f2:b6d9)", "Integrated Camera (04f2:b6da)", "Built in" ]
    end
  end
end

RSpec.describe Kiosk::System, ".block_cameras" do
  it "closes the chosen cameras, opens the rest, and says when that changed something" do
    Dir.mktmpdir do |dev|
      nodes = { "video0" => "Front", "video1" => "Front", "video2" => "Back", "video9" => "Unplugged" }
      nodes.keys.first(3).each { |node| File.write("#{dev}/#{node}", "", perm: 0o660) && File.chmod(0o660, "#{dev}/#{node}") }
      modes = -> { nodes.keys.first(3).map { |node| File.stat("#{dev}/#{node}").mode & 0o777 } }
      expect(described_class.block_cameras([], nodes:, dev:)).to be false
      expect(described_class.block_cameras([ "Front" ], nodes:, dev:)).to be true
      expect(modes.call).to eq [ 0o600, 0o600, 0o660 ]
      expect(described_class.block_cameras([ "Front" ], nodes:, dev:)).to be false
      expect(described_class.block_cameras([ "Back" ], nodes:, dev:)).to be true
      expect(modes.call).to eq [ 0o660, 0o660, 0o600 ]
    end
  end

  it "leaves a camera that is still being set up alone, so that starting does not restart the browser" do
    allow(File).to receive(:stat).with("/dev/video0").and_return(instance_double(File::Stat, mode: 0o20600, gid: 0))
    allow(File).to receive(:chmod)
    expect(described_class.block_cameras([], nodes: { "video0" => "Front" })).to be false
    expect(File).not_to have_received(:chmod)
  end
end

RSpec.describe Kiosk::Browser do
  it "keeps its own pages out of reach unless it opened them" do
    browser = described_class.new
    allow(browser).to receive(:page).and_return({ "loaderId" => "1" })
    browser.allowlist = Kiosk::Allowlist.new("patterns" => [ "example.com" ])
    local = Kiosk::Allowlist::LOCAL
    browser.show("https://example.com/")
    browser.visit("#{local}/offline")

    browser.send(:moved_to, "#{local}/offline", nil)
    browser.send(:moved_to, "https://example.com/more", nil)
    expect(browser).to have_received(:page).with("Page.navigate", { url: "https://example.com/" }, timeout: 30).once
    browser.send(:moved_to, "#{local}/staff", nil)
    expect(browser).to have_received(:page).with("Page.navigate", { url: "https://example.com/" }, timeout: 30).twice
  end

  describe "when an allowed site sends people on" do
    let(:devtools) { instance_double(Kiosk::DevTools, call: {}) }
    let(:browser) do
      described_class.new.tap do |browser|
        { devtools:, target: "main" }.each { |name, value| browser.instance_variable_set("@#{name}", value) }
        allow(browser).to receive(:tools)
        browser.allowlist = Kiosk::Allowlist.new("patterns" => [ "example.com" ])
      end
    end

    def answer(status, to, frame: "main")
      browser.send(:handle, "Fetch.requestPaused", { "requestId" => "1", "frameId" => frame, "request" => { "url" => "https://example.com/out" },
        "responseStatusCode" => status, "responseHeaders" => [ { "name" => "location", "value" => to } ] }, "session")
    end

    it "refuses before anything opens, and says so" do
      answer(302, "//evil.net/")
      expect(devtools).to have_received(:call).with("Fetch.failRequest", { requestId: "1", errorReason: "Aborted" }, session: "session")
      expect(browser).to have_received(:tools).with(%(kioskTools?.blocked("https://evil.net/")))
    end

    it "lets everything else through" do
      answer(302, "/in")
      answer(200, "https://evil.net/")
      answer(302, "https://evil.net/", frame: "embedded")
      answer(302, "http://[")
      browser.instance_variable_set(:@sending, true)
      answer(302, "https://evil.net/")
      expect(devtools).to have_received(:call).with("Fetch.continueRequest", { requestId: "1" }, session: "session").exactly(5).times
      expect(browser).not_to have_received(:tools)
    end
  end

  describe "when something blocked gets as far as opening" do
    let(:browser) do
      described_class.new.tap do |browser|
        allow(browser).to receive_messages(page: { "loaderId" => "1" }, tools: nil)
        browser.allowlist = Kiosk::Allowlist.new("patterns" => [ "example.com" ])
        browser.show("https://example.com/")
        browser.send(:moved_to, "https://example.com/more", nil)
      end
    end

    it "goes back to the page people were on, and says why once it is there" do
      browser.send(:moved_to, "https://evil.net/", nil)
      expect(browser).to have_received(:page).with("Page.navigate", { url: "https://example.com/more" }, timeout: 30)
      expect(browser).not_to have_received(:tools)
      browser.send(:explain_refusal)
      browser.send(:explain_refusal)
      expect(browser).to have_received(:tools).with(%(kioskTools?.blocked("https://evil.net/"))).once
    end

    it "goes home if that page only sends them there again" do
      2.times { browser.send(:moved_to, "https://evil.net/", nil) }
      expect(browser).to have_received(:page).with("Page.navigate", { url: "https://example.com/" }, timeout: 30).twice
    end
  end
end

RSpec.describe Kiosk::Browser, "boot screen" do
  it "goes once there is a page to see, and not before" do
    browser = described_class.new
    browser.allowlist = Kiosk::Allowlist.new("patterns" => [ "example.com" ])
    { :@session => "s", :@target => "main", :@covered => true }.each { |name, value| browser.instance_variable_set(name, value) }
    allow(browser).to receive_messages(system: true, page: {})
    painted = ->(frame) { browser.send(:handle, "Page.lifecycleEvent", { "name" => "firstContentfulPaint", "frameId" => frame }, "s") }

    painted.call("main")
    browser.send(:moved_to, "#{Kiosk::Allowlist::LOCAL}/starting", nil)
    painted.call("main")
    browser.send(:moved_to, "https://example.com/", nil)
    painted.call("an advert")
    expect(browser).not_to have_received(:system)
    2.times { painted.call("main") }
    expect(browser).to have_received(:system).with("pkill", "-x", "kiosk-splash").once
  end

  it "has a picture saved the one way kiosk-splash can read" do
    data = File.binread(File.expand_path("../agent/web/booting.png", __dir__))
    width, height, *format = data[16, 13].unpack("NNC5")
    expect(format).to eq [ 8, 2, 0, 0, 0 ]
    expect(data[37, 4]).to eq "IDAT"
    raw = Zlib.inflate(data[41, data[33, 4].unpack1("N")])
    expect(raw.bytesize).to eq height * (width * 3 + 1)
    expect((0...height).map { |y| raw.getbyte(y * (width * 3 + 1)) }.uniq).to eq [ 0 ]
  end
end

RSpec.describe Kiosk::Browser, "history" do
  it "is forgotten once the new page is there, and tried again if refused" do
    browser = described_class.new
    browser.allowlist = Kiosk::Allowlist.new("patterns" => [ "example.com" ])
    refusals = 1
    resets = 0
    allow(browser).to receive(:page) do |method, *|
      next { "loaderId" => "new" } unless method == "Page.resetNavigationHistory"
      raise Kiosk::DevTools::Error, "Not attached to an active page" if (refusals -= 1) >= 0

      resets += 1
    end
    browser.show("https://example.com/")
    browser.forget_past
    expect(refusals).to eq 1
    browser.send(:next_page, { "url" => "https://example.com/", "loaderId" => "new" })
    3.times { browser.forget_past }
    expect(resets).to eq 1
  end
end

RSpec.describe Kiosk::Controller do
  it "keeps the boot screen while the network is still coming, but not for ever" do
    controller = described_class.allocate
    browser = instance_double(Kiosk::Browser, ready?: true, show: true)
    { :@lock => Monitor.new, :@browser => browser, :@token => "t", :@needs_showing => true,
      :@state => { "settings" => { "home_url" => "https://example.com/" } } }.each { |name, value| controller.instance_variable_set(name, value) }
    allow(Kiosk::System).to receive(:address).and_return(nil)
    allow(controller).to receive(:now).and_return(10)
    controller.send(:settle)
    expect(browser).not_to have_received(:show)
    allow(controller).to receive(:now).and_return(31)
    controller.send(:settle)
    expect(browser).to have_received(:show).with("https://example.com/")
  end

  it "updates itself once after the machine starts, and only to something different" do
    Dir.mktmpdir do |folder|
      stub_const("Kiosk::Controller::UPDATE_CHECKED", "#{folder}/checked")
      controller = described_class.allocate
      commands = Queue.new
      controller.instance_variable_set(:@commands, commands)
      controller.instance_variable_set(:@version, "old")
      start = lambda do |*versions|
        FileUtils.rm_f("#{folder}/checked")
        versions.each { |version| controller.send(:receive, { "type" => "software", "version" => version }) }
        Array.new(commands.size) { commands.pop }
      end
      expect(start.call("old", "new")).to eq []
      expect(start.call("new", "newer")).to eq [ { "kind" => "update_agent" } ]
      controller.instance_variable_set(:@version, "development")
      expect(start.call("new")).to eq []
    end
  end

  it "keeps a level set at the kiosk until the dashboard has heard of it" do
    Dir.mktmpdir do |folder|
      log = Kiosk::StaffLog.new("#{folder}/log.json")
      controller = described_class.allocate
      controller.instance_variable_set(:@staff_log, log)
      state = { "settings" => { "volume" => 70, "brightness" => 80 } }
      log.add("volume_changed", detail: "20%")
      event = log.add("volume_changed", detail: "35%")
      log.add("wifi_joined", detail: "5")
      expect(controller.send(:with_unsent_changes, state)["settings"]).to eq("volume" => 35, "brightness" => 80)
      log.each { |sent| log.recorded(sent["id"]) }
      expect(controller.send(:with_unsent_changes, state)).to eq state
      expect(event[:detail]).to eq "35%"
    end
  end
end

RSpec.describe Kiosk::Controller, "settings changed in the staff menu" do
  let(:inputs) { instance_double(Kiosk::Inputs, block_shortcuts: nil, allow_usb: nil, enable: nil, disable_all: nil) }
  let(:form) do
    [ { "key" => "touch_enabled", "type" => "boolean", "value" => true }, { "key" => "idle_timeout_seconds", "type" => "integer", "min" => 10, "max" => 60, "value" => 20 },
      { "key" => "rotation", "type" => "choice", "options" => [ [ "0", "Normal" ], [ "180", "Upside down" ] ], "value" => "0" },
      { "key" => "allowed_urls", "type" => "url_list", "value" => [ "example.com" ] } ]
  end
  let(:controller) do
    described_class.allocate.tap do |controller|
      { lock: Monitor.new, staff_log: Kiosk::StaffLog.new("#{@folder}/log.json"), answers: {}, inputs:, token: "t",
        staff: { "id" => "1", "name" => "Jo" }, state: { "settings" => { "touch_enabled" => true, "idle_timeout_seconds" => 20, "rotation" => "0" }, "form" => form } }
        .each { |name, value| controller.instance_variable_set("@#{name}", value) }
      allow(controller).to receive(:apply) { |state| controller.instance_variable_set(:@state, controller.send(:with_unsent_changes, state)) }
      allow(Kiosk::System).to receive_messages(cameras: [], close_terminal: true)
    end
  end

  around { |example| Dir.mktmpdir { |folder| (@folder = folder) && example.run } }

  def shown(key) = controller.settings_form.find { |entry| entry["key"] == key }["value"]

  it "take effect here together, and are kept for the dashboard" do
    changes = { "touch_enabled" => false, "rotation" => "180" }
    expect(controller.change_settings(changes)).to eq({})
    expect(controller).to have_received(:apply).once
    expect([ shown("touch_enabled"), shown("rotation") ]).to eq [ false, "180" ]
    expect(controller.instance_variable_get(:@staff_log).each.map { |event| event.values_at("action_taken", "settings") }).to eq [ [ "setting_changed", changes ] ]
  end

  it "are still known if an older version wrote them down" do
    controller.instance_variable_get(:@staff_log).add("setting_changed", setting: "rotation", value: "180")
    expect(controller.send(:with_unsent_changes, controller.state)["settings"]["rotation"]).to eq "180"
  end

  it "are all refused when one makes no sense" do
    { "touch_enabled" => "yes", "idle_timeout_seconds" => 5, "rotation" => "45; reboot", "unheard_of" => 1 }.each do |key, value|
      expect(controller.change_settings({ "rotation" => "180", key => value })[:problems]).to match(key => String)
    end
    [ nil, {}, [ "rotation" ] ].each { |nonsense| expect(controller.change_settings(nonsense)).to include(error: String) }
    expect(controller.instance_variable_get(:@staff_log).each.to_a).to be_empty
    expect(controller).not_to have_received(:apply)
  end

  it "need the dashboard for addresses, and say what it made of them" do
    changes = { "allowed_urls" => "???", "touch_enabled" => false }
    expect(controller.change_settings(changes)[:problems]).to match("allowed_urls" => include("can't be reached"))
    link = instance_double(Kiosk::ServerLink, connected?: true)
    allow(link).to receive(:perform) { |_, event| controller.send(:receive, { "type" => "recorded", "id" => event[:id], "problems" => { "allowed_urls" => "No good" } }) }
    controller.instance_variable_set(:@link, link)
    expect(controller.change_settings(changes)).to eq(problems: { "allowed_urls" => "No good" })
    expect([ shown("allowed_urls"), shown("touch_enabled") ]).to eq [ [ "example.com" ], true ]
    allow(link).to receive(:perform) { |_, event| controller.send(:receive, { "type" => "recorded", "id" => event[:id] }) }
    expect(controller.change_settings(changes)).to eq({})
    expect(controller).not_to have_received(:apply) # It waits for the dashboard's new state, to restart only once.
  end

  it "are out of reach when nobody opened the menu" do
    controller.instance_variable_set(:@staff, nil)
    expect(controller.change_settings({ "touch_enabled" => false })).to include(error: String)
    expect(shown("touch_enabled")).to be true
  end

  describe "the terminal" do
    before { allow(controller).to receive_messages(send_staff_event: nil, go_home: nil, report: nil, apply_allowlist: nil) }

    it "opens only for a key in the kiosk" do
      expect(Kiosk::System).not_to receive(:run_terminal)
      expect(controller.open_terminal).to include "staff key"
    end

    it "is closed, with input off, before anybody else can use the kiosk" do
      done = Queue.new
      allow(Kiosk::System).to receive(:run_terminal) { done.pop }
      controller.instance_variable_set(:@staff_drive, "sda1")
      expect(controller.open_terminal).to be_nil
      expect(inputs).to have_received(:block_shortcuts).with([])

      expect(inputs).to receive(:disable_all).ordered
      expect(Kiosk::System).to receive(:close_terminal).ordered
      expect(inputs).to receive(:block_shortcuts).with(Kiosk::KeyFilter::DEFAULT).ordered
      controller.send(:key_removed, "sda1")
      expect(controller.terminal_allowed?).to be false
      done << true
    end
  end
end

RSpec.describe Kiosk::System, ".battery" do
  def battery(**files)
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p("#{root}/BAT0")
      { type: "Battery", capacity: 50, voltage_now: 10_000_000, **files }.each { |name, value| File.write("#{root}/BAT0/#{name}", "#{value}\n") }
      described_class.battery(root)
    end
  end

  it "works out watts and time from energy or from charge" do
    expect(battery(status: "Discharging", power_now: 10_000_000, energy_now: 25_000_000, energy_full: 50_000_000))
      .to eq(battery: 50, charging: false, battery_watts: 10.0, battery_minutes: 150)
    expect(battery(status: "Charging", current_now: -2_000_000, charge_now: 1_000_000, charge_full: 4_000_000))
      .to eq(battery: 50, charging: true, battery_watts: 20.0, battery_minutes: 90)
  end

  it "does not guess a time when nothing flows, or say what it does not know" do
    expect(battery(status: "Full", power_now: 0, energy_now: 1, energy_full: 1)).to include(battery_watts: 0.0, battery_minutes: nil)
    expect(battery(status: "Discharging")).to include(battery: 50, battery_watts: nil, battery_minutes: nil)
    expect(described_class.battery("/nowhere")).to eq(battery: nil, charging: nil)
  end
end

RSpec.describe Kiosk::System, ".rotate" do
  it "turns every screen" do
    allow(described_class).to receive(:display_socket).and_return("/run/user/9/wayland-0")
    allow(Open3).to receive(:capture2).and_return([ "eDP-1 \"Panel\"\n  Enabled: yes\nHDMI-A-1 \"TV\"\n", instance_double(Process::Status, success?: true) ])
    asked = []
    allow(described_class).to receive(:system) { |_, *command| asked << command.last(3) }
    expect(described_class.rotate("180")).to be true
    expect(described_class.rotate("0")).to be true
    expect(asked.map(&:last)).to eq %w[180 180 normal normal]
    expect(asked.map(&:first)).to eq %w[eDP-1 HDMI-A-1 eDP-1 HDMI-A-1]
  end
end

RSpec.describe Kiosk::Browser, "embedded pages" do
  it "get our scripts, and start even if that fails" do
    devtools = instance_double(Kiosk::DevTools)
    browser = described_class.new
    browser.instance_variable_set(:@devtools, devtools)
    asked = []
    allow(devtools).to receive(:call) do |method, *, **options|
      asked << [ method, options[:session] ]
      raise Kiosk::DevTools::Error, "gone" if method == "Target.setAutoAttach"

      { "identifier" => "1" }
    end
    browser.send(:handle, "Target.attachedToTarget", { "sessionId" => "frame", "targetInfo" => { "type" => "iframe" } }, "page")
    expect(asked).to include([ "Page.addScriptToEvaluateOnNewDocument", "frame" ])
    expect(asked.last).to eq [ "Runtime.runIfWaitingForDebugger", "frame" ]
  end
end

RSpec.describe Kiosk::Browser, "turning the camera" do
  let(:browser) { described_class.new }

  before { allow(browser).to receive_messages(ready?: true, install_tools: true, reload: true) }

  it "gives pages the script only when there is something to turn" do
    browser.configure_page({}, camera_turn: "0")
    expect(browser.send(:turn_camera)).to be_nil
    browser.configure_page({}, camera_turn: "180")
    expect(browser.send(:turn_camera)).to end_with '("180")'
  end

  it "reloads the page when it changes, and not otherwise" do
    2.times { browser.configure_page({}, camera_turn: "mirror") }
    expect(browser).to have_received(:reload).once
  end
end

RSpec.describe Kiosk::LocalServer do
  it "has a place on its pages for everything their script looks up by name" do
    pages = Dir["#{described_class::WEB}/*.html.erb"].map { |page| File.read(page) }.join
    wanted = File.read("#{described_class::WEB}/page.js").scan(/\$\("#([\w-]+)/).flatten.uniq
    expect(wanted).to include "cameras"
    expect(wanted.reject { |id| pages.include?(%(id="#{id}")) }).to eq []
  end

  it "offers settings and the terminal in the staff menu only to those who may use them" do
    kiosk = instance_double(Kiosk::Controller, state: { "name" => "<Desk>" }, staff_name: "Jo", terminal_allowed?: true, connected?: true, staff_page: "settings")
    page = described_class.new(kiosk).send(:render, "staff")
    expect(page).to include("/staff.css", "<h1>&lt;Desk&gt;</h1>", "Opened by Jo", 'data-show="settings"', "data-terminal", 'data-start="settings"')

    allow(kiosk).to receive_messages(staff_name: nil, terminal_allowed?: false)
    page = described_class.new(kiosk).send(:render, "staff")
    expect(page).to include('data-show="wifi"', 'data-start="overview"')
    expect(page).not_to include('data-show="settings"')
    expect(page).not_to include("data-terminal")
  end
end

RSpec.describe Kiosk::System, "joining Wi-Fi" do
  old, new = "11111111-1111-1111-1111-111111111111", "22222222-2222-2222-2222-222222222222"

  # Plays the part of NetworkManager, which already knows this network.
  def pretend(old, new, works:, security: "WPA2")
    @asked = asked = []
    allow(described_class).to receive(:nmcli) do |*arguments|
      asked << arguments.join(" ")
      case arguments.join(" ")
      when /connection add/ then [ "Connection 'Hall' (#{new}) successfully added.", true ]
      when /connection up/ then [ "Error: Connection activation failed: Secrets were required, but not provided.", works ]
      when /wifi list/ then [ "#{security}:Hall\nWPA3:Other\n", true ]
      when /UUID,TYPE/ then [ "#{old}:802-11-wireless\n#{new}:802-11-wireless\n9:loopback\n", true ]
      when /get-values/ then [ "Hall\n", true ]
      else [ "", true ]
      end
    end
  end

  def deleted = @asked.grep(/connection delete/).map { |command| command.split.last }

  it "marks the network in use, even when another transmitter of it is stronger" do
    allow(described_class).to receive(:nmcli).and_return([ " :90:WPA2:Hall\n*:60:WPA2:Hall\n :70::Guest: 2\n", true ])
    expect(described_class.wifi_networks).to eq [ { ssid: "Hall", signal: 60, secured: true, connected: true },
      { ssid: "Guest: 2", signal: 70, secured: false, connected: false } ]
  end

  it "replaces what it knew about a network once the new password works" do
    pretend(old, new, works: true)
    expect(described_class.join_wifi("Hall", "new password")).to be_nil
    expect(deleted).to eq [ old ]
  end

  it "keeps what it knew when the new password is wrong" do
    pretend(old, new, works: false)
    expect(described_class.join_wifi("Hall", "mistyped")).to eq "Could not join. Check the password."
    expect(deleted).to eq [ new ]
  end

  it "uses WPA3 only where there is nothing else" do
    { "WPA2" => "wpa-psk", "WPA2 WPA3" => "wpa-psk", "WPA3" => "sae" }.each do |security, wanted|
      pretend(old, new, works: true, security:)
      described_class.join_wifi("Hall", "password")
      expect(@asked.grep(/connection add/).first).to include "key-mgmt #{wanted} "
    end
  end
end
