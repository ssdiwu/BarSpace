# 工程边界

## 软件更新

分发环境由 BarSpaceUpdateChannel 约束，安装包标识 BarSpaceBuildTrack 和 BarSpaceBuildIteration，用户选择保存在同一应用域 BarSpace.UpdateTrack。稳定版使用 Sparkle 默认通道，每日版额外允许 daily。稳定通道使用 GitHub Latest 上的签名清单。选择每日通道后，宿主从 GitHub 上 daily 分支的 updates/appcast.xml 获取独立签名清单，其中包含当前稳定版及其后的每日版。两个地址均固定，回环演练不会转向公网。检查原始和解析后的通道值，仅接受更大的十进制 CFBundleVersion。签名清单校验无到期豁免，版本文本只用于展示。

使用 Sparkle 明确重启安装时，旧进程在退出前两次检查活动、申请分享独占锁并暂停自动记录。对剪贴板只交接索引，复用临时目录和文件身份。短期加密索引与单次票据分开保存，同应用、路径、启动会话、目标构建或回退的原构建才可接管。接管先于旧目录清理。防休眠使用内嵌助手的独立短时进程，先验证系统断言再允许旧版退出，接手确认后撤离。普通流量统计进程不持有防休眠请求。普通退出、停用及取消保留各自的清理和授权规则。

更新会再次检查暂存和剪贴板占用，写回待保存偏好，校验并原子覆盖最近一次 Preferences-before-update.backup。备份范围仅限已有 Preferences.json。格式版本 1 的外层及 preferences 对象可保留未知字段，嵌套结构无法安全写回时停止，明确恢复会另存原件。通道选择、授权标记、网络用量、插件和临时内容各自独立，备份不复制这些文件。

宿主的 SoftwareUpdates 负责 Sparkle 生命周期、定期检查与提醒，设置和菜单共享同一实例。GitHub 版只接受固定地址、签名清单及匹配的应用标识和包。独立测试版本只接受回环地址。系统画像关闭。应用进入安装准备后，普通退出与更新重启都要检查现场。暂缓重启不代表已撤销安装。分享期间 TransferLease 持共享锁，更新独占该锁直到宿主退出。后台统计只在已启用且有授权时临时注销，落盘标记供取消或重启恢复。关闭、等待用户批准的服务不主动开启。

首版是本机个人使用的原生应用。优先 AppKit 的状态项、原生窗口管理和系统扩展，SwiftUI 实现内容。核心逻辑与系统适配分开，方便离线验证。没有服务端、账号、遥测或远程插件加载。

## 本地菜单栏插件

### 快速截图与存放栏

[截图控制器](../App/Screenshot/ScreenshotController.swift)负责全局快捷键、权限、选区和编码。确认时冻结剪贴板变更编号、存放栏状态版本、反馈标识和可选的选区位置，经[成图接口](PLUGINS.md#截图插件交付成图)交给 AppModel。ShelfStore 拒绝并发交付，后台校验 PNG，写入前复查取消、启用状态和剪贴板编号。写入后排除自身回录，主动存放与历史共用一条。清空历史或停止记录会使旧存放请求失效。原生截图能力不向 JavaScript 开放。

主动存放成功后，ShelfStore 同步交回实际条目，重复图片沿用原标识。IslandController 检查屏幕、入口和状态，再异步读取缩略图供 [ScreenshotFlight](../App/Island/ScreenshotFlight.swift) 使用。切换桌面时取消未确认操作，已确认的交付保留，旧反馈失效。更新等待截图和存放任务收尾，包括[兼容取屏](../App/Screenshot/ScreenshotFrameReader.swift)的启动结果、停止确认与已接收帧的转换。飞入不阻塞复制或更新。

### 本地脚本插件

[社区插件管理](../App/Community/CommunityPlugins.swift)与原生 PluginCatalog 分开。菜单栏与设置预览共用 BarDrawing 和 MenuGeometry，社区文字排在原生列之后。点击进入插件设置，查询对应 ID。隐藏只改变这一列的可见性。停用、卸载、睡眠或退出取消任务，恢复后只重启已启用项。跨分钟才返回的读数立即安排下一次刷新。

[文件读取](../App/Community/LocalPlugin.swift)只从所选目录读固定文件，拒绝链接和超限输入。确认前只检查声明，确认后才把同一份内容发给[执行器](../PluginRunner/main.swift)。成功后把脚本副本、清单、开关和显示偏好一并原子写入宿主应用支持目录的 LocalPlugins-v1.json。读取损坏时禁止覆盖。原生 Preferences.json 不变。隔离调试模式只保存在内存中。

[调用方](../App/Community/PluginRenderer.swift)核对执行器签名、标识与唯一沙盒权限。配置正式共享组的宿主还检查团队。每次只传入毫秒时间戳和脚本文本，独立 JavaScriptCore 上下文同步求值，只接受有界单行文字。没有原生对象桥接。超时或取消终止进程，不接收迟到结果。每分钟启动一次的成本及不同签名渠道仍需分开评价。接口见[插件开发](PLUGIN_DEVELOPMENT-zh.md)。

## 界面刷新边界

收起态用 [IslandGeometry](../Modules/Sources/BarSpaceCore/IslandGeometry.swift) 分开计算两侧内容和中央触发区。[两侧读数窗口](../App/Island/IslandController.swift)与[设置预览](../App/Settings/IslandPreview.swift)共用 [IslandWings](../App/Island/IslandView.swift) 和 [外弯轮廓](../App/Island/Shoulder.swift)。外弯只扩大绘制区域。默认按可见行定位高亮和详情，避让模式才在靠近时隐藏两侧并透传点击。中央悬停和单击独立处理。双侧无读数时仅显示中央触发区。旧版额外的第三项保留在偏好顶层，不参与当前布局。

[灵动岛设置](../App/Settings/IslandSettings.swift)与[菜单栏](../App/Settings/MenuSettings.swift)共用分段、预览标题和[选择器](../App/Settings/PairEditor.swift)。两个编辑位置及缩放分别保存于窗口会话。逐行隐藏在偏好顶层按位置和内容比对，读入时跳过不匹配的旧隐藏标记。交换左右时携带旧版回退槽。绘制层不接收点击，[行按钮](../App/Island/IslandWingButton.swift)覆盖对应侧列并按整行绘制命中底，悬停高亮单独内缩。

[样式和尺寸偏好](../Modules/Sources/BarSpaceCore/ReadingAppearance.swift)保存在顶层，菜单栏和灵动岛共用[字体计算](../App/Interface/ReadingFont.swift)和[编辑控件](../App/Settings/ReadingAppearanceSettings.swift)。菜单栏用实际字体度量文字并从原生按钮图像框推导锚点。岛按列重算可用宽度，保持中央区域不变。速率列变宽时复用原生按钮，按左右侧和行号识别重复点击。普通详情只收起岛并暂停悬停，擦拭和休眠仍可隐藏整岛。

[IslandContent](../Modules/Sources/BarSpaceCore/MenuModels.swift) 保留 plugin、field，新增 mark、iconOnly、unit，缺省分别为 nil、false、.compact。`marks(_:)` 合并 LineStyle 和 SingleStyle 的可选标识并去重。`resolvedMark(in:)` 优先取独立选择，未指定时按配对状态取合排行或单项标识。仅图标跟随到隐藏时改用该插件的默认行标识。双环共用单项表盘的外环、内环和环心，供电符号使用 menuSupply。灵动岛设置不改写菜单栏样式。

[设置窗口](../App/Settings/SettingsWindow.swift)根据程序坞偏好和窗口开闭状态请求宿主切换激活策略。最小化不等于关窗。设置内的返回只保存页内来源，关闭设置不重开原面板。

设置窗口关闭、主动隐藏或最小化时，设置根视图保留页面选择、查询、筛选、合排草稿、缩放及待确认的插件导入，暂停装载实时页面。恢复时直接读共享快照。详情面板关闭时仍释放内容。菜单栏继续接收相同频率的数据，按实际显示的文字、趋势、进度及供电符号判断是否换图，保留独立的辅助功能值和位置检查。插件执行器通过退出通知结束等待，超过原有时限仍拒收结果。

## 责任与数据流

1. [插件清单](../Modules/Sources/BarSpaceCore/Plugins.swift)为五个内置监测、可选官方插件和原生贡献插件声明身份、来源、功能类别、入口、动作、可见性开关、依赖、读数与默认值。宿主根据启用意图和运行状态决定能否执行。依赖缺失仅影响相关插件。详情见[插件接入](PLUGINS.md)。
2. 只有宿主维护布局和用户偏好。显示某项、停用插件、临时缺读数各自独立。读取时校验、归一化并处理历史缺字段。指标采集在 UI 主线程外运行，发布不可变快照。菜单栏、详情、灵动岛和预览共用快照，避免重复轮询。
3. 真实菜单栏用一个系统状态项内的分列布局。紧凑绘制、测宽、命中与锚点共享同一份几何数据。面板与灵动岛独立于设置窗口。每个入口沿同一套导航定位项目。
4. 原生充电上限由适配层读回系统。写入只能从用户提交的档位发起。以系统返回的实际值为准。无法读取上限时继续提供电池状态，不把缓存当成系统已生效值。
5. 微信使用独立系统分享扩展接收 NSItemProvider。只信任可访问的当前文件。先完成暂存和校验，再发布文件对象。主程序和扩展之间如何传递选项、保护临时包、失败反馈和测试约束以当前实现及决策记录为准。
6. 擦拭会话和常规状态采样隔离。事件过滤只在用户触发的有限时间内存在。控制器处理权限、到期、长按、系统通知、异常结束和幂等清理。单独测试会话状态，避免在普通验收中接管设备。
7. [ShelfStore](../App/Shelf/ShelfStore.swift) 由宿主持有，设置、面板和灵动岛共用。首次选择写入偏好，重启自动记录还要有单独的本机同意标记。显式开启后只检查变更编号，在后台按编号读取、校验、去重，失败保留原列表。手动拖入只读拖放板。隐藏保留，暂停或睡眠停止采集，恢复从新编号开始。
8. [L10n](../Modules/Sources/BarSpaceCore/L10n.swift) 从 Swift 包的分表资源读取简体中文和英文。宿主和扩展分别携带一份同源资源。系统显示名来自各自的 `InfoPlist.strings`。偏好值、文件路径、系统键和程序标识独立于这些文案。
9. [睡眠模式](../App/Awake/AwakeController.swift)由宿主持有，独立于采样。屏幕休眠、整机睡眠及登录会话切换分别记录暂停原因，全部解除后才恢复界面。防空闲请求仍按连续时钟和系统超时结束，初次确认失败且回滚失败时也会重试。重启不恢复运行态。只在用户明确点击「立即熄屏」时请求系统关闭显示器。
10. [系统适配](../Modules/Sources/BarSpaceSystem/AwakePower.swift)只读取系统最近报告的合盖策略。单独的开盖实验没有加入产品和常规测试，详见[合盖条件](VERIFICATION.md#lid-open-6)。

## 安装边界

开发构建只落在项目控制的目录。本机已有 Xcode，优先不引入第三方构建工具。开发测试不申请新的证书、开发者账号或 App Group。更新演练采用独立标识、存储和本机回环地址。原生分享、系统登录项和敏感权限分别验证，不能用一个开关代替全部授权。

## 一次用户操作经过哪里

| 操作 | 入口 | 后续行为 |
| --- | --- | --- |
| 点击读数 | `StatusController` 或 `MenuPreview` | `MenuGeometry` 划分列和半行。宿主按 `PanelRoute` 进入同一详情，位置跟随点击来源。 |
| 点击收起灵动岛的读数 | 两侧可见行 | 由对应监测项目打开详情，不经过中央展开操作。开启「避让菜单栏」时不接管点击。 |
| 停用插件 | `AppModel.change` | 先核对业务设置，再发布布局变更。先串行执行停用，新的采样要等待旧状态清理。只取消一个位置时不会重启采样。 |
| 修改上限 | `ChargeLimitView`、`NativeBatteryView` | `ChargeDraft` 管理手势。一次提交交给 `ChargeTransaction`，检查支持档位、原值、取消，再由本机适配读取并核对。 |
| 复制聊天包 | `ShareViewController` | `ShareImport` 为每个提供者选一份原件，`TransferStore` 管理临时目录、顺序、校验和发布。扩展不依赖主应用当时运行。 |
| 擦拭 | `WipeController` | 只响应明确时长。驱动在工作线程检查时限、连续按住时长、权限和界面心跳。按下时间驱动独立的 Core Animation 线性填充，松开清空。动画不触发退出，收到过滤器释放确认后结束。 |
| 开始防休眠 | `AppModel.toggleAwake` → `AwakeController` | 共享时长草稿经校验后才启动。手动停止和到期释放本次请求，不保存运行状态。 |
| 把文件拖入灵动岛 | `IslandTrackingView` → `ShelfDrop` | 接受外部复制操作，按批次核对文件 URL、卷及身份。松开时重查入口仍启用，完成后固定存放栏。 |
| 复制存放栏中的一项 | `ShelfView` → `ShelfStore.copy` | 先校验来源和条目仍在，准备单一类型，再检查剪贴板代次并在本机发布。 |
| 打开权限列表 | `PermissionDragPanel` | 查前台系统设置的窗口边界，绘制非激活横条，拖动对象为实际运行应用的文件 URL。没有窗口位置时仍可从设置页拖动。 |

## CPU 详情与温度

[采样器](../Modules/Sources/BarSpaceSystem/SystemSampler.swift)提供读数，详情和插件设置共享[温度来源选择](../spec/PRODUCT.md#cpu-temperature)。当前均温和最高值取同次有效 CPU 测点。近 30 秒均温按实际采样时间筛选有效均温样本，复用上次读数仍剔除过期点，不增加样本数。采样失败时窗口内的均温仍可用，但曲线保留断点。AirPort 单独记录。电池温度留给电池插件，CPU 历史不再保存电池温度曲线。系统热状态独立于这些温度值。

最近 60 秒图的选择只影响 CPU 详情。使用率图读取使用率历史，温度图读取所选来源的历史，缺测处断开。切换来源不能把上一种温度当作新来源的样本。

## 电池数据流

[PanelController](../App/Panels/PanelController.swift) 在 macOS 26 以上为具备可写档位、能容纳内容的电池详情选择 [NativeBatteryRoot](../App/Panels/NativeBatteryRoot.swift)。它按模型变化重新观察，无独立轮询。仅在原窗口仍持有该根视图时响应变化。文字或快捷工具放不下、只读、异常、减少透明度、可见高度不足及旧系统沿用 PanelView，当前窗口降级后直到重新准备才再次选路。设置和其他面板保留原路径。

[NativeBatteryView](../App/Panels/NativeBatteryView.swift) 独立管理固定内容、实时读数、选点图例、游标和高亮。仅功率曲线持续跟踪指针，按钮按进入、退出和布局变化更新高亮。采样时复用未变的图例，外观变化时清理缓存。视图使用同一份 PowerAxis、PowerInputDisplay、ChargeDraft 和 AppModel 操作。虚拟控件切换焦点和窗口中断均撤销草稿，系统写入仍只经 commitLimit。更改电池文案、布局、操作或无障碍语义时同步核对 StatusContents、ChargeLimitView 及原生分支。

[Readings.menuSupply](../Modules/Sources/BarSpaceCore/Readings.swift)只负责常驻图标、紧凑供电文案和预览。灵动岛两翼和菜单栏的读屏值使用相同的状态与完整单位。以当前显示的百分比、实际连接和读回的合法上限判定。它不会改写原始 `BatteryInfo.state`、`watts`、整机耗电和协商数据。电池面板、历史、插拔事件仍走原始数据。[PowerAxis](../App/Interface/TrendView.swift)直接使用最近一分钟的带符号净功率，纵轴随峰值按整步长取值，悬停以实际时间选点。

[只读桥](../Modules/Sources/BarSpaceBridge/BatterySample.m) 将真实外接连接与当前供电来源分开。[Power.swift](../Modules/Sources/BarSpaceSystem/Power.swift) 解析实际协商档位与净功率，[Readings.swift](../Modules/Sources/BarSpaceCore/Readings.swift) 提供共用的状态与原因。详情、插件设置和菜单栏不各自猜测供电状态。

- 物理连接以 `ExternalConnected` 优先。适配器信息仅在已接电时读取。公开的 `Watts` 用于适配器功率。只有当前档位索引唯一，且电压、电流与候选匹配并通过范围检查时才显示协商值。未公开的档位字段可能因系统、机型或供电方式而缺失。没有捕获 USB PD 报文。
- 本地版优先取同轮只读仪表的外接输入、整机负载和有符号净功率。净功率优先 `B0AP`，随后为电流与电压乘积、设备快照 `BatteryPower`、快照电流与电压乘积。旧值和实时读数不混算原因。负值不会因系统报告充电而丢弃，确认接电耗电需要电流、功率差或低输入等辅助证据。拔线残留正读数不反转。
- 各传感器刷新独立，即使同一轮采集也不保证三个数字严格加减相等。只有同源和量级一致才解释功率差额。系统上限提交后以重新采集的整份读数更新展示。图表首个有效样本是点，缺测不会被补成零。

## 本地数据

- 菜单布局、插件偏好等由宿主保存在 `~/Library/Application Support/BarSpace/Preferences.json`。启动读取不主动覆盖，连续修改在停止编辑后短暂合并写入，退出前保存。遇到损坏或无法识别的版本，只有用户明确选择备份和恢复后才覆盖。
- [用户级服务](../UsageAgent/UsageAgent.swift)经主应用的 SMAppService 显式登记。随包[配置](../Config/app.barspace.mac.usage.plist)限定 Aqua 用户会话。宿主持有用量目录写锁时服务休眠等待，宿主退出释放锁后服务重新加载用量，约 30 秒取一次网络计数。宿主重开时用无载荷通知请求交接，服务结束采样并保存、释放锁，宿主取得锁后从新基准继续。通知不授予写入权。后台没有防休眠、剪贴板或分享任务。
- [网络用量](../Modules/Sources/BarSpaceCore/NetworkUsage.swift)与最近一分钟曲线、启用后的实时累计分开。系统采样器读取一次承载网卡，宿主只接收当前采样任务的帧。仅熄屏时改调 `networkOnly()`，不刷新其他仪表。整机睡眠、会话停用、停用网络、退出和清除使计量基准失效。通知重叠时按仍有效的原因决定是否切换为低频采样。
- [用量存储](../Modules/Sources/BarSpaceCore/UsageFiles.swift)位于偏好目录的 `NetworkUsage/`，以 UTC 日编号分文件，每分钟仅存记录起止时间、收发字节和缺口标记。按本地时间查询，保留当日及前 30 个 UTC 日以容纳时区边界。同级的 `BackgroundUsage.enabled` 只保存用户的后台同意标记。服务还检查网络偏好有效且当前登录会话活跃。另存 `UsageClock.plist`，仅含当次开机标识与时间偏移，同一次开机交接沿用，清除用量时删除。加载本身不触发过期删除，收到可信样本后才清理。目录锁排除第二个写入者，按日原子替换，每 5 分钟合并写入，生命周期断点额外保存。读失败暂停记录，清除需单独确认。隔离启动只用内存，持久化测试传入独立目录。
- 微信复制使用同团队的 `app.barspace.shared` 共享组。子目录 `BarSpace/Transfers` 中的 `options.json` 决定扩展实际启用状态及保留时长。两个设置来源不一致时以共享选项为准。发布顺序只存请求编号、启动时刻标记、单调时钟和剪贴板代次。
- `Incoming` 和 `Items` 分别保存处理中的附件和已发布的 ZIP。已发布目录具有匿名清理凭据。文件仍在剪贴板或不能确认文件来源时延期。临时 ZIP 和附件本身可能包含隐私内容，沿用系统文件与容器保护，没有上传。成功或失败的最近事件只含随机编号、时间和结果。
- 最近一分钟的状态样本仅在内存。电池健康报告解析完即丢弃。擦拭只保留当前会话时间和 Esc 按住起点，无输入历史。登录项、共享扩展的系统开关和充电上限属于 macOS，不写入自有偏好冒充系统结果。
- [临时存储](../App/Shelf/ShelfStorage.swift) 为每个会话分配独立目录并加锁，重新启动清理失去锁的旧目录。原件引用不复制文件，主动固定按块读写临时副本。预览保留有限文本，图片按需解码。50 项和 1 GB 约束保留的载荷，事务准备、文件元数据和系统剪贴板另有开销。退出和停用清理。复制、拖出前复核文件，复制出的临时 URL 在仍被占用时随会话保留。系统接管写入之后无法保证回滚，不预读旧剪贴板来备份。

## 后续增加官方插件

先在 [插件清单](../Modules/Sources/BarSpaceCore/Plugins.swift) 中声明来源、类别、可用位置和读数。按位置接入现有宿主并补启用、仅隐藏、停用、恢复和数据不可用的测试。新指标需要明确单位和未知值，新操作需要明确触发、取消和失败路径。涉及系统权限先记录用途和验收边界。已有的 [开发手册](DEVELOPMENT.md) 列出实际入口。

## 系统依赖的限制

- 充电上限由 [NativeCharge.m](../Modules/Sources/BarSpaceBridge/NativeCharge.m) 动态访问系统私有 PowerUI。它操作 macOS 原有的充电上限。当前机器能读到有效档位。此接口可能在系统升级后改变或失效，不能把当前开发签名和本机可读当作跨版本或公开分发的保证。适配层检查方法签名、档位和读回，不能确认时停止写入。
- 温度、供电和部分状态需要系统服务及硬件提供数据。温度读数只表示当前可用传感器，不做设备诊断。电池健康使用本地系统报告，健康百分比和条件可独立缺失。应用无后台充放电任务。
- 擦拭的真实键鼠及手势覆盖范围取决于系统事件投递。界面说明限制并在异常时停止。内屏、外接设备及系统保留操作须按 [验收清单](../spec/ACCEPTANCE.md) 分开核对。
- 当前本机签名、系统私有接口、商店要求与参考工程的授权分别核对。见[来源与分发](SOURCES_AND_DISTRIBUTION.md)。

## USB-C 只读快照

[CablePorts](../Modules/Sources/BarSpaceSystem/CablePorts.swift) 以 IOKit 端口子树为范围，按需读取字段。活动 USB 2 和 USB 3 节点分别解析 DataRateDescription。缺少可信数值时，设备速度回退需上游端口路径与设备标识共同匹配。机身位置从该端口上级节点的 port-location 取得，须同时验证 port-type 和 port-number。仅将 SOP′ 字传入 [CableIdentity](../Modules/Sources/BarSpaceCore/CableIdentity.swift)。整机读数沿用电池采样，不按档位数值猜测供电口。[CableMonitor](../App/Cables/CableMonitor.swift) 在主队列接收设备匹配与移除事件，合并后异步读取，失效结果不回写。旧版偏好把新插件作为顶层字段保留。

设备分配沿用同一轮 USB 快照。即使已有速率，也按主链路的厂商和产品编号、物理端口完整路径与注册表对象匹配直连设备，排除下挂设备、重复项、明确的速率冲突与连接变动。按 macOS SDK 的 IOUSBHostFamilyDefinitions.h，UsbPowerSinkAllocation 为 USB 5 V 总线分配的 mA。UsbPowerSinkCapability 仅用于检查上限，不能补填分配。保留 0 和毫安精度，独立于电源输入、PD 档位和线材标称。不向设备发请求，不增加定时器。

单端接线无须等待 ConnectionActive 成立即可读取标记。CC 服务常驻，需分清活动接触和节点存在。设备匹配、终止和 CC 状态变更触发合并刷新，CC 服务重建时更新订阅。仅在详情显示期间每三秒空闲复查，关闭、休眠和停用时按插件生命周期取消。接入提示只在有新增端口时触发。

[CableInspector](../App/Cables/CableInspector.swift) 由原生详情页底部按钮展开。线材面板持有展开状态，沿用相同的端口快照，不另设计时器。首次需要时按 hw.model 在进程内匹配[规格表](PORT_SPECS.md)，仅在同一代 Mac mini 需要区分配置时读取芯片名。默认离线，Apple 链接只含语言与公开文章编号。端口分区、标称速率与当前主链路各自判定，不用 USB 2 兼容链路推断主链路。

线材详情单独采用固定标题与工具栏，正文高度由内容测量。窗口高度最多 560 pt，仍受屏幕可用区限制，保留正文真实高度供滚动判定。首次安装后，面板高度变化延至当前 SwiftUI 布局结束再处理。新高度、切换面板或关闭都会取消待处理更新。规格入口使用本窗口内不参与点击的 AppKit 视图定位，只在展开或收起时按文档范围滚动，不监听全局事件。
