<p align="center">
  <img src="doc/images/BarSpace.png" width="116" height="116" alt="栏间的黑猫抱着一块蓝色拼图">
</p>

<h1 align="center">栏间 · BarSpace</h1>

<p align="center">
  <strong>在 Mac 菜单栏看系统状态，按需启用常用工具。</strong><br>
  任意两项读数可以上下合排，点哪一行就看哪一项的详情。
</p>

<p align="center">
  <a href="https://github.com/ssdiwu/BarSpace/releases/latest"><strong>下载 macOS 版</strong></a> ·
  <a href="doc/GETTING_STARTED-zh.md">上手指南</a> ·
  <a href="README.md">English</a>
</p>

## 选择版本

| 通道 | 主要区别 |
| --- | --- |
| [稳定版 0.1.6 · 全局 23](https://github.com/ssdiwu/BarSpace/releases/tag/v0.1.6) | 灵动岛每侧可选一项。macOS 26 起共用一组背景不透明度，最低 30%。剪贴板列表支持双向滚动。 |
| [每日版 0.1.6 (8) · 全局 30](https://github.com/ssdiwu/BarSpace/releases/tag/v0.1.6-daily.30) | [菜单栏与灵动岛](doc/GETTING_STARTED-zh.md#compact)分别调整字体和宽度，合排选项优先等宽，滑块和分段按钮对齐。打开详情时收起读数仍可见。[CPU 温度](doc/GETTING_STARTED-zh.md#cpu)保留四个来源，电池温度见电池详情。 |

[安全升级](doc/GETTING_STARTED-zh.md#updates) · [灵动岛和程序坞](doc/GETTING_STARTED-zh.md#compact) · [背景与磨砂](doc/GETTING_STARTED-zh.md#backgrounds) · [插件兼容](doc/PLUGIN_DEVELOPMENT-zh.md#metadata-compatibility) · [历版更新](CHANGELOG.md)

<p align="center">
  <strong>菜单栏</strong><br>
  <img src="doc/images/MenuBar.png" width="480" alt="菜单栏中的 CPU 和内存上下合排，旁边是上传与下载速度、电池电量和预计续航">
</p>

<p align="center">
  <strong>灵动岛</strong><br>
  <img src="doc/images/Island-zh.png" width="480" alt="展开灵动岛查看 CPU、内存、磁盘剩余空间、网速和电量，底部可打开剪贴板、擦拭模式和设置">
</p>

## 设置你的菜单栏

1. 在[下载页](https://github.com/ssdiwu/BarSpace/releases/latest)的 **Assets** 中下载 DMG。打开后把「栏间」拖进「应用程序」，从那里启动。支持 macOS 14 及以上的 Apple 芯片和 Intel Mac。
2. 右键点菜单栏里的读数，进入「设置 → 菜单栏」。从 CPU、内存、磁盘、网络和电池中勾选你想常看的项目。
3. 试试把网速放在上行，磁盘剩余空间放在下行。点上行看网络用量，点下行看磁盘详情。悬停在刘海中央可展开灵动岛，单击中央可固定。没有刘海的显示器也能用浮层。

[调整布局](doc/GETTING_STARTED-zh.md#layout) · [查看网络用量](doc/GETTING_STARTED-zh.md#network-usage) · [看懂电池功率](doc/GETTING_STARTED-zh.md#battery)

## 选择插件

栏间内置五项系统监测。进入「设置 → 插件 → 全部」，可以分别启停四个官方可选插件。

| 插件 | 怎么用 |
| --- | --- |
| [剪贴板](doc/GETTING_STARTED-zh.md#shelf) | 选择自动记录或手动暂存，固定常用内容后仍可在最近复制里找到。 |
| [微信复制](doc/GETTING_STARTED-zh.md#wechat) | 主动分享选中的消息与附件，切到目标应用粘贴一个 ZIP。 |
| [睡眠模式](doc/GETTING_STARTED-zh.md#awake) | 保持开盖，让任务在熄屏后继续运行，也可以让屏幕常亮。 |
| [擦拭模式](doc/GETTING_STARTED-zh.md#cleaning) | 临时屏蔽键盘和指针输入，连续按住 Esc 三秒可提前退出。 |

从[每日版 0.1.6 (5)](https://github.com/ssdiwu/BarSpace/releases/tag/v0.1.6-daily.27) 起，栏间随包提供 [RexYoung000](https://github.com/RexYoung000) 贡献的[快速截图](doc/GETTING_STARTED-zh.md#capture)（[PR #4](https://github.com/ssdiwu/BarSpace/pull/4)）。在「原生贡献插件」中开启并设置快捷键，即可框选、标注、复制或另存 PNG。默认关闭，无预设快捷键。

**我能装自己写的插件吗？** 可以。在「设置 → 插件 → 添加插件」导入本地 JavaScript 文件夹，或导出[世界时钟示例](Examples/WorldClock)。改好城市后重新加载即可。[从第一个插件开始](doc/PLUGIN_DEVELOPMENT-zh.md) · [English](doc/PLUGIN_DEVELOPMENT.md)。

## 构建与参与开发

在装有 Xcode 和 Swift 6 的 Mac 上进入项目根目录。首次构建会下载锁定的 Sparkle 依赖。如果已经在用栏间，打开另一份应用前请先读[开发手册](doc/DEVELOPMENT.md)，两份应用可能共用标识和网络用量数据。

```sh
Scripts/build --standalone
open .build/Xcode/Build/Products/Debug/BarSpace.app
```

独立构建不启用微信复制所需的签名共享容器。开发构建不连接正式更新源。运行 `Scripts/test` 可检查核心模块、打包和原生界面。

想贡献插件，可以先描述使用场景、入口和所需权限，再看[插件清单](Modules/Sources/BarSpaceCore/Plugins.swift)、[插件接入](doc/PLUGINS.md)和[贡献指南](CONTRIBUTING.md)。另有[工程架构](doc/ARCHITECTURE.md)、[界面设计](design/DESIGN.md)和[验证记录](doc/VERIFICATION.md)。

## 许可

栏间的源代码公开可读。[源码许可](LICENSE)允许个人非商业自用、本地编译、修改与社区协作。商业使用、公开分发完整应用或衍生构建均需另获授权，免费分发也适用。以中文许可正文为准。

**NO CLAUDE**　[源码许可 1.1 第 1.1 条](LICENSE)排除对 Anthropic 及其关联方、代表和为其利益运行的系统的授权，包括抓取、训练和评测。独立用户仍可在原许可范围内为自己的用途选择工具，包括 Claude Code。

贡献者保留著作权，并按[贡献者协议](CLA.md)授权栏间用于付费发行。另见[第三方声明](THIRD_PARTY_NOTICES.md)、[参考来源与分发](doc/SOURCES_AND_DISTRIBUTION.md)和[许可核查](doc/LICENSING_AUDIT.md)。
