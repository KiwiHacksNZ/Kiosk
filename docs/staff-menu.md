# The staff menu

A page on the kiosk itself for when something needs fixing in person:

- Connection, version, address, Wi-Fi, battery, temperature and recent messages
- Joining a different Wi-Fi network
- Brightness and volume. Changes take effect at once, with or without a network, and
  become that kiosk's own setting on the dashboard once it can be told
- Testing the touchscreen, trackpad, speakers and cameras. With more than one camera,
  **Show the camera** gives a button for each. Cameras turned off in the settings are
  not listed
- Restarting the browser, restarting the device, powering off

There is no PIN and no hidden gesture, so nothing is there for the public to find.
It opens in two ways.

## With a USB key

1. An admin adds a key under **Staff keys**: a name, one group or every kiosk, and
   when it expires (a day to a year, or never).
2. **Export** downloads `kiosk.key`. Copy it to the top folder of a USB drive
   formatted as FAT32 or exFAT. The name can vary, such as `kiosk (1).key`.
3. Put the drive in a kiosk. The menu opens within a second or two, and closes when
   you take it out.

Name keys after a person or a set of keys, because that name is what the activity log
shows. A key works like a house key: whoever has the file can use it, and it can be
copied.

- **Lost one?** Revoke it. Connected kiosks stop accepting it at once and the rest when
  they reconnect. A menu it has open closes.
- **Exporting again** makes a new key. Files exported earlier stop working.
- **It works with no network**, which is when you need it most.

The file holds a private key. The dashboard keeps only the public half, and that is all
kiosks receive, so nobody can make a working key from a stolen kiosk or a copy of the
database. If you lose the file, export again.

## From the dashboard

A manager can press **Open staff menu** on a kiosk's page, for example from a phone
while standing next to it. It takes a connection. Anyone at the kiosk can then use the
menu, so press it when somebody is there.

## When it closes

- The key is removed, or somebody presses **Done** or **Close staff menu**
- Nobody has touched it for five minutes
- The kiosk is paused, locked or shut down while it is open
- The key is revoked or expires

It can be opened on a kiosk that is already shut down. Input works in the menu and
nothing else can be reached from it. Afterwards the kiosk goes back to being shut down.

## What is recorded

Opening, closing, refused keys, joining Wi-Fi, brightness, volume, restarts and power-offs, each with the
name of the key or person. Kiosks keep these while offline and send them later.

A kiosk that has never reached the dashboard shows the menu to anybody, because it may
have been given the wrong Wi-Fi and has no keys to check yet.
