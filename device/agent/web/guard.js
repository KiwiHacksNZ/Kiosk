// Runs in every page and every page inside it, before anything of theirs. Refuses
// links to blocked places where they are pressed, so that no window or page opens.
// Chromium and the agent check again, so this only has to agree in ordinary cases.
(sites, allowPopups) => {
  const top = window.top, inside = top !== window, realOpen = window.open;

  const matches = ([host, port, path], url, anyPort) => {
    if (!new RegExp(`^${host}$`).test(url.hostname.replace(/\.$/, ""))) return false;
    if (port ? (url.port || { "http:": "80", "https:": "443" }[url.protocol]) !== port : url.port && !anyPort) return false;
    if (!path) return true;
    let actual = url.pathname;
    try { actual = decodeURIComponent(actual); } catch { /* Not a valid one. Judge it as it is. */ }
    return new RegExp(`^${path}$`, "s").test(actual.replace(/\/+/g, "/"));
  };
  const whole = (address) => { try { return new URL(address, document.baseURI); } catch { return null; } };
  const blocked = (url) => {
    if (!url || !/^https?:$/.test(url.protocol) || url.origin === "http://127.0.0.1:7070") return false;
    const page = (url.origin + url.pathname).replace(/\/$/, "");
    if (sites.pages.some((known) => new URL(known).href.replace(/\/$/, "") === page)) return false;
    if (sites.blocked.some((rule) => matches(rule, url, true))) return true;
    return !sites.unrestricted && !sites.allowed.some((rule) => matches(rule, url));
  };
  // Whether it was refused. The page tools, beside the outermost page, say so.
  const refuse = (address, event) => {
    const url = whole(address);
    if ((event && !event.cancelable) || !blocked(url)) return false;
    event?.preventDefault();
    event?.stopImmediatePropagation();
    top.postMessage({ kioskBlocked: url.href }, "*");
    return true;
  };

  // Pages inside others move by themselves all the time, such as advertisements.
  // Only what somebody pressed is worth interrupting them for.
  window.navigation?.addEventListener("navigate", (event) => {
    if (!inside || event.userInitiated) refuse(event.destination.url, event);
  });

  const elsewhere = (target) => target && target !== "_self";
  // Without pop-ups everything opens in the one window. Sending it there to begin
  // with means no other appears, even when the site turns out to lead elsewhere.
  const oneWindow = !allowPopups && !inside;
  const isFrame = (name) => ["_self", "_top", "_parent"].includes(name) || [...document.querySelectorAll("iframe, frame")].some((frame) => frame.name === name);
  const stay = (element, attribute = "target") => {
    const before = element.getAttribute(attribute);
    element.setAttribute(attribute, "_self");
    setTimeout(() => (before === null ? element.removeAttribute(attribute) : element.setAttribute(attribute, before)));
  };
  for (const type of ["click", "auxclick"]) {
    addEventListener(type, (event) => {
      const link = event.composedPath().find((element) => element.localName === "a" || element.localName === "area");
      const address = link?.href?.baseVal ?? link?.href;
      if (!address || event.button > 1) return;
      const target = link.target?.baseVal ?? (link.target || document.querySelector("base[target]")?.target);
      if (event.button === 1 || event.ctrlKey || event.shiftKey || event.metaKey || elsewhere(target)) {
        if (!refuse(address, event) && oneWindow && event.button === 0 && elsewhere(target) && !isFrame(target)) stay(link);
      }
    }, true);
  }
  addEventListener("submit", (event) => {
    const by = event.submitter;
    const form = event.target, target = by?.formTarget || form.getAttribute("target");
    if (!elsewhere(target) || refuse(by?.hasAttribute("formaction") ? by.formAction : form.action, event)) return;
    if (oneWindow && !isFrame(target)) by?.hasAttribute("formtarget") ? stay(by, "formtarget") : stay(form);
  }, true);

  // Some sites open an empty window and then send it somewhere. This stands in for
  // the window until there is somewhere to go.
  const standIn = () => {
    const go = (address) => { if (!refuse(address)) inside ? realOpen.call(window, address) : location.assign(address); };
    const place = { assign: go, replace: go, reload() {}, toString: () => "about:blank", get href() { return "about:blank"; }, set href(address) { go(address); } };
    return { closed: false, opener: null, document: document.implementation.createHTMLDocument(), close() { this.closed = true; }, focus() {}, blur() {}, postMessage() {},
      get location() { return place; }, set location(address) { go(address); } };
  };
  window.open = function open(address = "", ...rest) {
    if (refuse(address)) return null;
    if (!allowPopups && ["", "about:blank"].includes(String(address))) return standIn();
    // Only for a press: browsers block the ones that sites open by themselves.
    if (oneWindow && navigator.userActivation.isActive && whole(address) && !isFrame(rest[0])) {
      const window = standIn();
      window.location = address;
      return window;
    }
    return realOpen.call(window, address, ...rest);
  };
}
