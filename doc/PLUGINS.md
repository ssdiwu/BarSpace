# 插件开发与原生功能接入

**给菜单栏增加文字读数**　用[世界时钟入门](PLUGIN_DEVELOPMENT-zh.md)或 [English guide](PLUGIN_DEVELOPMENT.md)，直接从[示例](../Examples/WorldClock)制作独立插件。试验版支持从文件夹安装，只执行确认时读取的副本。没有运行时下载或在线市场。

**给栏间贡献原生功能**　下面的流程适用于需要新系统指标、特殊交互或系统权限的原生实现。提出需求时说明用户场景、数据来源、展示位置、权限及停用后要结束的工作。

## 随应用编译的功能

栏间只内置 CPU、内存、磁盘、网络和电池五项监测。擦拭模式、微信复制、剪贴板、睡眠模式和接口与线材由作者作为可选官方插件提供。快速截图随包编译，单列在「原生贡献插件」，无需从文件夹安装。用户可分别停用这些工具。商店包要按能力和授权决定包含哪些插件。[插件清单](../Modules/Sources/BarSpaceCore/Plugins.swift)统一登记能力和入口，[插件页](../App/Settings/PluginSettings.swift)展示启停、显示位置和设置。管理体验与声明方式参考 [Magpie](SOURCES_AND_DISTRIBUTION.md)。本地社区插件使用独立的注册表和执行器，不加入原生枚举。微信有单独的系统分享扩展进程，由 macOS 按需启动。

社区插件提案先按[贡献规范](../CONTRIBUTING.md)说明免费使用、代码来源、随收费宿主分发的授权与权限范围。独立插件本地使用无需提交 PR。

## 来源、功能和开关

`PluginOrigin` 区分系统监测、作者的官方插件和原生贡献插件。`PluginKind` 区分读数、工具动作、分享。来源决定管理页分组，功能类别决定如何接入。初次使用时前三个官方工具可用，睡眠模式与接口与线材默认停用。升级保留用户原有选择。停用与隐藏分开，启用手动工具不会自动开始执行。

## 三个容易混淆的概念

- **入口** `PluginSurface` 表示实际发生动作的界面或系统事件。例如灵动岛内的按钮和拖入文件是两个不同入口。
- **动作** `PluginAction` 表示该入口能触发什么。例如点「加入存放栏」接收当前复制内容，文件拖入则在松开时接收。擦拭入口只能打开时长选择。
- **位置开关** `Location` 决定哪些入口一起显示或隐藏。两个灵动岛入口共用一个开关。新增入口不一定需要新增开关。所有枚举的存储标识与显示名称分开。

`PluginEntry` 把三者关联。没有位置开关的入口仍需检查插件启用状态。设置管理是例外，停用的插件仍能在管理界面中重新启用。系统分享另由 macOS 管理是否列出，停用本地插件会拒收请求，不能代改系统的列表。

## 当前入口

| 插件 | 入口与动作 | 运行条件和停用结果 |
| --- | --- | --- |
| CPU、内存、磁盘、网络、电池 | `menu`、`overview`、`island`、`contextMenu` 打开同一详情。前 3 个位置可以分别隐藏。 | 共用采样。隐藏一处不重置累计量。停用后移除实时曲线、快照并停止采样。[已记录的网络用量](../spec/PRODUCT.md#network-usage)单独保留。电池还要停止健康报告任务，保留系统当前上限。 |
| 擦拭模式 | `shortcuts`、`island`、`menu`、`contextMenu` 发出 `chooseDuration`。右键与快捷操作共用展示开关。 | 依赖辅助功能、输入监控及安全输入状态。必须再次明确选择时长才能开始。停用撤掉权限拖动条并终止会话。 |
| 微信复制 | `sharing` 接收当前分享，`island` 只允许反馈结果。 | 依赖系统扩展和同团队应用组。扩展接收和发布时复查共享选项。停用不清除已发布包。 |
| 剪贴板 | 灵动岛手动加入或拖入文件，面板与插件页共用最近复制和存放栏。 | 首次明确同意后才记录新内容，独立开关可暂停。隐藏保留，停用或普通退出清理临时目录，应用内更新重启时可交接。 |
| 快速截图 | 用户自定的全局快捷键，插件页管理。 | 默认关闭，无预设快捷键，首次主动触发时按需请求屏幕录制，停用释放快捷键和会话。 |
| 睡眠模式 | `island` 按当前选择开始或停止，`menu`、`shortcuts` 和 `contextMenu` 打开详情。常驻入口初始隐藏。 | 依赖系统防空闲请求，开关编辑不执行。时长草稿共享，启动前统一验证。隐藏不断会话，手动停止、到期、停用和退出均释放。释放未获确认时保留重试。 |
| [接口与线材](GETTING_STARTED-zh.md#cables) | 菜单栏、面板快捷工具、右键及展开的灵动岛打开同一详情。 | 默认关闭。详情和可选接入提示共用只读监听，睡眠或停用时释放。无提示时关面板停止。 |
| 官方插件的管理链接 | `generalSettings` 进入设置。可从插件列表重新定位。 | 只导航，不能触发读取剪贴板、接收分享、调整上限或全局屏蔽。 |

## 增加下一项功能

1. 在 [Plugins.swift](../Modules/Sources/BarSpaceCore/Plugins.swift) 新增稳定的 `PluginID`，在 `PluginCatalog.definition` 注册清单。先按产品规格核对来源，再明确功能类别、图标、双语名称和说明、读数、入口、默认隐藏位置、权限依赖。新增动作或入口时扩展相应枚举，保持注册表的穷举检查。不要用显示字符串充当标识。
2. 在 [Preferences.swift](../Modules/Sources/BarSpaceCore/Preferences.swift) 核对偏好归一化和 `action(_:at:)`、`tools(at:)`。新位置有独立的用户选择才增加 `Location`。为缺字段的旧配置补默认值，保留停用、排序和隐藏选择。损坏的配置不能静默重置。
3. 沿 [AppModel](../App/Host/AppModel.swift) 和 [AppDelegate](../App/Host/AppDelegate.swift) 接上宿主路由。对新入口同时写明“谁消费这个动作”和“不可用时怎样拒绝”。从入口显示到真正执行间可能发生停用，执行前再核对。设置导航和功能执行分开。声明权限只描述依赖，实际检查仍在相应驱动完成。
4. 指标由 [SystemSampler](../Modules/Sources/BarSpaceSystem/SystemSampler.swift) 串行采集并发布，明确单位、未知值、零值、间隔、断点和休眠处理。涉及菜单栏时同步核对 [字段和布局](../Modules/Sources/BarSpaceCore/MenuModels.swift)、[几何](../Modules/Sources/BarSpaceCore/Geometry.swift)、[绘制](../App/Menu/MenuDrawing.swift) 与详情。工具使用独立状态，写清关闭入口、停用、退出、失败和恢复各自如何释放资源。
5. 接入实际显示处。右键和面板快捷工具走已声明路由。灵动岛的悬停和拖放由 [IslandController](../App/Island/IslandController.swift) 管理，页面内容由 [IslandView](../App/Island/IslandView.swift) 生成。需要专有控件时在 [插件设置](../App/Settings/PluginSettings.swift) 与适用面板加入对应视图。新增声明本身不会自动产生新控件或系统权限。
6. 语言键在 [Resources](../Modules/Sources/BarSpaceCore/Resources) 的 `zh-Hans.lproj` 与 `en.lproj` 成对新增，代码用 [L10n](../Modules/Sources/BarSpaceCore/L10n.swift) 的 `text` 或 `format`。资源文件名对应键前缀。应用和扩展的展示名另见各自的 `InfoPlist.strings`。具体检查命令见[开发手册](DEVELOPMENT.md)。
7. 补[产品行为](../spec/PRODUCT.md)、[验收路径](../spec/ACCEPTANCE.md)、[参考来源](SOURCES_AND_DISTRIBUTION.md)和[验证记录](VERIFICATION.md)。用实际消费者验证开关、路由、失败提示、资源释放和恢复，单测清单完整不等于系统端已获权限。

## 网络用量

详情和插件设置复用 [NetworkUsageView](../App/Interface/NetworkUsageView.swift)。后台统计由网络设置单独登记。隐藏不影响登记，停用网络时先注销，重新启用不主动登记。时段保存在宿主偏好，停用后仍能查看与清除历史。实时布局可用的累计读数仍按本次启用计，与时段汇总分开。仅显示器休眠时保留网络单独采样，其他暂停原因优先。数据目录和保存时机见[工程边界](ARCHITECTURE.md#本地数据)。

## 睡眠模式示例

[模式与时长](../Modules/Sources/BarSpaceCore/AwakeMode.swift)是下次启动的选择。[AppModel](../App/Host/AppModel.swift) 把面板、设置和灵动岛的草稿与开始条件统一。修改自定输入不写入数字前缀，确定或启动才提交。非法时长必须纠正，不能变成无限期。运行与否由[会话控制器](../App/Awake/AwakeController.swift) 和 [IOKit 适配](../Modules/Sources/BarSpaceSystem/AwakePower.swift)核实。系统不接受或不能确认时显示原因。应用启动不读取上一个运行状态。

[会话测试](../Verification/NativeTests/AwakeControllerTests.swift)覆盖跨入口、释放重试和时限。公开请求用于阻止空闲睡眠。[合盖实验](VERIFICATION.md#lid-open-6)只在本机开盖测试，写入程序与应用隔离。合盖持续运行是独立验收项。

## 存放栏示例

使用 [ShelfStore](../App/Shelf/ShelfStore.swift) 管理条目，[ShelfView](../App/Shelf/ShelfView.swift) 被灵动岛、工具面板和插件设置复用。用户收下、复制回去和外部拖放是三个独立事件。清单对照 [LayoutTests](../Modules/Tests/BarSpaceTests/LayoutTests.swift)，跨入口与停用对照 [HostLifecycleTests](../Verification/NativeTests/HostLifecycleTests.swift)，数据和拖放写出对照 [ShelfStoreTests](../Verification/NativeTests/ShelfStoreTests.swift)。测试使用命名剪贴板和自制文件，手动触发的真实操作另记。

## 截图插件交付成图

**接入状态**　[快速截图与标注](https://github.com/ssdiwu/BarSpace/pull/4)由 [RexYoung000](https://github.com/RexYoung000) 贡献，默认关闭，无预设快捷键。[图标收纳提案](https://github.com/ssdiwu/BarSpace/issues/5)仍在讨论。

适用于随应用编译的 Swift 原生插件。截图开发者负责插件注册与设置、默认关闭、快捷键冲突、按需权限、框选、标注、不可逆打码、确认、取消及停用清理。宿主提供存放栏反馈和[成图接收接口](../App/Shelf/ScreenshotOutput.swift)。快捷键由用户设置，仅在启用时注册。不增加 JavaScript 权限、后台采屏或默认记录行为。

`hotKey` 是截图入口，没有对应的 `Location`。宿主在内存中用 `plugins[.screenshot]` 管理启停，在 v1 偏好文件中只用 `preferences.screenshotEnabled` 布尔值保存这个开关。构建 19 等兼容旧版能读取这种布局，正常修改其他偏好时保留该字段，不注册截图快捷键。

试用版的 `preferences.plugins` 中若有 `screenshot`，仅接受位置列表为空的合法记录。读取时不改文件，下次正常保存才迁移，迁移前构建 19 仍无法读取该文件。两种表示都缺失时默认关闭。两种表示并存、开关或插件记录重复、类型错误及未知插件属性会阻止正常写回。

插件通过构造参数接收 `any ScreenshotOutput`，由宿主在集成时注入 AppModel。请勿依赖 AppModel 本身或直接读写系统剪贴板、存放栏和灵动岛。先在后台扁平化标注并移除敏感元数据，得到用户最终确认的单张静态 PNG。宿主保留编码字节，不代为移除图层、校验打码效果或清理元数据。宿主另行注入只返回剪贴板变更编号的闭包。用户确认时（另存时以确认保存为准）同步记录编号，编码完成后复核。若已改变，保留较新的内容，跳过交付并提示。否则调用一次，按顺序等待每次调用结束。取消不调用，停用或关闭时取消进行中的任务。

```swift
let delivery = try await output.deliverScreenshot(
    png: finalPNG, saveToShelf: saveToShelf, submission: submission
)
let receipt = delivery.receipt
```

在关闭选区前构造 `ScreenshotSubmission`，保留确认时的剪贴板变更编号、存放栏状态版本和反馈标识。仅主动存放时附上选区位置。不要在编码完成后重新取值。旧接收方的默认实现转交 `publishScreenshot`，由插件提示。宿主返回 `feedbackHandled == true` 时不重复提示。下一次取屏前先调用 `dismissScreenshotFeedback()`。

`saveToShelf` 默认 false。只有用户明确选择「同时加入存放栏」时才传 true。自动记录按用户现有选择执行，调用不会改变偏好。所有成功返回都已经完成本机系统剪贴板复制。

| 返回 | 插件处理 |
| --- | --- |
| `.copied` | 只复制。 |
| `.recorded` | 同时加入最近复制。 |
| `.saved` | 已加入存放栏。已开启自动记录时两处共用一条。 |
| `.copiedWithWarning(let message)` | 简短显示暂存失败原因，不重复复制。 |
| 抛出异常 | 取消时不打扰。其他错误显示本地化原因，不自动重试，不覆盖较新的复制操作。 |

宿主不为此次保存挤掉旧条目。停用、暂存已满或超过本机上限时仍可复制。旧内容浏览和拖出不改系统剪贴板。接口测试见 [ShelfStoreTests](../Verification/NativeTests/ShelfStoreTests.swift)。请基于 [daily 分支](https://github.com/ssdiwu/BarSpace/tree/daily) 开发并向该分支提交 PR。已使用 [#3 临时定义](https://github.com/ssdiwu/BarSpace/issues/3#issuecomment-8173449266) 的贡献者请移除重复定义，直接引用仓库中的协议，测试替身仅用于测试。该接口只对原生协作代码开放，正式发行和权限审核独立进行。
