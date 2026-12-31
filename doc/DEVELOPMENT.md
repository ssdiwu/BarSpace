# 从源码构建栏间

开发环境为 Apple 芯片 Mac、完整 Xcode 和 Swift 6。部署目标为 macOS 14。主程序首次构建会下载锁定的 Sparkle 2.11.1。普通开发副本不连接更新通道。部署目标不代表所有系统版本都经过测试。

## 每日版与插件

0.1.7 (1) 稳定版对应全局 31（`v0.1.7`），产品代码与每日版 30（`v0.1.6-daily.30`）相同。源码构建号由 Scripts/build_number.py 校验。稳定版清单位于 GitHub Latest，每日版使用 daily 分支的 updates/appcast.xml。两份清单均须通过 Sparkle 验签。原生插件协作基于 daily 分支，参见[截图插件接口](PLUGINS.md#截图插件交付成图)。

[安装镜像脚本](../Scripts/package-dmg)使用 Python 3.11 以上及构建依赖 ds_store==1.3.4、mac_alias==2.2.4。参数依次为已签名应用、[背景](../design/Installer/Kitty.tiff)和新 DMG 路径。普通构建和测试不需要这些额外依赖。

用带时间戳的合成读数分别核对 CPU 同次测点、近 30 秒均温和最近 60 秒图。给无线、电池和 CPU 设置不同温度，检查来源切换、缺测和停用后的采集边界。灵动岛按[验收清单](../spec/ACCEPTANCE.md)的 I1f–I1h 分别验证逐行点击、菜单避让与三页编辑。另查放大预览、英文窄窗与隐藏行回读，实际系统菜单接收点击需另验。

下拉控件使用 [CenteredPicker](../App/Interface/CenteredPicker.swift)。[原生专项](../Verification/NativeTests/CenteredPickerTests.swift)检查选择、禁用项、列位置及遗漏。按用途区分下拉选择、分段选择和动作菜单。另验变宽后的行点击、菜单栏实际图像留白和两处的字号保存。

核对快速截图时，用合成图、独立命名的剪贴板和模拟取帧事件验证取消、超时、更新等待及存放栏交付。灵动岛标识另用合成读数核对单项与合排。真实系统权限、快捷键占用和多屏操作应单独记录，见[验证范围](VERIFICATION.md)。

## 云端回归

GitHub 用于保存源码。候选分支的轻量检查在 Codex 云机上执行，不使用 GitHub Actions。每次从已确认的版本和干净的工作区开始，记录提交与代码树。改动后由独立的云端会话在相同基线上重建待交付的补丁，核对代码树再运行检查。独立验收通过后才可将同一份改动提交并推送至候选分支。

在安装了 Swift 6.1 以上（含 SwiftPM 和 Swift Testing）、Python 3.8 以上和 Bash 的 Linux 云机上，进入仓库根目录执行以下命令。

```sh
git rev-parse HEAD 'HEAD^{tree}'
git status --short --branch
Scripts/test-portable
git diff --check HEAD
```

脚本运行当前版本的三项 Swift 计数器测试、七项版本编号测试和四项合成签名测试。每个进程必须正常退出。按 Swift Testing 的 xUnit 报告和 Python unittest 的逐项结果核对，每个预期方法须恰好通过一次。换名、漏项、跳过、重复或多出用例都会报错。调整测试名单时，同步审查 [预期名称](../Scripts/check_portable.py)。这些用例也在 Mac 完整测试中，统计时只计一次。

Swift 合并核对所有 xUnit 报告，按本地名识别带命名空间的元素和属性。每项的 `classname` 和 `name` 必须分别匹配预期类名和方法名。根节点、套件和用例的结果必须一致。用于核对的同名属性值冲突时，检查失败。

Python 沿用各测试文件的原入口，在 unittest 的开始和成功回调中用 `TestCase.id` 核对执行的类和方法。详细日志将说明首行缩进显示，允许版本号、括号和标点。说明文字不能代替用例。核对脚本兼容旧版方法名格式和 CRLF 换行，每项须有独立的成功结果，末尾须有且仅有一组成功汇总。

入口或核对脚本有改动时，另跑 `python3 -B Verification/test_portable.py -v`。这组专项测试不计入原 14 项。显示标题、执行顺序或方法体的调整不需要更新名单。便携入口无法判断数值断言是否仍足够严格，也未运行 `SamplingTests.swift` 的原生方法。审查时单独核对这些变更，保留 Mac 原生验收。

Linux 检查不覆盖 AppKit 窗口、硬件、功耗和签名共享组。原生测试仍可在 Mac 上按下文运行。`SamplingTests.realMac` 根据 `hw.model` 区分 VirtualMac 与实体 Mac。只有虚拟磁盘的 VirtualMac 应能读到容量，读写速度保持缺测并显示原因。实体或未识别机型须取得读写速度。

## 无团队构建

不同副本共用标识和用量目录。已有栏间副本时，先取回存放栏内容，结束分享、擦拭和防休眠会话。若要替换应用，先从原版网络设置关闭后台统计，确认已注销后再退出。推荐在独立测试环境中操作。请在源码根目录执行：

```sh
Scripts/build --standalone
open .build/Xcode/Build/Products/Debug/BarSpace.app
```

调试版支持隔离设置界面。在未运行其他实例时，也可以运行下面的命令。隔离实例不写正式偏好，不会自动申请系统权限。系统分享扩展是独立进程，不能把它当作隔离窗口的一部分。

```sh
.build/Xcode/Build/Products/Debug/BarSpace.app/Contents/MacOS/BarSpace --isolated --settings
```

## 签名和安装

微信复制的共享存储依赖同一团队签名的宿主与扩展，独立构建只能验证其他功能。请使用自己的 Apple Development 身份和团队，勿索取或提交他人的证书、私钥和本地配置。

- `Scripts/build` 读取已有的有效开发身份。存在多个团队时需要指定 `BARSPACE_TEAM`。仅在选定团队内选择到期最晚的证书。
- 也可在 Git 忽略的 `Config/Local.xcconfig` 写入个人配置。把下面第一行的占位符换成自己的十位团队编号。环境变量与文件冲突时脚本会停止。
- `Scripts/stage` 会替换项目内的 `build/BarSpace.app`。不要在日常使用的副本上执行。签名团队变化会影响权限和共享容器，旧组数据不会自动迁移。
- 主程序和扩展均携带根目录的许可与第三方声明。构建脚本会核对两份资源的内容。开发签名不代表商店发行或公证。

```xcconfig
DEVELOPMENT_TEAM = YOURTEAMID
BARSPACE_SIGNING_IDENTITY = Apple Development
BARSPACE_GROUP = $(DEVELOPMENT_TEAM).app.barspace.shared
BARSPACE_HOST_PERMISSIONS = Config/App.entitlements
BARSPACE_SHARE_PERMISSIONS = Config/Share.entitlements
```

## 应用程序目录

开发构建输出仍为 `BarSpace.app`，系统显示名为「栏间」。日常使用请选择一份用自己身份签名的完整 Release 副本，安装为 `/Applications/栏间.app`。始终保留内部文件名、应用标识和代码签名。项目内的 `Scripts/stage` 不会更新应用程序目录。升级前先从旧版关闭后台统计、保护暂存、结束分享和活动会话，核实备份再正常退出。更新后核对运行路径、签名、共享扩展、系统权限和后台统计状态，避免新旧副本同时运行。

## 退出后统计

后台统计默认关闭，由「设置 → 插件 → 网络」单独控制，与主应用登录启动相互独立。仅在本人同意的测试环境中启用。系统要求批准时，从提示进入登录项。无团队构建用于验证编译和打包，实际登记及跨进程交接请用自己签名的应用单独验证。

随应用编译的 [栏间网络统计](../UsageAgent/UsageAgent.swift) 由 [LaunchAgent 配置](../Config/app.barspace.mac.usage.plist) 指向。它只为当前登录用户工作。普通退出会结束防休眠。日常统计服务不阻止系统睡眠。更新重启时，由同一可执行文件的独立进程短时保护现有会话，不启动流量采集。关闭开关或停用网络后确认服务消失，重新启用插件不自动登记。卸载、替换或回退前均先注销，更新后按需重新开启。不要手动复制服务到系统目录。

## 验证

[自动接续演练](../Verification/ContinuityRehearsal.md)使用专属标识、临时密钥、回环服务、合成数据和实际的系统空闲休眠断言。仅在授权的测试设备运行。

| 命令 | 检查范围 |
| --- | --- |
| `Scripts/test` | 双语资源、Swift 包、打包保护、签名选择与原生测试。无需个人证书。 |
| `TEST_RUNNER_BARSPACE_TIMER_MINUTE=1 Scripts/test` | 包含额外的一分钟计时测试，使用隔离电源驱动。 |
| `Scripts/check-native -testLanguage en -testRegion US` | 在测试进程内切到英文，复核原生界面。 |
| `Scripts/check-share` | 需要开发签名。用合成数据、隔离目录和专用剪贴板验证跨进程分享。 |
| `Scripts/check-awake` | 只读系统状态。不能由此得出合盖运行的结论。 |
| `Scripts/check-wipe --worker` | 仅绑定测试进程的驱动验证。不得用真实全局输入屏蔽代替。 |
| `Scripts/icon` | 重新生成正式图标。运行前保留已有资源改动。 |

构建可能使系统登记调试副本。可用 `pluginkit -m -A -D -v -i app.barspace.mac.share` 核对扩展来源，勿直接发布含个人路径的输出。其他说明见[贡献指南](../CONTRIBUTING.md)、[验证边界](VERIFICATION.md)和[工程边界](ARCHITECTURE.md)。

## 本地插件试验

按[中文指南](PLUGIN_DEVELOPMENT-zh.md)或[英文指南](PLUGIN_DEVELOPMENT.md)导出示例。用 `Scripts/build --standalone` 核对执行器签名与权限、两个示例文件和应用包。宿主开发构建与测试目标都嵌入 BarSpacePluginRunner。Xcode 可能在测试构建时注入额外访问权限，测试目标仅对自己的执行器副本重新施加与应用相同的沙盒配置。不要放宽宿主的校验。

```sh
Scripts/check-native '-only-testing:BarSpaceNativeTests/CommunityPluginTests'
TEST_RUNNER_BARSPACE_CLOCK_MINUTE=1 Scripts/check-native '-only-testing:BarSpaceNativeTests/CommunityPluginTests/worldClockLifecycle()'
```

第二条会在实际分钟边界前后核验隐藏时仍在刷新。测试只在临时目录写副本。正式签名及更新包须另验。开发版试验不代表商店渠道已批准脚本执行。

## 设置关闭后的性能复测

在项目根目录运行 `Scripts/check-performance`。使用隔离的 Release 进程，保持同样的供电与菜单栏布局，交替从「菜单栏」和「通用」关闭设置。对比 CPU、预览生成次数与含网络读数的采样，另查隐藏、最小化、恢复和重复开合。

## 剪贴板性能复测

用 `Scripts/check-clipboard` 构建隔离的 Release 宿主，只在独立命名板上写合成数据。可指定 `idle rates` 对照固定间隔、`adaptive` 对照三轮开启与关闭及连续复制、`image files full` 验证大图、近 1 GB 文件副本和条数上限。运行期间避免并行编译。输出 CSV，CPU 以单核为 100%，主线程延迟是测试心跳超出预定时刻的时间。先看 samples 和 network 是否同步，再比较各轮均值和遗漏。
