# Getting started with BarSpace

[BarSpace](../README.md) · [简体中文](GETTING_STARTED-zh.md)

[Updates](#updates) · [Dynamic Island and Dock](#compact) · [Backgrounds](#backgrounds) · [Menu bar](#layout) · [Plugins](#plugins) · [Quick Capture](#capture) · [Shelf](#shelf) · [WeChat](#wechat) · [Keep awake](#awake) · [Cleaning](#cleaning) · [CPU temperature](#cpu) · [Network](#network-usage) · [Battery](#battery)

## Open BarSpace for the first time

1. On the [download page](https://github.com/ssdiwu/BarSpace/releases/latest), open **Assets** and download the file ending in **.dmg**.
2. Open the disk image. Drag **栏间** to **Applications**, then launch it from there. **栏间** is the name you’ll see in Finder.
3. Look at the top right of your screen. Click a reading to open its panel. Click it again or press **Esc** to close it.

**No window appeared?** BarSpace starts in the menu bar. Open **栏间** again from Applications to bring up Settings. You can also right-click a reading and choose **Settings**.

This guide covers **[Stable 0.1.7 (build 31)](https://github.com/ssdiwu/BarSpace/releases/tag/v0.1.7)**. Upgrading from Stable 0.1.6 adds a second reading on each side, independent display settings and [Quick Capture](#capture). Daily 30 users keep the same features and settings. Manually returning to Daily 28 and saving settings limits menu bar label spacing of 7 or 8 pt to 6 pt.

<a id="compact"></a>
## Island readings and the Settings window

Open **Settings → Dynamic Island**. Switch the preview between 1× and 2× or click a reading for details. The three editors work like the menu bar settings.

**Adjust the type.** Open **Display & Order → Font & Display** in Menu Bar or Dynamic Island. Each keeps its own typeface, weight, size, digit spacing, icon size, row spacing and alignment. Text sizes run from 8 to 12 pt in half-point steps. Two-row layouts may shrink text and icons to fit. Use the arrows to restore automatic text and icon sizes, reset individual spacing values or fit the menu bar to its contents. The preview zoom only changes the preview.

**Adjust the wings.** In **Display & Order → Island Width**, turn off **Equal widths** to set each side separately. The island keeps enough space for the content. Adjust the spacing and padding, or use **Narrowest** to fit the current style. Choose **Reserve Three Digits** to keep network rates steady. The preview includes a sample camera gap. On screen the island follows the physical notch.

- **Display & Order** lets you show or hide rows, reorder them and swap sides. Hiding a row preserves its style and expanded card. Use + for a second row. Either side can be empty.
- **Stacked Pairs** lets you choose the item, mark, reading and units for each row. The controls share space evenly unless a longer label needs more room. Try upload speed above CPU usage on the left. Use − to remove a row.
- **Item Style** lets you edit one position at a time. Try the battery double ring and charge level on the right. Select **Icon Only** to hide the number.

The first two rows from older versions stay in use. A saved third row moves with its side when you swap sides and is cleared when you remove a reading from that side.

By default, the readings stay visible when you open details from the menu bar or the island. Click another row to switch, or click the same row again to close the panel. While details are open, hovering over the center pauses. Click the center to dismiss details and pin the island.

**Need to reach a menu behind the readings?** Turn on **Settings → Dynamic Island → Display & Order → Interaction → Yield to Menu Bar**. This is off by default. When enabled, the side readings hide as you approach and clicks pass through to the menu underneath. The center still works the same way.

Each row can follow the menu bar or use its own mark, reading and units. **Double Ring** uses the battery dial from the menu bar. With the power symbol at its center, the rings show a lightning bolt while charging. Choose **Battery → Double Ring → Icon Only** for the dial by itself, or **Power Icon → Icon Only** for just the power symbol. Choosing a mark leaves the menu bar mark unchanged. Choose **Edit Shared Dial in Menu Bar** to edit the two rings and the center. Changes to the dial apply wherever that dial is used.

On a notched display, the top corners of the reading area curve out to the screen edge, even with just one side in use. The floating layout on other displays is unchanged.

Enable **Show BarSpace in the Dock** in General to show the app icon while Settings is open or minimized. Close the window to hide it. Reopening Settings brings it back. Leave the option off to keep it hidden. To open a menu bar popover again, close Settings and click its reading. Back navigation inside Settings still works.

<a id="backgrounds"></a>
## Adjust the two backgrounds independently

On macOS 26 and later, open **Settings → General → Backgrounds**. The menu bar panel and the expanded Dynamic Island have separate controls. To see colors without the detail underneath, choose **Clear & frosted** for either surface. It sets opacity to 0% and frost to 100%. **Reset** restores the original glass for that surface.

Opacity adjusts the glass layer. Frost blends in a separate system material, which can add a light or dark tint. Both controls range from 0% to 100%. The camera mask and the faint backing behind the scrolling list remain in place. Both surfaces inherit your previous opacity on upgrade. Lower opacity starts with more frost. Later edits are independent. Reduce Transparency switches to a solid background without discarding your values.

On a notched display, open **Settings → Dynamic Island → When Expanded → Notch fade**. Choose how far the fade extends into the top of the cards. Use 3 pt (the default) for a lighter edge, 6 pt for a softer transition, or 4 or 5 pt in between. Reduce Transparency keeps your choice but uses a solid background.

<a id="layout"></a>
## Put two readings in one column

Try download speed above free disk space. This gives you two separate click targets in the space of one menu item.

1. In **Settings → Menu Bar → Display & Order**, select **Network** and **Disk**.
2. Open **Stacked Pairs → New Pair**. Set the upper row to **Network → Download Speed** and the lower row to **Disk → Free Space**.
3. Click the upper row in the preview to see the network panel. Click the lower row for disk details.

![Stacked Pairs with Network above Disk, alongside a CPU and Memory pair](images/Pairs.png)

If **New Pair** is unavailable, check that two enabled items are still unpaired. You can edit an existing pair or select **Unpair**. Hiding one row lets the other use its individual style.

To show both network speeds, first unpair Network from Disk. Open **Item Style → Network**, choose **Two rows**, then select upload and download speed. Both rows then open the network panel. Under **Display & Order**, use **Reserve Three Digits** to keep the width steady or **Fit to Reading** to save space.

<a id="plugins"></a>
## Find a tool or change where it appears

Open **Settings → Plugins → All**. Scroll down to **Official Plugins**. The switch turns a tool on or off. Click its name to choose where it appears, such as the island or Quick Actions.

![Plugins settings with system monitors and official plugins in separate groups](images/Plugins.png)

- **Only remember the action?** Search for “network speed”, “clipboard” or “keep awake”. Select **All** or **Disabled** to find a disabled tool.
- **No matches?** Clear the search field and select **All**. **Needs Setup** shows items that need attention. An empty result there can be normal.
- **Enabled but missing?** Check the tool’s location settings. Hiding an entry keeps the tool enabled.
- **Writing a plugin?** Open **Add Plugin → Export World Clock Example…** or **Add from Folder…**. [Change the city and reload](PLUGIN_DEVELOPMENT.md).

On displays without a notch, enable the floating panel in **Settings → Dynamic Island**. The handle below the menu bar acts as the center of the island.

<a id="capture"></a>
## Quick Capture

BarSpace 0.1.7 Stable includes Quick Capture by [RexYoung000](https://github.com/RexYoung000) ([PR #4](https://github.com/ssdiwu/BarSpace/pull/4)). No separate installation is needed. [Menu bar icon storage #5](https://github.com/ssdiwu/BarSpace/issues/5) is a separate proposal.

1. Open **Settings → Plugins → Native contributions → Quick Capture**. The plugin is off by default and has no preset shortcut. Turn it on, click **Set shortcut** and hold ⌘, ⌃ or ⌥ while pressing a letter or digit. If the shortcut is taken, choose another.
2. The first time you use the shortcut, allow Screen Recording for BarSpace when prompted. If needed, grant access in **System Settings → Privacy & Security** and try again. Click a window or drag across part of one display.
3. Annotate with a rectangle, ellipse, arrow, pen, text, mosaic or number. After editing text, press Return to finish and copy, or ⌘S to save a PNG and copy it. Cancel the save dialog to resume editing. Cancel the capture to discard it.

**Want a copy on the Shelf?** Turn on **Also add to Shelf** in Settings or the toolbar. It’s off by default. A thumbnail can fly from the selection only after a successful save to the Shelf, with the island collapsed on the same display and its Clipboard entry available. Reduce Motion skips the flight. Switching Spaces cancels an unconfirmed capture and removes the preview. A confirmed copy can finish. If you copy something newer first, BarSpace skips the clipboard and Shelf writes and keeps any PNG already saved.

BarSpace reserves common editing shortcuts such as ⌘C, ⌘S and ⌘Z. Rapid captures can occasionally time out. Wait for macOS to stop capturing before trying again. If an update is waiting to restart BarSpace, finish or cancel the capture and let background work finish before retrying.

<a id="shelf"></a>
## Clipboard and Shelf

Open **Settings → Plugins → Clipboard**. Choose automatic recording or manual capture. Only new copies after opting in are eligible. Pause at any time. Marked secrets and transient items are skipped, but ordinary text may still contain secrets. Rapid copies can be missed.

Use **Add to Shelf** or drag in files from Finder. The island shows up to three full-width entries at once. Scroll up or down over the list, just as in Settings and the panel. Copy or drag items out. Pin a recent item to show it on the Shelf as well. Its position in Recent stays the same. When it appears in both lists, × removes it only from the current list. Files are references until you pin a recent file or request a temporary copy of a manually added file. Wait for the copy to finish before moving the original. Folders remain references.

The 50 items share 1 GB of local storage. Oldest unpinned items expire first. Clearing history keeps pins and copies whose originals are missing. **Quitting BarSpace or disabling Clipboard clears all items, including pins.** The system may purge temporary files. Save important copies elsewhere. Hiding the shortcut preserves your items.

<a id="wechat"></a>
## Paste a WeChat selection as one ZIP

1. In **Settings → Plugins → WeChat Copy**, check that the plugin and its share extension are enabled. If the action is missing, choose **Manage Share Extensions** and enable **Copy Chat ZIP** in macOS.
2. In WeChat, select your messages and choose **Forward as Chat History → Forward to Other Apps → Copy Chat ZIP**.
3. Switch to an app that accepts file attachments and press **⌘V**. You should see one ZIP. You decide whether to send it.

BarSpace only receives what WeChat shares. It cannot recover omitted attachments from your conversations. For a permanent copy, paste the ZIP into a Finder folder before the temporary copy expires.

<a id="cables"></a>
## Ports & Cables

Search for USB-C in Settings → Plugins → All. Enable Ports & Cables and choose View connections. You can also open Ports from a panel, the context menu or the expanded island. A persistent menu icon and clickable connection alerts are opt-in.

**View port specifications and troubleshooting**　Select the row at the bottom to compare the USB-C ports on this Mac, including ports with no reported signal. The title and toolbar stay visible while the reports scroll. Collapsing returns to your previous reading position. The Apple link opens the [model’s specifications](PORT_SPECS.md) or a port guide for unlisted Macs. When a mixed layout lacks a reliable physical position, only the group ratings are shown.

If a USB 2 link and cable both report 480 Mb/s, verify that the port and device support USB 3, then compare a known USB 3 cable on the same port. If the cable reports a higher speed, try a direct connection first. Thunderbolt 5 normally provides 80 Gb/s in each direction. Its 120 Gb/s peak is a one-way display bandwidth boost.

- **One end connected**　BarSpace looks for an electronic marking even before a device connects. Supported passive cable markings can report power and speed. If you see “Plug detected”, try connecting the other end. An unknown rating does not indicate a faulty cable.
- **USB allocation**　Connect a USB device directly to your Mac. Check the port card or expand the specifications. A 2.4 A allocation at 5 V gives the device a 12 W budget. Actual draw can vary. A 100 W cable rating describes the cable’s stated limit. The allocation is omitted if macOS provides no value or the device cannot be matched to one port.

- **Find a port**　When the Mac reports a reliable location, the panel shows it under the port number. On a side with two front and rear USB-C ports, count from the hinge toward the trackpad. Expand available ports to find unused connectors. A missing location leaves the system number visible.
- **No signal reported**　A cable with the far end disconnected can look like an empty port to macOS. Connect a device or power source to the other end, then wait for the panel to update or refresh it manually.
- **USB speed**　A USB 3 hub can show a 10 Gb/s link and a separate 480 Mb/s USB 2 companion link. Do not add these rates. Link speed, cable rating and file throughput are distinct. If a precise rate is unavailable, the panel shows the known protocol.
- **Reported and current speed**　A cable can report USB4 Gen 4, 80 Gb/s and 240 W while a phone uses a 480 Mb/s USB 2 link. A marking without a vendor can still supply consistent power and speed ratings. It does not establish Thunderbolt certification.
- **Power and video**　The selected profile belongs to the port. Battery monitoring supplies the Mac’s PD limit and actual input separately. USB 2 remains available when all four high-speed lanes carry video.
- The panel rechecks while open. Refresh manually at any time. Closing it stops monitoring unless alerts are enabled. No device history is saved.

<a id="awake"></a>
## Keep a task running while the screen sleeps

Enable **Settings → Plugins → Sleep Mode**. Choose **Allow Display Sleep** to let the display turn off, or **Keep Display On** to keep it lit. Pick a duration and click **Keep Awake**. Enabling the plugin alone does not start a session.

**Keep the lid open.** Sleep Mode prevents idle sleep. Click **End Session** to stop early. The timer ending, disabling the plugin or quitting BarSpace also ends the session.

Stopping a session releases BarSpace’s own request. macOS power settings and requests from other apps can still keep your Mac awake. Check the current blockers with the read-only command `pmset -g assertions`.

<a id="cleaning"></a>
## Wipe the keyboard and trackpad

Save your work first. Under **Settings → Plugins → Cleaning Mode**, check **Accessibility** and **Input Monitoring**. If needed, open each permission list, drag the app from the BarSpace prompt into the list and approve it. Return to BarSpace and click **Check Again**.

Click **Choose Cleaning Duration…**. Selecting **60, 90 or 120 seconds** there starts blocking input immediately. Changing **Default duration** only changes which option is highlighted. Hold **Esc** continuously for **three seconds** to stop early, or wait for the timer. Some system shortcuts and gestures can still work. Use the macOS lock screen when leaving your Mac unattended.

<a id="cpu"></a>
## Read CPU temperature and trends

Click a CPU reading. Choose a source below the temperature at the top right of the panel, or change the same setting in **Settings → Plugins → CPU**. The system thermal state appears separately.

- **CPU sensor average** is the default. It averages the available CPU sensors at the current sample. Choose the **hottest CPU sensor** for the highest current reading.
- The **30-second CPU average** uses only valid samples from the past 30 seconds. It starts with the samples available and never counts missing values as zero.
- The **AirPort (Wi-Fi) sensor** measures temperature near the wireless module. It cannot tell you the case temperature or diagnose a fault. Find battery temperature in Battery details. If you previously selected Battery for the CPU panel, it returns to the CPU sensor average and keeps your graph choice.

The 60-second graph starts with CPU usage. Switch to temperature to see the selected source in °C, with gaps for missing data. BarSpace remembers the source and graph choices. Switching graphs affects only this panel. The AirPort sensor never replaces CPU readings in the menu bar or island.

<a id="network-usage"></a>
## Check network usage

Click a network reading. The live graph shows speed. Below it, select a period to see data transferred. **Today** starts at local midnight. **24 hours** rolls back from now. **View Details** shows hourly totals for those periods and daily totals for the longer periods.

**0 B** means a recorded interval had no traffic. **—** means there is no record. To keep counting after you quit, turn on **Keep tracking traffic after quitting BarSpace** in **Settings → Plugins → Network**. The service runs for your login and stores summaries locally. It does not keep your Mac awake.

<a id="battery"></a>
## Read the battery panel

If **Input / negotiated** shows **82 / 100 W**, the Mac is drawing about 82 W against a negotiated limit of 100 W. If the label reads **Input / adapter**, the second number is the adapter rating and the negotiated limit is unknown.

Some of the input powers the computer. Check **Battery Power** to see what reaches the battery. A positive reading means charging, a negative reading means the battery is supplying power.

After a full charge, the bolt stays at 99% while your Mac remains plugged in. At 98% or below, a confirmed battery draw shows the down arrow. Unplugging takes effect immediately. The wattage and chart keep their actual signs.

On supported Macs, click a charge limit or drag across the percentages and release to apply your selection. Setting it to **100%** removes the cap. macOS decides when charging resumes.

<a id="updates"></a>
## Check for updates

Open **Settings → About → Check for Updates**. Stable is the default. Daily also receives newer stable releases. Switching back to Stable does not downgrade the installed app. Build 26 and earlier releases do not include Quick Capture. Compatible older builds preserve its switch and show only the island options they support.

**From 0.1.5, 0.1.6 or 0.1.4 Daily (3) through (8)**, choose **Install and Relaunch**. Compatible updates keep Recents, the Shelf, pinned items and Keep Awake. Timers keep their original end time. Quitting, manually replacing the app or turning off a plugin still ends its session. Copies made during the restart are not recorded retroactively. Save important files separately.

**From older builds, including 0.1.4 Stable and 0.1.4 Daily (2)**, retrieve important items and verify that they are saved elsewhere before clearing the shelf. Stop Keep Awake and let any active transfers finish. These builds cannot carry temporary items across an update.
