# oppo-moondrop-buds-hmos
HarmonyOS 蓝牙耳机控制 App，支持 OPPO Enco / 一加及水月雨（Moondrop）耳机。蓝牙连接协议参考/移植自，感谢原作者。
## 🙏 协议来源与致谢

本项目的 UI、HarmonyOS 适配与业务逻辑为原创实现；蓝牙连接及设备通信协议部分参考了以下开源项目的协议分析，特此致谢：

- [MiuixMoondrop](https://github.com/huime180/MiuixMoondrop) (`huime180/MiuixMoondrop`)
  - 参考内容：水月雨耳机 GAIA over BLE 协议参考

- [oneplus-buds-web](https://github.com/HXHGTS/oneplus-buds-web) (`HXHGTS/oneplus-buds-web`)
  - 参考内容：OPPO 耳机协议分析参考

以上项目版权归各自原作者所有。本项目仅参考其公开的协议分析思路与通信指令格式，并在 HarmonyOS 环境下使用 ArkTS 独立实现；如涉及直接复用的代码片段，将严格遵循原仓库对应的开源协议。