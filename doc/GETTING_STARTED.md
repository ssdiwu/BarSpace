# Getting started with BarSpace

[BarSpace](../README.md) · [简体中文](GETTING_STARTED-zh.md)

On macOS 26 and later, Daily uses native Regular glass. When the island expands, its edges curve around the notch and its header fades into the background. Go to **Settings → General → Panel and Dynamic Island opacity** to adjust the backgrounds of menu bar panels and the expanded island from 30% to 100%. The default of 100% preserves the system effect. The slider leaves text, charts and buttons unchanged. Reduce Transparency disables the slider without changing your saved setting.

On a notched display, open **Settings → Dynamic Island → When Expanded → Notch fade**. Choose how far the fade extends into the top of the cards. Use 3 pt (the default) for a lighter edge, 6 pt for a softer transition, or 4 or 5 pt in between. Reduce Transparency keeps your choice but uses a solid background.

[Menu bar](#layout) · [Plugins](#plugins) · [Shelf](#shelf) · [WeChat](#wechat) · [Keep awake](#awake) · [Cleaning](#cleaning) · [Network](#network-usage) · [Battery](#battery)

## Open BarSpace for the first time

1. On the [download page](https://github.com/ssdiwu/BarSpace/releases/latest), open **Assets** and download the file ending in **.dmg**.
2. Open the disk image. Drag **栏间** to **Applications**, then launch it from there. **栏间** is the name you’ll see in Finder.
3. Look at the top right of your screen. Click a reading to open its panel. Click it again or press **Esc** to close it.

**No window appeared?** BarSpace starts in the menu bar. Open **栏间** again from Applications to bring up Settings. You can also right-click a reading and choose **Settings**.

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

- **Only remember the action?** In 0.1.4 or later, search for “network speed”, “clipboard” or “keep awake”. Select **All** or **Disabled** to find a disabled tool.
- **No matches?** Clear the search field and select **All**. **Needs Setup** shows items that need attention. An empty result there can be normal.
- **Enabled but missing?** Check the tool’s location settings. Hiding an entry keeps the tool enabled.
- **Writing a plugin?** In 0.1.4 or later, open **Add Plugin → Export World Clock Example…** or **Add from Folder…**. [Change the city and reload](PLUGIN_DEVELOPMENT.md).

Hover over the notch to expand the island. On displays without a notch, turn on the floating panel in **Settings → Dynamic Island** and click the handle below the menu bar.

<a id="shelf"></a>
## Clipboard and Shelf

In the Daily build, open **Settings → Plugins → Clipboard**. Choose automatic recording or manual capture. Only new copies after opting in are eligible. Pause at any time. Marked secrets and transient items are skipped, but ordinary text may still contain secrets. Rapid copies can be missed. The 0.1.4 stable release offers manual capture via **Clipboard Shelf → Save Clipboard**.

Use **Add to Shelf** or drag in files from Finder. The island shows up to three full-width entries at once. Scroll up or down over the list, just as in Settings and the panel. Copy or drag items out. Pin a recent item to show it on the Shelf as well. Its position in Recent stays the same. When it appears in both lists, × removes it only from the current list. Files are references until you pin a recent file or request a temporary copy of a manually added file. Wait for the copy to finish before moving the original. Folders remain references.

The 50 items share 1 GB of local storage. Oldest unpinned items expire first. Clearing history keeps pins and copies whose originals are missing. **Quitting BarSpace or disabling Clipboard clears all items, including pins.** The system may purge temporary files. Save important copies elsewhere. Hiding the shortcut preserves your items.

<a id="wechat"></a>
## Paste a WeChat selection as one ZIP

1. In **Settings → Plugins → WeChat Copy**, check that the plugin and its share extension are enabled. If the action is missing, choose **Manage Share Extensions** and enable **Copy Chat ZIP** in macOS.
2. In WeChat, select your messages and choose **Forward as Chat History → Forward to Other Apps → Copy Chat ZIP**.
3. Switch to an app that accepts file attachments and press **⌘V**. You should see one ZIP. You decide whether to send it.

BarSpace only receives what WeChat shares. It cannot recover omitted attachments from your conversations. For a permanent copy, paste the ZIP into a Finder folder before the temporary copy expires.

<a id="awake"></a>
## Keep a task running while the screen sleeps

Enable **Settings → Plugins → Sleep Mode**. Choose **Allow Display Sleep** to let the display turn off, or **Keep Display On** to keep it lit. Pick a duration and click **Keep Awake**. Enabling the plugin alone does not start a session.

**Keep the lid open.** Sleep Mode prevents idle sleep. Click **End Session** to stop early. The timer ending, disabling the plugin or quitting BarSpace also ends the session.

<a id="cleaning"></a>
## Wipe the keyboard and trackpad

Save your work first. Under **Settings → Plugins → Cleaning Mode**, check **Accessibility** and **Input Monitoring**. If needed, open each permission list, drag the app from the BarSpace prompt into the list and approve it. Return to BarSpace and click **Check Again**.

Click **Choose Cleaning Duration…**. Selecting **60, 90 or 120 seconds** there starts blocking input immediately. Changing **Default duration** only changes which option is highlighted. Hold **Esc** continuously for **three seconds** to stop early, or wait for the timer. Some system shortcuts and gestures can still work. Use the macOS lock screen when leaving your Mac unattended.

<a id="network-usage"></a>
## Check network usage

Click a network reading. The live graph shows speed. Below it, select a period to see data transferred. **Today** starts at local midnight. **24 hours** rolls back from now. **View Details** shows hourly totals for those periods and daily totals for the longer periods.

**0 B** means a recorded interval had no traffic. **—** means there is no record. To keep counting after you quit, turn on **Keep tracking traffic after quitting BarSpace** in **Settings → Plugins → Network**. The service runs for your login and stores summaries locally. It does not keep your Mac awake.

<a id="battery"></a>
## Read the battery panel

If **Input / negotiated** shows **82 / 100 W**, the Mac is drawing about 82 W against a negotiated limit of 100 W. If the label reads **Input / adapter**, the second number is the adapter rating and the negotiated limit is unknown.

Some of the input powers the computer. Check **Battery Power** to see what reaches the battery. A positive reading means charging, a negative reading means the battery is supplying power.

On supported Macs, click a charge limit or drag across the percentages and release to apply your selection. Setting it to **100%** removes the cap. macOS decides when charging resumes.

## Check for updates

To move from 0.1.4 Stable to the [Daily preview](https://github.com/ssdiwu/BarSpace/releases/tag/v0.1.4-daily.11), install it manually once. Retrieve temporary items, finish active sessions and quit the previous copy before replacing it in Applications. Choose your update channel in **Settings → About**. Stable is the default. Daily offers early builds and newer stable releases. Switching back to Stable keeps your current build until a newer stable release is available.

Open **Settings → About → Check for Updates**. When upgrading from Daily (2), first retrieve important items, clear the shelf and end Keep Awake. Let file copies, sharing and cleaning finish before installing.

Starting with Daily (3), choose **Install and Relaunch** to pass Recents, pins, shelf items and Keep Awake to a compatible update. Timers keep their original end time. Quitting, replacing the app manually or disabling a plugin still ends its session. Copies made during the restart are not recorded retroactively. Save important files separately.
