# Using the dashboard

Everything here works on a phone as well as a computer. On a phone the main pages
are along the bottom and the rest are behind the menu button. Use your browser's
"Add to Home Screen" to keep it as an app.

## Kiosks

The front page shows every kiosk you can see, with a small preview of its screen
and its status:

| Status | Meaning |
|---|---|
| Not set up | Added here, but no device has used its code yet |
| Installing | The code was used and setup is still running |
| Online | Working normally |
| Paused, Locked, Shut down | The kiosk has confirmed it is showing that screen |
| Pausing, Locking, Shutting down, Reopening | Asked, but **not confirmed yet** |
| Offline | Nothing heard for 50 seconds. It keeps working by itself |
| Powered off | Switched off from here or from its staff menu |

A kiosk's own page adds its battery, temperature, Wi-Fi, address, current page,
hardware, drivers and recent activity.

## Panic, lock and pause

| | Screen | Input | For |
|---|---|---|---|
| **Pause** | "Back in a moment" | Off | A short break |
| **Lock** | "This kiosk is locked" | Off | End of the day |
| **Panic** | "This kiosk has been shut down" | Off | Something is wrong, now |

All three switch off the touchscreen, keyboard and trackpad before the screen
changes. They differ in what they show and in how the activity log reads.

- They work on one kiosk, a group, or everything at once.
- **Panic is not a power-off.** The kiosk stays on and connected, so you can see it
  happen and undo it. Use "Power off" to switch a machine off.
- The dashboard says "Shutting down" until each kiosk reports its screen has
  changed. A kiosk that is offline gets the message when it reconnects.
- It survives a restart: a kiosk that was shut down starts up shut down, even with
  no network.
- **Reopen** gives the kiosk back.

## Actions

| Action | Who | |
|---|---|---|
| Reload | Operator | Reloads the current page |
| Clear cookies and reload | Operator | Signs out of every site and returns home |
| Restart browser | Operator | For a page that has hung |
| Take screenshot | Operator | One full-size picture |
| Restart device | Operator | |
| Power off | Operator | Somebody has to switch it on again by hand |
| Open or close staff menu | Manager to open, operator to close | See [staff-menu.md](staff-menu.md) |
| Detect and install drivers | Manager | See [devices.md](devices.md#drivers) |
| Update software | Manager | Installs this dashboard's version of the kiosk software, and updates to Chromium and Debian, without restarting the device |

An action not collected within a minute or two expires, so a kiosk that was offline
does not act on it hours later. Drivers and updates wait 30 minutes.

Reload, clear cookies, restart, power off and update can also be sent to a group or
to every kiosk.

## Quick links and the launcher

A quick link is a site worth one click: a name, an address, a colour and any other
sites it needs. Use one in two ways:

- **Open it on a kiosk or group.** It becomes the home page, and the kiosk is locked
  to that site, unless **Allow any site** is on. This replaces any launcher.
- **Offer several as a launcher.** Tick them under Settings > Browsing > Launcher.
  The kiosk's home screen becomes a page of buttons, and it is locked to those
  sites together, plus anything under Allowed sites.

A link allows the whole domain of its address, unless you list domains or paths under
"Lock to these". Then it allows only those and the address itself.

Editing a link updates every launcher that uses it. A kiosk that was *assigned* the
link keeps the address it was given until you assign it again.

Kiosk is separate from KiwiHacks Nest. To use Nest on a kiosk, add its address as a
quick link like any other site.

## Locking to a site

Set under Settings > Browsing > Allowed sites, one per line:

| Entry | Allows |
|---|---|
| `example.com` | That domain and its subdomains |
| `example.com/check-in` | Only that path and what is under it |
| `shop-*.example.com` | `shop-1.example.com`, `shop-auckland.example.com` and so on |
| `example.com/*/check-in` | `example.com/desk/check-in`, but not `example.com/a/b/check-in` |
| nothing | The home page's domain |

A `*` stands for anything within one part of a name, up to the next dot or slash.
Be careful with one at the end, such as `example.*`: anybody can register
`example.something`. Sites matched by a `*` anywhere but the start (`*.example.com`)
are asked about the camera and microphone rather than given them automatically.

Anything a page embeds from another site, such as a map, a video or a sign-in page,
needs listing too. Everything else is refused, including addresses reached by
redirects or scripts.

**Blocked sites** are written the same way and win over allowed ones, so you can allow
`example.com` and block `example.com/admin`. The home page, quick links in the launcher
and screens that are web pages still open even if they are on a blocked site.

### Allowing any site

Turn on **Allow any site** to open the whole web except the blocked sites. There is no
address bar, so people get around by links: make the home page a search engine or a
page of links.

- Allowed sites no longer limits anything. It only decides which sites get the camera,
  microphone, location and notifications automatically.
- This includes your own network, such as a router's page. Block those addresses, for
  example `192.168.1.*`, if visitors should not see them.
- A list of blocked sites is never complete. To keep people to particular sites, leave
  this off.
- A blocked entry with a `*` inside it stops the page itself, just after it starts to
  load, but not a frame of that site inside another page. Plain domains are stopped in both.
- Assigning a quick link does not turn this off.

A kiosk with older software ignores all of this and stays locked to its allowed sites.
Update it first.

## Groups

A group is a set of kiosks that share settings and people: a venue, a room, an
event. A kiosk is in one group or none. Removing a group keeps its kiosks, which go
back to the global defaults.

## Screens

What a kiosk shows when it is paused, locked or shut down. Three are built in and
can be edited but not removed. Add your own as either:

- **A message** with a title, text and colours. Works with no network.
- **A web page.** If it cannot be reached, the kiosk shows a plain message instead.

Choose which screen is used under Settings > Screens, so one group can say something
different from another.

## Previews, screenshots and camera

- **Preview:** a small, low-quality picture every 60 seconds. Only the latest is kept.
- **Full screenshot:** taken when you ask. The last five are kept.
- **Live camera:** press **View camera** to start; opening the page does not. You get
  about one picture a second until you stop or leave the page. Never saved. The kiosk shows a notice on its own screen the whole time, and each viewing
  is in the activity log. Turn it off under Settings > Monitoring.
  A website can use the same camera at the same time. With more than one camera, choose
  which under [Settings](settings.md#choosing-a-camera). If the picture is upside down or
  sideways, [turn the camera](settings.md#turning-the-camera).

Previews show whatever is on screen, which can include what somebody is typing. Turn
them off for kiosks where that matters.

## People and roles

Anybody can sign in with a KiwiHacks account. That alone gives access to nothing: an
admin has to give them a role, for every kiosk or for one group.

| | Viewer | Operator | Manager | Admin |
|---|:-:|:-:|:-:|:-:|
| See kiosks, status and previews | ✓ | ✓ | ✓ | ✓ |
| Pause, lock, panic, reload, restart, power off | | ✓ | ✓ | ✓ |
| Open a quick link on a kiosk | | ✓ | ✓ | ✓ |
| Change one kiosk's brightness and volume | | ✓ | ✓ | ✓ |
| Full screenshots and live camera | | ✓ | ✓ | ✓ |
| Change settings; add, move and remove kiosks | | | ✓ | ✓ |
| Open the staff menu, install drivers, update | | | ✓ | ✓ |
| Links, screens, global defaults, groups, staff keys, people, activity | | | | ✓ |

Viewer and operator can be given for every kiosk or for a group. Manager is for a
group. Admin covers everything. Addresses in `ADMIN_EMAILS` become admins each time
they sign in.

## Activity

Admins can see who did what and when: every mode change, action, setting, camera
viewing, code, staff key and use of a staff menu. Things done at a kiosk while it was
offline appear once it reconnects, with the time they happened.
