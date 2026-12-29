# frozen_string_literal: true

require "fileutils"
require "monitor"
require "kiosk/devtools"
require "kiosk/allowlist"

module Kiosk
  # The kiosk's one window. Shows a page, keeps it within bounds, and takes
  # pictures of it.
  class Browser
    SERVICE = "kiosk-browser.service"
    PROFILE = "/var/lib/kiosk-browser/profile"
    INJECTED = File.expand_path("../../web/injected.js", __dir__)
    ASSETS = %w[Figtree.ttf ABeeZee.ttf mascot.png].freeze # For what is drawn over other people's pages.
    CHOOSE_CAMERA = File.expand_path("../../web/choose_camera.js", __dir__)
    TURN_CAMERA = File.expand_path("../../web/turn_camera.js", __dir__)
    GUARD = File.expand_path("../../web/guard.js", __dir__)
    FULLSCREEN = File.expand_path("../../web/fullscreen.js", __dir__)
    # Everything the page tools run in is kept apart from the page's own scripts.
    WORLD = "kiosk"
    # A page that sends people somewhere blocked by itself would do so again.
    REFUSED_AGAIN = 4
    # How long a new window may take to say where it is going.
    BLANK_FOR = 5

    attr_accessor :allowlist, :allow_popups, :on_unreachable, :on_restarted
    attr_reader :url, :title

    def initialize
      @lock = Monitor.new
      @allowlist = Allowlist.new({})
      @page_options = {}
      @scripts = []
      @arrived = []
      @ours = []
    end

    def ready? = !@session.nil? && @devtools&.alive?

    def version = @devtools&.version

    # Attaches to the browser if it is not attached. Called every second, so it
    # recovers by itself whenever the browser restarts.
    def ensure_attached
      return true if ready?

      @lock.synchronize do
        @devtools&.close
        @session = @target = @camera = @tools_context = nil
        @ours = []
        @scripts = []
        @devtools = DevTools.new { |method, params, session| handle(method, params, session) }
        page = @devtools.call("Target.getTargets")["targetInfos"].find { |target| target["type"] == "page" } or return false
        attach(page["targetId"])
        @devtools.call("Target.setDiscoverTargets", { discover: true })
      end
      on_restarted&.call
      true
    rescue DevTools::Error, WebSocket::Closed, SystemCallError, Timeout::Error, JSON::ParserError, IOError
      false
    end

    # Goes to an address and makes it the one to return to.
    def show(address)
      @home = address
      navigate(address)
    end

    # Goes somewhere for now. Returning home still means the page from `show`.
    # Either way what came before is forgotten, so that nobody can go back to it.
    def visit(address) = navigate(address)

    # Called every half second. Chromium refuses this while a page is changing, so
    # it waits for the page we sent the browser to, and tries again if refused.
    def forget_past
      return unless @arriving && @arrived.include?(@arriving)

      page("Page.resetNavigationHistory")
      @arriving = nil
    rescue DevTools::Error
      nil
    end

    def return_home = @home && navigate(@home)

    def reload = page("Page.reload", { ignoreCache: true })

    # Options for the tools drawn over the page, such as the on-screen keyboard,
    # the name of the camera that sites should get, and which way up.
    def configure_page(options, camera: "", camera_turn: "0")
      return if options == @page_options && camera == @wanted_camera && camera_turn == @camera_turn

      @page_options = options
      @wanted_camera = camera
      @camera_turn = camera_turn
      install_tools && reload if ready?
    end

    # Full pictures are for reading; previews are for recognising, and cost
    # little enough to take every minute on a slow connection. Never pass a clip
    # or a scale: Chromium resizes the page people are looking at to do it.
    def screenshot(quality)
      page("Page.captureScreenshot", { format: "jpeg", quality: quality == "preview" ? 25 : 88 }, timeout: 20)["data"].unpack1("m0")
    end

    def restart = system("systemctl", "restart", SERVICE)

    # Starting again from an empty profile is the only way to be sure: it takes
    # cookies, storage, service workers, caches and saved logins together.
    def clear_data
      system("systemctl", "stop", SERVICE)
      FileUtils.rm_rf(PROFILE)
      system("systemctl", "start", SERVICE)
    end

    # --- the camera, for a dashboard admin --------------------------------

    # A hidden tab, so the page on screen carries on undisturbed. Chromium lets
    # both use the camera at once.
    def open_camera
      return if @camera

      # The browser announces the new tab before it answers with its id.
      @opening_camera = true
      target = @devtools.call("Target.createTarget", { url: "about:blank", background: true })["targetId"]
      @ours << target
      @opening_camera = false
      session = @devtools.call("Target.attachToTarget", { targetId: target, flatten: true })["sessionId"]
      @camera = { target:, session: }
      @devtools.call("Page.enable", {}, session:)
      add_page_scripts(session)
      @devtools.call("Page.navigate", { url: "#{Allowlist::LOCAL}/camera" }, session:)
    end

    def camera_frame
      result = @devtools.call("Runtime.evaluate",
        { expression: "window.kioskFrame ? window.kioskFrame() : null", awaitPromise: true, returnByValue: true },
        session: @camera[:session])
      result.dig("result", "value")&.unpack1("m0")
    end

    def camera_open? = !@camera.nil?

    def close_camera
      return unless @camera

      target = @camera[:target]
      @camera = nil
      @devtools.call("Target.closeTarget", { targetId: target })
    rescue DevTools::Error
      nil # Already gone, which is what we wanted.
    end

    # A notice on the kiosk's own screen, for as long as somebody is watching.
    def show_camera_notice(visible) = tools("kioskTools?.cameraNotice(#{visible})")

    # On a page where nothing moves, some displays go on showing part of what was
    # there before: the last page, or a cursor that has gone.
    def repaint = tools("kioskTools?.repaint()")

    private

    def page(method, params = {}, timeout: 10)
      raise DevTools::Error, "the browser is not running" unless @session

      @devtools.call(method, params, session: @session, timeout:)
    end

    def navigate(address)
      @sent_to = address
      @sending = true
      result = page("Page.navigate", { url: address }, timeout: 30)
      @arriving = result["loaderId"]
      return true if result["errorText"].nil? || result["errorText"] == "net::ERR_ABORTED"

      Kiosk.log "Could not open #{address}: #{result['errorText']}"
      false
    ensure
      @sending = false
    end

    # A site that sends people on to somewhere blocked is stopped while the page
    # they are on is still showing. Not when we sent the browser there ourselves:
    # there may be nothing else on the screen.
    def refuse_redirect(params, session)
      to = redirect_from(params)
      if to && !@sending && params["frameId"] == @target && !@allowlist.allowed?(to)
        Kiosk.log "Blocked #{to[0, 200]}"
        @devtools.call("Fetch.failRequest", { requestId: params["requestId"], errorReason: "Aborted" }, session:)
        say_blocked(to)
      else
        @devtools.call("Fetch.continueRequest", { requestId: params["requestId"] }, session:)
      end
    rescue DevTools::Error
      nil # The page has gone somewhere else meanwhile.
    end

    def redirect_from(params)
      return unless [ 301, 302, 303, 307, 308 ].include?(params["responseStatusCode"])

      place = params.fetch("responseHeaders", []).find { |header| header["name"].casecmp?("location") } or return
      URI.join(params.dig("request", "url"), place["value"]).to_s
    rescue URI::Error
      nil
    end

    def attach(target)
      @target = target
      @url = nil
      @covered = true
      @session = @devtools.call("Target.attachToTarget", { targetId: target, flatten: true })["sessionId"]
      page("Page.enable")
      page("Page.setLifecycleEventsEnabled", { enabled: true })
      page("Runtime.enable")
      # Answers are held until refuse_redirect has seen where they lead.
      page("Fetch.enable", { patterns: [ { urlPattern: "http*", resourceType: "Document", requestStage: "Response" } ] })
      page("Runtime.addBinding", { name: "kioskSignal", executionContextName: WORLD })
      install_tools
      reach_embedded_pages(@session)
    end

    # Pages from another site inside this one run apart from it, and have to be
    # given our scripts separately. Each waits for us before it starts.
    def reach_embedded_pages(session)
      @devtools.call("Target.setAutoAttach", { autoAttach: true, waitForDebuggerOnStart: true, flatten: true, filter: [ { type: "iframe" } ] }, session:)
    end

    def embedded(session)
      @devtools.call("Page.enable", {}, session:)
      add_page_scripts(session)
      reach_embedded_pages(session)
    rescue DevTools::Error => e
      Kiosk.log "Embedded page: #{e.message}" # Often only that it has gone again.
    ensure
      begin
        @devtools.call("Runtime.runIfWaitingForDebugger", {}, session:)
      rescue DevTools::Error
        nil
      end
    end

    def install_tools
      page("Page.removeScriptToEvaluateOnNewDocument", { identifier: @scripts.last }) && @scripts.pop while @scripts.any?
      source = "globalThis.kioskAssets = #{assets};\nglobalThis.kioskOptions = #{JSON.generate(@page_options)};\n#{File.read(INJECTED)}"
      @scripts << page("Page.addScriptToEvaluateOnNewDocument", { source:, worldName: WORLD })["identifier"]
      @scripts.concat(add_page_scripts(@session))
    rescue DevTools::Error
      @scripts.clear
      raise
    end

    def assets
      @assets ||= JSON.generate(ASSETS.to_h { |name| [ name, [ File.binread(File.expand_path("../#{name}", INJECTED)) ].pack("m0") ] })
    end

    # These have to run in the page's own world: that is where sites ask for a
    # camera, or for the full screen.
    def add_page_scripts(session)
      [ guard, File.read(FULLSCREEN), choose_camera, turn_camera ].compact.map do |source|
        @devtools.call("Page.addScriptToEvaluateOnNewDocument", { source: }, session:)["identifier"]
      end
    end

    def guard
      "(#{File.read(GUARD)})(#{JSON.generate(@page_options[:sites])}, #{allow_popups == true})" if @page_options[:sites]
    end

    def choose_camera
      "(#{File.read(CHOOSE_CAMERA)})(#{JSON.generate(@wanted_camera)})" unless @wanted_camera.to_s.empty?
    end

    def turn_camera
      "(#{File.read(TURN_CAMERA)})(#{JSON.generate(@camera_turn)})" unless [ nil, "0" ].include?(@camera_turn)
    end

    # Takes away the picture that has hidden the browser since the display started.
    # Only once there is a page to see: "starting" is not one, just more of the same.
    def uncover
      return if !@covered || @url.nil? || @url == "#{Allowlist::LOCAL}/starting"

      @covered = false
      Kiosk.log "The first page is on the screen"
      system("pkill", "-x", "kiosk-splash")
    end

    def tools(expression)
      page("Runtime.evaluate", { expression: "globalThis.#{expression}", contextId: @tools_context }) if @tools_context
    rescue DevTools::Error => e
      Kiosk.log e.message
    end

    def handle(method, params, session)
      case method
      when "Fetch.requestPaused" then refuse_redirect(params, session)
      when "Target.targetCreated", "Target.targetInfoChanged" then consider(params["targetInfo"])
      when "Target.attachedToTarget" then embedded(params["sessionId"]) if params.dig("targetInfo", "type") == "iframe"
      when "Target.targetDestroyed" then @ours.delete(params["targetId"])
      when "Page.javascriptDialogOpening"
        # Alerts would sit there for ever on an unattended screen.
        @devtools.call("Page.handleJavaScriptDialog", { accept: params["type"] != "prompt" }, session:)
      end
      return unless session == @session

      case method
      when "Runtime.executionContextCreated"
        context = params["context"]
        if context["name"] == WORLD && context.dig("auxData", "frameId") == @target
          @tools_context = context["id"]
        end
      when "Runtime.bindingCalled" then signal(params["payload"])
      when "Page.frameNavigated"
        frame = params["frame"]
        next_page(frame) unless frame["parentId"]
      when "Page.loadEventFired"
        repaint
        explain_refusal
      when "Page.lifecycleEvent" then uncover if params["name"] == "firstContentfulPaint" && params["frameId"] == @target
      when "Page.navigatedWithinDocument"
        moved_to(params["url"], nil) if params["frameId"] == @target
      end
    end

    def next_page(frame)
      @arrived = [ *@arrived, frame["loaderId"] ].last(20)
      moved_to(frame["url"], frame["unreachableUrl"])
    end

    def moved_to(address, unreachable)
      @url = unreachable || address
      if uninvited?(@url)
        Kiosk.log "Blocked #{@url[0, 200]}"
        return_home
      elsif !@allowlist.allowed?(@url)
        go_back_from(@url)
      elsif unreachable
        on_unreachable&.call(unreachable)
      elsif !@url.start_with?("#{Allowlist::LOCAL}/") || @url == @home
        @last_page = @url
      end
    end

    # Links are stopped before they open. This is for what gets past that, such as
    # a site that redirects: back to the page people were on, which then says why.
    def go_back_from(address)
      Kiosk.log "Blocked #{address[0, 200]}"
      time = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      again = @refused_at && time - @refused_at < REFUSED_AGAIN
      @refused_at = time
      @refused = address
      again || @last_page.nil? ? return_home : navigate(@last_page)
    end

    def say_blocked(address) = tools("kioskTools?.blocked(#{JSON.generate(address.to_s[0, 2000])})")

    def explain_refusal
      say_blocked(@refused) if @refused
      @refused = nil
    end

    # Our own pages, such as the staff menu, are for us to open. A website's
    # link or the browser's history must not reach them.
    def uninvited?(address)
      address.start_with?("#{Allowlist::LOCAL}/") && @home && ![ @home, @sent_to ].include?(address)
    end

    # A page opened something of its own. Unless pop-ups are allowed, bring the
    # address into the main window and close the extra one.
    def consider(target)
      return @title = target["title"] if target["targetId"] == @target
      return if target["type"] != "page" || @ours.include?(target["targetId"]) || target["url"].start_with?("#{Allowlist::LOCAL}/camera")

      address = target["url"].to_s
      return if @opening_camera && address == "about:blank"

      return close_if_blank(target["targetId"]) if !allow_popups && address == "about:blank"

      permitted = address.start_with?("http") && @allowlist.allowed?(address)
      say_blocked(address) if address.start_with?("http") && !permitted
      if allow_popups
        @devtools.call("Target.closeTarget", { targetId: target["targetId"] }) if address.start_with?("http", "chrome") && !permitted
      elsif !address.empty?
        @ours << target["targetId"] # Being dealt with; ignore its further events.
        @devtools.call("Target.closeTarget", { targetId: target["targetId"] })
        navigate(address) if permitted
      end
    end

    # Some sites open an empty window and only then send it somewhere.
    def close_if_blank(target)
      return if @blank&.include?(target)

      (@blank ||= []) << target
      Thread.new do
        sleep BLANK_FOR
        @blank.delete(target)
        @devtools.call("Target.closeTarget", { targetId: target }) unless @ours.include?(target)
      rescue DevTools::Error
        nil # Closed already.
      end
    end

    def signal(payload)
      message = JSON.parse(payload)
      type_key(message["key"]) if message["type"] == "key"
    end

    # Typed by the browser rather than by script, so sites see real key presses
    # and it reaches whichever frame has the focus.
    def type_key(key)
      case key
      when "Backspace", "Enter", "Tab"
        code = { "Backspace" => 8, "Enter" => 13, "Tab" => 9 }.fetch(key)
        down = { type: "keyDown", key:, code: key, windowsVirtualKeyCode: code }
        down[:text] = "\r" if key == "Enter"
        page("Input.dispatchKeyEvent", down)
        page("Input.dispatchKeyEvent", { type: "keyUp", key:, code: key, windowsVirtualKeyCode: code })
      when String
        page("Input.dispatchKeyEvent", { type: "keyDown", key:, text: key }) if key.length == 1
        page("Input.dispatchKeyEvent", { type: "keyUp", key: }) if key.length == 1
      end
    end
  end
end
