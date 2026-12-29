import { router, window, KeyboardAvoidMode as ArkKeyboardAvoidMode } from '@kit.ArkUI';
import uiMaterial from '@ohos.arkui.uiMaterial';
import { common, bundleManager, ConfigurationConstant } from '@kit.AbilityKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { preferences } from '@kit.ArkData';
import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { connection } from '@kit.ConnectivityKit';
import { HdsNavigation, HdsNavigationTitleMode, ScrollEffectType, ScrollEffectOptions, SystemMaterialParams, HdsBarWidthRangeOptions, HdsTabsBackgroundStyle, hdsMaterial, HdsTabs } from '@kit.UIDesignKit';
import { SegmentButton, SegmentButtonOptions, SegmentButtonTextItem, ItemRestriction, SymbolGlyphModifier } from '@kit.ArkUI';
import { APP_LOG_KEY, appendAppLog, clearAppLog } from '../common/AppLog';
import { GlassConfig, ImmersiveGlassCard, ImmersiveGlassPill, themeCardBg, cardSurfaceBg, cardGlassBlur, cardGlassBorder, cardGlassGradient, themeCardBorder, glassBlurStyle, glassBlurOptions, glassInsetBg, onBgMainColor, onBgSubColor, buildOfficialNavTitleOptions, officialNavMaterial } from '../common/ImmersiveGlass';
import { DeviceFindDialog } from '../dialog/DeviceFindDialog';
import { checkOfficialPrivacyOnLaunch, getOfficialAgreementUrls, PRIVACY_LOCAL_SUMMARY, AGREEMENT_LOCAL_SUMMARY } from '../common/OfficialPrivacy';
import { DeviceBrand, EarbudDevice, OPPO_MODEL_NAMES, MOONDROP_MODEL_NAMES, defaultHomeDevices, deviceImageOf, sharedIdOf } from '../common/DeviceCatalog';
import { addHomeDevice, loadHomeDevices, removeHomeDevice, saveHomeDevices, loadArtworkKey, saveArtworkKey } from '../common/DeviceStore';
import { tryFetchOfficialArtwork } from '../common/OppoArtwork';
import { savePairedDevice } from '../common/SettingsStore';
import { GaiaClient, GaiaBattery } from '../ble/GaiaClient';
import { OppoLiveCache } from '../common/OppoLiveCache';
import { OppoSession } from '../spp/OppoSession';
import { CaseBatteryIcon } from '../common/CaseIcon';
import { isOppoFamily } from '../common/DeviceCatalog';
import { WidgetBridge, WidgetBatteryData } from '../common/WidgetBridge';

/**
 * 主页：设备卡片 + 底部 HdsTabs 三页（设备/日志/关于）
 * Tab 栏：官方沉浸光感悬浮胶囊
 * 背景：可自定义壁纸（相册选图保存到沙箱）
 */
@Entry
@Component
struct HomePage {
  @State appVersion: string = '';      // 从应用信息读取的版本号
  @State currentTab: number = 0;
  @State wallpaperPath: string = '';   // 当前壁纸（沙箱文件路径，空=纯色背景）
  @StorageLink('glass_level') blurLevel: number = 2;   // 全局光感档位：0=关闭 1=轻 2=中 3=强
  @State customTitle: string = '我的耳机';  // 可自定义标题
  @State tabOnLightBg: boolean = true; // 壁纸是否浅色（用于 Tab 反色适配）
  @State hidingCardId: string = '';    // 点击时淡出的卡片（副标题不参与一镜到底）
  @State pressedCard: string = '';     // 当前按压中的卡片 key，抬手/Cancel 必须归零，避免卡在缩放态
  // 主页官方风格设备电量服务卡片状态
  @State widgetConnected: boolean = false;
  @State widgetName: string = 'MOONDROP PILL';
  @State widgetLeft: string = '--';
  @State widgetRight: string = '--';
  @State widgetCase: string = '--';
  @State widgetBusy: boolean = false;
  @State widgetPressed: boolean = false;
  private widgetTimer: number = -1;
  @StorageLink(APP_LOG_KEY) appLogs: string = '';  // 全局日志
  @State logsExpanded: boolean = false;   // 日志默认折叠，点按钮展开
  @State ossExpanded: boolean = false;    // 开源声明默认折叠
  @StorageLink('activeDevice') activeDevice: string = '';  // 最近查看的设备类型（关于页图标用）
  @StorageLink('dark_theme') isDarkTheme: boolean = true;   // 全局深浅色主题（联动系统 colorMode）
  @StorageLink('wallpaper_is_light') wallpaperIsLight: boolean = true; // 壁纸整体亮度
  @StorageLink('wallpaper_top_is_light') wallpaperTopIsLight: boolean = false; // 壁纸顶部区域亮度
  @StorageLink('status_bar_h') statusBarH: number = 36; // 系统状态栏实际高度（vp）
  @StorageLink('bottom_bar_h') bottomBarH: number = 16; // 底部手势条/导航条实际高度（vp）
  @State homeDevices: EarbudDevice[] = defaultHomeDevices();  // 主页设备（默认只显示 OPPO 与水月雨）
  @State compatExpanded: boolean = false;   // 关于页「适配清单」折叠态
  @State artworkKeyInput: string = '';      // 本地配置的官方素材密钥（不写入源码）
  private longPressHandled: boolean = false; // 长按移除后拦截随后的 onClick
  private ossProjects: OssProject[] = [
    { name: 'MiuixMoondrop', desc: '水月雨 GAIA over BLE 协议参考（huime180/MiuixMoondrop）' },
    { name: 'FxxkMoondrop', desc: '水月雨 9ECA 服务与 A5 帧协议情报（bqj6666/FxxkMoondrop）' },
    { name: 'oneplus-buds-web', desc: 'OPPO 耳机协议分析参考（HXHGTS/oneplus-buds-web）' },
    { name: 'QuickBuds', desc: 'OPPO/一加/realme 型号表与协议资料（spizganed/QuickBuds）' },
    { name: 'OppoPodsManager', desc: 'OPOv1 帧格式与命令表参考（Zhaoyi-ya/OppoPodsManager）' },
    { name: 'EncoDeck', desc: '降噪掩码帧与型号配置参考（TIANLI0/EncoDeck）' },
    { name: 'BudsDesk', desc: '降噪掩码实测参考（shashank99928/BudsDesk）' },
    { name: 'OppoPods', desc: '官方产品图资源接口参考（Leaf-tk/OppoPods）' }
  ];
  @State selectedBlur: number[] = [2];     // SegmentButton 光感选中索引（@Link）
  @State selectedTheme: number[] = [1];    // SegmentButton 主题选中索引（@Link）
  private themeButtons: ItemRestriction<SegmentButtonTextItem> = [{ text: '浅色' }, { text: '深色' }];
  private blurButtons: ItemRestriction<SegmentButtonTextItem> = [{ text: '关闭' }, { text: '轻' }, { text: '中' }, { text: '强' }];
  @State themeSegOptions: SegmentButtonOptions = this.makeSegOptions(this.themeButtons, true);
  @State blurSegOptions: SegmentButtonOptions = this.makeSegOptions(this.blurButtons, true);
  /** 查找设备弹窗：扫描 OPPO / 水月雨，连接成功后加入主页并进入控制页 */
  private findDialogController: CustomDialogController = new CustomDialogController({
    builder: DeviceFindDialog({
      onConnected: (dev: EarbudDevice, demo: boolean): void => { this.onDeviceConnected(dev, demo); }
    }),
    autoCancel: true,
    alignment: DialogAlignment.Center,
    customStyle: true,
    width: '90%'
  });
  private prefName: string = 'home_settings';
  private wallpaperKey: string = 'wallpaper_path';
  private blurKey: string = 'blur_level';
  private titleKey: string = 'custom_title';
  private themeKey: string = 'dark_theme';


  /** 当前档位对应的模糊半径（px） */
  private get blurRadius(): number {
    return cardGlassBlur(this.blurLevel, this.wallpaperPath !== '');
  }

  onPageShow(): void {
    // 从详情页返回时恢复卡片副标题，避免共享元素位置错乱
    this.hidingCardId = '';
    this.updateStatusBarColor();
    this.reloadHomeDevices();
    this.syncWidgetFromLive();
    // 应用已在后台时点击桌面卡片：onPageShow 里消费拉起事件并自动连接/刷新
    if (WidgetBridge.consumeWidgetLaunch()) {
      setTimeout(() => { this.onWidgetTap(); }, 200);
    }
  }

  aboutToDisappear(): void {
    if (this.widgetTimer !== -1) {
      clearInterval(this.widgetTimer);
      this.widgetTimer = -1;
    }
  }

  aboutToAppear(): void {
    appendAppLog('=== 应用启动 HomePage ===');
    this.hidingCardId = '';
    this.selectedTheme = [this.isDarkTheme ? 1 : 0];
    this.refreshSegOptions();
    this.loadAppVersion();
    this.loadWallpaper();
    this.loadBlurLevel();
    this.updateTabBarMaterial();
    this.loadTitle();
    this.loadTheme();
    this.reloadHomeDevices();
    this.loadArtworkKey();
    checkOfficialPrivacyOnLaunch();
    this.syncWidgetFromLive();
    // 从桌面电量卡片点进来：自动连接并读取电量，随后实时推送回桌面
    if (WidgetBridge.consumeWidgetLaunch()) {
      setTimeout(() => { this.onWidgetTap(); }, 300);
    }
    if (this.widgetTimer === -1) {
      this.widgetTimer = setInterval(() => { this.syncWidgetFromLive(); }, 1000);
    }
    try {
      this.getUIContext().setKeyboardAvoidMode(ArkKeyboardAvoidMode.RESIZE);
    } catch (err) {}
  }

  /** 悬浮底栏高度 56 + 底部导航条/安全区 + 20vp 内容留白 */
  private bottomReserve(): number {
    return 56 + this.bottomBarH + 20;
  }

  /** 1 秒同步一次应用级实时状态到主页卡片与桌面服务卡片（只读内存，不产生蓝牙流量） */
  private syncWidgetFromLive(): void {
    const gaia = GaiaClient.shared();
    const live = gaia.getLiveState();
    let brand: string = '';
    if (gaia.isConnected()) {
      this.widgetConnected = true;
      brand = 'moondrop';
      this.widgetName = 'MOONDROP PILL';
      this.widgetLeft = live.battery.left >= 0 ? (live.battery.left + '%') : '--';
      this.widgetRight = live.battery.right >= 0 ? (live.battery.right + '%') : '--';
      this.widgetCase = live.battery.caseVal >= 0 ? (live.battery.caseVal + '%') : '--';
    } else if (OppoLiveCache.isConnected()) {
      const s = OppoLiveCache.snapshot;
      this.widgetConnected = true;
      brand = 'oppo';
      this.widgetName = s.deviceName !== '' ? s.deviceName : 'OPPO 耳机';
      this.widgetLeft = s.leftVal;
      this.widgetRight = s.rightVal;
      this.widgetCase = s.caseVal;
    } else {
      this.widgetConnected = false;
      this.widgetName = '未连接设备';
      this.widgetLeft = '--';
      this.widgetRight = '--';
      this.widgetCase = '--';
    }
    // 推送到桌面服务卡片（数据有变化才更新，避免频繁 IPC）
    const data: WidgetBatteryData = {
      left: this.widgetLeft,
      right: this.widgetRight,
      caseVal: this.widgetCase,
      deviceName: this.widgetName,
      statusText: this.widgetConnected ? '已连接 · 实时刷新' : '点击连接读取',
      connected: this.widgetConnected,
      brand: brand
    };
    try {
      WidgetBridge.updateAll(this.getUIContext().getHostContext() as common.UIAbilityContext, data);
    } catch (e) {}
  }

  /** 官方电量卡片点击：已连接立即刷新，未连接则建立长连接并读取电量 */
  private async onWidgetTap(): Promise<void> {
    if (this.widgetBusy) { return; }
    this.widgetBusy = true;
    try {
      if (GaiaClient.shared().isConnected()) {
        await GaiaClient.shared().refreshBatteryNow();
        this.syncWidgetFromLive();
        this.getUIContext().getPromptAction().showToast({ message: '电量已刷新', duration: 1200 });
        return;
      }
      if (OppoLiveCache.isConnected()) {
        await OppoLiveCache.refreshNow();
        this.syncWidgetFromLive();
        this.getUIContext().getPromptAction().showToast({ message: '电量已刷新', duration: 1200 });
        return;
      }
      // 未连接：优先水月雨缓存地址直连，失败再尝试 OPPO 配对设备
      const cached: string = AppStorage.get<string>('pillBleAddr') ?? '';
      let ok: boolean = false;
      if (cached !== '' || AppStorage.get<string>('activeDevice') !== 'oppo') {
        const found = await GaiaClient.shared().autoConnectByName('pill', 2500);
        ok = GaiaClient.shared().isConnected();
        if (ok) {
          await GaiaClient.shared().readBattery();
          this.widgetName = found !== null ? found.name : 'MOONDROP PILL';
        }
      }
      if (!ok) {
        const oppoId: string = this.findFirstOppoPairedId();
        if (oppoId !== '') {
          ok = await OppoLiveCache.connectDevice(oppoId,
            (payload: number[]): void => { this.applyWidgetOppoBattery(payload); },
            (): void => {}
          );
          if (ok) {
            this.widgetName = OppoLiveCache.snapshot.deviceName !== '' ?
              OppoLiveCache.snapshot.deviceName : 'OPPO 耳机';
          }
        }
      }
      this.syncWidgetFromLive();
      this.getUIContext().getPromptAction().showToast({
        message: ok ? '已连接并读取电量，实时刷新中' : '连接失败，请确认耳机已开机且未被其他设备占用',
        duration: 1800
      });
    } finally {
      this.widgetBusy = false;
    }
  }

  private findFirstOppoPairedId(): string {
    try {
      const ids: string[] = connection.getPairedDevices();
      for (const id of ids) {
        let name: string = '';
        try { name = connection.getRemoteDeviceName(id); } catch (e) { continue; }
        if (isOppoFamily(name)) { return id; }
      }
    } catch (e) {}
    return '';
  }

  private applyWidgetOppoBattery(payload: number[]): void {
    if (payload.length < 2 || payload[0] !== 0) { return; }
    const count: number = payload[1];
    let left: string = '--';
    let right: string = '--';
    let caseV: string = '--';
    for (let i: number = 0; i < count && (2 + i * 2 + 1) < payload.length; i++) {
      const idx: number = payload[2 + i * 2];
      const raw: number = payload[3 + i * 2];
      const text: string = raw === 0 ? '--' : ((raw & 0x7F) + '%');
      if (idx === 1) { left = text; }
      else if (idx === 2) { right = text; }
      else if (idx === 3) { caseV = text; }
    }
    OppoLiveCache.snapshot.leftVal = left;
    OppoLiveCache.snapshot.rightVal = right;
    OppoLiveCache.snapshot.caseVal = caseV;
    this.syncWidgetFromLive();
  }

  /** 显式按压态：用 onTouch 保证 Up/Cancel 一定回弹，不依赖 stateStyles 的隐式复位 */
  private pressScale(key: string): number {
    return this.pressedCard === key ? 0.97 : 1.0;
  }

  private pressBright(key: string): number {
    return this.pressedCard === key ? 1.08 : 1.0;
  }

  private onCardTouch(key: string, e: TouchEvent): void {
    if (e.type === TouchType.Down) {
      this.pressedCard = key;
    } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
      if (this.pressedCard === key) { this.pressedCard = ''; }
    }
  }

  /** 官方隐私托管：系统负责首启弹官方弹窗，本地只查询状态，绝不自弹重复弹窗 */
  private async openOfficialAgreement(isUserAgreement: boolean): Promise<void> {
    try {
      const urls: string[] = getOfficialAgreementUrls(isUserAgreement);
      if (urls.length > 0) {
        const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
        await ctx.openLink(urls[0]);
        return;
      }
    } catch (e) {}
    AlertDialog.show({
      title: isUserAgreement ? '用户协议（本地说明）' : '隐私政策（本地说明）',
      message: isUserAgreement ? AGREEMENT_LOCAL_SUMMARY : PRIVACY_LOCAL_SUMMARY,
      confirm: { value: '我知道了', action: () => {} }
    });
  }

  /** 调起华为官方标准化隐私弹窗（需已在开发者中心开启隐私托管） */
  /** 构造官方底栏 Tab 项：symbol 必须通过 TabBarSymbol + SymbolGlyphModifier 传入，
   *  传 $r('sys.symbol.xxx') 会被当成普通图片路径加载导致图标空白（iconStyle 仅对 SVG 生效） */
  private makeBottomTab(symbol: Resource, label: string): BottomTabBarStyle {
    const normalMod: SymbolGlyphModifier = new SymbolGlyphModifier(symbol)
      .fontSize(22)
      .fontColor([$r('sys.color.font_primary')]);
    const selectedMod: SymbolGlyphModifier = new SymbolGlyphModifier(symbol)
      .fontSize(22)
      .fontColor([$r('sys.color.brand')]);
    const tabSymbol: TabBarSymbol = { normal: normalMod, selected: selectedMod };
    return new BottomTabBarStyle(tabSymbol, label)
      .layoutMode(LayoutMode.VERTICAL)
      .verticalAlign(VerticalAlign.Center)
      .labelStyle({ selectedColor: $r('sys.color.brand'), unselectedColor: $r('sys.color.font_primary') });
  }

  /** 构造分段按钮配置（整体赋给 @State 以驱动 @ObjectLink 刷新） */
  private makeSegOptions(buttons: ItemRestriction<SegmentButtonTextItem>, dark: boolean): SegmentButtonOptions {
    // 官方 SegmentButton + 主题令牌约束选中/未选中文字色，避免深色下白底白字
    return SegmentButtonOptions.tab({
      buttons: buttons,
      fontSize: 13,
      selectedFontSize: 13,
      fontColor: $r('app.color.segment_unselected_text'),
      selectedFontColor: $r('app.color.segment_selected_text')
    });
  }

  private refreshSegOptions(): void {
    this.themeSegOptions = this.makeSegOptions(this.themeButtons, this.isDarkTheme);
    this.blurSegOptions = this.makeSegOptions(this.blurButtons, this.isDarkTheme);
  }

  /** 读取本地官方素材密钥配置 */
  private async loadArtworkKey(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.artworkKeyInput = await loadArtworkKey(ctx);
    } catch (err) {}
  }

  /** 读取主页设备列表（含查找设备后新增的设备），并尝试补齐官方产品图 */
  private devicesSignature(list: EarbudDevice[]): string {
    return list.map((d: EarbudDevice) => d.id + '|' + d.name + '|' + (d.imagePath ?? '') + '|' + (d.officialImagePath ?? '')).join(';');
  }

  private async reloadHomeDevices(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const rawLoaded: EarbudDevice[] = await loadHomeDevices(ctx);
      const loaded: EarbudDevice[] = rawLoaded;
      // 列表未变化时不替换引用，避免返回一镜到底时重建卡片 Image 导致闪帧
      if (this.devicesSignature(loaded) !== this.devicesSignature(this.homeDevices)) {
        this.homeDevices = loaded;
      }
      this.tryAutoArtwork();
    } catch (err) {}
  }

  /** 后台按 productId + 配色自动获取 OPPO 官方产品图（未配置密钥则跳过） */
  private async tryAutoArtwork(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      for (const dev of this.homeDevices.slice()) {
        if (dev.brand !== 'oppo' || dev.productId === undefined || dev.productId === '' ||
            (dev.imagePath !== undefined && dev.imagePath !== '') ||
            (dev.officialImagePath !== undefined && dev.officialImagePath !== '')) {
          continue;
        }
        const uri: string = await tryFetchOfficialArtwork(ctx, dev);
        if (uri !== '') {
          const nextList: EarbudDevice[] = await loadHomeDevices(ctx);
          if (this.devicesSignature(nextList) !== this.devicesSignature(this.homeDevices)) { this.homeDevices = nextList; }
        }
      }
    } catch (err) {}
  }

  /** 查找设备连接成功：保存到主页，并打开对应控制页 */
  private async onDeviceConnected(dev: EarbudDevice, demo: boolean): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.homeDevices = await addHomeDevice(ctx, dev);
      if (!demo) {
        // 不阻塞页面跳转，后台持久化
        savePairedDevice(ctx, dev.id, dev.name);
      }
      appendAppLog('主页新增设备' + (demo ? '（演示）' : '') + ': ' + dev.name + ' | ' + dev.id);
    } catch (err) {
      appendAppLog('保存设备失败: ' + (err as BusinessError).message);
    }
    const sid: string = sharedIdOf(dev);
    this.hidingCardId = sid;
    AppStorage.setOrCreate('activeDevice', dev.brand);
    router.pushUrl({
      url: dev.brand === 'moondrop' ? 'pages/MoondropTest' : 'pages/Index',
      params: { deviceId: dev.id, deviceName: dev.name, brand: dev.brand, sharedId: sid,
        demo: demo, imagePath: deviceImageOf(dev) }
    });
  }

  /** 移除已添加的设备（长按卡片） */
  private async removeDevice(dev: EarbudDevice): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.homeDevices = await removeHomeDevice(ctx, dev.id);
      this.getUIContext().getPromptAction().showToast({ message: '已移除 ' + dev.name, duration: 1500 });
      appendAppLog('主页移除设备: ' + dev.name);
    } catch (err) {}
  }

  /** 清除全部演示设备 */
  private async clearDemoDevices(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const next: EarbudDevice[] = this.homeDevices.filter((d: EarbudDevice) => !d.id.startsWith('demo_'));
      this.homeDevices = next;
      await saveHomeDevices(ctx, next);
      appendAppLog('已清除演示设备');
    } catch (err) {}
  }

  /** 设备卡片两两分组 */
  private devicePairs(): EarbudDevice[][] {
    const pairs: EarbudDevice[][] = [];
    for (let i: number = 0; i < this.homeDevices.length; i += 2) {
      pairs.push(this.homeDevices.slice(i, i + 2));
    }
    return pairs;
  }

  /** 适配清单分组（按品牌/协议族） */
  private compatSections(): CompatSection[] {
    const enco: string[] = [];
    const oneplus: string[] = [];
    const realme: string[] = [];
    for (const m of OPPO_MODEL_NAMES) {
      const lower: string = m.toLowerCase();
      if (lower.startsWith('oppo')) { enco.push(m); }
      else if (lower.startsWith('oneplus')) { oneplus.push(m); }
      else { realme.push(m); }
    }
    return [
      { title: 'OPPO Enco 系列（' + enco.length + '）', text: enco.join('、') },
      { title: '一加 Buds / Nord（' + oneplus.length + '）', text: oneplus.join('、') },
      { title: 'realme / DIZO（' + realme.length + '）', text: realme.join('、') },
      { title: '水月雨 GAIA over BLE（' + MOONDROP_MODEL_NAMES.length + '）',
        text: MOONDROP_MODEL_NAMES.join('、') + '；按 GAIA 协议特征识别同类耳机' }
    ];
  }

  /** 同步应用深浅色：颜色资源、系统组件、状态栏图标、全局 StorageLink 一起切换 */
  private applyColorMode(dark: boolean): void {
    this.isDarkTheme = dark;
    AppStorage.setOrCreate('dark_theme', dark);
    this.refreshSegOptions();
    this.updateTabBarMaterial();
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      ctx.getApplicationContext().setColorMode(dark
        ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
        : ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
    } catch (err) {}
    this.updateStatusBarColor();
  }

  /** 按壁纸顶部明暗设置状态栏图标颜色（深底白图标，浅底黑图标） */
  private updateStatusBarColor(): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const hasWallpaper: boolean = this.wallpaperPath !== '';
      const bottomLight: boolean = AppStorage.get<boolean>('wallpaper_is_light') ?? true;
      const topDark: boolean = hasWallpaper ? !this.wallpaperTopIsLight : this.isDarkTheme;
      const bottomDark: boolean = hasWallpaper ? !bottomLight : this.isDarkTheme;
      window.getLastWindow(ctx).then((win: window.Window) => {
        try {
          win.setWindowSystemBarProperties({
            statusBarColor: '#00000000',
            navigationBarColor: '#00000000',
            statusBarContentColor: topDark ? '#FFFFFF' : '#000000',
            navigationBarContentColor: bottomDark ? '#FFFFFF' : '#000000'
          });
        } catch (e) {}
      }).catch(() => {});
    } catch (err) {}
  }

  /** 读取用户深浅色主题偏好 */
  private async loadTheme(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const pref = await preferences.getPreferences(ctx, this.prefName);
      const dark: boolean = await pref.get(this.themeKey, true) as boolean;
      this.selectedTheme = [dark ? 1 : 0];
      this.applyColorMode(dark);
      this.updateStatusBarColor();
    } catch (err) {}
  }

  /** 保存深浅色主题偏好 */
  private async setTheme(dark: boolean): Promise<void> {
    this.selectedTheme = [dark ? 1 : 0];
    this.applyColorMode(dark);
    this.updateStatusBarColor();
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const pref = await preferences.getPreferences(ctx, this.prefName);
      await pref.put(this.themeKey, dark);
      await pref.flush();
      appendAppLog('主题已切换: ' + (dark ? '深色' : '浅色'));
    } catch (err) {}
  }

  /** 从应用包信息读取版本号（与 app.json5 保持一致） */
  private loadAppVersion(): void {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
      this.appVersion = (info.appInfo as ESObject).versionName as string;
      if (this.appVersion === undefined || this.appVersion === null || this.appVersion === '') {
        this.appVersion = this.getUIContext().getHostContext()!.resourceManager.getStringSync($r('app.string.app_version'));
      }
      appendAppLog('应用版本: ' + this.appVersion);
    } catch (err) {
      this.appVersion = '';
      appendAppLog('版本读取失败: ' + (err as BusinessError).message);
    }
  }

  /** 读取自定义标题 */
  private async loadTitle(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const pref = await preferences.getPreferences(ctx, this.prefName);
      const t = await pref.get(this.titleKey, '') as string;
      if (t !== '') { this.customTitle = t; }
    } catch (err) {}
  }

  /** 保存自定义标题 */
  private async saveTitle(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const pref = await preferences.getPreferences(ctx, this.prefName);
      await pref.put(this.titleKey, this.customTitle);
      await pref.flush();
      appendAppLog('标题已设为: ' + this.customTitle);
    } catch (err) {
      appendAppLog('标题保存失败: ' + (err as BusinessError).message);
    }
  }

  /** 读取沉浸光感档位（@StorageLink 已由 PersistentStorage 自动读回，这里仅同步选中态+日志） */
  private loadBlurLevel(): void {
    const v: number = Math.max(0, Math.min(3, Math.round(this.blurLevel)));
    this.selectedBlur = [v];
    appendAppLog('光感档位: ' + v + ' (' + this.blurName(v) + ')');
  }

  /** 设置沉浸光感档位（@StorageLink 写入即自动持久化） */
  private setBlurLevel(level: number): void {
    this.blurLevel = level;
    this.selectedBlur = [level];
    this.updateTabBarMaterial();
    appendAppLog('沉浸光感已设为: ' + this.blurName(level));
  }

  private blurName(level: number): string {
    return ['关闭', '轻', '中', '强'][level];
  }

  /** 读取已保存的壁纸路径 */
  private async loadWallpaper(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const pref = await preferences.getPreferences(ctx, this.prefName);
      const p = await pref.get(this.wallpaperKey, '') as string;
      if (p !== '') {
        const filePath = new fileUri.FileUri(p).path;
        if (fileIo.accessSync(filePath)) {
          if (this.wallpaperPath !== p) { this.wallpaperPath = p; }
          AppStorage.setOrCreate('globalWallpaper', p);
          appendAppLog('壁纸: 已加载 ' + p);
          this.detectWallpaperBrightness(p);
        } else {
          appendAppLog('壁纸: 文件不存在，使用纯色背景');
        }
      } else {
        appendAppLog('壁纸: 无保存的壁纸，使用纯色背景');
      }
    } catch (err) {
      appendAppLog('壁纸加载失败: ' + (err as BusinessError).message);
    }
  }

  /** 从相册选壁纸，复制到沙箱并保存 */
  private async pickWallpaper(): Promise<void> {
    try {
      appendAppLog('壁纸: 打开相册选择器');
      const picker = new photoAccessHelper.PhotoViewPicker();
      const option = new photoAccessHelper.PhotoSelectOptions();
      option.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      option.maxSelectNumber = 1;
      const result: photoAccessHelper.PhotoSelectResult = await picker.select(option);
      const uris: string[] = result.photoUris;
      appendAppLog('壁纸: 选择结果 ' + uris.length + ' 张');
      if (uris.length === 0) { return; }
      const uri: string = uris[0];
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      // 缩放到屏幕级尺寸并重编码 JPEG：避免详情页加载 12MP 原图首帧来不及解码而闪屏
      const dest = ctx.filesDir + '/wallpaper_' + Date.now() + '.jpg';
      await this.compressWallpaperToSandbox(uri, dest);
      // 删除旧壁纸文件
      if (this.wallpaperPath !== '') {
        try { fileIo.unlinkSync(new fileUri.FileUri(this.wallpaperPath).path); } catch (e) {}
      }
      const wallpaperUri = new fileUri.FileUri(dest).toString();
      const pref = await preferences.getPreferences(ctx, this.prefName);
      await pref.put(this.wallpaperKey, wallpaperUri);
      await pref.flush();
      this.wallpaperPath = wallpaperUri;
      AppStorage.setOrCreate('globalWallpaper', wallpaperUri);
      appendAppLog('壁纸: 已保存 ' + wallpaperUri);
      await this.detectWallpaperBrightness(wallpaperUri);
    } catch (err) {
      appendAppLog('壁纸失败: ' + (err as BusinessError).message);
    }
  }

  /** 恢复默认纯色背景 */
  private async resetWallpaper(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const pref = await preferences.getPreferences(ctx, this.prefName);
      await pref.put(this.wallpaperKey, '');
      await pref.flush();
      this.wallpaperPath = '';
      AppStorage.setOrCreate('globalWallpaper', '');
      this.tabOnLightBg = true;
      this.wallpaperTopIsLight = true;
      AppStorage.setOrCreate('wallpaper_is_light', true);
      AppStorage.setOrCreate('wallpaper_top_is_light', true);
      this.updateStatusBarColor();
    } catch (err) {}
  }

  /** 选图后先按 2 的幂下采样到约屏幕分辨率，编码成轻量 JPEG（解码快、内存小） */
  private async compressWallpaperToSandbox(srcUri: string, destPath: string): Promise<void> {
    let srcFile: fileIo.File | null = null;
    let destFile: fileIo.File | null = null;
    let src: image.ImageSource | null = null;
    let packer: image.ImagePacker | null = null;
    let pm: image.PixelMap | null = null;
    try {
      srcFile = fileIo.openSync(srcUri, fileIo.OpenMode.READ_ONLY);
      src = image.createImageSource(srcFile.fd);
      const info = src.getImageInfoSync();
      let sample: number = 1;
      while (sample < 16 && (info.size.width / sample > 1440 || info.size.height / sample > 2800)) {
        sample *= 2;
      }
      const opts: image.DecodingOptions = { sampleSize: sample, desiredPixelFormat: image.PixelMapFormat.RGBA_8888 };
      pm = await src.createPixelMap(opts);
      destFile = fileIo.openSync(destPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      packer = image.createImagePacker();
      await packer.packToFile(pm, destFile.fd, { format: 'image/jpeg', quality: 90 });
    } catch (err) {
      // 解码压缩失败时兜底直接复制原图
      try {
        if (srcFile !== null) { try { fileIo.closeSync(srcFile); } catch (e) {} srcFile = null; }
        if (destFile !== null) { try { fileIo.closeSync(destFile); } catch (e) {} destFile = null; }
        let s2: fileIo.File | null = null;
        let d2: fileIo.File | null = null;
        try {
          s2 = fileIo.openSync(srcUri, fileIo.OpenMode.READ_ONLY);
          d2 = fileIo.openSync(destPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
          fileIo.copyFileSync(s2.fd, d2.fd);
        } finally {
          if (s2 !== null) { try { fileIo.closeSync(s2); } catch (e) {} }
          if (d2 !== null) { try { fileIo.closeSync(d2); } catch (e) {} }
        }
      } catch (e) {}
    } finally {
      if (packer !== null) { try { packer.release(); } catch (e) {} }
      if (pm !== null) { try { pm.release(); } catch (e) {} }
      if (src !== null) { try { await src.release(); } catch (e) {} }
      if (srcFile !== null) { try { fileIo.closeSync(srcFile); } catch (e) {} }
      if (destFile !== null) { try { fileIo.closeSync(destFile); } catch (e) {} }
    }
  }

  /** 解码缩略图一次性读像素：计算整体亮度与顶部标题栏区域亮度（不阻塞导航动画） */
  private async detectWallpaperBrightness(uri: string): Promise<void> {
    let fd: number = -1;
    let pm: image.PixelMap | null = null;
    let src: image.ImageSource | null = null;
    try {
      const path: string = new fileUri.FileUri(uri).path ?? uri.replace('file://', '');
      fd = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY).fd;
      src = image.createImageSource(fd);
      const info = src.getImageInfoSync();
      let sample: number = 1;
      while (sample < 128 && (info.size.width / sample > 96 || info.size.height / sample > 96)) {
        sample *= 2;
      }
      const opts: image.DecodingOptions = { sampleSize: sample, desiredPixelFormat: image.PixelMapFormat.RGBA_8888 };
      pm = await src.createPixelMap(opts);
      const pmInfo = pm.getImageInfoSync();
      const w: number = pmInfo.size.width;
      const h: number = pmInfo.size.height;
      const buf: ArrayBuffer = new ArrayBuffer(w * h * 4);
      const region: image.PositionArea = {
        pixels: buf, offset: 0, stride: w * 4,
        region: { size: { width: w, height: h }, x: 0, y: 0 }
      };
      await pm.readPixels(region);
      const arr = new Uint8Array(buf);
      let sum: number = 0;
      let topSum: number = 0;
      let topCount: number = 0;
      const topRows: number = Math.max(1, Math.round(h * 0.15));
      for (let y: number = 0; y < h; y++) {
        for (let x: number = 0; x < w; x++) {
          const idx: number = (y * w + x) * 4;
          const lum: number = (arr[idx + 2] * 299 + arr[idx + 1] * 587 + arr[idx] * 114) / 1000;
          sum += lum;
          if (y < topRows) { topSum += lum; topCount++; }
        }
      }
      const avgLum: number = w * h > 0 ? sum / (w * h) : 255;
      const topLum: number = topCount > 0 ? topSum / topCount : 128;
      const topLight: boolean = topLum > 130;
      this.tabOnLightBg = topLight;
      this.wallpaperTopIsLight = topLight;
      AppStorage.setOrCreate('wallpaper_is_light', avgLum > 135);
      AppStorage.setOrCreate('wallpaper_top_is_light', topLight);
      this.updateStatusBarColor();
      appendAppLog('壁纸亮度 整体=' + avgLum.toFixed(0) + ' 顶部=' + topLum.toFixed(0) + ' → ' + (topLight ? '顶浅深字' : '顶深白字'));
    } catch (err) {
      const msg: string = err instanceof Error ? err.message : String(err);
      appendAppLog('亮度分析失败: ' + msg + '，按当前主题兜底反色');
      // 兜底跟随当前主题，避免浅色主题下被误判为暗壁纸
      const fallbackDark: boolean = this.isDarkTheme;
      this.tabOnLightBg = !fallbackDark;
      this.wallpaperTopIsLight = !fallbackDark;
      AppStorage.setOrCreate('wallpaper_is_light', !fallbackDark);
      AppStorage.setOrCreate('wallpaper_top_is_light', !fallbackDark);
      this.updateStatusBarColor();
    } finally {
      if (pm !== null) { try { pm.release(); } catch (e) {} }
      if (src !== null) { try { await src.release(); } catch (e) {} }
      if (fd >= 0) { try { fileIo.closeSync(fd); } catch (e) {} }
    }
  }

  /** 页签颜色：光感开启时用官方 sys.color 可反色资源，配合 TabBar ImmersiveMaterial 自动反色 */
  private tabItemColor(selected: boolean): ResourceColor {
    // 底栏胶囊为浅色磨砂玻璃，固定深灰未选中 + 品牌蓝选中，避免 colorInvert 把字反成白色看不见
    if (selected) { return '#0A84FF'; }
    // 官方浅色磨砂底栏上用近黑线性图标，避免亮壁纸下融进背景
    return this.blurLevel > 0 ? '#1C1C1E' : (this.isDarkTheme ? '#E8EDF5' : '#4A5260');
  }

  @Builder TabItem(symbol: Resource, label: string, index: number) {
    Column() {
      SymbolGlyph(symbol)
        .fontSize(20)
        .fontColor([this.tabItemColor(this.currentTab === index)])
      Text(label).fontSize(10).margin({ top: 1 })
        .fontColor(this.tabItemColor(this.currentTab === index))
    }.width('100%').height('100%').justifyContent(FlexAlign.Center)
  }

  /** 卡片背景色：深色为深灰玻璃、浅色为白玻璃，保证卡片文字对比度 */
  private cardBgColor(): ResourceColor {
    return themeCardBg(this.isDarkTheme, this.blurLevel);
  }

  private onBgMain(): string {
    return onBgMainColor(this.wallpaperPath !== '', this.wallpaperTopIsLight, this.isDarkTheme);
  }

  private cardPrimary(): string { return (!this.isDarkTheme && this.wallpaperPath === '') ? '#1A1A1A' : '#FFFFFF'; }
  private cardSub(): string {
    if (this.wallpaperPath !== '') { return '#C7FFFFFF'; } // 壁纸模式 78% 白字，保证副标题清晰
    return !this.isDarkTheme ? '#5A5E66' : '#D6DCE8';
  }
  private cardDivider(): string { return (!this.isDarkTheme && this.wallpaperPath === '') ? '#1A000000' : '#2EFFFFFF'; }
  private glassBtnBg(): string { return this.cardPrimary() === '#FFFFFF' ? '#26FFFFFF' : '#14000000'; }

  private onBgSub(): string {
    return onBgSubColor(this.wallpaperPath !== '', this.wallpaperIsLight, this.isDarkTheme);
  }

  /** 紧凑设备卡片（左右并列）：官方光感玻璃 + 随壁纸反色 */
  @Builder DeviceCard(title: string, subtitle: string, sharedId: string, imagePath: string,
    brand: DeviceBrand, onClick: () => void, onLongPress: () => void) {
    Column() {
      if (imagePath !== '') {
        Image(imagePath)
          .width(76).height(64).objectFit(ImageFit.Contain)
          .margin({ top: 12, bottom: 10 })
          .sharedTransition(sharedId, { duration: 400, curve: Curve.Friction })
      } else if (brand === 'oppo') {
        Image($r('app.media.enco_product'))
          .width(76).height(64).objectFit(ImageFit.Contain)
          .margin({ top: 12, bottom: 10 })
          .sharedTransition(sharedId, { duration: 400, curve: Curve.Friction })
      } else {
        Image($r('app.media.moondrop_product'))
          .width(76).height(64).objectFit(ImageFit.Contain)
          .margin({ top: 12, bottom: 10 })
          .sharedTransition(sharedId, { duration: 400, curve: Curve.Friction })
      }

      Text(title).fontSize(13).fontWeight(FontWeight.Bold)
        .fontColor(this.cardPrimary())
        .width('100%').height(24)  // 固定单行高度，保证两张卡片标题基线对齐
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .sharedTransition(sharedId + 'Title', { duration: 400, curve: Curve.Friction })
      Text(subtitle).fontSize(10)
        .fontColor(this.cardSub())
        .width('100%').height(14).margin({ top: 4 }).maxLines(1)
        .opacity(this.hidingCardId === sharedId ? 0 : 1)
        .transition(TransitionEffect.OPACITY.animation({ duration: 200 }))
    }
    .width('100%').height(180).padding(14).borderRadius(22)
    // 内容区不在官方托管范围：降级近似，非完整沉浸光感（强模糊 + 深色玻璃 + 1vp 高光内描边）
    .backgroundColor(cardSurfaceBg(this.isDarkTheme, this.blurLevel, this.wallpaperPath !== '', this.wallpaperIsLight))
    .backdropBlur(cardGlassBlur(this.blurLevel, this.wallpaperPath !== ''))
    .linearGradient({ angle: 135, colors: cardGlassGradient(this.blurLevel, this.wallpaperPath !== '') })
    .border({ width: 1, color: cardGlassBorder(this.blurLevel, this.wallpaperPath !== '') })
    .shadow({ radius: GlassConfig.get(this.blurLevel).shadowRadius, color: GlassConfig.get(this.blurLevel).shadowColor, offsetY: 4 })
    .scale({ x: this.pressScale(sharedId), y: this.pressScale(sharedId) })
    .brightness(this.pressBright(sharedId))
    .animation({ duration: 160, curve: Curve.EaseOut })
    .onTouch((e: TouchEvent) => { this.onCardTouch(sharedId, e); })
    .onClick(onClick)
    .gesture(LongPressGesture().onAction(() => { onLongPress(); }))
  }

  /** 华为官方服务卡片规范：24vp 圆角 / 16vp 内边距 / 标题区-数据区-操作区三段式 */
  @Builder BatteryWidgetCard() {
    Column() {
      // 标题区：设备图标 + 标题 + 连接状态
      Row({ space: 8 }) {
        Image(this.widgetConnected && this.widgetName.indexOf('OPPO') >= 0 ?
          $r('app.media.enco_product') : $r('app.media.moondrop_product'))
          .width(28).height(28).objectFit(ImageFit.Contain)
        Text('设备电量').fontSize(14).fontWeight(FontWeight.Medium)
          .fontColor(this.cardPrimary())
        Blank()
        Row({ space: 5 }) {
          Circle().width(6).height(6)
            .fill(this.widgetConnected ? $r('app.color.accent') : '#8099A8')
          Text(this.widgetConnected ? '已连接 · 实时刷新' : '点击连接读取')
            .fontSize(11).fontColor(this.widgetConnected ? $r('app.color.accent') : this.cardSub())
        }
      }.width('100%').height(28)

      // 数据区：左耳 / 右耳 / 充电仓（大号数字 + 分级标签，对齐官方服务卡片）
      Row() {
        Column() {
          Text(this.widgetLeft).fontSize(26).fontWeight(FontWeight.Bold)
            .fontColor(this.cardPrimary()).height(34).maxLines(1)
          Text('左耳 L').fontSize(12).fontColor(this.cardSub()).margin({ top: 4 })
        }.layoutWeight(1).alignItems(HorizontalAlign.Center)
        Column().width(1).height(48).backgroundColor(this.cardDivider())
        Column() {
          Text(this.widgetRight).fontSize(26).fontWeight(FontWeight.Bold)
            .fontColor(this.cardPrimary()).height(34).maxLines(1)
          Text('右耳 R').fontSize(12).fontColor(this.cardSub()).margin({ top: 4 })
        }.layoutWeight(1).alignItems(HorizontalAlign.Center)
        Column().width(1).height(48).backgroundColor(this.cardDivider())
        Column() {
          Text(this.widgetCase).fontSize(26).fontWeight(FontWeight.Bold)
            .fontColor(this.cardPrimary()).height(34).maxLines(1)
          Row() {
            CaseBatteryIcon({ color: this.cardSub() })
          }.height(20).justifyContent(FlexAlign.Center).margin({ top: 4 })
        }.layoutWeight(1).alignItems(HorizontalAlign.Center)
      }.width('100%').margin({ top: 12, bottom: 12 })

      // 操作区：设备名 + 点击指引
      Row() {
        Text(this.widgetBusy ? '正在连接并读取电量...' : this.widgetName)
          .fontSize(11).fontColor(this.cardSub()).layoutWeight(1)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.widgetConnected ? '刷新电量 ›' : '连接并读取 ›')
          .fontSize(12).fontColor($r('app.color.accent'))
      }.width('100%')
    }
    .width('100%').padding(16).borderRadius(24)
    .backgroundColor(cardSurfaceBg(this.isDarkTheme, this.blurLevel, this.wallpaperPath !== '', this.wallpaperIsLight))
    .backdropBlur(cardGlassBlur(this.blurLevel, this.wallpaperPath !== ''))
    .linearGradient({ angle: 135, colors: cardGlassGradient(this.blurLevel, this.wallpaperPath !== '') })
    .border({ width: 1, color: cardGlassBorder(this.blurLevel, this.wallpaperPath !== '') })
    .shadow({ radius: GlassConfig.get(this.blurLevel).shadowRadius,
      color: GlassConfig.get(this.blurLevel).shadowColor, offsetY: 4 })
    .scale({ x: this.widgetPressed ? 0.98 : 1.0, y: this.widgetPressed ? 0.98 : 1.0 })
    .brightness(this.widgetPressed ? 1.06 : 1.0)
    .animation({ duration: 160, curve: Curve.EaseOut })
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) { this.widgetPressed = true; }
      else if (e.type === TouchType.Up || e.type === TouchType.Cancel) { this.widgetPressed = false; }
    })
    .onClick(() => { this.onWidgetTap(); })
    .margin({ top: 8, bottom: 16 })
  }

  @Builder DeviceList() {
    Scroll() {
      Column() {
        this.BatteryWidgetCard()
        Row() {
          Text('常用设备').fontSize(15).fontWeight(FontWeight.Medium)
            .fontColor(this.onBgMain())
          Blank()
          Button() {
            Row({ space: 4 }) {
              Text('＋').fontSize(14)
                .fontColor(this.cardPrimary())
              Text('查找设备').fontSize(12)
                .fontColor(this.cardPrimary())
            }
          }
          .height(32).padding({ left: 12, right: 12 })
          .backgroundColor(cardSurfaceBg(this.isDarkTheme, this.blurLevel, this.wallpaperPath !== '', this.wallpaperIsLight))
          .backdropBlur(cardGlassBlur(this.blurLevel, this.wallpaperPath !== ''))
          .border({ width: 1, color: cardGlassBorder(this.blurLevel, this.wallpaperPath !== '') })
          .onClick(() => { this.findDialogController.open(); })
        }.width('100%').margin({ top: 8, bottom: 12 })

        ForEach(this.devicePairs(), (pair: EarbudDevice[]) => {
          Row({ space: 14 }) {
            ForEach(pair, (dev: EarbudDevice) => {
              Column() {
                this.DeviceCard(dev.name,
                  (dev.id.startsWith('demo_') ? '演示 · ' : '')
                    + (dev.brand === 'oppo' ? 'OPPO 系列 · 点击控制' : '水月雨 · 点击控制'),
                  sharedIdOf(dev),
                  deviceImageOf(dev),
                  dev.brand,
                  () => {
                    if (this.longPressHandled) {
                      this.longPressHandled = false;
                      return;
                    }
                    const sid: string = sharedIdOf(dev);
                    this.hidingCardId = sid;
                    AppStorage.setOrCreate('activeDevice', dev.brand);
                    router.pushUrl({
                      url: dev.brand === 'moondrop' ? 'pages/MoondropTest' : 'pages/Index',
                      params: { deviceId: dev.id, deviceName: dev.name, brand: dev.brand,
                        sharedId: sid, imagePath: deviceImageOf(dev) }
                    });
                  },
                  () => {
                    if (dev.id !== 'default_oppo' && dev.id !== 'default_moondrop') {
                      this.longPressHandled = true;
                      this.removeDevice(dev);
                    }
                  })
              }.layoutWeight(1)
            }, (dev: EarbudDevice) => dev.id)
          }.width('100%').margin({ bottom: 14 })
        }, (pair: EarbudDevice[]) => pair.map((d: EarbudDevice) => d.id).join('_'))

        Text('点击卡片进入控制 · 长按新增卡片可移除').fontSize(12)
          .fontColor(this.wallpaperPath !== '' ? '#FFFFFF' : this.cardSub())
          .padding({ left: 12, right: 12, top: 6, bottom: 6 }).borderRadius(14)
          // 壁纸模式下用深色玻璃胶囊托底，浅灰壁纸上不发虚
          .backgroundColor(this.wallpaperPath !== '' ? '#CC121620' :
            cardSurfaceBg(this.isDarkTheme, this.blurLevel, false, false))
          .backdropBlur(cardGlassBlur(this.blurLevel, this.wallpaperPath !== ''))
          .border({ width: 1, color: cardGlassBorder(this.blurLevel, this.wallpaperPath !== '') })
          .alignSelf(ItemAlign.Start).margin({ top: 8 })
      }
      .width('100%').padding({ left: 16, right: 16, top: 12, bottom: this.bottomReserve() })
    }.width('100%').height('100%')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }

  /** 复制全局日志到剪贴板 */
  private copyLogs(): void {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.appLogs);
      pasteboard.getSystemPasteboard().setData(data);
      appendAppLog('日志已复制到剪贴板');
    } catch (err) {
      appendAppLog('日志复制失败: ' + (err as BusinessError).message);
    }
  }

  @Builder AboutPage() {
    Scroll() {
      Column() {
        // 顶部品牌信息：布局起点由 HdsNavigation enableComponentSafeArea 自动避让标题栏
        Column() {
          Image($r('app.media.moondrop_product')).width(80).height(60).objectFit(ImageFit.Contain)
          Text('音频管家').fontSize(20).fontWeight(FontWeight.Bold)
            .fontColor(this.onBgMain())
            .margin({ top: 4 })
          Text('版本 ' + this.appVersion).fontSize(12)
            .fontColor(this.wallpaperPath !== '' ? (this.wallpaperTopIsLight ? '#4A4E55' : '#DCE2EC') : this.onBgSub())
            .margin({ top: 2 })
        }.width('100%').margin({ top: 0, bottom: 4 })

        // ===== 1. 外观与壁纸卡：GlassConfig 高透磨砂玻璃（backdropBlur 跟随圆角与滚动，不用 backgroundBlurStyle） =====
        Column() {
          Text('外观').fontSize(14).fontWeight(FontWeight.Medium)
            .fontColor(this.cardSub()).width('100%')
            .margin({ bottom: 10 }).textAlign(TextAlign.Center)
          Column() {
            SegmentButton({
              options: this.themeSegOptions,
              selectedIndexes: $selectedTheme,
              onItemClicked: (index: number): void => { this.setTheme(index === 1); }
            }).width(240).height(36)
          }.width('100%')

          Text('光感').fontSize(14).fontWeight(FontWeight.Medium)
            .fontColor(this.cardSub()).width('100%')
            .margin({ top: 20, bottom: 10 }).textAlign(TextAlign.Center)
          Column() {
            SegmentButton({
              options: this.blurSegOptions,
              selectedIndexes: $selectedBlur,
              onItemClicked: (index: number): void => { this.setBlurLevel(index); }
            }).width('100%').height(36)
          }.width('100%')
          Text('调节卡片毛玻璃强度').fontSize(11).fontColor(this.cardSub())
            .width('100%').textAlign(TextAlign.Center).margin({ top: 8 })

          Text('主页标题').fontSize(14).fontWeight(FontWeight.Medium)
            .fontColor(this.cardSub()).width('100%')
            .margin({ top: 20, bottom: 10 }).textAlign(TextAlign.Center)
          TextInput({ text: this.customTitle, placeholder: '输入自定义标题（自动保存）' })
            .width('100%').height(42).fontSize(14)
            .fontColor(this.cardPrimary()).placeholderColor(this.cardSub())
            .enterKeyType(EnterKeyType.Done)
            .keyboardAppearance(this.isDarkTheme ?
              KeyboardAppearance.DARK_IMMERSIVE : KeyboardAppearance.LIGHT_IMMERSIVE)
            .backgroundColor(this.glassBtnBg()).borderRadius(14)
            .border({ width: 1, color: cardGlassBorder(this.blurLevel, this.wallpaperPath !== '') })
            .onChange((v: string) => { this.customTitle = v; this.saveTitle(); })

          Text('壁纸').fontSize(14).fontWeight(FontWeight.Medium)
            .fontColor(this.cardSub()).width('100%')
            .margin({ top: 20, bottom: 10 }).textAlign(TextAlign.Center)
          Button('从相册选择壁纸').width('100%').height(42).fontSize(14)
            .fontColor('#FFFFFF').backgroundColor('#2E7CF6').borderRadius(21)
            .onClick(() => { this.pickWallpaper(); })
          Button('恢复默认背景').width('100%').height(40).fontSize(13)
            .margin({ top: 10 }).fontColor(this.cardPrimary())
            .backgroundColor(this.glassBtnBg()).borderRadius(20)
            .border({ width: 1, color: cardGlassBorder(this.blurLevel, this.wallpaperPath !== '') })
            .onClick(() => { this.resetWallpaper(); })
        }
        .width('100%').padding(20)
        .borderRadius(24)
        .backgroundColor(cardSurfaceBg(this.isDarkTheme, this.blurLevel, this.wallpaperPath !== '', this.wallpaperIsLight))
        .backdropBlur(cardGlassBlur(this.blurLevel, this.wallpaperPath !== ''))
        .linearGradient({ angle: 135, colors: [
          [cardGlassGradient(this.blurLevel, this.wallpaperPath !== '')[0][0], 0],
          [cardGlassGradient(this.blurLevel, this.wallpaperPath !== '')[1][0], 1]
        ] })
        .border({ width: 1, color: cardGlassBorder(this.blurLevel, this.wallpaperPath !== '') })
        .shadow({ radius: GlassConfig.get(this.blurLevel).shadowRadius, color: GlassConfig.get(this.blurLevel).shadowColor, offsetY: 4 })

        // ===== 2. 适配清单卡（独立小卡，整行可点展开/收起） =====
        Column() {
          Row() {
            Text('适配清单').fontSize(15).fontWeight(FontWeight.Medium)
              .fontColor(this.cardPrimary())
            Blank()
            Text('OPPO 系列 ' + OPPO_MODEL_NAMES.length + ' 款 · 水月雨')
              .fontSize(10).fontColor(this.cardSub()).margin({ right: 10 })
            Text(this.compatExpanded ? '收起 ∧' : '展开 ∨').fontSize(13).fontColor('#0A84FF')
          }
          .width('100%').height(36)
          .onClick(() => { this.compatExpanded = !this.compatExpanded; })

          if (this.compatExpanded) {
            Text('按型号目录与协议能力匹配；未列出的同系列耳机也可能可用，欢迎反馈。')
              .fontSize(11).fontColor(this.cardSub()).width('100%').margin({ top: 6, bottom: 10 }).lineHeight(17)
            if (this.homeDevices.some((d: EarbudDevice) => d.id.startsWith('demo_'))) {
              Button('清除演示设备').height(32).fontSize(12)
                .fontColor(this.cardPrimary()).backgroundColor(this.glassBtnBg()).borderRadius(16)
                .margin({ bottom: 10 })
                .onClick(() => { this.clearDemoDevices(); })
            }
            Scroll() {
              Column({ space: 14 }) {
                ForEach(this.compatSections(), (sec: CompatSection) => {
                  Column() {
                    Text(sec.title).fontSize(12).fontWeight(FontWeight.Medium)
                      .fontColor('#0A84FF').width('100%').margin({ bottom: 4 })
                    Text(sec.text).fontSize(11).fontColor(this.cardPrimary())
                      .width('100%').lineHeight(18)
                  }.width('100%').alignItems(HorizontalAlign.Start)
                }, (sec: CompatSection) => sec.title)
              }.width('100%')
            }.width('100%').height(220).scrollBar(BarState.Off)
            .borderRadius(14)
            .backgroundColor(glassInsetBg(this.isDarkTheme))
            .padding(12)
            .border({ width: 1, color: cardGlassBorder(this.blurLevel, this.wallpaperPath !== '') })
          }
        }
        .width('100%').padding(20).margin({ top: 16 })
        .borderRadius(24)
        .backgroundColor(cardSurfaceBg(this.isDarkTheme, this.blurLevel, this.wallpaperPath !== '', this.wallpaperIsLight))
        .backdropBlur(cardGlassBlur(this.blurLevel, this.wallpaperPath !== ''))
        .linearGradient({ angle: 135, colors: [
          [cardGlassGradient(this.blurLevel, this.wallpaperPath !== '')[0][0], 0],
          [cardGlassGradient(this.blurLevel, this.wallpaperPath !== '')[1][0], 1]
        ] })
        .border({ width: 1, color: cardGlassBorder(this.blurLevel, this.wallpaperPath !== '') })
        .shadow({ radius: GlassConfig.get(this.blurLevel).shadowRadius, color: GlassConfig.get(this.blurLevel).shadowColor, offsetY: 4 })

        // ===== 3. 官方产品图卡 =====
        Column() {
          Row() {
            Text('官方产品图').fontSize(15).fontWeight(FontWeight.Medium)
              .fontColor(this.cardPrimary()).layoutWeight(1)
            if (this.artworkKeyInput !== '') {
              Text('已配置').fontSize(10).fontColor('#0A84FF').padding({ left: 8, right: 8, top: 3, bottom: 3 }).borderRadius(10).backgroundColor(this.glassBtnBg())
            }
          }.width('100%').margin({ bottom: 8 })
          Text('连接 OPPO 耳机后按产品 ID 自动拉取官方图；密钥只保存在本机，不随源码分发。留空则用内置图，也可在设备详情页「更换产品图」手动指定。')
            .fontSize(11).fontColor(this.cardSub()).width('100%').lineHeight(17)
            .margin({ bottom: 10 })
          TextInput({ text: this.artworkKeyInput, placeholder: '本地素材密钥（仅存本机）' })
              .type(InputType.Password).width('100%').height(42).fontSize(13)
              .fontColor(this.cardPrimary()).placeholderColor(this.cardSub())
              .backgroundColor(this.glassBtnBg()).borderRadius(14)
              .border({ width: 1, color: cardGlassBorder(this.blurLevel, this.wallpaperPath !== '') })
              .onChange((v: string) => { this.artworkKeyInput = v; })
            Row({ space: 10 }) {
              Button('保存').height(36).fontSize(13).layoutWeight(1)
                .fontColor('#FFFFFF').backgroundColor('#2E7CF6').borderRadius(18)
                .onClick(async () => {
                  const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
                  await saveArtworkKey(ctx, this.artworkKeyInput);
                  this.getUIContext().getPromptAction().showToast({ message: '已保存到本机', duration: 1500 });
                  appendAppLog('官方素材密钥已' + (this.artworkKeyInput !== '' ? '配置' : '清除'));
                  if (this.artworkKeyInput !== '') { this.tryAutoArtwork(); }
                })
              Button('清除').height(36).fontSize(13).layoutWeight(1)
                .fontColor(this.cardPrimary()).backgroundColor(this.glassBtnBg()).borderRadius(18)
                .border({ width: 1, color: cardGlassBorder(this.blurLevel, this.wallpaperPath !== '') })
                .onClick(async () => {
                  const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
                  this.artworkKeyInput = '';
                  await saveArtworkKey(ctx, '');
                  this.getUIContext().getPromptAction().showToast({ message: '已清除', duration: 1500 });
                })
            }.width('100%').margin({ top: 10 })
        }
        .width('100%').padding(20).margin({ top: 16 })
        .borderRadius(24)
        .backgroundColor(cardSurfaceBg(this.isDarkTheme, this.blurLevel, this.wallpaperPath !== '', this.wallpaperIsLight))
        .backdropBlur(cardGlassBlur(this.blurLevel, this.wallpaperPath !== ''))
        .linearGradient({ angle: 135, colors: [
          [cardGlassGradient(this.blurLevel, this.wallpaperPath !== '')[0][0], 0],
          [cardGlassGradient(this.blurLevel, this.wallpaperPath !== '')[1][0], 1]
        ] })
        .border({ width: 1, color: cardGlassBorder(this.blurLevel, this.wallpaperPath !== '') })
        .shadow({ radius: GlassConfig.get(this.blurLevel).shadowRadius, color: GlassConfig.get(this.blurLevel).shadowColor, offsetY: 4 })

        // ===== 官方隐私托管入口卡（跳转官方协议 URL / 调起官方标准弹窗） =====
        Column() {
          Row() {
            Text('隐私政策').fontSize(15).fontWeight(FontWeight.Medium)
              .fontColor(this.cardPrimary()).layoutWeight(1)
            Text('查看 ›').fontSize(13).fontColor('#0A84FF')
          }.width('100%').height(36)
          .onClick(() => { this.openOfficialAgreement(false); })
          Row() {
            Text('用户协议').fontSize(15).fontWeight(FontWeight.Medium)
              .fontColor(this.cardPrimary()).layoutWeight(1)
            Text('查看 ›').fontSize(13).fontColor('#0A84FF')
          }.width('100%').height(36)
          .onClick(() => { this.openOfficialAgreement(true); })
        }
        .width('100%').padding(20).margin({ top: 16 })
        .borderRadius(24)
        .backgroundColor(cardSurfaceBg(this.isDarkTheme, this.blurLevel, this.wallpaperPath !== '', this.wallpaperIsLight))
        .backdropBlur(cardGlassBlur(this.blurLevel, this.wallpaperPath !== ''))
        .linearGradient({ angle: 135, colors: [
          [cardGlassGradient(this.blurLevel, this.wallpaperPath !== '')[0][0], 0],
          [cardGlassGradient(this.blurLevel, this.wallpaperPath !== '')[1][0], 1]
        ] })
        .border({ width: 1, color: cardGlassBorder(this.blurLevel, this.wallpaperPath !== '') })
        .shadow({ radius: GlassConfig.get(this.blurLevel).shadowRadius, color: GlassConfig.get(this.blurLevel).shadowColor, offsetY: 4 })

        // ===== 4. 开源项目声明卡 =====
        Column() {
          Row() {
            Text('开源项目声明').fontSize(15).fontWeight(FontWeight.Medium)
              .fontColor(this.cardPrimary()).layoutWeight(1)
            Text(this.ossExpanded ? '收起 ∧' : '查看 ∨').fontSize(13).fontColor('#0A84FF')
          }.width('100%').height(32)
          .onClick(() => { this.ossExpanded = !this.ossExpanded; })
          if (this.ossExpanded) {
            Text('本应用的实现参考了以下开源项目，在此致谢：')
              .fontSize(12).fontColor(this.cardSub()).width('100%').margin({ top: 8, bottom: 12 })
            Column({ space: 12 }) {
              ForEach(this.ossProjects, (item: OssProject) => {
                Column() {
                  Text(item.name).fontSize(13).fontWeight(FontWeight.Medium).fontColor('#0A84FF')
                  Text(item.desc)
                    .fontSize(11).fontColor(this.cardSub()).margin({ top: 3 }).lineHeight(17)
                }.width('100%').alignItems(HorizontalAlign.Start)
              }, (item: OssProject) => item.name)
            }.width('100%').padding(12).borderRadius(14)
            .backgroundColor(glassInsetBg(this.isDarkTheme))
          }
        }
        .width('100%').padding(20).margin({ top: 16 })
        .borderRadius(24)
        .backgroundColor(cardSurfaceBg(this.isDarkTheme, this.blurLevel, this.wallpaperPath !== '', this.wallpaperIsLight))
        .backdropBlur(cardGlassBlur(this.blurLevel, this.wallpaperPath !== ''))
        .linearGradient({ angle: 135, colors: [
          [cardGlassGradient(this.blurLevel, this.wallpaperPath !== '')[0][0], 0],
          [cardGlassGradient(this.blurLevel, this.wallpaperPath !== '')[1][0], 1]
        ] })
        .border({ width: 1, color: cardGlassBorder(this.blurLevel, this.wallpaperPath !== '') })
        .shadow({ radius: GlassConfig.get(this.blurLevel).shadowRadius, color: GlassConfig.get(this.blurLevel).shadowColor, offsetY: 4 })

        // ===== 5. 软件日志卡 =====
        Column() {
          Row() {
            Text('软件日志').fontSize(15).fontWeight(FontWeight.Medium)
              .fontColor(this.cardPrimary()).layoutWeight(1)
            Text('清空').fontSize(13).fontColor('#0A84FF')
              .onClick(() => { clearAppLog(); })
          }.width('100%').margin({ bottom: 12 })
          Row({ space: 10 }) {
            Button('复制全部日志').fontSize(13).layoutWeight(1).height(38)
              .fontColor('#FFFFFF').backgroundColor('#2E7CF6').borderRadius(19)
              .onClick(() => { this.copyLogs(); })
            Button(this.logsExpanded ? '收起' : '展开').fontSize(13).width(76).height(38)
              .fontColor(this.cardPrimary()).backgroundColor(this.glassBtnBg()).borderRadius(19)
              .border({ width: 1, color: cardGlassBorder(this.blurLevel, this.wallpaperPath !== '') })
              .onClick(() => { this.logsExpanded = !this.logsExpanded; })
          }.width('100%')
          if (this.logsExpanded) {
            Scroll() {
              Text(this.appLogs === '' ? '（暂无日志，进入设备页面操作后会产生日志）' : this.appLogs)
                .fontSize(11).fontFamily('monospace')
                .fontColor(this.cardPrimary())
                .textAlign(TextAlign.Start).padding(12)
            }.width('100%').height(200).margin({ top: 12 })
            .borderRadius(14).scrollBar(BarState.Off)
            .backgroundColor(glassInsetBg(this.isDarkTheme))
            .border({ width: 1, color: cardGlassBorder(this.blurLevel, this.wallpaperPath !== '') })
          }
        }
        .width('100%').padding(20).margin({ top: 16 })
        .borderRadius(24)
        .backgroundColor(cardSurfaceBg(this.isDarkTheme, this.blurLevel, this.wallpaperPath !== '', this.wallpaperIsLight))
        .backdropBlur(cardGlassBlur(this.blurLevel, this.wallpaperPath !== ''))
        .linearGradient({ angle: 135, colors: [
          [cardGlassGradient(this.blurLevel, this.wallpaperPath !== '')[0][0], 0],
          [cardGlassGradient(this.blurLevel, this.wallpaperPath !== '')[1][0], 1]
        ] })
        .border({ width: 1, color: cardGlassBorder(this.blurLevel, this.wallpaperPath !== '') })
        .shadow({ radius: GlassConfig.get(this.blurLevel).shadowRadius, color: GlassConfig.get(this.blurLevel).shadowColor, offsetY: 4 })
      }
      .width('100%').padding({ left: 16, right: 16, bottom: this.bottomReserve() })
    }
    .width('100%').height('100%').scrollBar(BarState.Off)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }

  // 标题栏不使用系统材质底色（避免顶部灰白条），纯透明透出壁纸
  private immersiveMaterial: SystemMaterialParams = {
    materialType: hdsMaterial.MaterialType.NONE,
    materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
  };
  private materialLow: SystemMaterialParams = {
    materialType: hdsMaterial.MaterialType.IMMERSIVE,
    materialLevel: hdsMaterial.MaterialLevel.SMOOTH
  };
  private materialMid: SystemMaterialParams = {
    materialType: hdsMaterial.MaterialType.IMMERSIVE,
    materialLevel: hdsMaterial.MaterialLevel.GENTLE
  };
  private materialHigh: SystemMaterialParams = {
    materialType: hdsMaterial.MaterialType.IMMERSIVE,
    materialLevel: hdsMaterial.MaterialLevel.EXQUISITE
  };
  private barWidth: HdsBarWidthRangeOptions = { smallWidth: 300, mediumWidth: 300 };

  /** 底栏悬浮材质（缓存对象，避免 build 反复 new 造成闪屏）
   *  严格按官方沉浸光感指南：ULTRA_THIN 超薄最高通透 + lightEffect/colorInvert/interactive/applyShadow 全开 */
  @State tabBarMat: uiMaterial.Material = this.buildOfficialTabBarMaterial(3, true);

  /** 官方沉浸材质构造（style 按档位，反色/光效/形变全开）
   *  高档=ULTRA_THIN 官方最高通透档；中档=THIN；轻档=ULTRA_THIN 无光效 */
  private buildOfficialTabBarMaterial(level: number, withLight: boolean): uiMaterial.Material {
    const lightOn: uiMaterial.LightEffectOptions = {};
    // 高档用官方最高通透档 ULTRA_THIN；中档 THIN；轻档 ULTRA_THIN
    const style: uiMaterial.ImmersiveStyle = level === 2
      ? uiMaterial.ImmersiveStyle.THIN
      : uiMaterial.ImmersiveStyle.ULTRA_THIN;
    const opts: uiMaterial.ImmersiveOptions = {
      style: style,
      materialColor: '#40FFFFFF',
      colorInvert: false,
      interactive: true,
      applyShadow: true
    };
    if (withLight) {
      opts.lightEffect = lightOn;
    }
    return new uiMaterial.ImmersiveMaterial(opts);
  }

  /** 档位联动：关闭空 / 轻无光感 / 中 THIN+官方光感 / 强 ULTRA_THIN 官方最高档 */
  private updateTabBarMaterial(): void {
    if (this.blurLevel === 0) {
      this.tabBarMat = uiMaterial.Material.empty;
    } else if (this.blurLevel === 1) {
      this.tabBarMat = this.buildOfficialTabBarMaterial(1, false);
    } else if (this.blurLevel === 2) {
      this.tabBarMat = this.buildOfficialTabBarMaterial(2, true);
    } else {
      this.tabBarMat = this.buildOfficialTabBarMaterial(3, true);
    }
  }

  /** 随手滑动光感：官方沉浸渐变模糊（滚动时标题栏材质随内容变化） */
  private scrollOpts: ScrollEffectOptions = {
    enableScrollEffect: false,
    scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR
  };

  /** 关闭 Tab 渐变遮罩高光 */
  private gradientMaskOff: HdsTabsBackgroundStyle = { maskColor: Color.Transparent, maskHeight: 0 };

  /** 官方胶囊分段按钮：光感三档（回调放 options 内） */
  build() {
    Stack({ alignContent: Alignment.Top }) {
      // 底层全屏壁纸（独立于 Navigation 扩展区域，铺满状态栏后方）
      Column()
        .width('100%').height('100%')
        .linearGradient({
          angle: 180,
          colors: [
            [$r('app.color.bg_gradient_top'), 0],
            [$r('app.color.bg_gradient_mid'), 0.5],
            [$r('app.color.bg_gradient_bottom'), 1]
          ]
        })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      if (this.wallpaperPath !== '') {
        Image(this.wallpaperPath)
          .width('100%').height('100%').objectFit(ImageFit.Cover)
          .syncLoad(true)
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      }

      // 标准官方 Navigation + 官方标题栏托管沉浸光感（材质接管背景/边框/阴影，不叠加手动背景色）
      Navigation() {
        Tabs({ barPosition: BarPosition.End, index: this.currentTab }) {
          TabContent() { this.DeviceList() }
            .tabBar(this.makeBottomTab($r('sys.symbol.house'), '设备'))
          TabContent() { this.AboutPage() }
            .tabBar(this.makeBottomTab($r('sys.symbol.person'), '关于'))
        }
        .barOverlap(true)
        .vertical(false)
        .barHeight(56)
        .barBackgroundColor(Color.Transparent)
        .barFloatingStyle({
          barSideMargin: 16,
          barBottomMargin: this.bottomBarH + 14,
          maskColor: Color.Transparent,
          systemMaterial: this.tabBarMat
        })
        .onChange((index: number) => { this.currentTab = index; })
        .width('100%').height('100%')
      }
      .title(this.customTitle, buildOfficialNavTitleOptions(
        this.blurLevel, this.isDarkTheme, this.wallpaperPath !== '', this.wallpaperTopIsLight))
      .titleMode(NavigationTitleMode.Mini)
      .mode(NavigationMode.Stack)
      .hideBackButton(true)
      .hideTitleBar(false)
      .width('100%').height('100%')
      .backgroundColor(Color.Transparent)
      .padding({ top: this.statusBarH + 8 })
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }
    .width('100%').height('100%')
    // 兜底：手指移出卡片或在别处抬起时强制回弹，避免任何路径残留按压态
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Up || e.type === TouchType.Cancel) { this.pressedCard = ''; }
    })
  }

  // 关闭系统默认页面转场，配合一镜到底共享元素动画
  pageTransition() {
    // 官方一镜到底写法：关闭整页转场属性动画，只跑共享元素动画，避免背景透明度闪屏
    PageTransitionEnter({ type: RouteType.None, duration: 0 })
    PageTransitionExit({ type: RouteType.None, duration: 0 })
  }
}

/** 开源致谢条目 */
interface OssProject {
  name: string;
  desc: string;
}

/** 适配清单分组 */
interface CompatSection {
  title: string;
  text: string;
}
