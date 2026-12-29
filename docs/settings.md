# Settings

Every setting can be given in three places. The most specific one wins. A group or kiosk can
also follow a [preset](dashboard.md#presets-and-the-launcher), which counts just below its own settings:

1. **Global defaults** (admins)
2. **A group** (its managers)
3. **One kiosk** (its group's managers)

Each setting shows where its value comes from. Leave it on "inherit" to follow the
level above. **Reset** on a kiosk clears its own settings and preset; **reset** on a group clears
the settings of every kiosk in it, so that they all follow the group again.

All of these can also be changed for one kiosk in its [staff menu](staff-menu.md).

Changes reach connected kiosks at once, and the rest when they reconnect.

## Browsing

| Setting | Default | |
|---|---|---|
| Home page | none | Where the kiosk starts and returns to |
| Allowed sites | the home page's domain | Domains or paths, as well as the home page's domain. See [Locking to a site](dashboard.md#locking-to-a-site) |
| Allow any site | Off | Opens everything except the blocked sites. See [Allowing any site](dashboard.md#allowing-any-site) |
| Blocked sites | none | Domains or paths that never open, even if they are also allowed |
| Launcher | none | Presets to show as buttons on the home screen, instead of the home page |
| Allow pop-up windows | Off | When off, pop-ups open in the main window. Some sign-in pages need them |

## Inactivity

| Setting | Default | |
|---|---|---|
| Return home when nobody is using it | On | |
| After | 120 seconds | 10 seconds to 24 hours |
| Clear cookies and logins too | Off | Signs people out of every site on the way home |
| Reload while idle every | 0 minutes, off | Keeps an unattended display fresh |
| Turn the display off after | 0 minutes, never | Any touch or key wakes it |

## Input

| Setting | Default | |
|---|---|---|
| Touchscreen | On | |
| Keyboard | On | The built-in one |
| Trackpad and mouse | On | When off, there is no cursor on the screen either |
| USB keyboards and mice | Off | When off, anything plugged in that types or points is ignored, including devices pretending to be keyboards |
| Blocked shortcuts | see below | One per line. These never reach the browser |
| On-screen keyboard | Off | Appears when a text field is tapped |

Blocked to begin with: Ctrl+W, Ctrl+Shift+W, Ctrl+F4, Alt+F4, Ctrl+Q, Ctrl+Shift+Q,
Ctrl+T, Ctrl+Shift+T, Ctrl+N, Ctrl+Shift+N, Shift+Esc, F11, F12, Ctrl+Shift+I,
Ctrl+Shift+J, Ctrl+Shift+C, Ctrl+U, Ctrl+O, Ctrl+P and Ctrl+S.

If you turn off every kind of input, the display never sleeps, because nothing could
wake it.

## Camera, sound and display

| Setting | Default | |
|---|---|---|
| Camera | On | |
| Which camera | the first one found | For kiosks with more than one. See [Choosing a camera](#choosing-a-camera) |
| Turn the camera | Normal | Upside down, a quarter turn either way, or mirrored. See [Turning the camera](#turning-the-camera) |
| Cameras to turn off | none | Nothing on the kiosk can use or see these. Others keep working |
| Microphone | On | |
| Speakers | On | |
| Grant site permissions automatically | On | Allowed sites can use the camera, microphone, location and notifications without asking. With **Allow any site** on, only sites listed under Allowed sites, the home page and the launcher's pages get this |
| Volume | 70% | |
| Brightness | 80% | 5 to 100% |
| Turn the picture | Normal | Upside down, or a quarter turn either way. For a device mounted upside down or on its side, or folded over. Touch turns with it |
| Low power mode | On | |

Volume and brightness also have sliders on each kiosk's page and in its
[staff menu](staff-menu.md). Moving one gives that kiosk its own value, so it no longer
follows its group for that setting.

### Choosing a camera

Pick from the cameras your kiosks have reported. The numbers after a name, such as
`(04f2:b6d9)`, tell apart two cameras with the same name. To see which is which, open
the kiosk's [staff menu](staff-menu.md), then **Tests** and **Show the
camera**, and press each name. From the dashboard, pick one, save, then press **View
camera** on the kiosk's **Camera** page. If you were already viewing, stop for ten
seconds first.

- It applies to websites, live viewing and what the staff menu's camera test shows first. Saving a
  different one reloads the page on the kiosk.
- Set it on a group when its kiosks are the same model. A kiosk without that camera
  uses its first one.
- A website with its own camera switcher can still change to another camera.
- Two identical cameras, with the same name and numbers, cannot be told apart.

**Cameras to turn off** goes further: the browser cannot open or list those cameras, so
neither can any website, the live view or the staff menu. Changing it restarts the
browser on the kiosk. If the camera you picked above is turned off, the kiosk uses the
first one left.

### Turning the camera

**Turn the picture** turns only the display. If the camera then shows people upside down
or sideways, set **Turn the camera** as well. **Mirrored** swaps left and right.

- Websites, live viewing and the staff menu's camera test all get the turned picture.
  Changing it reloads the page on the kiosk. If you were viewing the camera, stop for ten
  seconds first.
- It applies to every camera on the kiosk.
- Many websites mirror your own picture themselves. **Mirrored** turns that back round,
  and is also what others on a video call see.
- Each picture is redrawn on the kiosk, which takes a little more processor time.

## Screens

| Setting | Default |
|---|---|
| When paused | Paused |
| When locked | Locked |
| On panic | Shut down |

## Monitoring

| Setting | Default | |
|---|---|---|
| Take a preview every | 60 seconds | 0 turns previews off |
| Allow live camera viewing | On | The kiosk shows a notice while somebody is watching |
