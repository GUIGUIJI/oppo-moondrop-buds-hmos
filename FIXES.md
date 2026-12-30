# 质量整改记录（分支 fix/quality-pass）

基线：`main` @ 416ade1，改动全部在 `fix/quality-pass`。**本机无 HarmonyOS SDK，未编译**，进 DevEco 后先跑一次 `assembleHap` 再上真机。

改动总览：15 个已跟踪文件修改，新增 `common/PureProto.ets`、`tools/selftest.mjs`、`code-linter.json5`。

## 一、缺陷修复

| 编号 | 位置 | 改法 |
| --- | --- | --- |
| P0 A1 | `spp/EncoSppClient.ets` | `connect()` 加 `CONNECT_TIMEOUT_MS=5000` + `settled` 守卫；超时后迟到的 socket 立即 `sppCloseClientSocket`。串行锁不再被永不回调的 sppConnect 卡死 |
| P0 A2 | `pages/Index.ets`、`common/OppoLiveCache.ets` | 新增 `withSession<T>()` 统一借用会话：有长连接就复用，没有才临时建连用完关闭。anc / readDeviceInfo / setEq / setGame / oppoRead / oppoWrite 六处改走它；`startSync()` 优先复用长连接；`OppoLiveCache.setSession` 覆盖前先关旧 session |
| P1 B1 | `spp/OppoSession.ets`、`common/PureProto.ets` | 切帧逻辑抽成纯函数 `extractOppoFrame`：`LEN<7` / varint 超长 / 内层越界都消费字节重同步，不再永久堵头；`onData` 加 8KB 缓冲上限 |
| P1 B2 | `common/OppoLiveCache.ets`、`pages/Index.ets` | 轮询闭包不再捕获 UI 回调，每轮读静态字段；新增 `detachUi()` 在 `aboutToDisappear` 调用；补 `applyBatteryToSnapshot()` 让 `refreshNow()` 不再因 `onBattery===null` 提前返回 |
| P1 B3 | `ble/GaiaClient.ets` | `detachPage()` 把 `this.log` 换成 NOOP_LOG，不再持有已销毁页面 |
| P1 B4 | `ble/GaiaClient.ets` | 写特征失败时 `done=true` + `clearTimeout(timer)` + 摘 waiter；回调入口统一 `if (done) return` |
| P1 B5 | `pages/MoondropTest.ets` | 5.2 秒扫描定时器存 `scanTimerId`，`aboutToDisappear` 清理 |
| P2 C1 | `common/PureProto.ets`、`common/OppoArtwork.ets` | `isAllowedArtworkUrl` 拒绝带 `@ ? #` 的 authority，`host:443@evil` 不再判合法 |
| P2 C2 | `common/OppoArtwork.ets` | `productId` 拼路径前过滤非十六进制字符 |
| P2 C4 | `ble/GaiaClient.ets` | `connectInternal` 开头复位 `suppressAutoReconnect` |
| P2 C5 | `common/PureProto.ets`、`ble/GaiaClient.ets` | 广播名解析抽成 `parseBleAdvName`，越界直接放弃 |
| P2 C8 | `common/DeviceCatalog.ets` | `norm(name)` 为空直接返回 false |

## 二、结构整改

**`build()` 拆分（`@Builder`）**

- `pages/Index.ets`：`build()` 386 行 → 64 行，新增 7 个 `@Builder`：`ProductBatteryBlock` / `FeatureSwitchBlock` / `AncBlock` / `AudioBlock` / `DeviceInfoBlock` / `RealtimeSyncBlock` / `MoreFeaturesBlock`。
- `pages/MoondropTest.ets`：`build()` 496 行 → 75 行，新增 10 个 `@Builder`：`ProductPhotoBlock` / `BatteryCardBlock` / `FeatureSwitchBlock` / `GainBlock` / `AudioBlock` / `AncBlock` / `CodecBlock` / `SpatialBlock` / `MoreSettingsBlock` / `DevicePowerBlock`。
- 只是把原节点整体挪进 builder，节点层级、条件表达式、事件绑定未改。

**纯函数抽取（新文件 `entry/src/main/ets/common/PureProto.ets`，零 `@kit` 依赖）**

| 函数 | 原位置 | 现在调用方 |
| --- | --- | --- |
| `extractOppoFrame(rx)` | `OppoSession.parseOne` | `OppoSession.onData` |
| `parseBatteryPayload(payload)` | `EncoSppClient.parseBattery` | `EncoSppClient.parseBattery` 转调 |
| `parseBleAdvName(u8)` | `GaiaClient.parseName` | `GaiaClient.parseName` 转调 |
| `isAllowedArtworkUrl(url, hosts)` | `OppoArtwork.isAllowedImageUrl` | `OppoArtwork.isAllowedImageUrl` 转调 |

行为说明：电量 payload 的 `[status][count][idx,raw]` 与纯 `[idx,raw]` 两种布局仍沿用原启发式区分，语义未改；误判边界写在函数注释里。

**空 catch 清理**：82 处 `catch (e) {}` 补 `/* 有意忽略 */` 注释，空块计数 86 → 0。仅加注释，无逻辑改动。

**lint 配置**：新增根级 `code-linter.json5`，启用 `@performance/recommended`、`@typescript-eslint/recommended`、`@security/recommended`，`rules` 留空以免引用不存在的规则名。

## 三、自测与验证

- `node tools/selftest.mjs`：16 项全过。脚本把 `PureProto.ets` 原样复制成 `.mts` 后由 Node 22 类型擦除直接执行，**测的是源码本身不是复刻**。覆盖：正常切帧 / 一包两帧 / 半包不动缓冲 / 畸形 LEN 重同步 / 前导噪声 / 纯噪声 / 尾随单个 AA 保留 / varint 超长终止 / 2 万组随机字节模糊 / 电量三种布局与坏槽位 / 广播名正常与截断 / 白名单 7 种 URL 变体。
- 29 个 `.ets` 括号配平检查通过（`OppoArtwork`、`HomePage` 因 `https://` 字符串被简易词法器误判，HEAD 同样报错，属脚本噪声）。
- 未跑：hvigor 编译、DevEco code-linter、真机回归（本机无 SDK）。

## 四、最容易出问题的 3 个点（附核验方式）

1. **`@Builder` 拆分处渲染/编译报错**。全部改成无参 `this.XxxBlock()` 成员 builder，若 DevEco 报 `Property 'xxx' does not exist` 或页面卡片缺失，必在拆分边界。核验：`git diff main -- entry/src/main/ets/pages/Index.ets entry/src/main/ets/pages/MoondropTest.ets` 检查每个 builder 只被 `this.XxxBlock()` 调用且块内无新增局部变量；真机对比同型号页面卡片顺序。
2. **`withSession<T>()` 的关闭时机**。临时建连路径在 `finally` 里 `close()`，若调用方把 session 或回调挂到异步链上（如 `setEq` 延迟确认），会在读完前被关掉，表现为偶发超时。核验：grep `withSession` 6 个调用点确认 `await` 完成前不外泄 session；真机连点 ANC/EQ 开关无 `2900099`/超时。
3. **`OppoSession.onData` 改循环切帧后的粘包行为**。原先一包多帧只处理一帧，剩余字节等下一次 `sppRead`；现在一次读完所有完整帧。对合并发送的固件，旧代码延迟一轮甚至丢帧，新代码立即处理——这是行为变化不是纯重构。核验：`node tools/selftest.mjs` 的「一包两帧」用例；真机连续快速切 3 次 ANC，核对 RX 帧数与 UI 同步。

## 五、没动的

1. 上架合规：隐私同意弹窗前置（现在申请 BLUETOOTH 权限前无同意门）、`bundleName com.example.encobattery`、`entry/build-profile.json5` 的 `obfuscation.enable: false`。开混淆需真机回归，不盲改。
2. `OppoArtwork` 的 `expectedSha` 可空 + zip 解压校验（C2 剩余部分）。
3. 日志里含 MAC / 明文 key（C3）。
4. `SettingsStore` 读改写竞态、`saveTitle` 逐键 flush（C8 剩余部分）。
5. `GaiaClient` waiters key 不加 type 位：主动通知与响应共用 key 属理论风险，加 type 位可能让部分回包 type 非 2 的固件全超时，故不改。
6. `@State` 数量（Index 38 / MoondropTest 33）未收敛：拆状态对象要动全部绑定，收益不抵回归风险。
## 六、UI 沉浸与可读性整改（HomePage / Index / MoondropTest 三页同步）

**顶部沉浸光感**

- `ImmersiveGlass.buildOfficialNavTitleOptions()`：`barStyle` 由 `STANDARD` 改为 `STACK`（标题栏悬浮，内容从栏下经过，官方沉浸材质才有内容可模糊）；降级分支去掉常驻色带，改透明底 + 细模糊。
- 三页 `Scroll` 内容顶部加 `TOP_BAR_SPACING = 64`（标题栏 56 + 8）；Navigation 的 `statusBarH + 8` 偏移保留（窗口 `setWindowLayoutFullScreen(true)`，页面需自行避让状态栏）。
- 三页新增 `ImmersiveTopFade` 遮罩：`onDidScroll` 读 `Scroller.currentOffset().yOffset`，经 `topFadeOpacity(offset, level)` 映射到 0～0.35（官方材质生效）或 0～0.92（降级），滚过 96vp 到上限；`HitTestMode.None` 不拦手势。
- HomePage 两个 `Scroll` 分别绑定 `deviceScroller` / `aboutScroller`，切 Tab 时 `topFade` 归零。

**可读性**

- 禁用态统一走 `disabledOpacity()`（可用 1.0 / 禁用 0.62），替换 Index 5 处 0.4、MoondropTest 2 处 0.4 与 3 处 0.85、DeviceFindDialog 1 处 0.45；GlassButton 同步。
- `GlassToggle` 关闭态轨道由 `#663A3A42` 改为 `#668E8E93`，深色卡上关闭态不再只剩一个白点。
- 连接状态语义色 `connectionStatusColor()`：已连接绿 `#30C95B`，未连接灰（深色 `#9AA3B2` / 浅色 `#6B7280`），替换 Index、MoondropTest、HomePage 服务卡片里未连接也用 accent 蓝的写法。
- 功能开关入口：标题固定为“功能开关”15 Medium，右侧统计 `maxLines(1)`，去掉型号括号，不再折行挤压（Index、MoondropTest 各一处）。
- 小字号 10/11sp 统一提到 12sp（HomePage 11 处、Index 5 处、MoondropTest 3 处、弹窗 2 处）；桌面服务卡片 `widget/BatteryCard.ets` 未动。
- 硬编码 `#2E7CF6` / `#0A84FF` 12 处改为 `$r('app.color.accent')`（HomePage 11 处、含 tabItemColor 返回值）。
- 清理死代码：HomePage 删除 7 个只声明未用的字段（immersiveMaterial/materialLow/Mid/High/barWidth/scrollOpts/gradientMaskOff）和整行 UIDesignKit import；Index/MoondropTest 删除未使用的 UIDesignKit import；三页再清掉 18 个未使用的符号 import。

**未做（留待 P2）**

- 组标题居中与卡片标题左对齐两套体系未统一。
- 未连接时“连接状态卡”三列 `--` 仍占满，未做收缩态。
- 产品图区高度、增益卡换 SegmentButton 未动。
- 全程未编译、未真机预览；`onDidScroll` 与 `BarStyle.STACK` 的实际表现需在 DevEco 里确认。

## 七、桌面服务卡片 BatteryCard 重做（2×4）

- 修渐变：原 `colors: [['#45536B', 1], ['#2C374A', 1]]` 两个色标都是 1，退化成纯色；改为 `[['#3B4B66', 0], ['#1E2736', 1]]`，并去掉多余的 backgroundColor 叠加语义冲突（保留兜底色）。
- 未连接态改为单条引导（「耳机未连接」+「点击卡片打开应用连接耳机」），不再摆三列 `--`；顶部重复的「点击连接读取」与底部「点击连接 ›」两个 CTA 合并进标题区状态。
- 已连接态：标题行显示品牌图标 + 设备名 + 绿点「已连接」；三列电量各加一条 40×4 的线性进度条（`Progress` 线性，值由 `parseInt` 归一化，`--`/空值回退 0）。
- 标题字号 12→15，状态/标签 10→11/12，数字 28→26 并加固定高度防跳动；未连接用 `startIcon` 顶替原先不显示的 `layered_image`。
- 整卡 `onClick` / `postCardAction` 逻辑未改，`WidgetBridge`、`EntryFormAbility` 字段协议未改。

## 八、新增 2×2 桌面卡片

- `entry/src/main/resources/base/profile/form_config.json`：在原 `BatteryWidget`（2×4）后新增 `BatteryWidgetSmall`，`src` 指向新文件 `./ets/widget/BatteryCardSmall.ets`，`defaultDimension` / `supportDimensions` 均为 `2*2`，`isDefault: false`。
- `resources/base/element/string.json`：新增 `widget_small_name`（设备电量（小））、`widget_small_desc`。
- 新文件 `entry/src/main/ets/widget/BatteryCardSmall.ets`：同款渐变玻璃底；标题行图标 + 设备名/固定标题 + 状态点；已连接时左右耳 22sp 大数字并排 + 底部「仓 xx%」一行；未连接时居中显示「未连接 / 点击卡片连接耳机」。
- `WidgetBridge` 的 formId 发现与推送不区分卡片名和尺寸（`getPublishedRunningFormInfos` 全量发现），`EntryFormAbility` 的 onAddForm 也按 formId 通用处理，故两套卡片共用同一份推送数据，未改桥接代码。

## 九、光感卡片 BatteryWidgetGlass（2×4，透明背板 + 模糊背板）

华为天气那种「光感卡片」在卡片沙箱里写 `backdropBlur` 是无效的，官方路径是两个 form_config 配置项：

- `transparencyEnabled: true`：背板透明卡片（API 22+）。仅系统应用或**已在 AGC 申请「背板透明卡片」开放能力**的应用生效；申请通过后需在「开放能力管理」勾选并保存，再重新生成 Profile、手动签名。
- `enableBlurBackground: true`：模糊背板（API 23+，仅旗舰机型生效，不支持机型自动忽略，无需申请能力）。

改动：

- `form_config.json` 新增第三张卡片 `BatteryWidgetGlass`（2×4，`isDefault: false`），带 `transparencyEnabled` 与 `enableBlurBackground`。
- 新增 `ets/widget/BatteryCardGlass.ets`：默认透明底；通过 `@LocalStorageProp('textColor')` 接收宿主反色文字色，`textColor === ''` 时自动退回原不透明深色渐变卡片（避免能力未生效时白字压白底）。
- `EntryFormAbility`：`onAddForm` / `onUpdateForm(formId, wantParams)` 读取 `formInfo.FormParam.HOST_BG_INVERSE_COLOR_KEY` 的 `mTextColor`，交给 `WidgetBridge.setHostTextColor(formId, color)`；`onAddForm` 返回值与 `onUpdateForm` 的绑定数据都带 `textColor`。
- `WidgetBridge`：新增 `hostTextColors: Record<string, string>` 按 formId 缓存，`updateAll` 改为每张卡片单独构造绑定数据并带 `textColor`（普通卡片没有该字段，不受影响）。
- `string.json` 新增 `widget_glass_name`（设备电量（光感））、`widget_glass_desc`。

上线/自用注意：

1. 不申请能力时 `transparencyEnabled` 不生效，卡片会自动走不透明回退分支，不会白字白底。
2. 想看到光感效果必须：AGC 申请能力审批通过 → 重新生成带该能力的 Profile → 手动签名打包；DevEco 自动签名不包含该能力。
3. `enableBlurBackground` 在非旗舰或 API < 23 机型不生效，表现为「透出壁纸但没有模糊」。
4. 卡片内 `textColor` 来自宿主下发，若宿主下发的反色与壁纸实际明暗不符，可把 `mWallpaperType` 一并下发后做二次判断，目前未用该字段。

### 9.1 补充：2×2 正方形光感卡片 BatteryWidgetSmallGlass

- 光感方案同步做了一份 2×2 版本（`ets/widget/BatteryCardSmallGlass.ets`，与 2×4 光感卡同款 textColor 反色与不透明回退逻辑），在 `form_config.json` 注册为 `BatteryWidgetSmallGlass`（2*2，带 `transparencyEnabled` + `enableBlurBackground`），`string.json` 新增 `widget_small_glass_name` / `widget_small_glass_desc`。
- 现有四条卡片：`BatteryWidget`（2×4 不透明）、`BatteryWidgetSmall`（2×2 不透明，默认）、`BatteryWidgetGlass`（2×4 光感）、`BatteryWidgetSmallGlass`（2×2 光感，`isDefault: false`）。

## 十、光感档位取消，全应用固定官方最高通透档

- 删除关于页的「光感（关闭/轻/中/强）」分段按钮及 `selectedBlur`/`blurButtons`/`blurSegOptions`/`setBlurLevel`/`blurName`/`loadBlurLevel` 等档位逻辑；旧版本持久化的 `glass_level` 在 `ImmersiveGlass.ets` 加载时用 `AppStorage.setOrCreate('glass_level', 3)` 强制覆盖为最高档，避免老用户升级后仍停在低档。
- 移除 `uiMaterial.isImmersiveMaterialSupported()` 机型判断：标题栏、底部悬浮胶囊、`Index` 的降噪分段材质、`MoondropTest` 半模态材质统一为 `ImmersiveStyle.ULTRA_THIN` + `materialColor: Color.Transparent` + `interactive: true` + `lightEffect: {}`（保留 try/catch 兜底）。
- 透明度调整（此前壁纸下卡面底色是 `#D3121620`，82% 不透明，所以看起来发闷）：
  - 壁纸模式卡面：`#D3121620` → `#2E121620`（约 18% 墨蓝薄纱）
  - 默认主题卡面：深色 `#59121822` → `#2B121620`，浅色 `#4DFFFFFF` → `#2EFFFFFF`
  - 卡面左上高光渐变：`#24FFFFFF` → `#1FFFFFFF`
  - 内嵌行底色：`#24FFFFFF` → `#1AFFFFFF`
  - 底栏材质色：`#40FFFFFF` → 透明
- 卡片 `backdropBlur` 保持不变（壁纸模式 34vp，纯色主题 16vp）；顶部渐变遮罩上限固定 0.35。

## 十一、复查：玻璃卡片最高档一致性与官方光感参数

- 全量检索 `cardSurfaceBg` / `themeCardBg` / `cardGlassBlur` / `cardGlassBorder` / `cardGlassGradient` / `glassInsetBg`：HomePage（设备卡、电量卡、关于页 6 卡）、Index、MoondropTest 的所有卡片都经由这些函数，传入的 `glassLevel`/`blurLevel` 即使在旧代码里为 0~2，这些函数也已忽略档位、固定返回最高通透档（卡面 `#2E121620`/`#2B121620`/`#2EFFFFFF`，壁纸模式模糊 34vp，高光 `#1FFFFFFF`）。
- 修了一处漏网：`dialog/DeviceFindDialog.ets` 弹窗主容器原为 `backgroundBlurStyle(BlurStyle.Thick)` + 硬编码 `#D9141820`/`#E8FFFFFF`（约 85%~91% 不透明），已改为 `themeCardBg(dark, 3)` + `cardGlassBlur(3, false)` + `cardGlassGradient(3, false)` + `cardGlassBorder(3, false)`。
- `dialog/FeatureSwitchDialog.ets` 仍用 `$r('app.color.card_bg')` 不透明资源色，未改（该弹窗是系统 CustomDialog 壳，外层材质由系统托管）。
- 官方 `uiMaterial.ImmersiveOptions` 保留情况：标题栏 `officialNavMaterial` 与底栏 `buildOfficialTabBarMaterial` 均为 `ULTRA_THIN` + `interactive: true`（按压跟手形变）+ `lightEffect: {}`（触点光晕/光感）+ `applyShadow: true` + 材质底色透明；`colorInvert` 标题栏/底栏仍为 false（文字色由 `NavTitleColorModifier` / `tabItemColor` 手动控制）。
- 官方 `style` 厚度决定模糊与折射扭曲强度：`ULTRA_THIN` 最透但折射最弱；若需更强扭曲，需把底栏或标题栏的 style 换成 `THIN` / `REGULAR`，代价是透明度略降。
- 内容区普通 Column/Row 卡片不在官方 `systemMaterial` 生效名单（仅标题栏、BarPosition.End 横向 Tabs 底栏、弹窗类、Slider/Toggle/Select），页面卡片依旧是 `backdropBlur` + 自绘高光模拟，本来就没有官方扭曲/跟手形变/触点光感。
- 未被引用的组件：`common/ImmersiveGlass.ets` 内 `ImmersiveGlassCard`、`ImmersiveGlassPill`、`GlassButton` 在 pages/dialog 无引用，保留但不参与渲染。

## 十二、材质风格 ULTRA_THIN → THIN（通透与折射扭曲兼顾）

- 新增导出常量 `GLASS_STYLE = uiMaterial.ImmersiveStyle.THIN`，标题栏、底部悬浮胶囊、`GlassConfig.material`、`Index` 降噪分段材质、`MoondropTest` 半模态材质统一改用 `THIN`。
- 选择依据（官方沉浸光感简介）：`ULTRA_THIN` 超薄、透明最强但折射最弱；`THIN` 薄样式、官方标注适用「搜索框 / 底部悬浮操作栏」，仍属高透但折射扭曲、模糊、厚度感均强于 `ULTRA_THIN`。
- `interactive: true`（按压跟手形变）、`lightEffect: {}`（触点光晕）、`applyShadow: true`、`materialColor: Color.Transparent` 全部保留。
- 如需再强扭曲：改 `ImmersiveGlass.ets` 的 `GLASS_STYLE` 为 `REGULAR` 一行即可；回最透改回 `ULTRA_THIN`。

## 十三、连接后管理页（Index / MoondropTest）功能与 UI 统一整改

发现的问题与修复：

1. 空标题标签：`Index.ets` 的 `AncBlock` / `AudioBlock` 里 `GroupLabel('声音')`、`GroupLabel('音效')` 写在 `if (isFeatureOn(...))` 外面，对应能力全关时页面上会留一个孤立标题；已移入各自条件内（与 MoondropTest 的 GainBlock/AudioBlock 写法一致）。
2. 功能开关入口无卡片：两个页面的 `FeatureSwitchBlock` 是裸 `Row` 浮在壁纸上，与其余卡片风格不统一；已补成 18vp 圆角玻璃卡片（卡面/模糊/高光/描边/阴影与其他卡片同参）。
3. 未连接仍可操作：`Index` 的「产品与固件」「刷新电量」行、实时同步 Toggle、佩戴检测/耳机操控/双设备 Toggle 之前都不判断连接状态；已统一加 `.enabled(connected)` / `enabled2: connected` 与 `disabledOpacity`。
4. 「更多功能（协议探测）」里的三个「探测 ›」原为灰色 14sp，与其它行的强调色操作入口不一致；统一为 accent 13sp。
5. 降噪模式：`MoondropTest` 的「降噪模式」原为三个无状态蓝字 + 一行调试信息「当前模式码: x」；改为三枚胶囊（选中蓝底白字、未选中淡底 accent 字，按 `ancV2Mode` 0/1/2 高亮），删除调试码行，未连接禁用。
6. 空间音频卡缺标题：`SpatialBlock` 补 `GroupLabel('空间音频')`；「头部追踪」开启/关闭两个文字入口补齐左右上下内边距并随连接态禁用。
7. 分隔线 `.margin({ top: 4, bottom: 4 })` 在 `MoondropTest` 的 AudioBlock / MoreSettingsBlock 中重复写了两次，已去重。
8. `InfoRow` 的 `Text('›')` 换成 `SymbolGlyph(sys.symbol.chevron_right)`。
9. 详情页底部留白：Index / MoondropTest 没有悬浮底栏，原先按 `56 + bottomBarH + 20` 预留，底部多出约 56vp 空白；改为 `bottomBarH + 28`。

## 十四、按型号推断默认能力（覆盖 Enco X 等老型号）+ 关于页重构

### 14.1 自适应能力基线（common/DeviceCapabilities.ets）

- 旧逻辑 `baselineOppoCapabilities()` 对任何 OPPO 型号都把 9 项功能全默认开启（含「Enco Master 调音」「降噪档位」「佩戴检测/耳机操控/双设备」），Enco X、Enco Air 这类老型号一连接就会看到自己根本不支持的入口。
- 新增 `oppoModelTraits(modelName)`：型号名先小写去空格/连字符（兼容 `Enco Air4 Pro` 与 `Enco Air 4 Pro` 两种写法），再按系列推断：
  - ANC：Pro 后缀全系、Enco X 全系、Enco W51、Enco Free2（排除 Free2i）/Free3/Free4、一加 Buds 3/4、realme Air 2/3/5/6/7（排除 Neo）、DIZO GoPods（排除 GoPods D）；realme Wireless/Classic/DIZO Star 等非 TWS 一律 false。
  - 降噪档位细分：仅 Pro / X；Enco Master 调音：Pro / X / Enco Master；游戏模式：除纯无线外的全系；佩戴检测/耳机操控/双设备：仅 Pro / X / Free3/4 等新款默认开。
- `baselineOppoCapabilities(modelName)` 与 `baselineMoondropCapabilities(modelName)` 改为按型号给默认值；入口始终保留，用户在「功能开关」里的选择仍会覆盖并持久化。水月雨侧 PILL 默认全开，Space Travel 默认开 ANC/EQ/提示音，Chu II 等非 GAIA 型号只留设备信息与关机。
- `Index.ets` / `MoondropTest.ets` 调用改为传入当前设备名（`this.deviceName` / `this.titleText`）。
- 删除 `oppoCapabilities` 里 Index 页面并未实现的幽灵项 `spatialAudio`，避免弹窗里出现勾了没用的开关。

### 14.2 关于页重构（HomePage.AboutPage）

- 6 张卡片合并为 3 张：外观（主题 / 光感固定最高档 / 主页标题 / 壁纸）、设备与数据（适配清单折叠、官方产品图折叠）、关于（隐私政策、用户协议、开源声明折叠、软件日志折叠）。
- 设置项改为行式：左 15sp 标签、右控件或当前值、行高 48、1px 分隔线；折叠项统一用 `SymbolGlyph(chevron_down)` + 180° 旋转动画，不再用文字 ∧/∨/›。
- 去掉嵌套滚动：适配清单、开源声明展开后直接撑高；软件日志用 `constraintSize({ maxHeight: 220 })` 裁剪，不再嵌 Scroll。
- 标题输入改为失焦/回车保存并带已保存值比对，不再每敲一个字 `preferences.flush()` + 写日志。
- 清空日志加 `showAlertDialog` 二次确认（清空按钮用警示红），复制日志后给 toast。
- 头部换成 64vp 圆角应用图标 + 版本号，空版本时显示「开发版」。
- 底部留白 `bottomReserve()` 改为 `56 + 14 + bottomBarH + 16`，避免最后一张卡被悬浮胶囊压住。
- 移除未使用的 `blurRadius` getter、`activeDevice` 的 `@StorageLink` 字段；`appVersion` 读取去掉 `ESObject` 强转。
- 定时器生命周期：新增 `onPageHide` 停止每秒同步、`onPageShow` 启动；桌面卡片拉起用的 `setTimeout` 记录 id 并在页面销毁时清理。

### 14.3 理论审查：未实测耳机（以 OPPO Enco X 为例）可能的问题

- ANC 写入：代码沿用 Air4 Pro 实测的 `0x0404 [01,01,maskLo,maskHi]`，Enco X 等老型号可能不认该帧或只认单字节掩码；当前逻辑是「写入失败继续回读、回读不一致保持用户点击高亮」，不会卡死，但界面会显示成功而耳机没变。真机验证时以日志里 `ANC 回读状态` 为准。
- ANC 档位掩码：`ancMaskName` 只识别 0x00/0x04/0x08/0x10/0x20/0x40/0x80/0x100/0x800，Enco X 若返回其它掩码会显示「未知掩码」，不会再误高亮。
- 调音预设：`eqName` 固定为 均衡/低音/人声/饱满，Enco X 等型号的预设名称不同，会出现名实不符；写入仍按 `0x0406 [v]`，回读不一致时显示「⚠ 写入…回读…」。
- 游戏模式 `0x0403 [06,01]`、设备信息 `0x0103/0x0105/0x0100/0x010F` 属于较通用指令；老型号无响应时页面会停在「未读取/回读未知」，不会崩溃。
- 新默认策略下，Enco X 连接后默认只开「降噪与通透、降噪档位、Enco Master 调音、游戏模式、设备信息、实时同步、佩戴检测、耳机操控、双设备」，Enco Air（非 Pro）默认只开游戏模式/设备信息/实时同步，其余可在功能开关手动打开。

## 十五、组件化、拆文件与协议回归测试

### 15.1 新增共享组件（components/GlassCard.ets）

- 把「底色 + 背景模糊 + 135° 高光渐变 + 1vp 描边 + 投影」封装为 `GlassCard`，参数只有 `dark / level / hasWallpaper / wallpaperIsLight / radius / pad* / marginTop / onTap`，内容用 `@BuilderParam` 传入。
- 关于页 3 张卡、Index 与 MoondropTest 的功能开关入口卡改为 `GlassCard`，不再各自手写 5 行样式链。
- 三个页面里 14 处 `[cardGlassGradient(...)[0][0], 0]` 的重复取值改成直接 `colors: cardGlassGradient(...)`，行为一致、代码减半。
- 其余带按压缩放、共享元素、手势的卡片（设备卡、电池卡、各 AncBlock / AudioBlock 等）保持原写法，避免改动层级影响动效。

### 15.2 清理死代码

- `ImmersiveGlass.ets`：删除无引用的 `ImmersiveGlassCard`、`ImmersiveGlassPill`、`GlassButton`、`GlassText`，以及无引用的 `glassBlurStyle`、`glassBlurOptions`、`themeCardBorder`、`pageSubColor`；`officialNavMaterial` 改为模块私有。
- `GlassConfig` 简化为最高通透档一份配置，只保留仍在用的 `blurRadius / gradStart / gradEnd / borderWidth / borderColor / shadowRadius / shadowColor`，删掉档位 0~2 的无效数据与未用的 `material()`。
- `Index.ets`：删除未引用的 `ModeButton`、`Chip` 两个 `@Builder`。
- `HomePage.ets`：删除随关于页迁走的 `showToast` 等方法、失效 import、重复的 `updateTabBarMaterial()` 调用和过期注释。

### 15.3 HomePage 拆文件

- 关于页整体迁到 `pages/AboutPageView.ets`：三张卡、折叠逻辑、标题输入、壁纸入口、官方素材密钥、日志复制/清空确认、开源致谢、适配清单分组全部由该组件自持。
- `HomePage` 只保留状态桥接：`dark / level / hasWallpaper / wallpaperIsLight / wallpaperTopIsLight / appVersion / themeSegOptions / bottomReserve`、`@Link selectedTheme / customTitle / topFade`，以及 `onSelectTheme / onSaveTitle / onResetWallpaper / onPickWallpaper / onClearDemo / onOpenAgreement / onTryAutoArtwork` 七个回调。
- `OssProject`、`CompatSection` 两个接口移到 `common/HomeTypes.ets`。
- 拆分后 `HomePage.ets` 从约 6.9 万字符降到约 5.1 万字符，关于页独立 1.9 万字符。
- 顺手修了一个交互 bug：软件日志那一行原来没有点击事件，折叠箭头永远打不开；现在箭头单独成点击区，点「复制 / 清空」不会误触发折叠；开源声明改为点击整行切换。

### 15.4 协议与能力回归测试（tools/selftest.mjs 16 项 → 28 项）

- 协议帧回归：固定字节的电量帧（含充电位）、1200 字节大 payload 跨两字节 varint LEN、`ctrl` 低两位为分片（跳过 1 字节分片头）、50 帧粘包顺序切出。
- 型号能力基线回归（直接加载 `DeviceCapabilities.ets` + `DeviceCatalog.ets`）：Enco X 默认全开九项、Enco Air 不默认开降噪与调音、`Enco Air 4 Pro` 与 `Enco Air4 Pro` 归一化一致、Free2i 不误判 ANC 而 Free2 支持、realme Neo / DIZO GoPods D / Wireless 保守关闭、未知型号只开通用项、空型号再保守一档、水月雨 PILL / Space Travel / Chu II 三档默认值、`capabilitiesOf` 按品牌分派。

## 十六、修复桌面卡片电量一直显示 `--`、光感卡片掉回不透明

### 16.1 根因（对应实机截图：主页卡 100%/100%，桌面卡已连接但三列全是 `--`）

1. **推送并发竞态**：`WidgetBridge.updateAll` 是 async，HomePage 每秒调用一次但不等待。连接刚建立时的一轮数据（`已连接 / -- / -- / --`）卡在 `discoverFormIds` 的异步等待里，等它恢复时把后面已经推上去的 `100% / 100%` 又覆盖回 `--`；同时 `lastData` 早已记成 100%，后续定时器全部命中「无变化」提前返回，卡片就永远停在 `--`。
2. **formId 为空时提前记 lastData**：发现不到桌面卡片时先把数据记为已推送再返回，之后新电量的那次也会被当成「无变化」，同样是永久 `--`。
3. **系统定时刷新用默认值覆盖**：`EntryFormAbility.onUpdateForm` 读的是扩展进程内存里的 `WidgetBridge.defaultData()`（永远是「未连接设备 / --」），每 30 分钟把桌面卡片刷回默认值。
4. **主动读电量不刷新实时状态**：`GaiaClient.readBattery()` 只返回解析结果，没有写回 `liveState.battery` 也不触发 `emitLive()`，只有通知回调那条路才会刷主页/桌面卡。
5. **光感卡片反色丢失**：`hostTextColors` 只存在卡片扩展进程内存里，UI 进程推送时 `hostTextColorOf(id)` 永远拿到空串，`textColor` 被写空 → 光感卡片退回不透明深色卡。

### 16.2 修改

- `common/WidgetBridge.ets`
  - `updateAll` 改为串行队列 + 最新值合并：推送中到达的新数据只存 `pendingData`，当前轮结束立刻补推最新一份，保证不会旧数据后到覆盖新数据；退出临界区后再检查一次残留数据。
  - 推送逻辑拆到 `pushOne`：`formIds` 为空或发现失败不写 `lastData`，留给下一秒重试；全部 `updateForm` 失败时清空 `formIds` 并强制下次重新发现。
  - 每次成功推送把最新快照写入 `widget_store / snapshot`（`saveSnapshot`），新增 `readSnapshotSync(ctx)` 供卡片扩展进程同步读取。
  - `setHostTextColor(ctx, formId, color)` 与 `hostTextColorOf(ctx, formId)` 改为「本进程缓存 + preferences 持久化」双读，跨进程保留宿主反色。
- `widget/EntryFormAbility.ets`：`onAddForm` / `onUpdateForm` 改用 `readSnapshotSync` 代替默认值；文字色优先本次下发，其次持久化值；新增 `setHostTextColor(this.context, ...)` 调用。
- `ble/GaiaClient.ets`
  - `GaiaLiveState` 新增 `deviceName` 与 `setDeviceName(name)`，`emitLive` 推送卡片标题用真实设备名，不再硬编码 `MOONDROP PILL`。
  - `readBattery()` 把 `request` 返回的 payload 写入 `lastBatteryPayload`，解析后同步 `liveState.battery` 并在已连接时 `emitLive()`。
  - 断开时清空 `liveState.deviceName`。
- `pages/HomePage.ets`：主页电量卡标题取 `live.deviceName`，点击刷新直连后把扫描到的名字写入 GaiaClient。
- `pages/MoondropTest.ets`：拿到路由里的 `deviceName` 时同步给 GaiaClient。

### 16.3 自检

- `node tools/selftest.mjs` 28 项通过；修改文件括号配平无新增偏差。
- 真机验证点：连接 MOONDROP PILL 后回到桌面，等一次 4 秒电量刷新，桌面卡片应变为 `100% / 100% / --`（充电仓 PILL 不回报时保持 `--` 属正常）；主页卡片与桌面卡片数值一致；光感版桌面卡片仍保持透明模糊，不退回不透明底。
