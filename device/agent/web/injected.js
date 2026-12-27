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
  // The kiosk's own pages bring their own keypads, except for a Wi-Fi password.
  const local = location.origin === "http://127.0.0.1:7070";
  if (!options.onScreenKeyboard && !local) return;

  const LETTERS = ["1234567890", "qwertyuiop", "asdfghjkl", "zxcvbnm"];
  const SYMBOLS = ["1234567890", "@#$%&*-+=/", "()[]{}<>|\\", "!?.,:;'\"_~"];
  let keys, shift = false, symbols = false;

  const editable = (element) => element instanceof HTMLElement && (!local || element.name === "password") && !element.readOnly && !element.disabled && (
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
