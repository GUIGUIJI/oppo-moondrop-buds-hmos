# 音频管家（Audio Manager）

HarmonyOS（API 26）蓝牙耳机管理应用，支持 OPPO / 一加 / realme / DIZO 系列与水月雨（MOONDROP）GAIA 协议耳机的电量读取、功能控制与桌面服务卡片。

## 功能

- **电量与连接**：左右耳与充电仓三格电量、应用级长连接保活、断链自动重连、实时刷新。
- **桌面服务卡片**：2×4 官方服务卡片，显示当前已连接设备图标、名称与实时电量，点击卡片拉起应用并自动连接读取。
- **OPPO / 一加 / realme / DIZO（OPOv1 over SPP）**：降噪四档与通透、Enco Master 调音、游戏模式、实时同步推送、设备信息与固件读取、佩戴检测/耳机操控/双设备协议探测。
- **水月雨 GAIA over BLE**：增益档位、调音预设、提示音、双设备连接与超时、ANC、编解码开关（LC3/LDAC/LHDC）、空间音频与头部追踪、指示灯、动态低音、声道反转、佩戴检测、设备信息与关机。
- **功能开关**：所有可控能力按设备独立开关并持久化，功能入口不因连接失败而隐藏。
- **个性化**：深浅色主题、自定义壁纸、四档光感玻璃效果、自定义产品图。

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
| v1.0.0（versionCode 1000451） | HAP（HarmonyOS API 26） | 未签名，自用覆盖安装 | [Releases](https://github.com/GUIGUIJI/oppo-moondrop-buds-hmos/releases/tag/v1.0.0) |

> 将上方链接替换为 Release 实际地址即可；如需补充网盘链接，可在下面追加：
> - 备用下载：`<在此粘贴网盘链接>`
>
> 安装方式：下载 `.hap` 后通过 DevEco Studio 或 `hdc install` 安装到真机；未签名包无法直接上架应用市场，仅自用覆盖安装。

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
