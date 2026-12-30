# 音频管家 · OPPO Enco / 一加 / 水月雨耳机控制（HarmonyOS）

HarmonyOS（API 26）蓝牙耳机管理应用，面向 **OPPO Enco** 系列（Enco Air4 Pro、Enco X / X2 / X3、Enco Air / Free 系列）、一加 Buds、realme / DIZO 与水月雨 MOONDROP PILL（GAIA over BLE）耳机，提供电量显示、降噪/通透、EQ 调音、游戏模式等控制与桌面服务卡片。

> 关键词 / Keywords：OPPO Enco、OPPO Enco Air4 Pro、OPPO Enco X、OnePlus Buds、realme Buds、MOONDROP PILL、水月雨耳机、HarmonyOS、鸿蒙、ArkTS、蓝牙耳机、ANC 降噪、电量、桌面卡片、OPOv1、GAIA BLE

## 支持设备

- **OPPO Enco 系列**：Enco Air4 Pro、Enco Air3 Pro、Enco Air5 Pro、Enco X / X2 / X3、Enco Air / Enco Free 等（OPOv1 / SPP）
- **一加 / realme / DIZO**：OnePlus Buds Pro 系列、Buds 3 / 4、realme Buds Air / T 系列等
- **水月雨 MOONDROP**：PILL 音乐胶囊、空间旅行等（Qualcomm GAIA V3 over BLE）

支持情况以实际协议回包为准；不同型号可用功能不同，可在应用内「功能开关」逐项开启或关闭。

## 功能

- **电量与连接**：左右耳与充电仓三格电量、应用级长连接保活、断链自动重连、实时刷新。
- **桌面服务卡片**：2×4 官方服务卡片，显示当前已连接设备图标、名称与实时电量，点击卡片拉起应用并自动连接读取。
- **OPPO / 一加 / realme / DIZO（OPOv1 over SPP）**：降噪四档与通透、Enco Master 调音、游戏模式、实时同步推送、设备信息与固件读取、佩戴检测/耳机操控/双设备协议探测。
- **水月雨 GAIA over BLE**：增益档位、调音预设、提示音、双设备连接与超时、ANC、编解码开关（LC3/LDAC/LHDC）、空间音频与头部追踪、指示灯、动态低音、声道反转、佩戴检测、设备信息与关机。
- **功能开关**：所有可控能力按设备独立开关并持久化，功能入口不因连接失败而隐藏。
- **桌面服务卡片**：4 种规格（2×4 / 2×2 不透明、2×4 / 2×2 光感），显示当前已连接设备与实时电量
- **个性化**：深浅色主题、自定义壁纸、官方最高通透档沉浸光感、自定义产品图、重构后的关于页。

## 构建

环境：DevEco Studio（HarmonyOS API 26）、JDK、Node.js（随 DevEco 提供）。

```bash
hvigorw --no-daemon --mode module -p product=default -p module=entry@default assembleHap
```

产物：`entry/build/default/outputs/default/entry-default-unsigned.hap`（未签名自用包，覆盖安装前请先卸载旧版本或保持 versionCode 递增）。

签名发布需在 `build-profile.json5` 配置 `signingConfigs`，证书与密码文件请勿提交到仓库。

## 安装包下载

| 版本 | 类型 | 签名 | 下载 |
| :--- | :--- | :--- | :--- |
| v1.0.2（versionCode 1000453） | HAP（HarmonyOS API 26） | 未签名，自用覆盖安装 | [Releases](https://github.com/GUIGUIJI/oppo-moondrop-buds-hmos/releases/tag/v1.0.2) |
| v1.0.0 质量整改版（versionCode 1000451） | HAP（HarmonyOS API 26） | 未签名，自用覆盖安装 | [Releases](https://github.com/GUIGUIJI/oppo-moondrop-buds-hmos/releases/tag/v1.0.0) |

> 将上方链接替换为 Release 实际地址即可；如需补充网盘链接，可在下面追加：
> - 备用下载：`<在此粘贴网盘链接>`
>
> 安装方式：下载 `.hap` 后通过 DevEco Studio 或 `hdc install` 安装到真机；未签名包无法直接上架应用市场，仅自用覆盖安装。

## 更新日志

### v1.0.2（versionCode 1000453）
包含 v1.0.0 质量整改版全部改动，并统一版本号为 1.0.2；编译与 28 项回归自测通过。

### v1.0.0（质量整改版，versionCode 1000451）
- **连接稳定性**：`EncoSppClient.connect` 加 5 秒超时与迟到 socket 回收；OPPO 侧统一 `withSession()` 会话借用，长连接复用、用完即关；`OppoSession` 切帧抽为纯函数并加 8KB 缓冲上限，避免粘包/畸形帧堵死；`GaiaClient` 写特征失败清理 waiter 与定时器。
- **桌面卡片**：重做 2×4 电量卡（修渐变、未连接态引导、电量进度条），新增 2×2 与光感版本共 4 种；`WidgetBridge` 持久化电量快照与宿主反色，推送串行补推防旧数据覆盖；卡片设备名显示真实已连接设备。
- **沉浸光感与可读性**：全应用固定官方 `THIN` 通透档并取消档位切换；三页顶部随滚动渐变遮罩，禁用态/连接态语义色统一，小字号提到 12sp。
- **按型号推断默认能力**：`oppoModelTraits` 按 Enco X / Air4 Pro / Air / Free 等系列给默认开关，入口始终保留、用户选择持久化；关于页重构为 3 张卡片。
- **结构与测试**：`build()` 拆为 `@Builder` 块，抽 `PureProto.ets` 纯函数，新增 `GlassCard` 组件与 `tools/selftest.mjs`（28 项协议/能力回归测试全通过），详见 [FIXES.md](FIXES.md)。

## 已知限制

- 蓝牙连接依赖耳机当前未被官方 App 或其他设备占用；部分机型需先在系统蓝牙中配对。
- 部分协议的扩展能力（如 OPPO 佩戴检测、耳机操控、双设备写入）属于探测实现，实际支持情况以真机回包日志为准。
- 当前未提供签名包，仅支持自用覆盖安装。

## 许可

[MIT](LICENSE)

本项目为第三方个人自用/学习项目，与 OPPO、一加、realme、水月雨等品牌无官方关联；相关商标归各自权利人所有。
## 协议来源与致谢

本项目的 UI、HarmonyOS 适配与业务逻辑为原创实现；蓝牙连接及设备通信协议部分参考了以下开源项目的公开分析与资料：

**水月雨（MOONDROP）**
- [MiuixMoondrop](https://github.com/huime180/MiuixMoondrop)（`huime180/MiuixMoondrop`）：GAIA over BLE `PROTOCOL.md`，Feature/命令表与增益、提示音、EQ、双设备等实现参考
- [FxxkMoondrop](https://github.com/bqj6666/FxxkMoondrop)（`bqj6666/FxxkMoondrop`）：9ECA 私有服务与 `A5` 帧、`ADAPTATION.md` 协议情报参考

**OPPO / 一加 / realme / DIZO**
- [oneplus-buds-web](https://github.com/HXHGTS/oneplus-buds-web)（`HXHGTS/oneplus-buds-web`）：OPOv1 协议分析与 0205 订阅握手参考
- [QuickBuds](https://github.com/spizganed/QuickBuds)（`spizganed/QuickBuds`）：OPPO/一加/realme 型号表与协议资料参考
- [OppoPodsManager](https://github.com/Zhaoyi-ya/OppoPodsManager)（`Zhaoyi-ya/OppoPodsManager`）：帧格式、长度编码、命令表与降噪掩码参考
- [EncoDeck](https://github.com/TIANLI0/EncoDeck)（`TIANLI0/EncoDeck`）：降噪掩码写入帧、型号配置与公开型号表参考
- [BudsDesk](https://github.com/shashank99928/BudsDesk)（`shashank99928/BudsDesk`）：降噪四字节掩码帧与实测状态参考
- [OppoPods](https://github.com/Leaf-tk/OppoPods)（`Leaf-tk/OppoPods`）：`Official_Artwork_3D.md` 官方产品图资源接口参考

以上项目版权归各自原作者所有，并遵循各自开源许可。本项目仅参考公开的协议分析思路与通信指令格式，并在 HarmonyOS 环境下使用 ArkTS 独立实现；未直接复用上述项目的源代码。

**Topics**：`harmonyos` `hmos` `arkts` `ble` `gaia` `oppo-enco` `moondrop` `bluetooth-earbuds`
