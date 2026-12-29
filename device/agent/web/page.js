const $ = (selector) => document.querySelector(selector);
const post = async (path, body = {}) => {
  const response = await fetch(path, { method: "POST", body: JSON.stringify(body) });
  return response.json();
};
const complain = (form, message) => { form.querySelector(".error").textContent = message || ""; };

// On-screen keys, for devices with no keyboard.
document.addEventListener("click", (event) => {
  const key = event.target.closest("[data-key]")?.dataset.key;
  if (!key) return;
  const input = event.target.closest("form").querySelector("input");
  input.value = key === "delete" ? input.value.slice(0, -1) : (input.value + key).slice(0, input.maxLength);
});

$("#enroll")?.addEventListener("submit", async (event) => {
  event.preventDefault();
  const form = event.target;
  complain(form, "Connecting…");
  const { error } = await post("/api/enroll", { code: form.code.value });
  complain(form, error);
  if (!error) await post("/api/home");
});

let network;
const staff = (request, body) => post(`/api/staff/${request}`, body);
const show = (id) => {
  document.querySelectorAll(".page").forEach((page) => { page.hidden = page.id !== id; });
  document.querySelectorAll("nav [data-show]").forEach((button) => {
    if (button.dataset.show === (id === "join" ? "wifi" : id)) button.setAttribute("aria-current", "page");
    else button.removeAttribute("aria-current");
  });
  scrollTo(0, 0);
};
// The sidebar slides in on a small screen.
const drawer = (open) => {
  $(".shell").classList.toggle("drawer-open", open);
  $("#open-drawer").setAttribute("aria-expanded", open);
  if (open) $(".nav [aria-current]").focus();
};
const confirmed = (message, label) => new Promise((done) => {
  const sheet = $("#confirm");
  $("#confirm-message").textContent = message;
  sheet.querySelector("[value=yes]").textContent = label;
  sheet.returnValue = "";
  sheet.onclose = () => done(sheet.returnValue === "yes");
  sheet.showModal();
});

const scan = async () => {
  complain($("#wifi"), "Looking for networks…");
  const { networks, error } = await staff("networks");
  complain($("#wifi"), error || (networks.length ? "" : "No Wi-Fi networks found."));
  $(".networks").replaceChildren(...(networks || []).map((found) => {
    const button = make("button", { className: "button" }, found.ssid);
    const note = document.createElement("span");
    note.textContent = found.connected ? "Connected" : `${found.signal}%`;
    button.append(note);
    button.onclick = () => {
      network = found;
      const input = $("#join input");
      $("#join span").textContent = found.ssid;
      input.value = "";
      input.hidden = !found.secured;
      complain($("#join"));
      show("join");
      if (found.secured) input.focus();
    };
    return button;
  }));
};

const showLevel = (slider) => { slider.parentElement.querySelector("output").textContent = `${slider.value}%`; };
const readLevels = async () => {
  const found = await staff("levels");
  complain($("#levels"), found.error || (found.muted ? "The speakers are switched off on the dashboard." : ""));
  if (found.error) return;
  document.querySelectorAll("#levels input").forEach((slider) => {
    slider.value = found[slider.name];
    slider.closest("label").hidden = slider.name === "brightness" && !found.dimmable;
    showLevel(slider);
  });
};

// --- settings, from the same list as the dashboard's page ---

const make = (tag, properties = {}, ...children) => {
  const element = Object.assign(document.createElement(tag), properties);
  element.append(...children);
  return element;
};
// Each gives back the parts people use, and a way to read them.
const controls = {
  boolean(entry) {
    const toggle = make("input", { type: "checkbox", className: "switch", checked: entry.value });
    toggle.setAttribute("role", "switch");
    return [[toggle], () => toggle.checked];
  },
  select(entry) {
    const select = make("select", {}, ...entry.options.map(([value, label]) => new Option(label, value, false, value === entry.value)));
    return [[select], () => select.value];
  },
  checks(entry) {
    if (!entry.options.length) return [[make("span", { textContent: "None found" })], () => entry.value];
    const boxes = entry.options.map(([value]) => make("input", { type: "checkbox", value, checked: entry.value.includes(value) }));
    return [[make("div", { className: "checks" }, ...boxes.map((box, index) => make("label", {}, box, entry.options[index][1])))],
      () => boxes.filter((box) => box.checked).map((box) => box.value)];
  },
  typed(entry) {
    const list = Array.isArray(entry.value), number = entry.type === "integer";
    const input = make(list ? "textarea" : "input", { value: list ? entry.value.join("\n") : entry.value, autocomplete: "off", spellcheck: false });
    if (number) Object.assign(input, { type: "number", min: entry.min, max: entry.max });
    return [number ? [make("span", { className: "with-unit" }, input, entry.unit || "")] : [input], () => (number ? input.valueAsNumber : input.value)];
  },
};
const CONTROL = { boolean: "boolean", choice: "select", camera: "select", screen: "select", cameras: "checks", links: "checks" };

let rows = []; // Every setting shown: how to read it, what is saved, and where to complain.
const settingRow = (entry) => {
  const note = make("p", { className: "note error" });
  note.setAttribute("role", "alert");
  const [parts, read] = controls[CONTROL[entry.type] || "typed"](entry);
  const control = make("div", { className: "setting-control" }, ...parts);
  control.setAttribute("role", "group");
  control.setAttribute("aria-label", entry.label);
  control.querySelectorAll("select, textarea, input:not([type=checkbox]), .switch").forEach((part) => part.setAttribute("aria-label", entry.label));
  const about = make("div", {}, make("span", { className: "label", textContent: entry.label }), make("p", { className: "hint", textContent: entry.help || "" }));
  const toggle = entry.type === "boolean";
  (toggle ? about : control).append(note);
  rows.push({ key: entry.key, read, note, saved: JSON.stringify(read()) });
  return make("div", { className: toggle ? "setting toggle" : "setting" }, about, control);
};
const unsaved = () => rows.filter((row) => JSON.stringify(row.read()) !== row.saved);
const showUnsaved = (message) => {
  const count = unsaved().length;
  $("#save-bar").hidden = !count && !message;
  $("#save-bar p").textContent = message || `${count} ${count === 1 ? "change" : "changes"} not saved`;
  $("#save-bar .actions").hidden = !count;
};
const readSettings = async () => {
  complain($("#settings"));
  const { settings, error } = await staff("settings");
  if (unsaved().length) return; // Been to another page and back.
  if (error || !settings.length) return complain($("#settings"), error || "None yet. They come from the dashboard once it has been reached.");
  rows = [];
  $("#sections").replaceChildren(...[...new Set(settings.map((entry) => entry.section))].map((name) =>
    make("section", { className: "card" }, make("h2", { textContent: name }),
      make("div", {}, ...settings.filter((entry) => entry.section === name).map(settingRow)))));
  showUnsaved();
};
const saveSettings = async () => {
  const changed = unsaved().map((row) => ({ ...row, row, value: row.read() }));
  rows.forEach((row) => { row.note.textContent = ""; });
  $("#save").disabled = $("#discard").disabled = true;
  showUnsaved("Saving…");
  const { problems = {}, error } = await staff("save", { changes: Object.fromEntries(changed.map(({ key, value }) => [key, value])) })
    .catch(() => ({ error: "The kiosk did not answer. Try again." }));
  $("#save").disabled = $("#discard").disabled = false;
  const wrong = changed.filter(({ key }) => problems[key]);
  if (error) return showUnsaved(error);
  if (!wrong.length) {
    changed.forEach(({ row, value }) => { row.saved = JSON.stringify(value); });
    return showUnsaved(unsaved().length ? "" : "Saved.");
  }
  wrong.forEach(({ key, note }) => { note.textContent = problems[key]; });
  wrong[0].note.scrollIntoView({ block: "center" });
  showUnsaved("Nothing was saved. See the message in red.");
};

const time = (minutes) => `${Math.floor(minutes / 60)} h ${minutes % 60} min`;
const battery = (found) => {
  if (found.battery == null) return "None";
  const parts = [`${found.battery}%`];
  if (found.charging) parts.push("plugged in");
  if (found.battery_watts) parts.push(`${found.charging ? "charging at" : "using"} ${found.battery_watts} W`);
  if (found.battery_minutes != null) parts.push(found.charging ? `full in ${time(found.battery_minutes)}` : `${time(found.battery_minutes)} left`);
  return parts.join(", ");
};

const names = (inputs, kind) => inputs.filter((input) => input.kind === kind).map((input) => input.name).join(", ") || "None found";
const MODES = { active: ["Online", "success"], paused: ["Paused", "info"], locked: ["Locked", "warning"], panic: ["Shut down", "danger"] };
const fill = (list, rows) => list.replaceChildren(...Object.entries(rows).flatMap(([label, value]) =>
  [make("dt", { textContent: label }), make("dd", { textContent: value })]));
const refresh = async () => {
  const found = await staff("status");
  if (found.error) return;
  const [label, tone] = (found.connected && MODES[found.mode]) || ["Offline", ""];
  Object.assign($("#connection"), { textContent: label, className: `badge ${tone}` });
  fill($("#device"), {
    Dashboard: found.connected ? "Connected" : "Not connected",
    Address: found.address || "No network",
    "Wi-Fi": found.wifi ? `${found.wifi} (${found.signal}%)` : "Not in use",
    Battery: battery(found),
    Temperature: found.temperature == null ? "Unknown" : `${found.temperature} °C`,
    "Running for": time(Math.floor(found.uptime / 60)),
    Software: found.version,
    Browser: found.browser,
  });
  fill($("#hardware"), {
    Touchscreen: names(found.inputs, "touch"),
    Keyboard: names(found.inputs, "keyboard"),
    Trackpad: names(found.inputs, "pointer"),
    Camera: found.cameras.join(", ") || "None found",
    "Blocked USB": found.blocked_usb.join(", ") || "None",
  });
  const log = found.log.join("\n") || "Nothing yet.";
  if ($("#log").textContent !== log) $("#log").textContent = log; // Or it would jump back to the top.
};

const tests = {
  // Shows what the kiosk received, and from what kind of device.
  touch() {
    const canvas = $("canvas"), context = canvas.getContext("2d");
    canvas.width = canvas.clientWidth;
    canvas.height = canvas.clientHeight;
    const colours = { touch: "#76b070", mouse: "#155a72", pen: "#8a241e" };
    canvas.onpointerdown = canvas.onpointermove = (event) => {
      event.preventDefault();
      const pressed = event.type === "pointerdown";
      context.fillStyle = colours[event.pointerType];
      context.beginPath();
      context.arc(event.offsetX, event.offsetY, pressed ? 16 : 5, 0, 7);
      context.fill();
      $("#heard").textContent = `${{ touch: "Touch", mouse: "Trackpad or mouse", pen: "Pen" }[event.pointerType]}${pressed ? ", pressed" : ""}`;
    };
  },
  sound() {
    const audio = new AudioContext(), volume = audio.createGain();
    volume.gain.value = 0.3;
    volume.connect(audio.destination);
    [440, 554, 659].forEach((frequency, index) => {
      const tone = audio.createOscillator();
      tone.frequency.value = frequency;
      tone.connect(volume);
      tone.start(audio.currentTime + index * 0.25);
      tone.stop(audio.currentTime + index * 0.25 + 0.22);
    });
    setTimeout(() => audio.close(), 1200);
    $("#heard").textContent = "Playing three notes.";
  },
  camera() { showCamera(); },
};

let showing; // Which press the picture belongs to: a camera can take seconds to start.
const stopCamera = () => {
  const video = $("video");
  showing = null;
  video.srcObject?.getTracks().forEach((track) => track.stop());
  video.srcObject = null;
  video.hidden = true;
};
const showCamera = async (id) => {
  stopCamera();
  const press = showing = {}, video = $("video");
  $("#heard").textContent = "Starting the camera…";
  let message = "This picture stays on the kiosk.";
  try {
    const stream = await navigator.mediaDevices.getUserMedia({ video: id ? { deviceId: { exact: id } } : true });
    if (showing !== press) return stream.getTracks().forEach((track) => track.stop());
    video.srcObject = stream;
    video.hidden = false;
    id = stream.getVideoTracks()[0].getSettings().deviceId;
  } catch (error) {
    message = ["NotFoundError", "OverconstrainedError"].includes(error.name) ? "No camera found." : "The camera is switched off or in use.";
  }
  // Listed even when one fails, so that the others can still be tried.
  const found = (await navigator.mediaDevices.enumerateDevices()).filter((device) => device.kind === "videoinput");
  if (showing !== press) return;
  $("#heard").textContent = message;
  $("#cameras").replaceChildren(...(found.length > 1 ? found : []).map((device, index) => {
    const button = make("button", { className: "button", textContent: device.label || `Camera ${index + 1}` });
    button.setAttribute("aria-pressed", device.deviceId === id);
    button.onclick = () => showCamera(device.deviceId);
    return button;
  }));
};

if ($("#overview")) {
  const open = { overview: () => { readLevels(); refresh(); }, wifi: scan, settings: readSettings, tests: () => { $("#heard").textContent = ""; $("#cameras").replaceChildren(); tests.touch(); } };
  document.querySelectorAll("[data-show]").forEach((button) => {
    button.onclick = () => { stopCamera(); drawer(false); show(button.dataset.show); open[button.dataset.show](); };
  });
  $("#open-drawer").onclick = () => drawer(true);
  $(".scrim").onclick = $(".drawer-close").onclick = () => { drawer(false); $("#open-drawer").focus(); };
  show(document.body.dataset.start);
  open[document.body.dataset.start]();
  $("#sections").oninput = $("#sections").onchange = () => showUnsaved();
  $("#save").onclick = saveSettings;
  $("#discard").onclick = () => { rows = []; readSettings(); };
  // What the battery is doing changes from one moment to the next.
  setInterval(() => { if (!$("#overview").hidden) refresh(); }, 5000);
  document.querySelector("[data-terminal]")?.addEventListener("click", async () => {
    const { error } = await staff("terminal");
    complain($("#actions"), error);
  });
  document.querySelectorAll("#levels input").forEach((slider) => {
    slider.oninput = () => showLevel(slider);
    slider.onchange = async () => {
      const { error } = await staff("adjust", { name: slider.name, value: slider.valueAsNumber });
      if (error) complain($("#levels"), error);
      else if (slider.name === "volume") tests.sound(); // So you can hear what you chose.
    };
  });
  document.querySelectorAll("[data-test]").forEach((button) => { button.onclick = tests[button.dataset.test]; });
  document.querySelectorAll("[data-do]").forEach((button) => {
    button.onclick = async () => { if (await confirmed(button.dataset.confirm, button.textContent)) staff(button.dataset.do); };
  });
  document.querySelectorAll("[data-home]").forEach((button) => {
    button.onclick = async () => {
      if (!unsaved().length || await confirmed("Close without saving your changes to the settings?", "Close")) post("/api/home");
    };
  });
  $("#join").addEventListener("submit", async (event) => {
    event.preventDefault();
    complain(event.target, "Joining…");
    const { error } = await staff("join", { ssid: network.ssid, password: $("#join input").value });
    complain(event.target, error);
    if (!error) { show("wifi"); scan(); }
  });
}
