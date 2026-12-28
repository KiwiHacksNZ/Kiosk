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
const show = (id) => document.querySelectorAll("section, #join").forEach((panel) => { panel.hidden = panel.id !== id; });

const scan = async () => {
  complain($("#wifi"), "Looking for networks…");
  const { networks, error } = await staff("networks");
  complain($("#wifi"), error || (networks.length ? "" : "No Wi-Fi networks found."));
  $(".networks").replaceChildren(...(networks || []).map((found) => {
    const button = document.createElement("button");
    button.append(found.ssid);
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
// Each gives back the part people use, and a way to read it.
const controls = {
  boolean(entry, save) {
    const button = make("button", { type: "button" });
    const draw = (on) => { button.textContent = on ? "On" : "Off"; button.setAttribute("aria-pressed", on); };
    draw(entry.value);
    button.onclick = async () => {
      const wanted = button.getAttribute("aria-pressed") !== "true";
      if (await save(wanted)) draw(wanted);
    };
    return [button];
  },
  select(entry, save) {
    const select = make("select", {}, ...entry.options.map(([value, label]) => new Option(label, value, false, value === entry.value)));
    select.onchange = () => save(select.value);
    return [select];
  },
  checks(entry, save) {
    if (!entry.options.length) return [make("span", { textContent: "None found" })];
    const boxes = entry.options.map(([value]) => make("input", { type: "checkbox", value, checked: entry.value.includes(value) }));
    boxes.forEach((box) => { box.onchange = () => save(boxes.filter((other) => other.checked).map((other) => other.value)); });
    return boxes.map((box, index) => make("label", { className: "check" }, box, entry.options[index][1]));
  },
  typed(entry, save) {
    const list = Array.isArray(entry.value), number = entry.type === "integer";
    const input = make(list ? "textarea" : "input", { value: list ? entry.value.join("\n") : entry.value, autocomplete: "off", spellcheck: false });
    if (number) Object.assign(input, { type: "number", min: entry.min, max: entry.max });
    const button = make("button", { type: "button", textContent: "Save" });
    button.onclick = () => save(number ? input.valueAsNumber : input.value);
    return [input, entry.unit || "", button];
  },
};
const CONTROL = { boolean: "boolean", choice: "select", camera: "select", screen: "select", cameras: "checks", links: "checks" };

const settingRow = (entry) => {
  const note = make("p", { className: "note" });
  note.setAttribute("role", "status");
  const save = async (value) => {
    note.textContent = "Saving…";
    const { error } = await staff("set", { key: entry.key, value });
    note.textContent = error || "Saved.";
    return !error;
  };
  const control = make("div", { className: "control" }, ...controls[CONTROL[entry.type] || "typed"](entry, save));
  control.setAttribute("role", "group");
  control.setAttribute("aria-label", entry.label);
  control.querySelectorAll("button, select, textarea, input:not([type=checkbox])").forEach((part) => {
    part.setAttribute("aria-label", part.textContent === "Save" ? `Save ${entry.label}` : entry.label);
  });
  return make("div", { className: "setting" }, make("strong", { textContent: entry.label }), control, make("p", { textContent: entry.help || "" }), note);
};
const readSettings = async () => {
  complain($("#settings"));
  const { settings, error } = await staff("settings");
  if (error || !settings.length) return complain($("#settings"), error || "None yet. They come from the dashboard once it has been reached.");
  const wasOpen = [...document.querySelectorAll("#sections [open]")].map((section) => section.dataset.name);
  $("#sections").replaceChildren(...[...new Set(settings.map((entry) => entry.section))].map((name) => {
    const section = make("details", { open: wasOpen.includes(name) }, make("summary", { textContent: name }),
      ...settings.filter((entry) => entry.section === name).map(settingRow));
    section.dataset.name = name;
    return section;
  }));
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
const refresh = async () => {
  const found = await staff("status");
  if (found.error) return;
  const rows = {
    Dashboard: found.connected ? "Connected" : "Not connected",
    Address: found.address || "No network",
    "Wi-Fi": found.wifi ? `${found.wifi} (${found.signal}%)` : "Not in use",
    Touchscreen: names(found.inputs, "touch"),
    Keyboard: names(found.inputs, "keyboard"),
    Trackpad: names(found.inputs, "pointer"),
    Camera: found.cameras.join(", ") || "None found",
    "Blocked USB": found.blocked_usb.join(", ") || "None",
    Battery: battery(found),
    Temperature: found.temperature == null ? "Unknown" : `${found.temperature} °C`,
    "Running for": time(Math.floor(found.uptime / 60)),
    Software: found.version,
    Browser: found.browser,
  };
  $("#status").replaceChildren(...Object.entries(rows).flatMap(([label, value]) => {
    const term = document.createElement("dt"), detail = document.createElement("dd");
    term.textContent = label;
    detail.textContent = value;
    return [term, detail];
  }));
  $("#log").textContent = found.log.join("\n") || "Nothing yet.";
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
    const button = document.createElement("button");
    button.textContent = device.label || `Camera ${index + 1}`;
    button.setAttribute("aria-pressed", device.deviceId === id);
    button.onclick = () => showCamera(device.deviceId);
    return button;
  }));
};

if ($("#menu")) {
  const open = { wifi: scan, levels: readLevels, settings: readSettings, details: refresh, tests: () => { $("#heard").textContent = ""; $("#cameras").replaceChildren(); tests.touch(); } };
  document.querySelectorAll("[data-show]").forEach((button) => {
    button.onclick = () => { stopCamera(); show(button.dataset.show); open[button.dataset.show]?.(); };
  });
  // What the battery is doing changes from one moment to the next.
  setInterval(() => { if (!$("#details").hidden) refresh(); }, 5000);
  document.querySelector("[data-terminal]")?.addEventListener("click", async () => {
    const { error } = await staff("terminal");
    complain($("#menu"), error);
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
    button.onclick = () => {
      // Pressed twice: these are next to things people press often.
      if (!button.dataset.sure) {
        const label = button.textContent;
        button.dataset.sure = "yes";
        button.textContent = "Press again to confirm";
        return setTimeout(() => { button.textContent = label; delete button.dataset.sure; }, 4000);
      }
      staff(button.dataset.do);
    };
  });
  document.querySelectorAll("[data-home]").forEach((button) => { button.onclick = () => post("/api/home"); });
  $("#join").addEventListener("submit", async (event) => {
    event.preventDefault();
    complain(event.target, "Joining…");
    const { error } = await staff("join", { ssid: network.ssid, password: $("#join input").value });
    complain(event.target, error);
    if (!error) { show("wifi"); scan(); }
  });
}
