// Runs inside every page, before its own scripts, when the dashboard has chosen
// a camera. Sites ask for "a camera" and get the first one, so the first one is
// made to be the right one. A site that asks for a camera by id still gets it.
(wanted) => {
  const devices = globalThis.MediaDevices?.prototype;
  if (!devices) return;
  const open = devices.getUserMedia, list = devices.enumerateDevices;

  // Chromium adds the USB numbers to a camera's name: "Front Camera (04f2:b6d9)".
  const chosen = (device) => device.kind === "videoinput" && (device.label === wanted || device.label.startsWith(`${wanted} (`));

  devices.enumerateDevices = async function enumerateDevices() {
    const found = await list.call(this);
    return [...found.filter(chosen), ...found.filter((device) => !chosen(device))];
  };

  devices.getUserMedia = async function getUserMedia(constraints) {
    const video = constraints?.video;
    if (!video || video.deviceId) return open.call(this, constraints);

    const id = (await list.call(this)).find(chosen)?.deviceId;
    if (!id) return open.call(this, constraints);

    const { facingMode, ...rest } = video === true ? {} : video;
    try {
      return await open.call(this, { ...constraints, video: { ...rest, deviceId: { exact: id } } });
    } catch (error) {
      // Unplugged a moment ago, or cannot do what the site needs.
      if (!["OverconstrainedError", "NotFoundError", "NotReadableError"].includes(error.name)) throw error;
      return open.call(this, constraints);
    }
  };
}
