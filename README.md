# Kiosk

A dashboard for running touchscreen kiosks, and the software that turns a Debian
13 machine into one.

- **Panic.** One button switches off every input and shows a shut-down screen.
  The dashboard says "Shutting down" until each kiosk confirms it has happened.
- **Locked browsing** to a domain or a path, with wildcards, a list of blocked
  sites for kiosks that may go anywhere, and a launcher for several sites.
- **Presets** to share sites and input settings between kiosks.
- **No plugging in.** USB keyboards, mice and devices pretending to be them do
  nothing unless allowed in settings. Shortcuts such as Ctrl+W and Alt+F4 never
  reach the browser, and the list can be changed.
- **Staff keys.** A USB drive with a key exported from the dashboard opens a menu
  on the kiosk: Wi-Fi, diagnostics, hardware tests, restart and power off. Every
  use is in the activity log. Kiosks hold only public keys. Managers can also open
  it from the dashboard.
- **Settings** set globally, for a group or for one kiosk. The most specific wins.
- **Previews**, full screenshots and live camera, over one encrypted connection
  that the kiosk opens. Nothing on a kiosk listens to the network.

## Setting up a kiosk

Add a kiosk on the dashboard to get a code. Then either:

- **On Debian 13**, as root: `wget -qO- https://YOUR-HOST/install | bash`
- **From nothing:** `iso/build.sh https://YOUR-HOST` makes an installer for a USB
  stick. It asks for Wi-Fi, then the code, and does the rest. **It erases the disk.**

Set a BIOS password and turn off USB booting on machines left in public. No
software can stop somebody who is able to start a different system.

## Development

Needs Ruby 3.4 and Postgres.

```sh
bin/setup
bin/rails server          # sign in with "Development sign-in"
bundle exec rspec         # the dashboard
bundle exec rspec device/spec   # the kiosk software, which runs without Rails
```

Set `APP_URL` to an address your test machine can reach.

## Documentation

| | |
|---|---|
| [Using the dashboard](docs/dashboard.md) | Panic, actions, links, groups, screens, camera, roles |
| [Settings](docs/settings.md) | Every setting and its default |
| [The staff menu](docs/staff-menu.md) | USB keys, and opening it from the dashboard |
| [Devices](docs/devices.md) | Installing, drivers, updating, removing, troubleshooting |
| [Security](docs/security.md) | What a kiosk is protected from, and what it is not |
| [Deploying on Orchard](docs/deploy.md) | Running the dashboard behind a Cloudflare Tunnel |
| [How it works](docs/architecture.md) | For developers |
| [AGENTS.md](AGENTS.md) | Rules for changing this repository |
