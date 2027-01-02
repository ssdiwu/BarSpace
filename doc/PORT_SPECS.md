# USB-C 接口规格来源

[使用方法](GETTING_STARTED-zh.md#cables) · [规格与判断](../Modules/Sources/BarSpaceCore/CableSpecification.swift) · [本机字段](../Modules/Sources/BarSpaceSystem/CablePorts.swift)

## 核对方式

官方上限采用 Apple 各机型技术规格。对照来源为 [MacBook Pro](https://support.apple.com/en-us/108052)、[MacBook Air](https://support.apple.com/en-us/102869)、[Mac mini](https://support.apple.com/en-us/102852)、[Mac Studio](https://support.apple.com/en-us/102231)、[iMac](https://support.apple.com/en-us/108054) 和 [Mac Pro](https://support.apple.com/en-us/102887) 机型识别页。MacBook Neo 采用 [Apple 机身导览](https://support.apple.com/zh-hans/guide/macbook-neo/apd1628f4eb7/2026/mac/27)和技术规格，型号标识与转轴方向另由 [EveryMac](https://everymac.com/systems/apple/macbook-neo/specs/macbook-neo-a18-pro-6-core-cpu-5-core-gpu-13-2026-specs.html) 交叉核对。

- 雷雳 5 的 120 Gb/s 是单向增强上限，双向通常各 80 Gb/s。详见 [Intel 技术说明](https://www.intel.com/content/dam/www/central-libraries/us/en/documents/2023-09/thunderbolt-5-technology-brief.pdf)。型号表独立核对 USB 4 规格。Mac mini 的 128108 页面列出的 M5 Pro 后置雷雳 5 与 USB 4 上限不同。
- Mac mini 的 2024 年型号还要核对芯片。Mac Studio 和 Mac mini 的前后口、Neo 同侧前后口按可靠机身位置分配。混合 iMac 只给分组数量，不从编号猜测。未知机型保留 [Apple 接口指南](https://support.apple.com/zh-cn/109523)。
- 型号匹配仅用于展示主机能力。当前主链路、兼容链路、线材标记和功率分别读取。没有可靠协商值时保留未知。对比建议不验证线材认证、实际吞吐量或硬件故障。

## 型号索引

下列资料用于离线规则维护。新增机型时以最新官方资料核对型号、端口数量、位置和各协议上限，同步更新测试及本表。

| 机型标识 | Apple 技术规格 |
| --- | --- |
| Mac18,1 | [148300](https://support.apple.com/en-us/148300) |
| Mac17,11、Mac17,13 | [148301](https://support.apple.com/en-us/148301) |
| Mac17,10、Mac17,12 | [148302](https://support.apple.com/en-us/148302) |
| Mac17,7、Mac17,9 | [126318](https://support.apple.com/en-us/126318) |
| Mac17,6、Mac17,8 | [126319](https://support.apple.com/en-us/126319) |
| Mac17,2 | [125405](https://support.apple.com/en-us/125405) |
| Mac16,1 | [121552](https://support.apple.com/en-us/121552) |
| Mac16,6、Mac16,8 | [121553](https://support.apple.com/en-us/121553) |
| Mac16,7、Mac16,5 | [121554](https://support.apple.com/en-us/121554) |
| Mac15,3 | [117735](https://support.apple.com/en-us/117735) |
| Mac15,6、Mac15,8、Mac15,10 | [117736](https://support.apple.com/en-us/117736) |
| Mac15,7、Mac15,9、Mac15,11 | [117737](https://support.apple.com/en-us/117737) |
| Mac14,5、Mac14,9 | [111340](https://support.apple.com/en-us/111340) |
| Mac14,6、Mac14,10 | [111838](https://support.apple.com/en-us/111838) |
| Mac14,7 | [111869](https://support.apple.com/en-us/111869) |
| MacBookPro18,3、MacBookPro18,4 | [111902](https://support.apple.com/en-us/111902) |
| MacBookPro18,1、MacBookPro18,2 | [111901](https://support.apple.com/en-us/111901) |
| MacBookPro17,1 | [111893](https://support.apple.com/en-us/111893) |
| Mac17,4 | [126321](https://support.apple.com/en-us/126321) |
| Mac17,3 | [126320](https://support.apple.com/en-us/126320) |
| Mac16,13 | [122210](https://support.apple.com/en-us/122210) |
| Mac16,12 | [122209](https://support.apple.com/en-us/122209) |
| Mac15,13 | [118552](https://support.apple.com/en-us/118552) |
| Mac15,12 | [118551](https://support.apple.com/en-us/118551) |
| Mac14,15 | [111346](https://support.apple.com/en-us/111346) |
| Mac14,2 | [111867](https://support.apple.com/en-us/111867) |
| MacBookAir10,1 | [111883](https://support.apple.com/en-us/111883) |
| Mac17,5 | [126322](https://support.apple.com/en-us/126322) |
| Macmini9,1 | [111894](https://support.apple.com/en-us/111894) |
| Mac14,3、Mac14,12 | [111837](https://support.apple.com/en-us/111837) |
| Mac16,10、Mac16,11 | [121555](https://support.apple.com/en-us/121555) |
| Mac18,5、Mac17,16 | [128108](https://support.apple.com/en-us/128108) |
| Mac13,1、Mac13,2 | [111900](https://support.apple.com/en-us/111900) |
| Mac14,13、Mac14,14 | [111835](https://support.apple.com/en-us/111835) |
| Mac16,9、Mac15,14 | [122211](https://support.apple.com/en-us/122211) |
| Mac17,14、Mac17,15 | [128107](https://support.apple.com/en-us/128107) |
| iMac21,1、iMac21,2 | [111895](https://support.apple.com/en-us/111895) |
| Mac15,4 | [117733](https://support.apple.com/en-us/117733) |
| Mac15,5 | [117734](https://support.apple.com/en-us/117734) |
| Mac16,2 | [121556](https://support.apple.com/en-us/121556) |
| Mac16,3 | [121557](https://support.apple.com/en-us/121557) |
| Mac18,3 | [148298](https://support.apple.com/en-us/148298) |
| Mac18,4 | [148299](https://support.apple.com/en-us/148299) |
| Mac14,8 | [111343](https://support.apple.com/en-us/111343) |
