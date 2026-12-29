# The staff menu

A page on the kiosk itself for when something needs fixing in person. It looks and works
like the dashboard, with **Overview**, **Wi-Fi**, **Settings** and **Tests** down the side,
or along the bottom of a small or upright screen:

- Connection, version, address, Wi-Fi, temperature and recent messages
- Battery: how full it is, the watts it is using or charging at, and about how long is
  left. The time is worked out from what is being used at that moment, so it moves around
- Joining a different Wi-Fi network, or the same one with a new password. If it does not
  work, the kiosk goes back to the network it had
- Brightness and volume. These sliders are not part of Settings: changes take effect at once, with or without a network, and
  become that kiosk's own setting on the dashboard once it can be told
- Testing the touchscreen, trackpad, speakers and cameras. With more than one camera,
  **Show the camera** gives a button for each. Cameras turned off in the settings are
  not listed
- **Settings**: every setting the dashboard has, including switching off the
  touchscreen, keyboard, trackpad, cameras, microphone and speakers, and turning the
  picture or the camera. See [Changing settings](#changing-settings)
- **Terminal**, only with a USB key. See [The terminal](#the-terminal)
- Restarting the browser, restarting the device, powering off

There is no PIN and no hidden gesture, so nothing is there for the public to find.
It opens in two ways.

## With a USB key

1. An admin adds a key under **Staff keys**: a name, one group or every kiosk, and
   when it expires (a day to a year, or never).
2. Get it onto a USB drive formatted as FAT32 or exFAT, either way:
   - **From a kiosk:** plug the drive into any kiosk that is online. It appears under
     **Write one to a USB drive** on the staff keys page. Pick the key and the drive, and
     press **Write key**. Take the drive out once it says **Done**.
     The kiosk needs up-to-date software for its drives to be listed.
   - **From your computer:** **Export** downloads `kiosk.key`. Copy it to the top folder
     of the drive. The name can vary, such as `kiosk (1).key`.
3. Put the drive in a kiosk. The menu opens within a second or two, and closes when
   you take it out.

Name keys after a person or a set of keys, because that name is what the activity log
shows. A key works like a house key: whoever has the file can use it, and it can be
copied.

- **Lost one?** Revoke it. Connected kiosks stop accepting it at once and the rest when
  they reconnect. A menu it has open closes.
- **Exporting or writing it again** makes a new key. Copies made earlier stop working.
- **Writing only adds a file.** Nothing on the drive is changed, replaced or deleted. If
  there is already a `kiosk.key`, the new one is `kiosk-2.key`, and so on up to five.
- **If writing fails**, the key you had before still works.
- **It works with no network**, which is when you need it most.

A key written from a kiosk is made by that kiosk, on the drive. Only its public half is
sent to the dashboard. Use a kiosk you trust, because it sees the key for a moment.

The file holds a private key. The dashboard keeps only the public half, and that is all
kiosks receive, so nobody can make a working key from a stolen kiosk or a copy of the
database. If you lose the file, export again.

## From the dashboard

A manager can press **Open staff menu** on a kiosk's page, for example from a phone
while standing next to it. It takes a connection. Anyone at the kiosk can then use the
menu, so press it when somebody is there.

## Changing settings

Change as many as you like, then press **Save**. Nothing happens before that, and
**Discard** puts them back. They are saved together or not at all: if one is wrong, it
says which. The screen may go blank for a moment while the browser restarts, then the
menu opens at Settings again. Changes you have not saved are lost when the menu closes.

What you save becomes that kiosk's own setting on the dashboard, as if set there.

- Switches, numbers, cameras and turning the picture or the camera work with or without
  a network. The dashboard hears of them once it can be reached.
- Addresses, the launcher, blocked shortcuts and screens are checked by the dashboard, so
  they need a connection. So does anything saved along with them.
- The touchscreen, keyboard and trackpad stay on until the menu closes, so you cannot
  lock yourself out of it.
- To follow the group again, untick the setting on the kiosk's settings page on the
  dashboard.

## The terminal

**Terminal** opens a root shell over the menu. Type `exit` to go back. It can do anything
to the kiosk, so:

- It needs a staff key in the kiosk. A menu opened from the dashboard does not have it,
  because anybody might be standing there. Neither does a kiosk that is not set up.
- It closes at once when the key comes out, when the menu closes, and after five minutes
  without a key press or touch, along with whatever is running in it.
- It needs a real keyboard. One on USB works while the terminal is open, even if
  the settings block it. Shortcuts blocked in the browser work here.
- That it was opened is recorded. What was typed is not.

## When it closes

- The key is removed, or somebody presses **Done** or **Close staff menu**
- Nobody has touched it for five minutes
- The kiosk is paused, locked or shut down while it is open
- The key is revoked or expires

It can be opened on a kiosk that is already shut down. Input works in the menu and
nothing else can be reached from it. Afterwards the kiosk goes back to being shut down.

## What is recorded

Opening, closing, refused keys, joining Wi-Fi, brightness, volume, other settings, opening the
terminal, restarts and power-offs, each with the name of the key or person. Kiosks keep
these while offline and send them later.

A kiosk that has never reached the dashboard shows the menu to anybody, because it may
have been given the wrong Wi-Fi and has no keys to check yet.
