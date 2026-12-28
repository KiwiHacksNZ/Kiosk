# How it works

```
  browser ──HTTPS──▶ dashboard (Rails) ◀──one WebSocket, opened by the kiosk── agent
                         │                                                      │
                      Postgres                                     Chromium in cage, evdev, …
```

## The dashboard

One Rails process and one Postgres database. Solid Cache and Solid Cable keep the cache
and live messages in Postgres, so there is no Redis and no worker.

Pages subscribe to a "refresh" message that carries no data. When a kiosk changes, each
open page asks for itself again and Turbo morphs the difference in, so nobody is sent
something their role does not allow.

## Desired state

The dashboard never sends "lock yourself". It sends the whole description of how the kiosk
should be: mode, settings, allowed sites, launcher, screens, staff keys and the staff menu's settings form, with a
`revision`, a hash of the contents. The kiosk saves it, makes it so, and answers with the
mode and revision now on screen.

- Lost or repeated messages do no harm.
- A kiosk starting with no network uses the saved copy.
- `kiosks.mode` is what is wanted and `kiosks.applied_mode` what was confirmed. "Shutting
  down" is the time between them.
- Every heartbeat compares revisions, so a kiosk that missed something is put right within
  20 seconds.

One-off actions are `commands` rows instead, with an expiry and a result.

## Messages

`DeviceChannel` on `/cable`, signed in with `Authorization: Bearer <device token>`.

| To the kiosk | |
|---|---|
| `state` | The description above |
| `software` | The version the dashboard carries, on connecting |
| `command` | `id`, `kind`, and `by` for the staff menu |
| `camera` | Keep the camera on for a few more seconds |
| `recorded` | A staff event is saved and can be forgotten, or `problem`: why its setting was refused |
| `removed` | Erase the token and saved state, and ask for a code |

| From the kiosk | |
|---|---|
| `heartbeat` | Every 20 seconds, with telemetry. Offline after 50 seconds |
| `applied` | Mode and revision on screen, numbered because they can arrive out of order |
| `hardware` | On connecting and when input devices change |
| `command_result` | `running`, `done` or `failed`, with output |
| `staff_event` | Something done in the staff menu, repeated until `recorded` |
| `going_down` | About to restart or power off |

Plain HTTP carries the rest: `POST /device/enroll` swaps a code for a token,
`/device/captures/:quality` takes pictures, `/device/camera_frame` holds the latest
camera frame in the cache for a few seconds, and `/install` and `/install/agent.tar.gz`
serve the software.

## On the kiosk

| Service | Runs as | |
|---|---|---|
| `kiosk-agent` | root | Everything below |
| `kiosk-browser` | `kiosk` | `cage`, a Wayland compositor that shows one window, running Chromium |
| `kiosk-firewall` | root | Loads the nftables rules |
| `kiosk-preload` | root | Reads Chromium into memory while the rest starts, then ends |
| `kiosk-drivers` | root | Starts loading the graphics and Wi-Fi drivers, then ends |
| `kiosk-splash` | root | The boot screen, until the first page is there |

"Kiosk is booting" is one picture, `web/booting.png`, drawn four times in the same place
so that nothing seems to move:

1. `initramfs/draw`, by the kernel's first program, before the disk is found.
2. `kiosk-splash --console`, which puts it back whenever Debian clears the screen.
3. `kiosk-splash` once the display starts. It stays in front of the browser until the
   agent sees the first page drawn (`Browser#uncover`).
4. `web/starting.html.erb`, in the browser.

Plymouth is not used. It makes everything wait for the graphics driver, which on one of
our laptops took five seconds. `kiosk-early-drivers` loads that and the Wi-Fi driver
beside everything else instead, from a copy that loads sooner (`kiosk-quick-driver`
explains why). Debian's own copy is used if that one is missing or refused.

The agent, in `device/agent/lib/kiosk`:

| File | |
|---|---|
| `controller.rb` | Makes the machine match the wanted state. Start reading here |
| `server_link.rb`, `web_socket.rb` | The connection, reconnecting and uploads |
| `browser.rb`, `devtools.rb` | Drives Chromium through its debugging port, on loopback |
| `web/fullscreen.js` | Answers sites that ask for full screen. Chromium's `FullscreenAllowed` policy is no substitute: it also ends kiosk mode |
| `allowlist.rb`, `browser_policy.rb` | Which addresses may load |
| `inputs.rb`, `key_filter.rb`, `virtual_keyboard.rb` | Takes the keyboard, removes blocked shortcuts and passes on the rest |
| `usb_guard.rb` | Tells built-in input devices from plugged-in ones |
| `key_drive.rb`, `staff_log.rb` | Staff keys, and the record of their use |
| `local_server.rb` | The kiosk's own pages, at `127.0.0.1:7070` |
| `system.rb` | Brightness, turning the picture, the terminal, sound, Wi-Fi, telemetry and power |

| Path | |
|---|---|
| `/etc/kiosk/server`, `/etc/kiosk/token` | Which dashboard, and the login for it |
| `/var/lib/kiosk/state.json` | The last wanted state |
| `/var/lib/kiosk/staff-log.json` | Staff events not yet recorded |
| `/opt/kiosk/current` | The installed version, swapped in one step |
| `/var/lib/kiosk-browser` | The browser's profile |

`VERSION` is a hash of the agent's files, made when the dashboard packs them. Deploying the
dashboard publishes a new version; kiosks take it when they next start, or when told
to update.
