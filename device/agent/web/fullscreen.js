// Runs inside every page and embedded frame, before its own scripts. The kiosk
// already fills the screen, so when a site asks for full screen we enlarge that
// part of the page ourselves. Chromium's own way puts "To exit full screen, press
// Esc" over it, which nothing turns off, and lets Esc leave.
(() => {
  if (!Element.prototype.requestFullscreen) return;
  const MARK = "data-kiosk-fullscreen", MESSAGE = "kioskFullscreen";
  const nativeElement = Object.getOwnPropertyDescriptor(Document.prototype, "fullscreenElement").get;
  const nativeExit = Document.prototype.exitFullscreen;
  const stack = []; // Something full screen can hold something else that asks.

  const sheet = new CSSStyleSheet();
  sheet.replaceSync(`
    [${MARK}] { position: fixed !important; inset: 0 !important; z-index: 2147483646 !important; box-sizing: border-box !important;
      width: 100% !important; height: 100% !important; min-width: 0 !important; min-height: 0 !important; max-width: none !important;
      max-height: none !important; margin: 0 !important; transform: none !important; }
    [${MARK}=popover] { border: 0; padding: 0; color: inherit; background: transparent; }
    iframe[${MARK}] { border: 0 !important; padding: 0 !important; }
    video[${MARK}] { object-fit: contain; }
    [${MARK}]::backdrop { background: #000 !important; }`);

  const enlarge = (element) => {
    // The page itself already fills the screen.
    if (element === document.documentElement || element === document.body) return;
    const root = element.getRootNode();
    if (!root.adoptedStyleSheets.includes(sheet)) root.adoptedStyleSheets.push(sheet);
    element.setAttribute(MARK, "");
    if (!element.showPopover || element.hasAttribute("popover") || element.localName === "dialog") return;
    // Popovers are drawn above everything, whatever they are inside.
    try {
      element.setAttribute("popover", "manual");
      element.setAttribute(MARK, "popover");
      element.showPopover();
    } catch {
      element.removeAttribute("popover");
      element.setAttribute(MARK, "");
    }
  };

  const shrink = (element) => {
    if (element.getAttribute(MARK) === "popover") element.removeAttribute("popover");
    element.removeAttribute(MARK);
  };

  const announce = (element) => {
    const target = element.isConnected ? element : document;
    for (const name of ["fullscreenchange", "webkitfullscreenchange"]) target.dispatchEvent(new Event(name, { bubbles: true, composed: true }));
  };

  const tell = (frame, message) => frame.postMessage({ [MESSAGE]: message }, "*");
  const tellParent = (message) => { if (parent !== window) tell(parent, message); };

  // A site can take what is full screen off the page without saying so.
  const watcher = new MutationObserver(() => { if (stack.length && !stack.at(-1).isConnected) leave(); });

  const enter = (element) => {
    if (stack.at(-1) === element) return;
    if (!stack.length) {
      tellParent("enter");
      watcher.observe(document, { childList: true, subtree: true });
    }
    stack.push(element);
    enlarge(element);
    announce(element);
  };

  const leave = () => {
    const element = stack.pop();
    if (!element) return;
    shrink(element);
    if (element.localName === "iframe" && element.contentWindow) tell(element.contentWindow, "leave");
    if (!stack.length) {
      watcher.disconnect();
      tellParent("left");
    }
    announce(element);
  };

  const mayFill = (frame) => frame.allowFullscreen || /fullscreen/.test(frame.allow) || !!frame.contentDocument;

  addEventListener("message", (event) => {
    const message = event.data?.[MESSAGE];
    if (!message) return;
    event.stopImmediatePropagation();
    if (event.source === parent && parent !== window) { while (message === "leave" && stack.length) leave(); return; }
    const frame = [...document.querySelectorAll("iframe")].find((candidate) => candidate.contentWindow === event.source);
    if (!frame) return;
    if (message === "enter" && mayFill(frame)) enter(frame);
    if (message === "left" && stack.at(-1) === frame) leave();
  }, true);
  addEventListener("pagehide", () => { if (stack.length) tellParent("left"); });

  // The button in Chromium's own video controls does not go through the page.
  // Swap what it did for ours before the message has time to appear.
  for (const name of ["fullscreenchange", "webkitfullscreenchange"]) {
    addEventListener(name, (event) => {
      if (!event.isTrusted) return;
      event.stopImmediatePropagation();
      const element = nativeElement.call(document);
      // The page inside a frame hears of it too, and asks us in its turn.
      if (!element || element.localName === "iframe" || name !== "fullscreenchange") return;
      nativeExit.call(document).then(() => enter(element), () => {});
    }, true);
  }
  // Pressed again to leave, it asks for the full screen once more and is refused,
  // because we have already enlarged the video.
  for (const name of ["fullscreenerror", "webkitfullscreenerror"]) {
    addEventListener(name, (event) => {
      if (!event.isTrusted || !stack.length || event.composedPath()[0] !== stack.at(-1)) return;
      event.stopImmediatePropagation();
      leave();
    }, true);
  }

  const frame = () => new Promise((done) => requestAnimationFrame(done));
  const request = async function requestFullscreen() {
    if (!document.fullscreenEnabled || !this.isConnected || !(navigator.userActivation?.isActive ?? true)) {
      this.dispatchEvent(new Event("fullscreenerror", { bubbles: true, composed: true }));
      throw new TypeError("Permissions check failed");
    }
    await frame();
    enter(this);
  };
  const exit = async function exitFullscreen() {
    if (!stack.length) throw new TypeError("Document not active");
    await frame();
    leave();
  };
  // As seen from a document or shadow root: whichever of its own holds the element.
  const current = function () {
    let element = stack.at(-1);
    while (element && element.getRootNode() !== this) element = element.getRootNode().host;
    return element ?? null;
  };

  const replace = (prototype, names, value) => names.filter((name) => name in prototype)
    .forEach((name) => Object.defineProperty(prototype, name, { value, writable: true, configurable: true }));
  const answer = (prototype, names, get) => names.filter((name) => name in prototype)
    .forEach((name) => Object.defineProperty(prototype, name, { get, configurable: true }));
  const quietly = (action) => function () { action.call(this).catch(() => {}); };
  replace(Element.prototype, ["requestFullscreen"], request);
  replace(Element.prototype, ["webkitRequestFullscreen", "webkitRequestFullScreen"], quietly(request));
  replace(HTMLVideoElement.prototype, ["webkitEnterFullscreen", "webkitEnterFullScreen"], quietly(request));
  replace(HTMLVideoElement.prototype, ["webkitExitFullscreen", "webkitExitFullScreen"], quietly(exit));
  replace(Document.prototype, ["exitFullscreen"], exit);
  replace(Document.prototype, ["webkitExitFullscreen", "webkitCancelFullScreen"], quietly(exit));
  answer(Document.prototype, ["fullscreenElement", "webkitFullscreenElement", "webkitCurrentFullScreenElement"], current);
  answer(ShadowRoot.prototype, ["fullscreenElement"], current);
  answer(Document.prototype, ["fullscreen", "webkitIsFullScreen"], () => stack.length > 0);
  answer(HTMLVideoElement.prototype, ["webkitDisplayingFullscreen"], function () { return stack.at(-1) === this; });
})();
