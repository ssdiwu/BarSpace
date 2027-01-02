# BarSpace · 栏间

## 0.1.7 (6) Daily · 每日版 · 36

- [接口与线材](doc/GETTING_STARTED-zh.md#cables)在连接卡片和展开的规格里显示 Mac 分配给直连 USB 设备的电压、电流和功率。5 V × 2.4 A 对应 12 W 分配额度，实际功率可能不同。
- 线材标称、供电档位与整机输入保持独立。没有电子标记时仍可查看系统提供的分配值。切换接口或连接信息冲突时，不借用其他端口的读数。

[Ports & Cables](doc/GETTING_STARTED.md#cables) shows a directly connected device’s USB power budget in the connection card and expanded specifications. Cable ratings, negotiated input and actual power draw remain distinct. Ambiguous allocations are omitted.

## 0.1.7 (5) Daily · 每日版 · 35

- 修正「接口与线材」展开规格区域时面板拉长、底部留白和收起后内容错位的问题。标题和工具栏保持可见，收起后恢复展开前的阅读位置。
- 无连接信号的端口不再让用户猜测是否插线。即使其他接口已连接，也会提示有些线材需接上另一端后才能识别。

[Ports & Cables](doc/GETTING_STARTED.md#cables) keeps the title and toolbar visible and restores the previous scroll position on collapse. A no-signal message explains why a cable with one end disconnected may be invisible to macOS, even when another port is in use.

## 0.1.7 (4) Daily · 每日版 · 34

- [接口与线材](doc/GETTING_STARTED-zh.md#cables)底部增加「查看接口规格与排查建议」，保留已连接和空闲接口的位置，可点开 Apple 技术规格原文。
- 逐项对照机型标称上限、当前 USB 协议和速率、线材自报。根据端口上限、USB 2 连接或显示器占用高速通道等情况给出排查建议。
- 在接口规格不同的机型上，只有位置和数量一致时才匹配具体端口。无法确认机型或协商速率时保留未知。[规格来源](doc/PORT_SPECS.md)。

Expand the new row in [Ports & Cables](doc/GETTING_STARTED.md#cables) to compare the Mac’s specifications with the active USB link and cable rating. See idle ports, model-specific Apple references and troubleshooting tips. Unknown or conflicting readings remain unconfirmed.

## 0.1.7 (3) Daily · 每日版 · 33

- [接口与线材](doc/GETTING_STARTED-zh.md#cables) 可在只接一端时读取系统提供的被动线材标称。未读到标记时仍能展示已检测到的插入。
- 接口卡片显示机身位置。USB 3 主链路与 USB 2 兼容链路分别显示实际连接速率。修正插拔交替时的过期标记和速率冲突。
- 线材电子标记未提供厂商信息时，仍可查看完整且一致的自报规格。当前连接速率与标称上限分开显示。
- [Ports & Cables](doc/GETTING_STARTED.md#cables) can identify a single-ended plug and supported cable markings. The panel now shows reported physical positions and separate USB 3 and USB 2 link rates.

## 0.1.7 (2) Daily · 每日版 · 32

- [接口与线材](doc/GETTING_STARTED-zh.md#cables)　默认关闭。按 USB-C 端口查看供电档位、USB 速率与 DP 视频带宽。线材标称来自可识别的电子标记。整机协商上限与实时外接输入分开显示。
- 菜单栏和灵动岛可选入口，接入提示单独开启。读不到标称或无法确认端口时保留未知。
- [Ports & Cables](doc/GETTING_STARTED.md#cables) is off by default. Review per-port power profiles and USB and DP links, with reported cable ratings separate from Mac power readings. Connection alerts are optional.

## 0.1.7 Stable · 稳定版 · 31

### 从 0.1.6 稳定版升级

- **[快速截图与标注](doc/GETTING_STARTED-zh.md#capture)**　感谢 [RexYoung000](https://github.com/RexYoung000) 贡献的[原生插件](https://github.com/ssdiwu/BarSpace/pull/4)。启用后自定快捷键，框选或点选窗口，标注后可直接粘贴，也可另存 PNG 或同时加入存放栏。默认关闭。短时间连续截图偶尔会超时。
- **灵动岛**　每侧最多两行。点读数打开详情，换行切换，再点同一行关闭。打开普通详情时保留收起的读数。可以选用电池双环或开启菜单避让。
- **外观与设置**　菜单栏与灵动岛分别设置字体、宽度与间距。合排选择框优先等宽。macOS 26 及以上可分别设置两处背景的不透明度与磨砂度。程序坞图标可随设置窗口显隐。
- **CPU 温度**　可查看测点均温、最高测点、近 30 秒均温或 AirPort 附近温度，查看温度趋势和系统热状态。电池温度在电池详情查看。

### Upgrading from Stable 0.1.6

- **[Quick Capture](doc/GETTING_STARTED.md#capture)** by [RexYoung000](https://github.com/ssdiwu/BarSpace/pull/4) adds capture, annotation, copy, PNG export and optional Shelf storage. Enable the plugin and set a shortcut to get started. Rapid captures can occasionally time out.
- **Dynamic Island** supports two readings per side. Click a row to inspect it, another to switch or the same row to close. Compact readings stay visible while details are open. Choose a battery dial or enable Yield to Menu Bar.
- **Appearance** now has separate font, width and spacing settings for each surface. Stacked selectors share space evenly where possible. On macOS 26 and later, adjust opacity and frost independently for each background. The Dock icon can follow the Settings window.
- **CPU** offers sensor average, hottest sensor, 30-second average and AirPort readings, plus a temperature trend and system thermal state. Battery temperature stays in Battery.

与每日版 30 使用相同的产品代码，保留已选更新通道。Daily 30 users keep the same product code and their selected update channel.

## 0.1.6 (8) Daily · 每日版 · 30

- Menu Bar and Dynamic Island now share aligned settings. Stacked selectors split available space evenly, with extra room for long labels. Item Style uses a consistent selector width.
- Typeface, weight, alignment and speed controls share both edges. Slider tracks, values and reset arrows line up. Reset one spacing value at a time or use the arrow beside total width to fit the menu bar.
- 菜单栏和灵动岛的合排选择框优先等宽，长选项按需要加宽。单项样式中的下拉框统一宽度。
- 字体、字重、对齐与网速宽度的分段按钮左右对齐。滑块、数值和还原箭头各自成列。间距可逐行还原，菜单栏总宽度旁的箭头可收至最紧凑。

## 0.1.6 (7) Daily · 每日版 · 29

- **Font & Display** is available separately for the menu bar and [Dynamic Island](doc/GETTING_STARTED.md#compact). Fit the island to its contents, link the two widths or set each side separately.
- Pop-up buttons center their selected text. Stacked rows share column positions even when only one side needs units.
- Opening details keeps the collapsed island visible. Click another reading to switch or the same row to dismiss. Hover expansion pauses until the panel closes.
- [CPU](doc/GETTING_STARTED.md#cpu) offers three CPU readings and the AirPort temperature. Battery temperature stays in Battery. Existing CPU panels set to Battery return to the CPU sensor average.
- **字体与显示**可在菜单栏和[灵动岛](doc/GETTING_STARTED-zh.md#compact)分别设置。灵动岛可按内容收紧、左右等宽或分开调节。
- 下拉选择框内的文字居中。上下合排中只有一侧需要单位时，两组的同名列仍对齐。
- 打开详情时保留收起的灵动岛。点另一行可切换详情，再点同一行关闭。关闭详情后恢复中央悬停展开。
- [CPU 详情](doc/GETTING_STARTED-zh.md#cpu)保留三种 CPU 读数及 AirPort 附近温度。电池温度在电池详情查看。旧版在 CPU 中选过电池温度的用户，升级后恢复为 CPU 测点均温。

## 0.1.6 (6) Daily · 每日版 · 28

- **Dynamic Island** uses the same Display & Order, Stacked Pairs and Item Style editors as the menu bar. Preview at 1× or 2×, hide individual rows, reorder them or swap sides.
- [Island readings](doc/GETTING_STARTED.md#compact) stay visible and highlight on hover. Click a row to open its details. Turn on **Yield to Menu Bar** to hide the readings on approach and pass clicks through. Hovering over the center still expands the island and clicking it pins it.
- The [CPU panel](doc/GETTING_STARTED.md#cpu) offers five temperature sources, a separate system thermal state and a 60-second graph of usage or temperature. The panel remembers both choices.
- **灵动岛设置**沿用菜单栏的「显示与排序」「上下合排」「单项样式」。支持 1× 和 2× 预览、逐行勾选、排序和互换左右。取消勾选会保留样式。
- [收起的灵动岛](doc/GETTING_STARTED-zh.md#compact)默认保持显示，指向某行时轻微高亮，单击直达详情。开启「避让菜单栏」才会靠近隐藏、点击透传。中央悬停展开、单击固定不变。
- [CPU 详情](doc/GETTING_STARTED-zh.md#cpu)可选五种温度来源，单独显示系统热状态。最近 60 秒图可切换使用率或温度，来源和图表选择都会保存。

## 0.1.6 (5) Daily · 每日版 · 27

- [Quick Capture](doc/GETTING_STARTED.md#capture) by [RexYoung000](https://github.com/RexYoung000) ([PR #4](https://github.com/ssdiwu/BarSpace/pull/4)) is bundled under Native contributions. Set a shortcut to capture and annotate a window or area, copy it, save a PNG or add it to the Shelf. The plugin is off by default with no assigned shortcut. Rapid captures can occasionally time out.
- [Collapsed island](doc/GETTING_STARTED.md#compact) rows can follow the menu bar or use independent marks and units, including the battery power icon and double ring. Each side still holds up to two readings.
- 「原生贡献插件」随包提供 [RexYoung000](https://github.com/RexYoung000) 贡献的[快速截图](doc/GETTING_STARTED-zh.md#capture)（[PR #4](https://github.com/ssdiwu/BarSpace/pull/4)）。默认关闭，无预设快捷键。可截取窗口或区域、标注、复制、另存 PNG 或加入存放栏。短时间密集截图偶尔会超时。
- [收起的灵动岛](doc/GETTING_STARTED-zh.md#compact)每侧仍最多两项。标识可跟随菜单栏，也可独立选双环、供电图标等，支持仅图标和独立单位，不改菜单栏。

## 0.1.6 (4) Daily · 每日版

- On notched displays the upper corners curve outward when the island is showing readings. Each side now holds up to two readings. The preview matches the compact window. The center trigger stays in place.

修复灵动岛收起显示读数时左右上角呈直角的问题。刘海屏的实际窗口和设置预览使用同一条外弯弧线。每侧最多显示两个读数，左右各自设置，中央触发区不变。

## 0.1.6 (3) Daily · 每日版

- Display up to three readings on each side of the collapsed Dynamic Island. Keep a single reading or leave either side blank.
- The optional Dock icon appears while Settings is open, including when minimized. Closing Settings leaves BarSpace running in the menu bar.
- Settings no longer offers a shortcut back to the originating popover. Navigation inside Settings is unchanged.

收起的灵动岛每侧可留空或选 1 至 3 个读数。程序坞选项开启后，图标随设置窗口出现，最小化时保留，关窗后隐藏。移除设置右上角的「回到电池」等跨窗口按钮，设置页内的返回仍可用。

## 0.1.6 (2) Daily · 每日版

- The menu bar panel and expanded Dynamic Island have separate opacity and frost controls on macOS 26 and later. Choose Clear & frosted to remove the glass layer while keeping a blurred background.

macOS 26 及以上可在「设置 → 通用 → 背景」分别调节菜单栏弹窗和展开灵动岛的不透明度与磨砂度。选择「通透磨砂」即可将玻璃底色降至 0%，同时保留最高磨砂度。文字、图表和按钮不受背景模糊影响。

## 0.1.6 Stable · 稳定版

### 相对 0.1.5 稳定版的变化

- **灵动岛**　修复「最近复制」和「存放栏」上下滚动时带动下方窗口、回滚卡住和切换分组后惯性串到另一列表的问题。macOS 26 及以上可将面板和展开灵动岛的背景不透明度设为 30% 至 100%。
- **电池**　满电后持续接电，100% 和 99% 都保留闪电。到 98% 或以下且确认耗电才显示下行箭头。功率和曲线保留实时读数。
- **剪贴板**　支持从最近复制重新固定原文件夹。临时文字或图片文件缺失时，重新加入相同内容可修复条目。清空记录或停止记录后，更新前会等已取消的读取任务清理完毕。
- **监测与插件**　减少菜单栏、趋势图和网络采样的重复计算，修正部分时区的 7 天及 30 天用量统计。改进组合字符兼容性和插件库保存校验。手动回退前请阅读[兼容说明](doc/PLUGIN_DEVELOPMENT-zh.md#metadata-compatibility)。
- 项目采用[栏间源码许可 1.1](LICENSE)，保留个人非商业使用及分发限制，加入第 1.1 条列明的排除对象。

### Changes since 0.1.5 Stable

- Fixed scroll-through, stalled reverse scrolling and momentum crossing tabs in the expanded island. Panel and island backgrounds support 30% to 100% opacity on macOS 26 and later.
- The battery bolt stays visible at 100% and 99% after a full charge while plugged in. At 98% or below, confirmed battery draw can show the down arrow. Live wattage and charts retain their actual values.
- Re-pin original folders from Recent, repair missing temporary text or image files by adding the same content, and finish cleaning up cancelled reads before an update.
- Reduced repeated chart and network work, corrected 7-day and 30-day totals in affected time zones, and improved Unicode support and library validation for plugins. See [plugin compatibility](doc/PLUGIN_DEVELOPMENT.md#metadata-compatibility) before downgrading.
- [BarSpace Source License 1.1](LICENSE) retains the personal noncommercial use and distribution terms and adds the exclusions in section 1.1.

## 0.1.5 (10) Daily · 每日版

- After the battery reaches 100%, the menu bar keeps the bolt at 99% on the same power connection. At 98% or below, a confirmed battery draw can show the down arrow again. Unplugging takes effect immediately. The power reading and chart still show actual changes.

满电后持续接电，100% 和回落到 99% 时都保留闪电。降到 98% 或以下且确认电池仍在供电时，再显示下行箭头。拔线立即切换，电池功率和曲线继续显示实际变化。

## 0.1.5 (9) Daily · 每日版

- Fixed wheel and trackpad scrolling in the expanded island. The visible list now handles both directions and momentum, including when a gesture reaches the edge. The glass appearance and opacity setting are preserved.

修复灵动岛「最近复制」和「存放栏」滚动时带动下方窗口，或向下能滚、往回滚却停住的问题。列表接住滚轮、触控板手势和惯性，滚到两端也留在列表内。保留玻璃外观和原来的不透明度设置。

## 0.1.5 (8) Daily · 每日版

- Menu bar charts and panel trends retain only the series they display, reducing extra copies as new readings arrive. Oversized sample buffers can shrink again after a burst. The sampling rate, chart time span and gaps for missing readings stay the same.

菜单栏小图和面板趋势图只保留各自显示的曲线，减少读数刷新时的数据复制。短时间内采样密集时扩大的缓冲区，恢复常规采样后可缩小。采样频率、图表时间范围和缺测时的断线显示不变。

## 0.1.5 (7) Daily · 每日版

- Background traffic counting skips sorting names that are only used for display. Trend charts and battery accessibility descriptions reuse calculations during each refresh. Sampling intervals are unchanged.
- Before replacing the saved plugin library, BarSpace now checks each entry and rejects duplicate identifiers. If validation fails, the previous file stays intact.

仅在后台统计流量时，栏间会跳过用于界面展示的网卡名称排序。趋势图和电池输入功率的辅助功能描述会复用同一次刷新中的计算结果，采样频率不变。保存插件库前会逐项校验并检查重复标识，校验失败时保留原文件。

## 0.1.5 (6) Daily · 每日版

- If you clear Recents or stop recording while text or a PNG is being read, temporary files from the cancelled read could carry over to the next version. Starting with this build, BarSpace waits for those reads to finish before handing off to an update. If installation is briefly unavailable, try again after cleanup.

读取文字或 PNG 图片时，如果你清空「最近复制」或停止记录，随即更新应用，已取消的内容可能以临时文件的形式留到新版。从本版开始，栏间会等这些读取任务收尾后再交接。若安装暂时不可用，稍后重试即可。

## 0.1.5 (5) Daily · 每日版

- The compact island sets up pointer tracking as soon as its view is created. Scrolling Recents or the Shelf checks the current group without rebuilding the list for every wheel event.
- Menu updates reuse more of the work needed to compare readings and prepare accessibility descriptions. Changing metric settings and reordering menu items also require fewer intermediate collections. Sampling intervals are unchanged.

灵动岛创建时就准备好悬停区域。滚动「最近复制」或「存放栏」时仍会核对当前分组，省去每次重建列表的开销。菜单栏刷新、辅助功能描述、监测项开关和排序也减少了重复计算，采样间隔不变。

## 0.1.5 (4) Daily · 每日版

- A valid name, author or keyword can now use up to 40 characters even when its UTF-8 representation exceeds 160 bytes. The manifest is still limited to 4,096 bytes. Read the [compatibility note](doc/PLUGIN_DEVELOPMENT.md#metadata-compatibility) before switching to an older build.
- The 7-day and 30-day usage reports include the full first local day when midnight is skipped or repeated. The rolling 24-hour window is unchanged.

名称、作者或单个关键词不超过 40 个字符时，不再因其 UTF-8 编码超过 160 字节而误拒。清单仍限 4096 字节。手动换回旧版前请看[兼容说明](doc/PLUGIN_DEVELOPMENT-zh.md#metadata-compatibility)。修正部分时区在午夜切换夏令时导致 7 天、30 天用量漏算首小时的问题，滚动 24 小时的口径保持不变。

## 0.1.5 (3) Daily · 每日版

- Pin a folder again from Recents without copying its contents. If another folder replaces the original at the same path, BarSpace will not silently pin the replacement.
- If a temporary text or image file is missing, adding the same content again repairs the existing entry and keeps its group memberships.

文件夹取消固定后，可从「最近复制」重新固定。仍然只保留引用，同一路径换了文件夹不会自动改指新对象。文字或图片的临时文件丢失后，重新加入相同内容可以修复原条目，保留已有分组。

## 0.1.5 (2) Daily · 每日版

- Scroll Recents or the Shelf with the pointer over a row, a button or the group header. The island routes the wheel event to the visible list without taking keyboard focus.
- On macOS 26 or later, set panel and expanded island glass opacity from 30% to 100%. The setting leaves text, icons and charts unchanged.
- Reduce repeated work when updating graphs, preparing the battery panel and checking network interfaces. Community plugin manifests must use UTF-8.

灵动岛收到滚轮事件时，按指针位置滚动「最近复制」或「存放栏」当前列表。macOS 26 及以上的面板和展开灵动岛支持 30% 至 100% 的玻璃不透明度，前景文字、图标和图表保持不变。减少曲线刷新、电池面板准备和网卡采样时的重复工作。社区插件清单按 UTF-8 校验。

## 0.1.5 Stable · 稳定版

- Choose manual clipboard capture or opt in to recent history. Pin items without removing them from Recents.
- Use native glass on macOS 26 and later, adjust panel opacity and tune the fade below the notch.
- Battery details draw in layers to reduce temporary memory use. Monitoring intervals are unchanged.
- Choose Stable or Daily in About. Compatible in-app updates keep temporary clipboard items and Keep Awake sessions.

剪贴板支持手动暂存和自选的自动记录，固定后仍保留最近复制。macOS 26 起可调节原生玻璃背景和刘海渐变。电池详情分层绘制，保留原有监测频率。关于页可选择更新通道。支持接续的版本通过应用内更新保留暂存和防休眠。

## 0.1.4 (8) Daily · 每日版

- Battery details release temporary drawing buffers between layers and reuse text and icon measurements. This reduces memory use when opening the panel on supported Macs.
- The compact island loads its expanded view on demand. The menu bar reuses text measurements and icons. Sampling intervals remain unchanged.

电池详情分层绘制，及时释放临时绘图内存，复用文字与图标。刘海屏按需加载灵动岛展开内容。菜单栏复用文字排版和图标，监测频率不变。

## 0.1.4 (7) Daily · 每日版

- The native battery panel skips redundant redraws and tracks continuous pointer movement only over the power chart. Sampling frequency and precision are unchanged.
- Power labels keep their units visible. Buttons clear their hover highlight when the layout changes.

原生电池详情减少重复绘制，仅在功率曲线区域连续跟踪鼠标。修复功率单位显示不全、布局变化后按钮悬停高亮残留的问题。保留原有监测频率和读数精度。

## 0.1.4 (6) Daily · 每日版

- On notched displays with macOS 26 or later, choose a fade depth of 3, 4, 5 or 6 pt in Dynamic Island settings. The default is 3 pt.
- The battery panel uses a lighter native view on supported systems. It keeps the existing sampling interval and updates the cursor independently of the chart.

在 macOS 26 及以上的刘海屏上，可在「设置 → 灵动岛 → 展开内容」调节刘海渐变。默认 3 pt 更浅，6 pt 更柔和。优化电池详情的内存占用、曲线刷新和悬停反馈，保留采样间隔和读数精度。

## 0.1.4 (5) Daily · 每日版

- On macOS 26 and later, the expanded island curves outward at the top and blends the camera area into the glass below.
- Panels avoid repeated layout on first open. Trend charts reuse the plotted line while the pointer moves. Charge limit controls skip unnecessary refreshes. Sampling intervals and precision stay the same.

macOS 26 起，刘海屏展开灵动岛时，上沿向外弯曲，主体加宽，标题栏从刘海下缘淡入玻璃，阴影在指标卡片上方结束。减少面板首开的重复布局、移动游标时的曲线重绘和充电上限控件的不必要刷新，保留原有监测间隔与精度。

## 0.1.4 (4) Daily · 每日版

- Panels draw trend lines at the display scale and reuse a standard glass surface clipped to the menu pointer. App icons load on demand. This reduces panel memory use without changing the sampling interval.
- From Daily (3), use Install and Relaunch to transfer temporary clipboard items and Keep Awake. A normal quit clears temporary items.

趋势图按屏幕倍率绘制，菜单栏面板以标准玻璃裁出箭尖，应用图标按需加载。降低开窗峰值和关闭后的内存占用，保留原采样间隔。从每日版 (3) 升级请使用应用内的「安装并重启应用」，普通退出仍会清空暂存。

## 0.1.4 (3) Daily · 每日版

- On macOS 26 and later, the expanded Dynamic Island shares the menu panel’s native Regular glass and opacity setting.
- In-app restarts from this build can transfer clipboard history, pins, file backups and Keep Awake to the next compatible build. Timers keep their original end time. Quitting still clears temporary items.
- Daily (2) needs one last manual preparation before upgrading. Retrieve important items and end Keep Awake first.

macOS 26 起，展开灵动岛与面板共用原生玻璃和不透明度设置。从本版开始，后续应用内安装并重启会接续剪贴板和防休眠。限时防休眠保留原截止时间。普通退出仍会清空暂存。首次从每日版 (2) 升级时，请先取回重要内容并结束防休眠。

## 0.1.4 (2) Daily · 每日版 · 2026-12-29

- Opt in to recent clipboard history or keep manual capture. Scroll vertically and pin an item without removing it from Recents. Quitting or disabling Clipboard clears temporary items, including pins.
- On macOS 26 and later, adjust native Regular glass in Settings → General. The charging limit now uses separate buttons.
- Select Stable or Daily in About. Global build 6 follows Stable build 5. The first Daily requires manual installation.
- The [native screenshot output API](App/Shelf/ScreenshotOutput.swift) accepts finished PNGs. Capture and annotation tools are not included.

可选自动记录剪贴板，纵向查看，固定后在最近复制与存放栏都能找到。退出或停用时清空所有暂存，包括固定项。macOS 26 起可调原生玻璃背景，充电上限改用分段按钮。「关于」可选择更新通道。首次试用每日版需手动安装。为[截图插件](doc/PLUGINS.md#截图插件交付成图)提供成图接口，未内置截图和标注工具。

## 0.1.4 (5) · 2026-12-29

- 关闭或最小化设置后，菜单栏预览停止绘制，监测继续刷新。[#1](https://github.com/ssdiwu/BarSpace/issues/1)
- 在插件页搜「网速」「剪贴板」「防休眠」就能找到对应插件。原有筛选条件仍然生效。「待处理」为空时，提示在筛选栏下方居中。[#2](https://github.com/ssdiwu/BarSpace/issues/2)
- 可以导入本地 JavaScript 插件，在菜单栏显示一行文字。试试[世界时钟](doc/PLUGIN_DEVELOPMENT-zh.md)。
- 系统报告正在充电时，短暂的电流反向不再让菜单栏闪电来回切换。

Closing or minimizing Settings stops rendering the preview while monitoring continues. Plugin search understands “network speed”, “clipboard” and “keep awake” and respects the current filter. Empty results are centered below the filters. Install local JavaScript menu bar plugins starting with [World Clock](doc/PLUGIN_DEVELOPMENT.md). Brief current reversals no longer make the charging icon flicker while macOS reports charging.

## 0.1.3 (4) · 2026-12-28

栏间换上了「拼图猫」图标。一只抱着蓝色拼图的小黑猫，代表每个人都能按自己的习惯组合插件。这次只更换应用图标，功能和设置不变。

Meet Puzzle Cat, the new BarSpace app icon. The blue puzzle piece represents the plugins you can combine to suit your workflow. This update changes only the icon. Features and settings stay the same.

## 0.1.2 (3) · 2026-12-28

- 擦拭模式下，长按 Esc 的退出进度条改用连续匀速动画。倒计时变化不重新起步，提前松开立即归零。仍需连续长按 3 秒才会提前退出。
- 0.1.1 用户可在「设置 → 关于」检查更新。0.1.0 用户仍需手动升级一次。

- Cleaning Mode now animates the Esc hold indicator continuously across countdown ticks. Releasing early clears the bar. Hold Esc for three seconds to exit.
- Check for updates from Settings → About in 0.1.1. If you use 0.1.0, install this release manually once.

## 0.1.1 (2) · 2026-12-28

- 在菜单栏右键菜单和「设置 → 关于」检查更新。默认每天检查一次，用户确认后才下载安装。0.1.0 用户需手动升级一次。
- 安装前检查暂存内容与运行中的任务。关于页加入作者 507 的 GitHub 和小红书主页，技术参考移至文档。

- Check for signed updates from the menu bar or Settings → About. Daily checks are optional. Users on 0.1.0 need one manual upgrade.
- Check active tasks and the shelf before restarting. About now links to the author on GitHub and RedNote. Technical references stay in the docs.

## 0.1.0 (1) · Source preview

**首版历史范围**　主动放电、循环充放电、硬件写入、风扇和校准、第三方插件安装或市场、未经选择的后台剪贴板记录、自动更新服务均不进入首版。之后加入的功能请查对应版本记录。

The system app name is 栏间. Its optional background helper is 栏间网络统计. The project name and development build path remain BarSpace.

BarSpace brings five system monitors to the macOS menu bar. Stack two readings in a column and open each panel independently. The island adds a clipboard shelf and shortcuts to optional tools.

- CPU, memory, disk, network and battery readings, including a one-minute power chart.
- View upload and download totals for today, the last 24 hours, 7 days or 30 days. Physical links count once without adding VPN tunnel counters. Hourly and daily summaries stay on your Mac.
- Network settings offer an optional per-user background service. Quitting ends Keep Awake. Turning off background tracking or disabling Network removes the service.
- Optional Clipboard Shelf, WeChat Copy, Cleaning Mode and Sleep Mode, built into the app at compile time.
- English and Simplified Chinese interfaces, a native AppKit icon and local tests.
- Personal noncommercial use and community contributions under the [source license](LICENSE). The preview contains no installer or signed binaries.

See [Build and test notes](doc/DEVELOPMENT.md) before running a second copy. Sleep Mode does not guarantee closed-lid operation.

## 0.1.0 (1) · 源码预览

系统应用名称统一为「栏间」，可选的后台程序名为「栏间网络统计」。项目和开发构建路径保留 BarSpace。

- 菜单栏支持五项系统监测，两项可上下合排，分别点击打开各自面板。电池详情可查看最近一分钟的功率。
- 网络详情可看今天、滚动 24 小时、7 天和 30 天的收发用量，按小时或按天查看。按承载网卡计量，VPN 隧道不另加。历史只在本机保存。
- 在网络设置中可选退出后继续统计。当前用户的后台服务只记录流量，退出仍结束防休眠。关闭开关或停用网络即可移除服务。
- 灵动岛提供读数与工具入口。复制存放栏、微信复制、擦拭模式和睡眠模式随包编译，可单独停用。
- 提供简体中文与英文界面、栏猫图标绘制源、构建脚本和本地测试。主程序与分享扩展均包含许可和第三方声明。
- 仅提供源码。个人非商业使用、协作和再分发边界见[源码许可](LICENSE)。可按[开发手册](doc/DEVELOPMENT.md)自行编译。

此版本不提供合盖保护。微信复制需要有效的签名共享容器。擦拭模式依赖用户明确授予的系统权限。
