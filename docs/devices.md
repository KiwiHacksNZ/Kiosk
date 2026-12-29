# Setting up and looking after kiosks

## What you need

- A 64-bit PC or laptop. The USB installer is for Intel and AMD only.
- Debian 13, with or without a desktop, or nothing at all if you use the USB installer.
- A network connection that can reach the dashboard.

Before a kiosk goes out in public, set a BIOS password and turn off USB booting. No
software can stop somebody who is able to start a different system.

## 1. Get a code

**Add kiosk** on the dashboard. The code has eight characters, works once and lasts
24 hours. Make another from the kiosk's page if it runs out.

## 2a. On a machine with Debian 13

As root:

```sh
wget -qO- https://YOUR-HOST/install | bash
```

or `curl -fsSL https://YOUR-HOST/install | bash`. It asks for the code, installs
everything and restarts as a kiosk.

The machine becomes a kiosk and nothing else. A desktop is removed, with every app in
its menu and whatever was only there for them. Files in home folders, networks, drivers
and other things you added stay. `--uninstall` does not bring the desktop back.

Options go after `bash -s --`:

| Option | |
|---|---|
| `--code CODE` | Do not ask for the code |
| `--keep-ssh` | Leave SSH reachable. Otherwise the firewall blocks it |
| `--no-reboot` | Do not restart at the end |
| `--update` | Refresh the software on an existing kiosk |
| `--uninstall` | Give the machine back |
| `--unattended` | Never ask anything. Used by the USB installer |

The log is `/var/log/kiosk-install.log`.

## 2b. On an empty machine

Build an installer for your dashboard, on Linux with `xorriso`, `cpio`, `gzip`, `curl`,
`gpg` and `openssl`:

```sh
iso/build.sh https://YOUR-HOST kiosk.iso
```

It downloads Debian's own installer, checks Debian's signature, and adds the kiosk
setup. Write the result to a USB stick with `dd`, balenaEtcher or similar.

Start the machine from the stick, choose the Wi-Fi, and enter the code. **Entering the
code erases the largest internal disk.** The rest is automatic. The language and time
zone are New Zealand's; change them in `iso/preseed.cfg`.

The image holds your dashboard's address and no secrets. To offer it on the dashboard,
host it somewhere and set `KIOSK_ISO_URL`.

## Drivers

Setup finds the graphics, Wi-Fi, sound and touch hardware and installs the firmware
Debian has for it. The kiosk's page shows what was found. **Detect and install drivers**
does it again, for instance after changing a part.

The Lenovo 300e (82GK) has a trackpad Linux cannot see because of a mistake in its
firmware. A correction is installed for that model. It needs **Secure Boot turned off**.

## Starting up

From a second or two after the maker's logo until the first page is ready, the screen
says **Kiosk is booting**. Nothing else is shown, whatever is pressed.

- With a home page on the internet, it stays for up to 30 seconds after starting while
  the network connects, rather than showing "no connection" for a moment.
- Kiosks with **Secure Boot** on take longer. They only accept Debian's own copy of the
  graphics driver, not the quicker one made during setup.
- On a kiosk whose picture is turned, it is sideways until the browser opens.
- Only the drivers this machine needs are loaded at the very start. After moving a disk
  to a different machine, that machine may not start; set it up again instead.
- `journalctl -b -u kiosk-agent` says when "The first page is on the screen".
- To see what Debian prints while starting, use SSH and `journalctl -b`. For a machine
  that does not get that far, start it from a Debian USB stick.

Kiosks set up before this was added get it with their next software update, and show it
from the restart after that.

## With no network

- The kiosk keeps its last settings and mode, including shut down, through restarts.
- A page that cannot be reached is replaced by a "no connection" screen, which goes away
  by itself once the site answers.
- Staff keys work, and what is done with them is recorded and sent later.
- It reconnects by itself.

## Updating

- **Kiosk software:** a kiosk checks each time it starts, once it reaches the dashboard,
  and installs the dashboard's version if its own is different. The screen goes blank for
  a few seconds when it finishes, usually a minute or two after starting. It does this
  only once per start, so it never interrupts somebody later on. If it fails, the old
  version carries on, and it tries again after the next restart.
- **Without restarting:** press **Update software** on a kiosk, or **Update all software**
  on a group. This also installs any Chromium and Debian updates. People can use the kiosk
  while it downloads, then its screen restarts. Settings and mode are kept. Only a new
  Linux kernel still needs a device restart.
- **Debian and Chromium:** updates install themselves daily, or soon after starting if the
  kiosk was off at the time. A laptop has to be plugged in. Chromium and the system use
  their new versions from the next restart, so restart kiosks now and then.

## Moving, replacing and removing

- **Rename or change group:** the kiosk's **Name and group** tab.
- **Replace a broken machine:** make a new code on the same kiosk and use it on the new
  machine. The old one is disconnected and the settings stay.
- **Disconnect device:** its login stops working and its screen asks for a new code.
- **Remove kiosk:** the same, and it disappears from the dashboard.
- **Turn the machine back into plain Debian:** run the installer with `--uninstall`, over
  SSH if you kept it. Without SSH, reinstall it.

## When something is wrong

| | |
|---|---|
| "That code is not valid or has expired" | Codes work once and for 24 hours. Make another |
| "No connection" after converting a machine with a desktop | The Wi-Fi password was locked in somebody's keyring. Enter it again under **Set up Wi-Fi** |
| Stays "Installing" | Look at the machine's screen, then `/var/log/kiosk-install.log` |
| Offline | Open the staff menu with a USB key and check the Wi-Fi |
| The Wi-Fi list in the staff menu is empty | Update its software, then restart it. Setup hands Debian's Wi-Fi to the staff menu, from the next restart. It leaves fixed addresses and office logins as they were, and says so in `/var/log/kiosk-install.log` |
| A site you allowed is still blocked | Look at **Allowed sites** on the kiosk's own settings page. If **Set here** is ticked, that list replaces the group's. The message on the kiosk names the site to add |
| A page is missing its map, video or sign-in | Add the site it comes from to Allowed sites |
| A USB keyboard does nothing | That is the default. Allow it under Settings > Input |
| A USB touchscreen does nothing | Only one present during setup is recognised. Allow USB keyboards and mice, or set the kiosk up again with it plugged in |
| No trackpad on a Lenovo 300e | Turn off Secure Boot, then Detect and install drivers, then restart |
| Browser hung | Restart browser. A kiosk also does this itself after 90 seconds |

With SSH kept, `journalctl -u kiosk-agent -u kiosk-browser` has the details.
