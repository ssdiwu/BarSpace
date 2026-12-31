<p align="center">
  <img src="doc/images/BarSpace.png" width="116" height="116" alt="BarSpace’s black cat holding a blue puzzle piece">
</p>

<h1 align="center">BarSpace</h1>

<p align="center">
  <strong>System stats and optional tools for your Mac menu bar.</strong><br>
  Stack any two readings in one column. Click either row for details.
</p>

<p align="center">
  <a href="https://github.com/ssdiwu/BarSpace/releases/latest"><strong>Download for macOS</strong></a> ·
  <a href="doc/GETTING_STARTED.md">Getting started</a> ·
  <a href="README-zh.md">简体中文</a>
</p>

## Pick a release

| Channel | What you get |
| --- | --- |
| [Stable 0.1.6 · build 23](https://github.com/ssdiwu/BarSpace/releases/tag/v0.1.6) | One reading per side, a shared background opacity control on macOS 26 or later and two-way clipboard scrolling. |
| [Daily 0.1.6 (8) · build 30](https://github.com/ssdiwu/BarSpace/releases/tag/v0.1.6-daily.30) | Set type and width separately for the [island and menu bar](doc/GETTING_STARTED.md#compact). Stacked selectors share the space evenly. Sliders and segmented controls line up. Keep readings visible while inspecting details. [CPU](doc/GETTING_STARTED.md#cpu) has four sources. Battery temperature stays in Battery. |

[Update safely](doc/GETTING_STARTED.md#updates) · [Island and Dock](doc/GETTING_STARTED.md#compact) · [Backgrounds](doc/GETTING_STARTED.md#backgrounds) · [Plugin compatibility](doc/PLUGIN_DEVELOPMENT.md#metadata-compatibility) · [Release history](CHANGELOG.md)

<p align="center">
  <strong>Menu bar</strong><br>
  <img src="doc/images/MenuBar.png" width="480" alt="CPU stacked above memory in the menu bar, alongside upload and download speeds, battery level and estimated runtime">
</p>

<p align="center">
  <strong>Dynamic Island</strong><br>
  <img src="doc/images/Island.png" width="480" alt="The expanded island shows CPU, memory, free disk space, network speeds and battery, with shortcuts to Clipboard, Cleaning Mode and Settings">
</p>

## Set up your menu bar

1. [Download the DMG](https://github.com/ssdiwu/BarSpace/releases/latest) from **Assets**. Drag **栏间** (BarSpace) to **Applications** and open it. Requires macOS 14 or later on Apple silicon or Intel.
2. Right-click a reading and choose **Settings → Menu Bar**. Pick the CPU, memory, disk, network and battery readings you want to see.
3. Try stacking network speed above free disk space. Click the top row for network history or the bottom row for disk details. Hover over the center of the notch to expand the island or click the center to pin it. On a display without a notch, you can use a floating panel.

[Customize your layout](doc/GETTING_STARTED.md#layout) · [Read network usage](doc/GETTING_STARTED.md#network-usage) · [Understand battery power](doc/GETTING_STARTED.md#battery)

## Choose your plugins

BarSpace includes five system monitors. In **Settings → Plugins → All**, you can turn the four official tools on or off independently.

| Plugin | What you can do |
| --- | --- |
| [Clipboard](doc/GETTING_STARTED.md#shelf) | Choose optional history or manual capture. Pin an item to the Shelf and keep it in Recents. |
| [WeChat Copy](doc/GETTING_STARTED.md#wechat) | Share selected messages and attachments, then paste one ZIP into an app of your choice. |
| [Sleep Mode](doc/GETTING_STARTED.md#awake) | Keep a task running with the lid open while the display sleeps, or keep the display on. |
| [Cleaning Mode](doc/GETTING_STARTED.md#cleaning) | Temporarily block keyboard and pointer input. Hold Esc for three seconds to exit early. |

Since [Daily 0.1.6 (5)](https://github.com/ssdiwu/BarSpace/releases/tag/v0.1.6-daily.27), BarSpace has included [Quick Capture](doc/GETTING_STARTED.md#capture) by [RexYoung000](https://github.com/RexYoung000) ([PR #4](https://github.com/ssdiwu/BarSpace/pull/4)). Enable it under **Native contributions** and set a shortcut to capture, annotate, copy or save a PNG. It’s off by default with no shortcut assigned.

**Can I install my own plugin?** Choose **Settings → Plugins → Add Plugin** to install a local JavaScript folder or export the [World Clock example](Examples/WorldClock). Change a city and reload without rebuilding BarSpace. [Build your first plugin](doc/PLUGIN_DEVELOPMENT.md) · [简体中文](doc/PLUGIN_DEVELOPMENT-zh.md).

## Build and contribute

Use a Mac with Xcode and Swift 6. The first build fetches the pinned Sparkle dependency. If you already run BarSpace, read the [development guide](doc/DEVELOPMENT.md) before opening another copy. Both copies can share app identifiers and usage data.

```sh
Scripts/build --standalone
open .build/Xcode/Build/Products/Debug/BarSpace.app
```

Standalone builds omit the signed shared storage required by WeChat Copy. Development builds do not check the release feed. Run `Scripts/test` to check the modules, packaging and native views.

To propose a plugin, describe the task, where its controls belong and which permissions it needs. See the [plugin catalog](Modules/Sources/BarSpaceCore/Plugins.swift) and [contribution guide](CONTRIBUTING.md). The [plugin guide](doc/PLUGINS.md), [architecture](doc/ARCHITECTURE.md), [design](design/DESIGN.md) and [verification notes](doc/VERIFICATION.md) are in Chinese.

## License

BarSpace is source-available. The [license](LICENSE) permits personal, noncommercial use, local builds, modifications and community contributions. Commercial use and public redistribution of the app or derivative builds require separate permission, including for free downloads. The Chinese license text governs.

**NO CLAUDE** — Section 1.1 of the [BarSpace Source License 1.1](LICENSE) excludes Anthropic, its affiliates, their representatives acting on their behalf and their systems operating for their benefit. This includes scraping, training and evaluation. Independent users may still choose tools such as Claude Code for their own purposes within the existing license.

Contributors retain copyright and grant permission for paid distribution under the [contributor agreement](CLA.md). See [third-party notices](THIRD_PARTY_NOTICES.md), [sources and distribution](doc/SOURCES_AND_DISTRIBUTION.md) and the [license review](doc/LICENSING_AUDIT.md).
