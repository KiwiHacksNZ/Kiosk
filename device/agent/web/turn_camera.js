// Runs inside every page, before its own scripts, when the dashboard has asked
// for the camera's picture to be turned. The page is given a copy of the camera,
// redrawn the right way round, that otherwise behaves like the real one.
(turn) => {
  const devices = globalThis.MediaDevices?.prototype;
  if (!devices || !globalThis.MediaStreamTrackProcessor || !globalThis.MediaStreamTrackGenerator) return;
  const open = devices.getUserMedia;
  const mirrored = turn === "mirror";
  const degrees = mirrored ? 0 : 360 - Number(turn); // The setting counts anticlockwise, a canvas clockwise.
  const sideways = degrees % 180 !== 0;

  const redraw = async (camera, copy) => {
    const reader = new MediaStreamTrackProcessor({ track: camera }).readable.getReader();
    const writer = copy.writable.getWriter();
    const canvas = new OffscreenCanvas(1, 1), context = canvas.getContext("2d", { alpha: false });
    try {
      for (;;) {
        const { value: frame, done } = await reader.read();
        if (done) break;
        const { displayWidth: width, displayHeight: height, timestamp } = frame;
        const [across, down] = sideways ? [height, width] : [width, height];
        if (canvas.width !== across || canvas.height !== down) Object.assign(canvas, { width: across, height: down });
        context.setTransform(mirrored ? -1 : 1, 0, 0, 1, across / 2, down / 2);
        context.rotate((degrees * Math.PI) / 180);
        context.drawImage(frame, -width / 2, -height / 2, width, height);
        frame.close();
        await writer.write(new VideoFrame(canvas, { timestamp }));
      }
    } finally {
      // Unplugged, or nobody wants it any more. Never leave the camera on.
      camera.stop();
      writer.close().catch(() => {});
    }
  };

  const swapped = ({ width, height, aspectRatio, ...rest }) => ({
    ...rest,
    ...(height !== undefined && { width: height }),
    ...(width !== undefined && { height: width }),
    ...(typeof aspectRatio === "number" && { aspectRatio: 1 / aspectRatio }),
  });

  // Sites ask a track which camera it is, and stopping the last copy has to turn
  // the real camera off.
  const standIn = (track, camera, inUse) => {
    const stop = track.stop, clone = track.clone;
    inUse.add(track);
    Object.defineProperty(track, "label", { get: () => camera.label, configurable: true });
    return Object.assign(track, {
      getSettings: () => (sideways ? swapped(camera.getSettings()) : camera.getSettings()),
      getCapabilities: () => (sideways ? swapped(camera.getCapabilities()) : camera.getCapabilities()),
      getConstraints: () => camera.getConstraints(),
      applyConstraints: (constraints) => camera.applyConstraints(constraints),
      clone: () => standIn(clone.call(track), camera, inUse),
      stop: () => {
        stop.call(track);
        inUse.delete(track);
        if (!inUse.size) camera.stop();
      },
    });
  };

  // Chromium's own would copy the tracks without the above.
  MediaStream.prototype.clone = function clone() {
    return new MediaStream(this.getTracks().map((track) => track.clone()));
  };

  devices.getUserMedia = async function getUserMedia(constraints) {
    const stream = await open.call(this, constraints);
    for (const camera of stream.getVideoTracks()) {
      const copy = new MediaStreamTrackGenerator({ kind: "video" });
      redraw(camera, copy).catch(() => {});
      stream.removeTrack(camera);
      stream.addTrack(standIn(copy, camera, new Set()));
    }
    return stream;
  };
}
