// Runs beside every page the kiosk shows, in a world of its own: the page
// cannot see or call any of this. `kioskSignal` reaches the agent.
(() => {
  if (window.top !== window) return;
  const options = globalThis.kioskOptions;
  const signal = (message) => globalThis.kioskSignal(JSON.stringify(message));

  addEventListener("contextmenu", (event) => event.preventDefault(), true);
  addEventListener("dragstart", (event) => event.preventDefault(), true);

  // The browser refuses to do most of these here, but says so in a box that
  // would sit on the screen until somebody closed it.
  const BROWSER_KEYS = new Set(["F1", "F3", "F6", "F7", "F10", "F11", "F12"]);
  const BROWSER_CHORDS = new Set(["d", "e", "f", "g", "h", "j", "k", "l", "n", "o", "p", "s", "t", "u", "w"]);
  addEventListener("keydown", (event) => {
    const chord = (event.ctrlKey || event.metaKey) && !event.altKey;
    const key = event.key.toLowerCase();
    if (BROWSER_KEYS.has(event.key) || (chord && (BROWSER_CHORDS.has(key) || (event.shiftKey && "ijcmbq".includes(key))))) event.preventDefault();
  }, true);

  // Stops a link to somewhere blocked before anything happens. The browser and the
  // agent check again, so this only has to agree with them in ordinary cases.
  const matches = ([host, port, path], url, anyPort) => {
    if (!new RegExp(`^${host}$`).test(url.hostname.replace(/\.$/, ""))) return false;
    if (port ? (url.port || { "http:": "80", "https:": "443" }[url.protocol]) !== port : url.port && !anyPort) return false;
    if (!path) return true;
    let actual = url.pathname;
    try { actual = decodeURIComponent(actual); } catch { /* Not a valid one. Judge it as it is. */ }
    return new RegExp(`^${path}$`, "s").test(actual.replace(/\/+/g, "/"));
  };
  const refused = (address) => {
    const sites = options.sites;
    let url;
    try { url = new URL(address, document.baseURI); } catch { return false; }
    if (!sites || !/^https?:$/.test(url.protocol) || url.origin === "http://127.0.0.1:7070") return false;
    const page = (url.origin + url.pathname).replace(/\/$/, "");
    if (sites.pages.some((known) => new URL(known).href.replace(/\/$/, "") === page)) return false;
    if (sites.blocked.some((rule) => matches(rule, url, true))) return true;
    return !sites.unrestricted && !sites.allowed.some((rule) => matches(rule, url));
  };
  const stop = (event, address) => {
    if (!event.cancelable || !refused(address)) return;
    event.preventDefault();
    event.stopImmediatePropagation();
    globalThis.kioskTools.blocked(new URL(address, document.baseURI).href);
  };
  // Links, forms and scripts that would leave this page.
  globalThis.navigation?.addEventListener("navigate", (event) => stop(event, event.destination.url));
  // Links that open a window of their own.
  for (const type of ["click", "auxclick"]) {
    addEventListener(type, (event) => {
      const link = event.composedPath().find((element) => element instanceof HTMLAnchorElement && element.href);
      if (!link || event.button > 1) return;
      if (event.button === 1 || event.ctrlKey || event.shiftKey || event.metaKey || !["", "_self"].includes(link.target)) stop(event, link.href);
    }, true);
  }

  // No pointer sitting in the middle of a touchscreen until a mouse is used.
  const pointer = new CSSStyleSheet();
  const showPointer = (visible) => pointer.replaceSync(visible ? "" : "*, *::before, *::after { cursor: none !important; }");
  let lastTouch = -Infinity;
  showPointer(false);
  document.adoptedStyleSheets = [...document.adoptedStyleSheets, pointer];
  addEventListener("pointermove", (event) => {
    // Browsers follow a touch with an imitation mouse event.
    if (event.pointerType === "mouse" && (event.movementX || event.movementY) && event.timeStamp - lastTouch > 1000) showPointer(true);
  }, true);
  addEventListener("touchstart", (event) => { lastTouch = event.timeStamp; showPointer(false); }, { capture: true, passive: true });

  // Everything we draw lives in a closed shadow root, out of reach of the
  // page's styles.
  let root;
  const layer = () => {
    if (root?.host.isConnected) return root;
    const host = document.createElement("div");
    host.style.cssText = "all:initial;position:fixed;inset:0;z-index:2147483647;pointer-events:none";
    root = host.attachShadow({ mode: "closed" });
    const style = new CSSStyleSheet();
    style.replaceSync(`
      * { box-sizing: border-box; font-family: system-ui, sans-serif; }
      .notice { position: absolute; top: 12px; right: 12px; padding: 8px 14px; border-radius: 999px;
        background: #8a241e; color: #fff; font-size: 15px; font-weight: 600; }
      .blocked { position: absolute; inset: 0; display: grid; place-items: center; padding: 16px; pointer-events: auto; opacity: 0; transition: opacity 155ms ease-in; }
      .blocked::before { content: ""; position: absolute; inset: 0; backdrop-filter: blur(18px); }
      .blocked > div { position: relative; width: min(380px, 100%); padding: 26px 22px 22px; display: grid; justify-items: center; text-align: center; color: #132f1e;
        background: #f7f4f0; border-radius: 28px; font: 17px/1.45 "Kiosk Figtree", system-ui, sans-serif;
        box-shadow: 0 0 0 .5px rgba(19,47,30,.18), 0 2px 6px rgba(19,47,30,.12), 0 24px 60px rgba(19,47,30,.32); scale: .95; translate: 0 8px; transition: scale 155ms ease-in, translate 155ms ease-in; }
      .blocked.open { opacity: 1; transition: opacity 220ms ease-out; }
      .blocked.open > div { scale: 1; translate: 0; transition: scale 320ms cubic-bezier(.2,.9,.3,1.1), translate 320ms cubic-bezier(.2,.9,.3,1.1); }
      .blocked .grain { position: absolute; inset: 0; width: 100%; height: 100%; pointer-events: none; }
      .blocked .kiwi { width: 72px; height: 72px; }
      .blocked strong { margin-top: 10px; font: 400 23px/1.25 "Kiosk ABeeZee", "Kiosk Figtree", system-ui, sans-serif; text-wrap: balance; }
      .blocked span { max-width: 100%; margin-top: 6px; color: #2e522b; font-family: inherit; font-weight: 500; overflow-wrap: anywhere; }
      .blocked button { flex: none; width: 100%; max-width: none; height: 52px; margin-top: 20px; background: #76b070; border: 1.5px dashed #132f1e; border-radius: 15px;
        font: 650 18px/1 "Kiosk Figtree", system-ui, sans-serif; cursor: pointer; transition: transform 100ms; }
      .blocked button:active { background: #69a263; transform: scale(.98); }
      .blocked button:focus-visible { outline: 3px solid #155a72; outline-offset: 2px; }
      @media (prefers-reduced-transparency: reduce) { .blocked::before { background: rgba(19,47,30,.65); backdrop-filter: none; } .blocked .grain { display: none; } }
      @media (prefers-reduced-motion: reduce) { .blocked, .blocked *, .blocked.open > div { transition: none; scale: 1; translate: 0; } }
      .keys { position: absolute; inset: auto 0 0 0; padding: 10px; display: grid; gap: 7px; pointer-events: auto;
        background: #eae6e2; border-top: 1px solid rgba(19,47,30,.3); touch-action: manipulation; user-select: none; }
      .row { display: flex; gap: 7px; justify-content: center; }
      button { flex: 1 1 0; max-width: 96px; height: clamp(40px, 8.5vh, 60px); border: 1px solid rgba(19,47,30,.22);
        border-radius: 10px; background: #fff; color: #132f1e; font-size: 21px; }
      button:active { background: #76b070; }
      button.wide { max-width: 150px; font-size: 16px; font-weight: 600; background: #f7f4f0; }
      button.space { flex: 5; max-width: none; }
      button[aria-pressed="true"] { background: #baedff; }`);
    root.adoptedStyleSheets = [style];
    document.documentElement.append(host);
    return root;
  };

  // Our fonts and mascot, handed over with this script. A site can forbid loading
  // them from an address, but not using what is already here.
  const bytes = (name) => Uint8Array.from(atob(globalThis.kioskAssets[name]), (letter) => letter.charCodeAt(0));
  let dressed = false;
  const dress = async (canvas) => {
    if (!dressed) {
      dressed = true;
      document.fonts.add(new FontFace("Kiosk Figtree", bytes("Figtree.ttf"), { weight: "300 900" }));
      document.fonts.add(new FontFace("Kiosk ABeeZee", bytes("ABeeZee.ttf")));
    }
    const picture = await createImageBitmap(new Blob([bytes("mascot.png")], { type: "image/png" }));
    canvas.width = picture.width;
    canvas.height = picture.height;
    canvas.getContext("2d").drawImage(picture, 0, 0);
  };

  // A blur is so smooth that screens with few shades show it in stripes. Specks too
  // faint to see, lighter and darker by a few shades, hide where one meets the next.
  const grain = () => {
    const canvas = document.createElement("canvas"), tile = new OffscreenCanvas(256, 256);
    const specks = new ImageData(256, 256), values = new Uint32Array(specks.data.buffer);
    for (let index = 0; index < values.length; index++) {
      values[index] = ((Math.random() * 8) << 24) | (Math.random() < 0.5 ? 0 : 0xffffff);
    }
    tile.getContext("2d").putImageData(specks, 0, 0);
    canvas.className = "grain";
    canvas.width = innerWidth * devicePixelRatio;
    canvas.height = innerHeight * devicePixelRatio;
    const context = canvas.getContext("2d");
    context.fillStyle = context.createPattern(tile, "repeat");
    context.fillRect(0, 0, canvas.width, canvas.height);
    return canvas;
  };

  globalThis.kioskTools = {
    // Too faint to see, but enough to have the whole screen drawn again. Twice,
    // because embedded pages can appear a little after the page they are in.
    repaint(again = true) {
      if (!document.documentElement) return;
      const cover = document.createElement("div");
      cover.style.cssText = "position:absolute;inset:0;background:rgba(0,0,0,.01)";
      layer().append(cover);
      setTimeout(() => cover.remove(), 200);
      if (again) setTimeout(() => this.repaint(false), 1500);
    },
    blocked(address) {
      if (!document.documentElement) return addEventListener("DOMContentLoaded", () => this.blocked(address), { once: true });
      layer().querySelector(".blocked")?.remove();
      const cover = document.createElement("div"), card = document.createElement("div"), kiwi = document.createElement("canvas");
      const title = document.createElement("strong"), where = document.createElement("span"), button = document.createElement("button");
      cover.className = "blocked";
      kiwi.className = "kiwi";
      card.setAttribute("role", "alertdialog");
      card.setAttribute("aria-label", "This link is blocked on this kiosk");
      title.textContent = "This link is blocked on this kiosk";
      where.textContent = URL.canParse(address) ? new URL(address).hostname : "";
      button.textContent = "OK";
      card.append(kiwi, title, where, button);
      cover.append(grain(), card);
      const close = () => {
        cover.classList.remove("open");
        setTimeout(() => cover.remove(), 160);
      };
      button.addEventListener("click", close);
      cover.addEventListener("click", (event) => { if (event.target === cover) close(); });
      setTimeout(close, 10000); // For whoever comes next.
      layer().append(cover);
      dress(kiwi);
      cover.offsetWidth; // So that it starts from closed, and is seen to open.
      cover.classList.add("open");
      button.focus({ preventScroll: true });
    },
    cameraNotice(visible) {
      if (!document.documentElement) return addEventListener("DOMContentLoaded", () => this.cameraNotice(visible), { once: true });
      const shown = layer().querySelector(".notice");
      if (!visible) return shown?.remove();
      if (shown) return;
      const notice = document.createElement("div");
      notice.className = "notice";
      notice.textContent = "Camera is being viewed by staff";
      layer().append(notice);
    }
  };
  // Of the kiosk's own pages, only the one asking for a code brings its own keypad.
  const local = location.origin === "http://127.0.0.1:7070";
  if (!options.onScreenKeyboard && !local) return;

  const LETTERS = ["1234567890", "qwertyuiop", "asdfghjkl", "zxcvbnm"];
  const SYMBOLS = ["1234567890", "@#$%&*-+=/", "()[]{}<>|\\", "!?.,:;'\"_~"];
  let keys, shift = false, symbols = false;

  const editable = (element) => element instanceof HTMLElement && (!local || element.name !== "code") && !element.readOnly && !element.disabled && (
    element.isContentEditable || element instanceof HTMLTextAreaElement ||
    (element instanceof HTMLInputElement && !["button", "submit", "reset", "checkbox", "radio", "file", "range", "color", "image", "hidden"].includes(element.type)));

  const press = (key) => {
    if (key === "shift") { shift = !shift; return draw(); }
    if (key === "symbols") { symbols = !symbols; shift = false; return draw(); }
    if (key === "hide") return hide();
    signal({ type: "key", key });
    if (shift && key.length === 1) { shift = false; draw(); }
  };

  const draw = () => {
    const rows = (symbols ? SYMBOLS : LETTERS).map((row) => [...row].map((key) => [shift ? key.toUpperCase() : key]));
    rows[3] = [...(symbols ? [] : [["shift", "Shift"]]), ...rows[3], ["Backspace", "Delete"]];
    rows.push([["symbols", symbols ? "ABC" : "#+="], ["@"], [" ", "Space"], ["."], ["Enter", "Enter"], ["hide", "Hide"]]);
    keys.replaceChildren(...rows.map((row) => {
      const line = document.createElement("div");
      line.className = "row";
      line.append(...row.map(([key, label]) => {
        const button = document.createElement("button");
        button.textContent = label ?? key;
        button.className = key === " " ? "space" : label ? "wide" : "";
        if (key === "shift") button.setAttribute("aria-pressed", shift);
        button.dataset.key = key;
        return button;
      }));
      return line;
    }));
  };

  const hide = () => { keys?.remove(); keys = undefined; };
  const show = (element) => {
    if (!keys?.isConnected) {
      keys = document.createElement("div");
      keys.className = "keys";
      // Acting on pointerdown, and cancelling it, keeps the focus in the field.
      keys.addEventListener("pointerdown", (event) => {
        event.preventDefault();
        const button = event.target.closest("button");
        if (button) press(button.dataset.key);
      });
      keys.addEventListener("mousedown", (event) => event.preventDefault());
      layer().append(keys);
      draw();
    }
    setTimeout(() => {
      if (element.getBoundingClientRect().bottom > innerHeight - (keys?.offsetHeight ?? 0)) element.scrollIntoView({ block: "center" });
    }, 50);
  };

  addEventListener("focusin", (event) => (editable(event.target) ? show(event.target) : hide()), true);
  addEventListener("focusout", () => setTimeout(() => { if (!editable(document.activeElement)) hide(); }, 100), true);
  addEventListener("pointerup", () => { if (editable(document.activeElement)) show(document.activeElement); }, true);
})();
