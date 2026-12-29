# What protects a kiosk

| Somebody tries to | |
|---|---|
| Leave the site | Links to other sites are stopped with a message before they open. The browser only loads allowed sites, checked by Chromium's own policy and again by the kiosk software. With [any site allowed](dashboard.md#allowing-any-site), it loads all but the blocked ones |
| Open the browser's debugging port or the kiosk's own pages | Addresses on the kiosk itself stay closed, even with any site allowed |
| Swipe back to an earlier page | Swiping does not change pages, and what came before is forgotten each time the kiosk goes home. Its own pages, such as the staff menu, open only when the kiosk opens them |
| Use a camera you turned off | The browser's user has no permission to open it, whatever a website does |
| Leave full screen | The browser has no windowed mode to go back to. When a site makes a video fill the screen, the kiosk does it without Chromium's "press Esc" message, and Esc does not undo it |
| Close it with Ctrl+W, Alt+F4 and so on | Shortcuts are removed before the browser sees them |
| Switch to a console, or press Ctrl+Alt+Del | There are no consoles, and those keys do nothing |
| Plug in a keyboard, mouse or "rubber ducky" | USB devices that type or point are ignored unless allowed |
| Plug in a USB drive | Only drives with a staff key do anything. They are mounted read-only and out of sight, just long enough to read one small file. A drive is written to only when an admin asks for a key on it, and then one file is added |
| Connect over the network | Nothing listens. The firewall refuses everything except ping, and SSH if you kept it |
| Edit the boot menu | It is locked with a random password that is not kept |
| Break out through the browser | Chromium runs as a user with no login and no administrative rights, inside its own sandbox |
| Get a command line | Only the staff menu's terminal has one, and only while a staff key is in the kiosk. It closes when the key comes out |
| Copy a stolen kiosk's login | Disconnect it on the dashboard and the login stops working. It could only ever act as that one kiosk |
| Make a staff key from a kiosk or the database | Both hold public keys only. A kiosk that writes a key to a drive for an admin does not keep it |

## Getting into the dashboard

Every page and action needs somebody signed in with KiwiHacks **and** given a role. Every
kiosk address needs that kiosk's own token. Only these are open to anyone:

| Address | |
|---|---|
| `/sign-in`, `/auth/kiwihacks/callback`, `/sign-out` | Signing in and out |
| `/install`, `/install/agent.tar.gz` | The installer and kiosk software. The same code is public on GitHub, and holds no secrets |
| `/device/enroll` | Does nothing without a code from the dashboard, which works once and for 24 hours. Guesses are limited |
| `/up` | Says that the server is running |

A test tries every address as a stranger and as somebody with no role, and fails if a new
one is left open.

People in `ADMIN_EMAILS` are always admins, so keep that list short and protect those KiwiHacks
accounts with two-factor sign-in.

## The connection

- The kiosk calls the dashboard over HTTPS and keeps one encrypted WebSocket open.
- It enrols with a one-time code and gets its own token. The dashboard stores only a hash.
- It accepts a fixed list of instructions. There is no way to send one a shell command.
  The terminal in the staff menu can only be opened and used at the kiosk.
- An update installs what the dashboard serves, as root. **Whoever controls
  the dashboard's server controls the kiosks**, so look after its deployment.

## What it does not protect against

- **Somebody who can open the case or start another system.** Set a BIOS password and turn
  off USB booting. The disk is not encrypted, so a removed one can be read, including
  Wi-Fi passwords and that kiosk's token. Disconnect a stolen kiosk and change the Wi-Fi
  password if it matters.
- **Holding the power button**, which switches any computer off.
- **A copied staff key.** The file is all it takes, and it gives root access to the kiosks it
  opens, through the terminal. Give each an expiry date and revoke lost ones.
- **What the allowed sites do.** A site that links to a file manager or lets people post
  things still does on a kiosk.
- **People looking at previews.** Anyone with the viewer role sees small pictures of the
  screen.
