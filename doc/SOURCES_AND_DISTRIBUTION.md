# 来源与分发

## 安装镜像工具

本地脚本 Scripts/package-dmg 使用 [ds_store](https://github.com/dmgbuild/ds_store) 1.3.4 和 [mac_alias](https://github.com/dmgbuild/mac_alias) 2.2.4，均为 MIT 许可的构建依赖，不嵌入应用。Finder 布局字段参考 [dmgbuild](https://github.com/dmgbuild/dmgbuild/blob/main/src/dmgbuild/core.py)。插画复用栏间的拼图猫，镜像中的两个图标由 Finder 实际绘制。

## 更新依赖

0.1.1 开发版直接链接 [Sparkle 2.11.1](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.1)。SwiftPM 按 Package.resolved 固定源码版本，并校验官方二进制包。主程序内嵌框架，分享扩展和统计服务不链接。上游许可及所含依赖声明完整保存在 [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md)。来源比对报告仅代表各自历史版本。未来 Mac App Store 版须移除 Sparkle 依赖并使用商店更新。

## 栏间源码许可 1.1

[第 1.1 条 NO CLAUDE](../LICENSE)保留独立用户自选工具的权利，排除对 Anthropic 方及其代表和为其利益运行的系统的授权。适用范围参考 The Shop 的 [MIT + NO CLAUDE 1.0 第 2 条](https://github.com/the-shop/mitnc/blob/main/versions/MITNC-1.0/LICENSE)，按栏间既有条款独立表述。栏间未引入 MIT 的商业和再分发授权。旧版本按随附许可处理，贡献者协议仍为 1.0。

[源码许可](../LICENSE)允许个人非商业自用、编译、修改和社区协作。即使免费，公开分发完整安装包也需要单独授权。第三方素材和代码继续适用各自条款。请在引入新依赖时更新[第三方声明](../THIRD_PARTY_NOTICES.md)，提交前阅读[贡献规范](../CONTRIBUTING.md)及[贡献者协议](../CLA.md)。

## 产品与工程参考

- MacWake、腾讯柠檬清理 Lite 和 iPhone Duo 用于交互研究。MacWake 保留所有权利。请勿复制这些产品的源码、图形、商标或二进制。
- 渡口和微信流用于核对系统分享入口与文件交付。Magpie 用于插件管理和用量时段设计。另参考其[作者指南](https://usemagpie.ai/docs/zh/plugins)的本地调试方式，社区执行器用系统 JavaScriptCore 独立实现。CleanMyScreen 用于输入过滤和退出行为对照。
- 硬件字段与读数参考 Stats。充电上限实现参考 Battery Limit。batt、Amphetamine、LidOn 和 Sleepless 用于了解电源功能及其边界。未捆绑这些项目的应用或高权限助手。
- ZIP 处理链接 macOS 提供的系统 libarchive。工程使用 Apple 平台框架和系统符号，未随附 SDK、字体或符号库。[拼图猫](../design/PuzzleCat.png)由图像生成工具根据项目角色制作，经作者选定，由 [AppKit 生成器](../design/Icon.swift)导出图标。

核查范围、固定上游版本与传感器键表的来源见[许可说明](LICENSING_AUDIT.md)。新材料应逐文件核对出处和授权，不能用仓库首页的许可替代所有子目录条款。

## 渠道边界

源码预览仅供按许可构建和协作。开发版宿主尚未启用 App Sandbox，并使用系统私有接口。Mac App Store 付费发行是后续目标。商店版须独立评估系统接口、主程序与后台计量服务的沙盒和共享存储、用户同意、插件及隐私要求。官方平台收录的第三方插件免费使用。
