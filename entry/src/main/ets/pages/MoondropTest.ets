import { router, LengthMetrics, SegmentButton, SegmentButtonOptions, SegmentButtonTextItem, ItemRestriction, SymbolGlyphModifier } from '@kit.ArkUI';
import uiMaterial from '@ohos.arkui.uiMaterial';
import { OptionDialog } from '../dialog/OptionDialog';
import { ScanDialog } from '../dialog/ScanDialog';
import { CaseBatteryIcon } from '../common/CaseIcon';
import { buildOfficialNavTitleOptions } from '../common/ImmersiveGlass';
import { GlassConfig, ImmersiveGlassCard, ImmersiveGlassPill, GlassButton, GlassToggle, glassBlurStyle, glassBlurOptions, glassInsetBg, themeCardBg, cardSurfaceBg, cardGlassBlur, cardGlassBorder, cardGlassGradient, themeCardBorder, pageSubColor, onBgMainColor, onBgSubColor } from '../common/ImmersiveGlass';
import { loadSettings, saveSetting, savePairedDevice, loadPairedDevice, loadFeatureSwitches, saveFeatureSwitch } from '../common/SettingsStore';
import { FeatureCapability, baselineMoondropCapabilities } from '../common/DeviceCapabilities';
import { FeatureSwitchDialog } from '../dialog/FeatureSwitchDialog';
import { updateDeviceImage, clearDeviceImage } from '../common/DeviceStore';
import { pickProductImage } from '../common/ProductImagePicker';
import { BusinessError } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { GaiaClient, ScanDevice, GaiaBattery, GaiaValue, GaiaLiveState, GAIA_FEATURE } from '../ble/GaiaClient';
import { appendAppLog } from '../common/AppLog';
import { HdsNavigation, HdsNavigationTitleMode, ScrollEffectType, hdsMaterial } from '@kit.UIDesignKit';

/**
 * 水月雨 MOONDROP PILL 控制页（GAIA over BLE）
 * 功能对齐官方 App：提示音开关+音量、双设备连接+超时、增益低/中/高、场景预设、STI、DSP、使用说明
 * 协议参考 MiuixMoondrop PROTOCOL.md
 */
@Entry
@Component
struct MoondropTest {
  @StorageLink('glass_level') glassLevel: number = 2;   // 全局光感档位
  @StorageLink('status_bar_h') statusBarH: number = 36;
  @StorageLink('bottom_bar_h') bottomBarH: number = 16;
  @State devices: ScanDevice[] = [];
  @State connectedName: string = '未连接';
  private connectedDevice: ScanDevice | null = null;   // 已连接的设备（扫描时已连接设备不再广播）
  @State battery: GaiaBattery = { raw: '', left: -1, right: -1, caseVal: -1, single: -1 };
  @State scanning: boolean = false;
  @State busy: boolean = false;
  @StorageLink('k_voiceOn') voiceOn: boolean = true;       // 提示音开关（记忆）
  @StorageLink('k_voiceVol') voiceVol: number = 20;         // 提示音音量（记忆）
  @StorageLink('k_multiOn') multiOn: boolean = true;       // 双设备连接开关（记忆）
  @StorageLink('k_multiTimeout') multiTimeout: number = 1;      // 超时档位（记忆）
  @State selectedTimeout: number[] = [1];  // 超时 SegmentButton 选中索引（与档位码一致）
  @State timeoutSliderVal: number = 1;      // 超时当前值(0-4)
  @State featureCaps: FeatureCapability[] = [];
  @State featureStates: Record<string, boolean> = {};
  private timeoutPanStart: number = 1;      // 手势起始档位

  private timeoutName(v: number): string {
    return ['关闭', '5分', '10分', '30分', '60分'][Math.round(v)];
  }
  private timeoutButtons: ItemRestriction<SegmentButtonTextItem> = [
    { text: '关闭' }, { text: '5分' }, { text: '10分' }, { text: '30分' }, { text: '60分' }
  ];
  @StorageLink('k_gainLevel') gainLevel: number = -1;        // 增益（记忆）
  @State appVersion: string = '1.6.0';
  @State tipText: string = '';
  private client: GaiaClient = GaiaClient.shared();
  @State probing: boolean = false;
  @StorageLink('k_eqPreset') eqPreset: number = -1;   // EQ 预设（记忆）
  @State eqSheetSel: number = 0;   // 调音弹窗选中
  @State ancOn: boolean = false;
  @State ancV2Mode: number = -1;
  @State lc3On: boolean = false;
  @State ldacOn: boolean = false;
  @State lhdcOn: boolean = false;
  @State spatialOn: boolean = false;
  @State ledOn: boolean = false;
  @State dynBassOn: boolean = false;
  @State wearState: string = '未读取';
  @State channelSwapOn: boolean = false;
  @State deviceInfoText: string = '未读取';
  @State eqIds: number[] = [0, 1, 2];  // 官方3种预设: 0=Reference 1=Bass+ 2=Bass-

  /** 未连接时拦截并弹气泡提示；返回 true 表示已连接 */
  private guardMoondropConnected(): boolean {
    return this.isConnected;
  }

  private eqPresetName(id: number): string {
    return id === 0 ? 'Reference' : (id === 1 ? 'Bass+' : (id === 2 ? 'Bass-' : ('ID ' + id)));
  }

  private addLog(line: string): void {
    appendAppLog(line);  // 统一写到主页「日志」Tab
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

  @State isConnected: boolean = false;
  @State sharedId: string = 'card_moondrop';        // 主页共享元素 ID
  @State imagePath: string = '';                    // 自定义产品图
  @State demoMode: boolean = false;                 // 演示模式：模拟电量/GAIA 设置
  private demoSavedGain: number = -1;               // 演示前记忆值，退出时还原
  private demoSavedEq: number = -1;
  private demoSavedVoice: boolean = true;
  private demoSavedMulti: boolean = true;
  private demoSavedTimeout: number = 1;
  @State titleText: string = 'MOONDROP PILL';
  @State pressedGain: number = -1;
  @State pressedCard: string = '';       // 当前按压中的卡片 key，抬手/Cancel 必须归零
  @State gainSliderVal: number = 1;                 // 增益弹窗选中索引（0=低 1=中 2=高）
  private scroller: Scroller = new Scroller();
  @StorageLink('globalWallpaper') wallpaperPath: string = '';
  @StorageLink('dark_theme') isDarkTheme: boolean = true;
  @StorageLink('wallpaper_is_light') wallpaperIsLight: boolean = true;
  @StorageLink('wallpaper_top_is_light') wallpaperTopIsLight: boolean = false;
  private subColor(): string { return (!this.isDarkTheme && this.wallpaperPath === '') ? '#5A5E66' : '#D6DCE8'; }
  private cardPrimary(): string { return (!this.isDarkTheme && this.wallpaperPath === '') ? '#1A1A1A' : '#FFFFFF'; }
  private cardDivider(): string { return (!this.isDarkTheme && this.wallpaperPath === '') ? '#1A000000' : '#40FFFFFF'; }
  private onBgMain(): string { return onBgMainColor(this.wallpaperPath !== '', this.wallpaperTopIsLight, this.isDarkTheme); }
  private onBgSub(): string { return onBgSubColor(this.wallpaperPath !== '', this.wallpaperIsLight, this.isDarkTheme); }
  /** 增益档位单选弹窗（OPPO 风格三圆钮下的「档位」入口） */
  private gainDialogController: CustomDialogController = new CustomDialogController({
    builder: OptionDialog({
      titleText: '增益档位',
      current: $gainSliderVal,
      labels: ['低增益', '中增益', '高增益'],
      onSelect: (index: number): void => { this.setGain(index + 1); }
    }),
    autoCancel: true,
    alignment: DialogAlignment.Center,
    customStyle: false
  });
  // 官方半模态沉浸材质（替代自定义背景色，系统接管折射/模糊/阴影）
  private sheetMaterial: uiMaterial.ImmersiveMaterial =
    new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.ULTRA_THICK });
  // 双连接超时单选弹窗（官方 SelectDialog）
  private timeoutDialogController: CustomDialogController = new CustomDialogController({
    builder: OptionDialog({
      titleText: '超时关闭双连接',
      current: $timeoutSliderVal,
      labels: ['关闭', '5 分钟', '10 分钟', '30 分钟', '60 分钟'],
      onSelect: (index: number): void => { this.setMultiTimeout(index); }
    }),
    autoCancel: true,
    alignment: DialogAlignment.Center,
    customStyle: false
  });
  // 调音预设单选弹窗（官方 SelectDialog）
  private eqDialogController: CustomDialogController = new CustomDialogController({
    builder: OptionDialog({
      titleText: '调音预设',
      current: $eqSheetSel,
      labels: ['Reference', 'Bass+', 'Bass-'],
      onSelect: (index: number): void => { this.setEq(index); }
    }),
    autoCancel: true,
    alignment: DialogAlignment.Center,
    customStyle: false
  });
  // 扫描结果单选弹窗（官方 SelectDialog）
  private scanDialogController: CustomDialogController = new CustomDialogController({
    builder: ScanDialog({
      devices: $devices,
      onSelect: (device: ScanDevice): void => { this.doConnect(device); }
    }),
    autoCancel: true,
    alignment: DialogAlignment.Center,
    customStyle: false
  });

  private gainName(code: number): string {
    return code === 1 ? '低增益' : (code === 2 ? '中增益' : (code === 3 ? '高增益' : '未读取'));
  }

  aboutToAppear(): void {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    // 主页「查找设备」新增设备后传入真实 BLE 地址与型号
    try {
      const params: ESObject = router.getParams();
      if (params !== undefined && params !== null) {
        if (typeof params['deviceId'] === 'string') { this.targetDeviceId = params['deviceId'] as string; }
        if (typeof params['deviceName'] === 'string') { this.titleText = params['deviceName'] as string; }
        if (typeof params['sharedId'] === 'string') { this.sharedId = params['sharedId'] as string; }
        if (typeof params['demo'] === 'boolean') { this.demoMode = params['demo'] as boolean; }
        if (typeof params['imagePath'] === 'string') { this.imagePath = params['imagePath'] as string; }
      }
    } catch (err) {}
    // 先载入全部可控功能与用户记忆的开关，保证未连接/探测失败时功能入口仍然可见
    this.initBaselineFeatures();
    if (this.demoMode) {
      this.applyDemoState();
      return;
    }
    loadSettings(ctx).then(() => {
      // 记忆的超时档位同步到弹窗选中值
      this.timeoutSliderVal = this.multiTimeout;
      this.selectedTimeout = [this.multiTimeout];
    });
    // 绑定应用级实时状态：连接上后由后台保活刷新，进出页面只解绑 UI
    this.client.attachPage(
      { onLine: (line: string): void => { this.addLog(line); } },
      (state: GaiaLiveState): void => { this.applyLiveState(state); }
    );
    // 应用级链路已存在：只同步缓存状态，绝不重连、绝不全量重读设置
    if (this.client.isConnected()) {
      this.applyLiveState(this.client.getLiveState());
      this.addLog('复用应用级保活链路，无需重连或重新读取设置');
      return;
    }
    // 读回记忆的已连接设备，扫描弹窗里可直接选它；随后只发起一次自动连接
    loadPairedDevice(ctx).then((dev) => {
      if (dev !== null) {
        this.connectedDevice = { deviceId: dev.id, name: dev.name, rssi: 0 };
        this.devices = [this.connectedDevice];
        // 默认占位卡复用已记忆的真实 BLE 地址，不再要求重新查找
        if (!this.isRealBleId(this.targetDeviceId) && this.isRealBleId(dev.id) &&
          (dev.name.toLowerCase().indexOf('pill') >= 0 ||
            dev.name.toLowerCase().indexOf('moondrop') >= 0 ||
            AppStorage.get<string>('pillBleAddr') === dev.id)) {
          this.targetDeviceId = dev.id;
          AppStorage.setOrCreate('pillBleAddr', dev.id);
        }
      }
      this.tryAutoConnect();
    });
  }

  /** 实时状态回调：只更新电量与连接态，不做任何蓝牙读写 */
  private applyLiveState(state: GaiaLiveState): void {
    if (this.demoMode) { return; }
    this.isConnected = state.connected;
    this.battery = state.battery;
    this.connectedName = state.connected ? ('已连接: ' + this.titleText) : '未连接';
  }

  private autoConnectStarted: boolean = false;

  /** 页面进入后唯一的自动连接入口，避免定时器和配对读取重复发起 GATT 连接 */
  private async tryAutoConnect(): Promise<void> {
    if (this.autoConnectStarted || this.demoMode) {
      return;
    }
    this.autoConnectStarted = true;
    // 已在应用级保活链路中：只同步状态，不重连、不重读设置
    if (this.client.isConnected()) {
      this.applyLiveState(this.client.getLiveState());
      this.addLog('复用已建立的 GAIA 链路，实时状态后台持续刷新');
      return;
    }
    if (this.isRealBleId(this.targetDeviceId)) {
      await this.connectTarget(this.targetDeviceId);
    } else if (this.targetDeviceId !== '') {
      this.tipText = '默认设备卡未绑定真实蓝牙地址，请点下方「查找设备」配对';
      this.addLog('默认卡 ' + this.targetDeviceId + ' 无真实地址，等待扫描配对');
    } else {
      await this.autoConnectPaired();
    }
  }

  /** 功能开关使用的持久化设备键 */
  private featureDevKey(): string {
    return this.isRealBleId(this.targetDeviceId) ? this.targetDeviceId : this.titleText;
  }

  /** 页面出现即载入全部可控功能与用户记忆的开关，绝不因连接失败而隐藏入口 */
  private async initBaselineFeatures(): Promise<void> {
    const savedKeys: string = AppStorage.get<string>('gaia_confirmed_keys') ?? '';
    const confirmed: Set<string> = new Set<string>(savedKeys.split(',').filter((s: string) => s !== ''));
    const base: FeatureCapability[] = baselineMoondropCapabilities().map((c: FeatureCapability): FeatureCapability => {
      return { key: c.key, label: c.label, defaultOn: c.defaultOn, confirmed: confirmed.has(c.key) };
    });
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const states: Record<string, boolean> = await loadFeatureSwitches(ctx, this.featureDevKey(), base);
    this.featureCaps = base;
    this.featureStates = states;
  }

  /** 协议探测只做能力确认与日志，不再决定功能入口是否显示 */
  private async applyDetectedCapabilities(voiceOk: boolean, multiOk: boolean,
    gainOk: boolean, eqOk: boolean, extra: Set<string> = new Set<string>()): Promise<void> {
    const confirmed: Set<string> = new Set<string>(extra);
    if (gainOk) { confirmed.add('gain'); }
    if (eqOk) { confirmed.add('eq'); }
    if (voiceOk) { confirmed.add('promptTone'); }
    if (multiOk) { confirmed.add('dualDevice'); }
    const base: FeatureCapability[] = baselineMoondropCapabilities();
    const detected: FeatureCapability[] = base.map((c: FeatureCapability): FeatureCapability => {
      return { key: c.key, label: c.label, defaultOn: c.defaultOn, confirmed: confirmed.has(c.key) };
    });
    const keys: string[] = [];
    for (const c of detected) {
      if (c.confirmed === true) { keys.push(c.key); }
    }
    AppStorage.setOrCreate('gaia_confirmed_keys', keys.join(','));
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const states: Record<string, boolean> = await loadFeatureSwitches(ctx, this.featureDevKey(), detected);
    this.featureCaps = detected;
    this.featureStates = states;
    this.addLog('=== 功能开关 (' + confirmed.size + ' 项协议已确认 / 共 ' + detected.length + ' 项) ===');
    for (const c of detected) {
      this.addLog((c.confirmed ? '✓ ' : '○ ') + c.label + (states[c.key] ? '（开启）' : '（已关闭）'));
    }
  }

  private isFeatureOn(key: string): boolean {
    return this.featureStates[key] === true;
  }

  private toggleFeature(key: string, on: boolean): void {
    const next: Record<string, boolean> = {};
    const keys: string[] = Object.keys(this.featureStates);
    for (const k of keys) {
      next[k] = this.featureStates[k];
    }
    next[key] = on;
    this.featureStates = next;
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    saveFeatureSwitch(ctx, this.featureDevKey(), key, on);
  }

  private openFeatureDialog(): void {
    let ctrlRef: CustomDialogController | undefined = undefined;
    const ctrl = new CustomDialogController({
      builder: FeatureSwitchDialog({
        onRequestClose: (): void => {
          if (ctrlRef !== undefined) { ctrlRef.close(); }
        },
        titleText: this.titleText + ' 功能开关',
        features: this.featureCaps,
        states: this.featureStates,
        onToggle: (key: string, on: boolean): void => { this.toggleFeature(key, on); }
      }),
      autoCancel: true,
      alignment: DialogAlignment.Center,
      customStyle: false,
      cornerRadius: 22
    });
    ctrlRef = ctrl;
    ctrl.open();
  }

  /** 真实 BLE 地址判断（排除首页默认占位卡 ID） */
  private isRealBleId(id: string): boolean {
    return id !== '' && id !== 'default_moondrop' && id !== 'default_oppo';
  }

  private targetDeviceId: string = '';

  /** 当前设备在主页列表中的 ID（默认卡用 default_moondrop） */
  private imageDevId(): string {
    return this.targetDeviceId !== '' ? this.targetDeviceId : 'default_moondrop';
  }

  /** 从相册更换水月雨产品图 / 恢复内置图 */
  private async changeProductImage(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      if (this.imagePath !== '') {
        await clearDeviceImage(ctx, this.imageDevId());
        this.imagePath = '';
        this.addLog('已恢复内置产品图');
        return;
      }
      const uri: string = await pickProductImage(ctx);
      if (uri !== '') {
        await updateDeviceImage(ctx, this.imageDevId(), 'imagePath', uri);
        this.imagePath = uri;
        this.addLog('已设置自定义产品图');
      }
    } catch (err) {
      this.addLog('更换产品图失败: ' + (err as BusinessError).message);
    }
  }

  /** 演示模式：填充模拟电量与 GAIA 设置，仅展示界面 */
  private applyDemoState(): void {
    this.demoSavedGain = this.gainLevel;
    this.demoSavedEq = this.eqPreset;
    this.demoSavedVoice = this.voiceOn;
    this.demoSavedMulti = this.multiOn;
    this.demoSavedTimeout = this.multiTimeout;
    this.isConnected = true;
    this.connectedName = '已连接: ' + this.titleText;
    this.battery = { raw: '', left: 88, right: 91, caseVal: 75, single: -1 };
    this.gainLevel = 2;
    this.gainSliderVal = 1;
    this.eqPreset = 1;
    this.voiceOn = true;
    this.multiOn = true;
    this.multiTimeout = 1;
    this.timeoutSliderVal = 1;
    this.tipText = '';
    this.addLog('=== 演示模式已开启（不发送真实 GAIA 指令）===');
  }

  private demoToast(action: string): void {
    this.tip('演示模式：' + action + '（界面模拟）');
    this.addLog('演示操作: ' + action);
  }

  /** 连接主页指定的 BLE 设备 */
  private async connectTarget(id: string): Promise<void> {
    const name: string = this.titleText !== '' ? this.titleText : 'MOONDROP PILL';
    this.connectedName = '连接中: ' + name;
    await this.client.connect(id);
    if (!this.client.isConnected()) {
      this.connectedName = '未连接';
      if ((AppStorage.get<string>('pillBleAddr') ?? '') === id) {
        this.client.clearCachedAddress(id);
      }
      this.tipText = '连接失败：请确认耳机已开机、未被欢律/其他设备占用，或开关一次手机蓝牙；已清理失效地址时可点「查找设备」重选';
      return;
    }
    this.connectedName = '已连接: ' + name;
    this.connectedDevice = { deviceId: id, name: name, rssi: 0 };
    savePairedDevice(this.getUIContext().getHostContext() as common.UIAbilityContext, id, name);
    this.isConnected = true;
    await this.readBattery();
    await this.readAllSettings();
  }

  aboutToDisappear(): void {
    if (this.demoMode) {
      // 演示模式不污染真实耳机的记忆设置
      this.gainLevel = this.demoSavedGain;
      this.eqPreset = this.demoSavedEq;
      this.voiceOn = this.demoSavedVoice;
      this.multiOn = this.demoSavedMulti;
      this.multiTimeout = this.demoSavedTimeout;
    }
    // 只解绑页面 UI，不断开应用级 GATT 链路；只有应用退出才真正 disconnect
    this.client.detachPage();
    this.client.setConnectionCallback(null);
  }

  /** 自动扫描并连接 PILL 的真实 BLE 地址（配对列表虚拟MAC无法建GAIA） */
  private async autoConnectPaired(): Promise<void> {
    const found = await this.client.autoConnectByName('pill', 4000);
    if (found === null) {
      this.tipText = '未发现耳机，可点下方扫描';
      return;
    }
    if (!this.client.isConnected()) {
      this.tipText = '发现但连接失败，可点下方扫描重试';
      return;
    }
    this.connectedName = '已连接: ' + found.name;
    this.connectedDevice = found;
    savePairedDevice(this.getUIContext().getHostContext() as common.UIAbilityContext, found.deviceId, found.name);
    this.isConnected = true;
    await this.readBattery();
    await this.readAllSettings();
  }

  private ensureConn(): boolean {
    if (!this.client.isConnected()) {
      this.tipText = '请先连接耳机';
      return false;
    }
    return true;
  }

  /** 官方气泡提示（Toast） */
  private tip(msg: string): void {
    this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2000 });
  }

  private valText(v: GaiaValue): string {
    return v.ok ? v.hex : '无响应';
  }

  // ============ 业务 ============

  private doScan(): void {
    this.scanning = true;
    // 记忆的已连接设备始终保留在首位，可直接选；扫描结果合并进去
    const base: ScanDevice[] = this.connectedDevice !== null ? [this.connectedDevice] : [];
    this.devices = [...base];
    this.addLog('=== 开始 BLE 扫描 ===');
    this.client.scan((list: ScanDevice[]) => {
      // 只显示水月雨设备（名称含 pill / moondrop / 水月雨）
      const found: ScanDevice[] = list.filter((d: ScanDevice) => {
        const n = d.name.toLowerCase();
        return n.includes('pill') || n.includes('moondrop') || d.name.includes('水月雨');
      });
      // 合并去重（记忆设备排首位）
      const merged: ScanDevice[] = [...base];
      for (const d of found) {
        if (!merged.some((x: ScanDevice) => x.deviceId === d.deviceId)) { merged.push(d); }
      }
      this.devices = merged;
    });
    setTimeout(() => {
      this.scanning = false;
      if (this.devices.length > 0) { this.scanDialogController.open(); }
      else { this.tip('未发现水月雨耳机'); }
    }, 5200);
  }

  private async doConnect(d: ScanDevice): Promise<void> {
    this.busy = true;
    this.connectedName = '连接中: ' + d.name;
    this.client.stopScan();
    await this.client.connect(d.deviceId);
    this.busy = false;
    if (!this.client.isConnected()) {
      this.connectedName = '未连接';
      this.tip('连接失败，请确认耳机已开机且未被其他设备占用');
      this.tipText = '连接失败：' + d.name + '，可重新扫描';
      return;
    }
    this.connectedName = '已连接: ' + d.name;
    this.connectedDevice = d;
    this.targetDeviceId = d.deviceId;
    this.initBaselineFeatures();
    savePairedDevice(this.getUIContext().getHostContext() as common.UIAbilityContext, d.deviceId, d.name);
    this.isConnected = true;
    await this.readBattery();
    await this.readAllSettings();
  }

  private async readBattery(): Promise<void> {
    if (!this.ensureConn()) { return; }
    const std = await this.client.readStandardBattery();
    this.battery = await this.client.readBattery();
    if (std >= 0 && this.battery.left < 0) { this.battery.left = std; this.battery.right = std; }
    if (this.battery.caseVal < 0 && std >= 0) { this.battery.caseVal = std; }
    this.addLog('电量: L=' + this.battery.left + ' R=' + this.battery.right);
  }

  /** 连接后读取官方 App 对应的设置项 */
  private async readAllSettings(): Promise<void> {
    if (!this.ensureConn()) { return; }
    this.busy = true;
    this.addLog('=== 读取设置 ===');
    // 提示音 [enabled][volume][index]
    const voice = await this.client.getVoiceConf();
    if (voice.ok && voice.bytes.length >= 1) {
      this.voiceOn = voice.bytes[0] === 1;
      if (voice.bytes.length >= 2) { this.voiceVol = Math.min(100, voice.bytes[1] * 100 / 18); }
    }
    this.addLog('提示音配置: ' + this.valText(voice));
    // 双设备状态
    const mp = await this.client.getMultiPoint();
    if (mp.ok && mp.bytes.length >= 1) { this.multiOn = mp.bytes[0] === 1; }
    this.addLog('双设备状态: ' + this.valText(mp));
    // 双设备超时：真机回读1字节档位码
    const to = await this.client.getMultiPointTimeout();
    if (to.ok && to.bytes.length >= 1) { this.multiTimeout = to.bytes[to.bytes.length - 1]; this.selectedTimeout = [this.multiTimeout]; this.timeoutSliderVal = this.multiTimeout; }
    this.addLog('双设备超时档位: ' + this.valText(to));
    // 增益：保留原始码（真机读到 03）
    const g = await this.client.getGain();
    if (g.ok && g.bytes.length >= 1) { this.gainLevel = g.bytes[g.bytes.length - 1]; }
    this.addLog('增益码: ' + this.valText(g));
    // 应用版本
    const ver = await this.client.getAppVersion();
    if (ver.ok && ver.bytes.length > 0) {
      let s = '';
      for (let i = 0; i < ver.bytes.length; i++) {
        const b = toAsciiSafe(ver.bytes[i]);
        if (b !== '') { s += b; }
      }
      if (s !== '') { this.appVersion = s; }
    }
    // EQ 预设（GAIA Feature 0x05）
    const eqIds = await this.client.getEqPresetList();
    if (eqIds.length > 0) { this.eqIds = eqIds; this.addLog('EQ 预设列表: ' + eqIds.join(', ')); }
    const eq = await this.client.getEqPreset();
    this.addLog('EQ 预设: ' + this.valText(eq));
    if (eq.ok && eq.bytes.length >= 1) { this.eqPreset = eq.bytes[eq.bytes.length - 1]; }
    const extraConfirmed: Set<string> = await this.readExtendedSettings();
    await this.applyDetectedCapabilities(voice.ok && voice.bytes.length >= 1,
      mp.ok && mp.bytes.length >= 1, g.ok && g.bytes.length >= 1, eq.ok && eq.bytes.length >= 1,
      extraConfirmed);
    this.busy = false;
    this.addLog('=== 读取完成 ===');
  }

  /** 提示音开关：Toggle 传入目标值，一次写完整3字节 */
  private async toggleVoice(target: boolean): Promise<void> {
    if (this.demoMode) {
      this.voiceOn = target;
      this.demoToast('提示音 ' + (target ? '开' : '关'));
      return;
    }
    this.voiceOn = target;
    saveSetting(this.getUIContext().getHostContext() as common.UIAbilityContext, 'k_voiceOn', target);
    if (!this.ensureConn()) { return; }
    const r = await this.client.setVoiceConf(target ? 1 : 0, this.voiceVol, 1);
    this.tip('提示音 ' + (target ? '已开启' : '已关闭') + ' · ' + this.valText(r));
    const back = await this.client.getVoiceConf();
    if (back.ok && back.bytes.length >= 1) { this.voiceOn = back.bytes[0] === 1; }
    this.addLog('提示音回读: ' + this.valText(back));
  }

  /** 提示音音量：保留开关与索引 */
  private async setVoiceVolume(v: number): Promise<void> {
    this.voiceVol = Math.round(v);
    saveSetting(this.getUIContext().getHostContext() as common.UIAbilityContext, 'k_voiceVol', Math.round(v));
    if (!this.ensureConn()) { return; }
    const r = await this.client.setVoiceConf(this.voiceOn ? 1 : 0, Math.round(v), 1);
    this.addLog('提示音音量 ' + Math.round(v) + ': ' + this.valText(r));
  }

  private async toggleMulti(target: boolean): Promise<void> {
    if (this.demoMode) {
      this.multiOn = target;
      this.demoToast('双设备连接 ' + (target ? '开' : '关'));
      return;
    }
    this.multiOn = target;
    saveSetting(this.getUIContext().getHostContext() as common.UIAbilityContext, 'k_multiOn', target);
    if (!this.ensureConn()) { return; }
    const r = await this.client.setMultiPoint(target ? 1 : 0);
    this.tip('双设备连接已' + (target ? '开启' : '关闭'));
    this.addLog('双设备写: ' + this.valText(r));
    const back = await this.client.getMultiPoint();
    if (back.ok && back.bytes.length >= 1) { this.multiOn = back.bytes[0] === 1; }
    this.addLog('双设备回读: ' + this.valText(back));
  }

  private async setMultiTimeout(level: number): Promise<void> {
    if (this.demoMode) {
      this.multiTimeout = level;
      this.timeoutSliderVal = level;
      this.selectedTimeout = [level];
      this.demoToast('超时 ' + this.timeoutName(level));
      return;
    }
    this.multiTimeout = level;
    saveSetting(this.getUIContext().getHostContext() as common.UIAbilityContext, 'k_multiTimeout', level);
    if (!this.ensureConn()) { return; }
    this.selectedTimeout = [level];
    this.timeoutSliderVal = level;
    const r = await this.client.setMultiPointTimeoutLevel(level);
    this.tip('超时设为 ' + ['关闭', '5 min', '10 min', '30 min', '60 min'][level] + ' · ' + this.valText(r));
    this.addLog('超时档位写(' + level + '): ' + this.valText(r));
    const back = await this.client.getMultiPointTimeout();
    this.addLog('超时回读: ' + this.valText(back));
  }

  /** 增益：写入档位码并回读验证 */
  private async setGain(code: number): Promise<void> {
    if (this.demoMode) {
      this.gainLevel = code;
      this.gainSliderVal = Math.max(0, Math.min(2, code - 1));
      this.demoToast('增益 ' + this.gainName(code));
      return;
    }
    this.gainLevel = code;
    this.gainSliderVal = Math.max(0, Math.min(2, code - 1));
    saveSetting(this.getUIContext().getHostContext() as common.UIAbilityContext, 'k_gainLevel', code);
    if (!this.ensureConn()) { return; }
    const r = await this.client.setGain(code);
    this.addLog('增益写(code ' + code + '): ' + this.valText(r));
    const back = await this.client.getGain();
    if (back.ok && back.bytes.length >= 1) { this.gainLevel = back.bytes[back.bytes.length - 1]; }
    this.addLog('增益回读: ' + this.valText(back));
    this.tip('增益已写 code ' + code + '，回读 ' + this.gainLevel);
  }

  /** 读取 EQ 预设列表 + 当前值（GAIA Feature 0x05） */
  private async probeTuning(): Promise<void> {
    if (!this.ensureConn()) { return; }
    this.probing = true;
    this.tip('读取 EQ 预设中...');
    const ids: number[] = await this.client.getEqPresetList();
    if (ids.length > 0) {
      this.eqIds = ids;
      this.addLog('EQ 预设列表(' + ids.length + '): ' + ids.join(', '));
    } else {
      this.addLog('EQ 预设列表读取失败，沿用默认');
    }
    const cur = await this.client.getEqPreset();
    if (cur.ok && cur.bytes.length >= 1) { this.eqPreset = cur.bytes[cur.bytes.length - 1]; }
    this.probing = false;
    this.tip('已读取 ' + this.eqIds.length + ' 个 EQ 预设');
  }

  /** 切换 EQ 预设 */
  private async setEq(preset: number): Promise<void> {
    if (this.demoMode) {
      this.eqPreset = preset;
      this.demoToast('调音预设 ' + this.eqPresetName(preset));
      return;
    }
    this.eqPreset = preset;
    saveSetting(this.getUIContext().getHostContext() as common.UIAbilityContext, 'k_eqPreset', preset);
    if (!this.ensureConn()) { return; }
    const r = await this.client.setEqPreset(preset);
    this.addLog('EQ 切换预设 ' + preset + ': ' + this.valText(r));
    await new Promise<void>((resolve: () => void) => setTimeout(resolve, 300));
    const back = await this.client.getEqPreset();
    this.addLog('EQ 回读: ' + this.valText(back));
    if (back.ok && back.bytes.length >= 1) { this.eqPreset = back.bytes[back.bytes.length - 1]; }
    this.tip('已切预设 ' + preset + ' · ' + this.valText(r));
  }

  /** 读取全部扩展能力状态，回包成功即标记为协议已确认 */
  private async readExtendedSettings(): Promise<Set<string>> {
    const confirmed: Set<string> = new Set<string>();
    if (!this.ensureConn()) { return confirmed; }

    // 可选能力统一用 600ms 短超时探测，避免不支持的命令把整页读设置拖住半分钟
    const ancV1 = await this.client.query(GAIA_FEATURE.ANC_V1, 0x01, 600);
    if (ancV1.ok && ancV1.bytes.length >= 1) { this.ancOn = ancV1.bytes[0] === 1; confirmed.add('anc'); }
    this.addLog('ANC V1: ' + this.valText(ancV1));
    const ancV2 = await this.client.query(GAIA_FEATURE.ANC_V2, 0x03, 600);
    if (ancV2.ok && ancV2.bytes.length >= 1) { this.ancV2Mode = ancV2.bytes[ancV2.bytes.length - 1]; confirmed.add('anc'); }
    this.addLog('ANC V2 模式: ' + this.valText(ancV2));

    const lc3 = await this.client.query(GAIA_FEATURE.CODEC_TYPE, 0x01, 600);
    if (lc3.ok && lc3.bytes.length >= 1) { this.lc3On = lc3.bytes[0] === 1; confirmed.add('codec'); }
    const ldac = await this.client.query(GAIA_FEATURE.CODEC_TYPE, 0x02, 600);
    if (ldac.ok && ldac.bytes.length >= 1) { this.ldacOn = ldac.bytes[0] === 1; confirmed.add('codec'); }
    const lhdc = await this.client.query(GAIA_FEATURE.CODEC_TYPE, 0x05, 600);
    if (lhdc.ok && lhdc.bytes.length >= 1) { this.lhdcOn = lhdc.bytes[0] === 1; confirmed.add('codec'); }
    this.addLog('编解码 LC3=' + this.valText(lc3) + ' LDAC=' + this.valText(ldac) + ' LHDC=' + this.valText(lhdc));

    const spatial = await this.client.query(GAIA_FEATURE.SPATIAL_AUDIO, 0x01, 600);
    if (spatial.ok && spatial.bytes.length >= 1) { this.spatialOn = spatial.bytes[0] === 1; confirmed.add('spatialAudio'); }
    this.addLog('空间音频: ' + this.valText(spatial));

    const led = await this.client.query(GAIA_FEATURE.LED, 0x01, 600);
    if (led.ok && led.bytes.length >= 1) { this.ledOn = led.bytes[0] === 1; confirmed.add('led'); }
    const dyn = await this.client.query(GAIA_FEATURE.DYBASS, 0x01, 600);
    if (dyn.ok && dyn.bytes.length >= 1) { this.dynBassOn = dyn.bytes[0] === 1; confirmed.add('dynamicBass'); }
    const swap = await this.client.query(GAIA_FEATURE.LR_CHANNEL, 0x01, 600);
    if (swap.ok && swap.bytes.length >= 1) { this.channelSwapOn = swap.bytes[0] === 1; confirmed.add('channelSwap'); }
    const wear = await this.client.query(GAIA_FEATURE.EARBUD_FIT, 0x01, 600);
    if (wear.ok && wear.bytes.length >= 1) { this.wearState = '已响应 · ' + wear.hex; confirmed.add('wearDetect'); }
    this.addLog('LED=' + this.valText(led) + ' 动态低音=' + this.valText(dyn) + ' 声道反转=' + this.valText(swap) + ' 佩戴=' + this.valText(wear));

    const ver = await this.client.query(GAIA_FEATURE.BASIC, 0x05, 600);
    const sn = await this.client.query(GAIA_FEATURE.BASIC, 0x03, 600);
    const variant = await this.client.query(GAIA_FEATURE.BASIC, 0x04, 600);
    const tws = await this.client.query(GAIA_FEATURE.BASIC, 22, 600);
    if (ver.ok || sn.ok || variant.ok || tws.ok) { confirmed.add('deviceInfo'); }
    const info: string[] = [];
    if (ver.ok && ver.bytes.length > 0) {
      let s = '';
      for (let i = 0; i < ver.bytes.length; i++) { s += toAsciiSafe(ver.bytes[i]); }
      if (s !== '') { info.push('版本 ' + s); this.appVersion = s; }
    }
    if (sn.ok) { info.push('SN ' + sn.hex); }
    if (variant.ok) { info.push('变体 ' + variant.hex); }
    if (tws.ok) { info.push('TWS ' + tws.hex); }
    this.deviceInfoText = info.length > 0 ? info.join(' · ') : '未读取到设备信息';
    return confirmed;
  }

  /** 扩展能力写入：演示模式只模拟界面，真实模式发 GAIA 帧并回读 */
  private async writeExtended(key: string, on: boolean,
    setter: () => Promise<GaiaValue>, reader: () => Promise<GaiaValue>,
    apply: (bytes: number[]) => void): Promise<void> {
    if (this.demoMode) {
      this.demoToast(key + ' ' + (on ? '开' : '关'));
      return;
    }
    if (!this.ensureConn()) { return; }
    const r: GaiaValue = await setter();
    this.addLog(key + ' 写(' + (on ? '开' : '关') + '): ' + this.valText(r));
    const back: GaiaValue = await reader();
    if (back.ok && back.bytes.length >= 1) { apply(back.bytes); }
    this.addLog(key + ' 回读: ' + this.valText(back));
    this.tip(key + (r.ok ? ' 已下发' : ' 无响应，详见日志'));
  }

  private async toggleAnc(target: boolean): Promise<void> {
    await this.writeExtended('ANC', target,
      () => this.client.setAncV1(target ? 1 : 0),
      () => this.client.getAncV1(),
      (b: number[]) => { this.ancOn = b[0] === 1; });
  }

  private async setAncMode(mode: number): Promise<void> {
    if (this.demoMode) { this.ancV2Mode = mode; this.demoToast('ANC 模式 ' + mode); return; }
    if (!this.ensureConn()) { return; }
    const r: GaiaValue = await this.client.setAncV2Mode(mode);
    this.addLog('ANC V2 模式写(' + mode + '): ' + this.valText(r));
    const back: GaiaValue = await this.client.getAncV2Mode();
    if (back.ok && back.bytes.length >= 1) { this.ancV2Mode = back.bytes[back.bytes.length - 1]; }
    this.tip('ANC 模式 ' + mode + (r.ok ? ' 已下发' : ' 无响应'));
  }

  private async toggleCodec(kind: 'LC3' | 'LDAC' | 'LHDC', on: boolean): Promise<void> {
    if (kind === 'LC3') {
      await this.writeExtended('LC3', on, () => this.client.setLc3(on ? 1 : 0),
        () => this.client.getLc3(), (b: number[]) => { this.lc3On = b[0] === 1; });
    } else if (kind === 'LDAC') {
      await this.writeExtended('LDAC', on, () => this.client.setLdac(on ? 1 : 0),
        () => this.client.getLdac(), (b: number[]) => { this.ldacOn = b[0] === 1; });
    } else {
      await this.writeExtended('LHDC', on, () => this.client.setLhdc(on ? 1 : 0),
        () => this.client.getLhdc(), (b: number[]) => { this.lhdcOn = b[0] === 1; });
    }
  }

  private async toggleSpatial(target: boolean): Promise<void> {
    await this.writeExtended('空间音频', target,
      () => this.client.setSpatialAudio(target ? 1 : 0),
      () => this.client.getSpatialAudio(),
      (b: number[]) => { this.spatialOn = b[0] === 1; });
  }

  private async setHeadTracking(target: boolean): Promise<void> {
    if (this.demoMode) { this.demoToast('头部追踪 ' + (target ? '开' : '关')); return; }
    if (!this.ensureConn()) { return; }
    const r: GaiaValue = await this.client.setHeadTracking(target ? 1 : 0);
    this.addLog('头部追踪写(' + (target ? '开' : '关') + '): ' + this.valText(r));
    this.tip('头部追踪' + (r.ok ? ' 已下发' : ' 无响应'));
  }

  private async toggleLed(target: boolean): Promise<void> {
    await this.writeExtended('指示灯', target,
      () => this.client.setLed(target ? 1 : 0),
      () => this.client.getLed(),
      (b: number[]) => { this.ledOn = b[0] === 1; });
  }

  private async toggleDynamicBass(target: boolean): Promise<void> {
    await this.writeExtended('动态低音', target,
      () => this.client.setDynamicBass(target ? 1 : 0),
      () => this.client.getDynamicBass(),
      (b: number[]) => { this.dynBassOn = b[0] === 1; });
  }

  private async toggleChannelSwap(target: boolean): Promise<void> {
    await this.writeExtended('左右声道反转', target,
      () => this.client.setChannelSwap(target ? 1 : 0),
      () => this.client.getChannelSwap(),
      (b: number[]) => { this.channelSwapOn = b[0] === 1; });
  }

  private async readWear(): Promise<void> {
    if (this.demoMode) { this.wearState = '演示：已佩戴'; return; }
    if (!this.ensureConn()) { return; }
    const r: GaiaValue = await this.client.getWearDetect();
    this.wearState = r.ok ? ('已响应 · ' + r.hex) : '无响应（此型号未开放）';
    this.addLog('佩戴检测: ' + this.valText(r));
    this.tip('佩戴检测：' + this.wearState);
  }

  private confirmPowerOff(): void {
    AlertDialog.show({
      title: '关闭耳机',
      message: '将向已连接耳机下发关机指令，确定继续？',
      confirm: {
        value: '关机',
        action: () => {
          if (this.demoMode) { this.demoToast('关机'); return; }
          if (!this.ensureConn()) { return; }
          this.client.powerOff().then((r: GaiaValue) => {
            this.addLog('关机指令: ' + this.valText(r));
            this.tip('关机指令' + (r.ok ? '已下发' : '无响应'));
          });
        }
      },
      cancel: () => {}
    });
  }

  // ============ UI ============

  @Builder GroupLabel(title: string) {
    Text(title).fontSize(14).fontWeight(FontWeight.Medium)
      .fontColor(this.cardPrimary())
      .width('100%').textAlign(TextAlign.Center)
      .margin({ top: 16, bottom: 8 })
  }

  @Builder InfoRow(label: string, action: () => void) {
    Row() {
      Text(label).fontSize(14).fontColor(this.cardPrimary()).layoutWeight(1)
      Text('›').fontSize(18).fontColor(this.subColor())
    }.width('100%').padding(12).onClick(action)
  }

  /** OPPO 同款详情页：标题 + 产品图 + 连接状态 + 声音三圆钮 + 音效行 */
  build() {
    Stack({ alignContent: Alignment.Top }) {
      // 底层全屏壁纸（独立于 Navigation，铺满状态栏后方）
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

      // 标准官方 Navigation：标题栏与内容区分层（BarStyle.STANDARD），产品大图从标题栏下方开始，绝不与标题重叠
      Navigation() {
        Scroll(this.scroller) {
          Column() {

            // 产品图（自定义图优先，与主页卡片共享元素过渡）
            if (this.imagePath !== '') {
              Image(this.imagePath)
                .width(280).height(228).objectFit(ImageFit.Contain)
                .margin({ bottom: 4 })
                .sharedTransition(this.sharedId, { duration: 400, curve: Curve.Friction })
            } else {
              Image($r('app.media.moondrop_product'))
                .width(280).height(228).objectFit(ImageFit.Contain)
                .margin({ bottom: 4 })
                .sharedTransition(this.sharedId, { duration: 400, curve: Curve.Friction })
            }
            Text(this.imagePath !== '' ? '恢复默认图' : '更换产品图')
              .fontSize(11).fontColor(this.subColor())
              .width('100%').textAlign(TextAlign.Center)
              .margin({ bottom: 8 })
              .onClick(() => { this.changeProductImage(); })

            // 连接状态 + 电量（左耳 L / 右耳 R / 充电仓 图标，与 OPPO 一致三格）
            Column() {
              Row() {
                Text('连接状态').fontSize(16).fontColor(this.cardPrimary())
                Blank()
                Text('• ' + (this.isConnected ? '已连接' : '未连接')).fontSize(12).fontColor($r('app.color.accent'))
              }.width('100%').margin({ bottom: 12 })
              Row() {
                Column() {
                  Text(this.battery.left >= 0 ? this.battery.left + '%' : '--')
                    .fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.cardPrimary())
                    .height(30).maxLines(1)
                  Row() {
                    Text('L').fontSize(12).fontColor(this.subColor()).textAlign(TextAlign.Center)
                  }.width('100%').height(20).justifyContent(FlexAlign.Center).margin({ top: 4 })
                }.layoutWeight(1).alignItems(HorizontalAlign.Center)
                Column().width(1).height(44).backgroundColor(this.cardDivider())
                Column() {
                  Text(this.battery.right >= 0 ? this.battery.right + '%' : '--')
                    .fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.cardPrimary())
                    .height(30).maxLines(1)
                  Row() {
                    Text('R').fontSize(12).fontColor(this.subColor()).textAlign(TextAlign.Center)
                  }.width('100%').height(20).justifyContent(FlexAlign.Center).margin({ top: 4 })
                }.layoutWeight(1).alignItems(HorizontalAlign.Center)
                Column().width(1).height(44).backgroundColor(this.cardDivider())
                Column() {
                  Text(this.battery.caseVal >= 0 ? this.battery.caseVal + '%' : '--')
                    .fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.cardPrimary())
                    .height(30).maxLines(1)
                  Row() {
                    CaseBatteryIcon({ color: this.subColor() })
                  }.width('100%').height(20).justifyContent(FlexAlign.Center).margin({ top: 4 })
                }.layoutWeight(1).alignItems(HorizontalAlign.Center)
              }.width('100%').alignItems(VerticalAlign.Center)
            }
            .width('100%').padding(16).borderRadius(18)
            .backgroundColor(cardSurfaceBg(this.isDarkTheme, this.glassLevel, this.wallpaperPath !== '', this.wallpaperIsLight))
            .backdropBlur(cardGlassBlur(this.glassLevel, this.wallpaperPath !== ''))
            .linearGradient({ angle: 135, colors: [
              [cardGlassGradient(this.glassLevel, this.wallpaperPath !== '')[0][0], 0],
              [cardGlassGradient(this.glassLevel, this.wallpaperPath !== '')[1][0], 1]
            ] })
            .border({ width: GlassConfig.get(this.glassLevel).borderWidth, color: cardGlassBorder(this.glassLevel, this.wallpaperPath !== '') })
            .shadow({ radius: GlassConfig.get(this.glassLevel).shadowRadius,
              color: GlassConfig.get(this.glassLevel).shadowColor, offsetY: 4 })
            .scale({ x: this.pressScale('battery'), y: this.pressScale('battery') })
            .brightness(this.pressBright('battery'))
            .animation({ duration: 160, curve: Curve.EaseOut })
            .onTouch((e: TouchEvent) => { this.onCardTouch('battery', e); })
            .margin({ bottom: 10 })

            // 本型号功能开关入口：按实际支持逐项开启
            Row() {
              Text('功能开关（' + this.titleText + '）').fontSize(14).fontColor(this.cardPrimary())
                .layoutWeight(1)
              Text(this.featureCaps.length === 0 ? '连接后自动识别 ›' :
                ('已识别 ' + this.featureCaps.length + ' 项 · 已开启 ' +
                  this.featureCaps.filter((c: FeatureCapability) => this.isFeatureOn(c.key)).length.toString() + ' 项 ›'))
                .fontSize(12).fontColor($r('app.color.accent'))
            }.width('100%').padding({ left: 16, right: 16, top: 10, bottom: 10 })
            .onClick(() => { this.openFeatureDialog(); })

            // 声音：增益效果三圆钮（对应 OPPO 降噪效果三圆钮）
            if (this.isFeatureOn('gain')) {
            this.GroupLabel('声音')
            Column() {
              Row() {
                Text('增益效果').fontSize(16).fontColor(this.cardPrimary())
              }.width('100%').margin({ bottom: 16 })
              Row() {
                // 低增益
                Column() {
                  Image(this.gainLevel === 1 ? $r('app.media.ic_off_blue') : $r('app.media.ic_off_glyph_gray'))
                    .width(60).height(60).objectFit(ImageFit.Contain)
                    .scale({ x: this.pressedGain === 1 ? 0.82 : 1.0, y: this.pressedGain === 1 ? 0.82 : 1.0 })
                    .animation({ duration: 160, curve: Curve.EaseOut })
                  Text('低增益').fontSize(13)
                    .fontColor(this.gainLevel === 1 ? $r('app.color.accent') : this.cardPrimary())
                    .margin({ top: 8 })
                }.layoutWeight(1).enabled(this.isConnected).opacity(this.isConnected ? 1.0 : 0.85)
                .onClick(() => { this.pressedGain = 1; this.setGain(1); setTimeout(() => { this.pressedGain = -1; }, 180); })
                // 中增益
                Column() {
                  Image(this.gainLevel === 2 ? $r('app.media.ic_anc_blue') : $r('app.media.ic_anc_glyph_gray'))
                    .width(60).height(60).objectFit(ImageFit.Contain)
                    .scale({ x: this.pressedGain === 2 ? 0.82 : 1.0, y: this.pressedGain === 2 ? 0.82 : 1.0 })
                    .animation({ duration: 160, curve: Curve.EaseOut })
                  Text('中增益').fontSize(13)
                    .fontColor(this.gainLevel === 2 ? $r('app.color.accent') : this.cardPrimary())
                    .margin({ top: 8 })
                }.layoutWeight(1).enabled(this.isConnected).opacity(this.isConnected ? 1.0 : 0.85)
                .onClick(() => { this.pressedGain = 2; this.setGain(2); setTimeout(() => { this.pressedGain = -1; }, 180); })
                // 高增益
                Column() {
                  Image(this.gainLevel === 3 ? $r('app.media.ic_trans_blue') : $r('app.media.ic_trans_glyph_gray'))
                    .width(60).height(60).objectFit(ImageFit.Contain)
                    .scale({ x: this.pressedGain === 3 ? 0.82 : 1.0, y: this.pressedGain === 3 ? 0.82 : 1.0 })
                    .animation({ duration: 160, curve: Curve.EaseOut })
                  Text('高增益').fontSize(13)
                    .fontColor(this.gainLevel === 3 ? $r('app.color.accent') : this.cardPrimary())
                    .margin({ top: 8 })
                }.layoutWeight(1).enabled(this.isConnected).opacity(this.isConnected ? 1.0 : 0.85)
                .onClick(() => { this.pressedGain = 3; this.setGain(3); setTimeout(() => { this.pressedGain = -1; }, 180); })
              }.width('100%')
            }
            .width('100%').padding(16).borderRadius(18)
            .backgroundColor(cardSurfaceBg(this.isDarkTheme, this.glassLevel, this.wallpaperPath !== '', this.wallpaperIsLight))
            .backdropBlur(cardGlassBlur(this.glassLevel, this.wallpaperPath !== ''))
            .linearGradient({ angle: 135, colors: [
              [cardGlassGradient(this.glassLevel, this.wallpaperPath !== '')[0][0], 0],
              [cardGlassGradient(this.glassLevel, this.wallpaperPath !== '')[1][0], 1]
            ] })
            .border({ width: GlassConfig.get(this.glassLevel).borderWidth, color: cardGlassBorder(this.glassLevel, this.wallpaperPath !== '') })
            .shadow({ radius: GlassConfig.get(this.glassLevel).shadowRadius,
              color: GlassConfig.get(this.glassLevel).shadowColor, offsetY: 4 })
            .scale({ x: this.pressScale('gain'), y: this.pressScale('gain') })
            .brightness(this.pressBright('gain'))
            .animation({ duration: 160, curve: Curve.EaseOut })
            .onTouch((e: TouchEvent) => { this.onCardTouch('gain', e); })
            }

            // 音效：调音预设 + 提示音 + 双设备连接（对应 OPPO 音效列表行）
            if (this.isFeatureOn('eq') || this.isFeatureOn('promptTone') || this.isFeatureOn('dualDevice')) {
            this.GroupLabel('音效')
            Column() {
              if (this.isFeatureOn('eq')) {
              Row() {
                Text('调音预设').fontSize(16).fontColor(this.cardPrimary())
                Blank()
                Text((this.isConnected && this.eqPreset >= 0 ? this.eqPresetName(this.eqPreset) : '未读取') + ' ›')
                  .fontSize(14).fontColor(this.subColor())
              }.width('100%').padding({ top: 12, bottom: 12 })
              .enabled(this.isConnected).opacity(this.isConnected ? 1.0 : 0.4)
              .onClick(() => {
                this.eqSheetSel = this.eqPreset >= 0 ? this.eqPreset : 0;
                this.eqDialogController.open();
              })
              }
              if (this.isFeatureOn('eq') && (this.isFeatureOn('promptTone') || this.isFeatureOn('dualDevice'))) {
                Column().width('100%').height(1).backgroundColor(this.cardDivider()).margin({ top: 4, bottom: 4 })
                  .margin({ top: 4, bottom: 4 })
              }
              if (this.isFeatureOn('promptTone')) {
              Row() {
                Text('提示音').fontSize(16).fontColor(this.cardPrimary())
                Blank()
                GlassToggle({ isOn: this.isConnected && this.voiceOn, enabled2: this.isConnected,
                  onChange2: (v: boolean) => { this.toggleVoice(v); } })
              }.width('100%').padding({ top: 12, bottom: 12 })
              }
              if (this.isFeatureOn('promptTone') && this.isFeatureOn('dualDevice')) {
                Column().width('100%').height(1).backgroundColor(this.cardDivider()).margin({ top: 4, bottom: 4 })
                  .margin({ top: 4, bottom: 4 })
              }
              if (this.isFeatureOn('dualDevice')) {
              Row() {
                Text('双设备连接').fontSize(16).fontColor(this.cardPrimary())
                Blank()
                GlassToggle({ isOn: this.isConnected && this.multiOn, enabled2: this.isConnected,
                  onChange2: (v: boolean) => { this.toggleMulti(v); } })
              }.width('100%').padding({ top: 12, bottom: 12 })
              if (this.multiOn) {
                Column().width('100%').height(1).backgroundColor(this.cardDivider()).margin({ top: 4, bottom: 4 })
                  .margin({ top: 4, bottom: 4 })
                Row() {
                  Text('超时关闭双连接').fontSize(16).fontColor(this.cardPrimary())
                  Blank()
                  Text('当前: ' + this.timeoutName(this.timeoutSliderVal) + ' ›')
                    .fontSize(13).fontColor(this.subColor())
                }.width('100%').padding({ top: 12, bottom: 12 })
                .enabled(this.isConnected).opacity(this.isConnected ? 1.0 : 0.4)
                .onClick(() => { this.timeoutDialogController.open(); })
              }
              }
            }
            .width('100%').padding(16).borderRadius(18)
            .backgroundColor(cardSurfaceBg(this.isDarkTheme, this.glassLevel, this.wallpaperPath !== '', this.wallpaperIsLight))
            .backdropBlur(cardGlassBlur(this.glassLevel, this.wallpaperPath !== ''))
            .linearGradient({ angle: 135, colors: [
              [cardGlassGradient(this.glassLevel, this.wallpaperPath !== '')[0][0], 0],
              [cardGlassGradient(this.glassLevel, this.wallpaperPath !== '')[1][0], 1]
            ] })
            .border({ width: GlassConfig.get(this.glassLevel).borderWidth, color: cardGlassBorder(this.glassLevel, this.wallpaperPath !== '') })
            .shadow({ radius: GlassConfig.get(this.glassLevel).shadowRadius,
              color: GlassConfig.get(this.glassLevel).shadowColor, offsetY: 4 })
            .scale({ x: this.pressScale('audio'), y: this.pressScale('audio') })
            .brightness(this.pressBright('audio'))
            .animation({ duration: 160, curve: Curve.EaseOut })
            .onTouch((e: TouchEvent) => { this.onCardTouch('audio', e); })
            }

            // 降噪（GAIA ANC V1/V2）
            if (this.isFeatureOn('anc')) {
            this.GroupLabel('降噪')
            Column() {
              Row() {
                Text('降噪开关').fontSize(16).fontColor(this.cardPrimary())
                Blank()
                GlassToggle({ isOn: this.isConnected && this.ancOn, enabled2: this.isConnected,
                  onChange2: (v: boolean) => { this.toggleAnc(v); } })
              }.width('100%').padding({ top: 12, bottom: 12 })
              Column().width('100%').height(1).backgroundColor(this.cardDivider()).margin({ top: 4, bottom: 4 })
              Row() {
                Text('降噪模式').fontSize(14).fontColor(this.cardPrimary()).layoutWeight(1)
                Text('关闭').fontSize(12).fontColor($r('app.color.accent')).padding({ left: 8, right: 8 })
                  .onClick(() => { this.setAncMode(0); })
                Text('降噪').fontSize(12).fontColor($r('app.color.accent')).padding({ left: 8, right: 8 })
                  .onClick(() => { this.setAncMode(1); })
                Text('通透').fontSize(12).fontColor($r('app.color.accent')).padding({ left: 8, right: 8 })
                  .onClick(() => { this.setAncMode(2); })
              }.width('100%').padding({ top: 12, bottom: 12 })
              Text('当前模式码: ' + (this.ancV2Mode >= 0 ? this.ancV2Mode.toString() : '未读取'))
                .fontSize(11).fontColor(this.subColor()).width('100%').padding({ bottom: 6 })
            }
            .width('100%').padding(16).borderRadius(18)
            .backgroundColor(cardSurfaceBg(this.isDarkTheme, this.glassLevel, this.wallpaperPath !== '', this.wallpaperIsLight))
            .backdropBlur(cardGlassBlur(this.glassLevel, this.wallpaperPath !== ''))
            .linearGradient({ angle: 135, colors: [
              [cardGlassGradient(this.glassLevel, this.wallpaperPath !== '')[0][0], 0],
              [cardGlassGradient(this.glassLevel, this.wallpaperPath !== '')[1][0], 1]
            ] })
            .border({ width: GlassConfig.get(this.glassLevel).borderWidth, color: cardGlassBorder(this.glassLevel, this.wallpaperPath !== '') })
            .shadow({ radius: GlassConfig.get(this.glassLevel).shadowRadius,
              color: GlassConfig.get(this.glassLevel).shadowColor, offsetY: 4 })
            }

            // 编解码（LC3 / LDAC / LHDC）
            if (this.isFeatureOn('codec')) {
            this.GroupLabel('编解码')
            Column() {
              Row() {
                Text('LC3').fontSize(16).fontColor(this.cardPrimary())
                Blank()
                GlassToggle({ isOn: this.isConnected && this.lc3On, enabled2: this.isConnected,
                  onChange2: (v: boolean) => { this.toggleCodec('LC3', v); } })
              }.width('100%').padding({ top: 12, bottom: 12 })
              Column().width('100%').height(1).backgroundColor(this.cardDivider()).margin({ top: 4, bottom: 4 })
              Row() {
                Text('LDAC').fontSize(16).fontColor(this.cardPrimary())
                Blank()
                GlassToggle({ isOn: this.isConnected && this.ldacOn, enabled2: this.isConnected,
                  onChange2: (v: boolean) => { this.toggleCodec('LDAC', v); } })
              }.width('100%').padding({ top: 12, bottom: 12 })
              Column().width('100%').height(1).backgroundColor(this.cardDivider()).margin({ top: 4, bottom: 4 })
              Row() {
                Text('LHDC').fontSize(16).fontColor(this.cardPrimary())
                Blank()
                GlassToggle({ isOn: this.isConnected && this.lhdcOn, enabled2: this.isConnected,
                  onChange2: (v: boolean) => { this.toggleCodec('LHDC', v); } })
              }.width('100%').padding({ top: 12, bottom: 12 })
            }
            .width('100%').padding(16).borderRadius(18)
            .backgroundColor(cardSurfaceBg(this.isDarkTheme, this.glassLevel, this.wallpaperPath !== '', this.wallpaperIsLight))
            .backdropBlur(cardGlassBlur(this.glassLevel, this.wallpaperPath !== ''))
            .linearGradient({ angle: 135, colors: [
              [cardGlassGradient(this.glassLevel, this.wallpaperPath !== '')[0][0], 0],
              [cardGlassGradient(this.glassLevel, this.wallpaperPath !== '')[1][0], 1]
            ] })
            .border({ width: GlassConfig.get(this.glassLevel).borderWidth, color: cardGlassBorder(this.glassLevel, this.wallpaperPath !== '') })
            .shadow({ radius: GlassConfig.get(this.glassLevel).shadowRadius,
              color: GlassConfig.get(this.glassLevel).shadowColor, offsetY: 4 })
            }

            // 空间音频 + 头部追踪
            if (this.isFeatureOn('spatialAudio')) {
            Column() {
              Row() {
                Text('空间音频').fontSize(16).fontColor(this.cardPrimary())
                Blank()
                GlassToggle({ isOn: this.isConnected && this.spatialOn, enabled2: this.isConnected,
                  onChange2: (v: boolean) => { this.toggleSpatial(v); } })
              }.width('100%').padding({ top: 12, bottom: 12 })
              Column().width('100%').height(1).backgroundColor(this.cardDivider()).margin({ top: 4, bottom: 4 })
              Row() {
                Text('头部追踪').fontSize(16).fontColor(this.cardPrimary())
                Blank()
                Text('开启 ›').fontSize(12).fontColor($r('app.color.accent')).padding({ left: 10 })
                  .onClick(() => { this.setHeadTracking(true); })
                Text('关闭 ›').fontSize(12).fontColor($r('app.color.accent'))
                  .onClick(() => { this.setHeadTracking(false); })
              }.width('100%').padding({ top: 12, bottom: 12 })
            }
            .width('100%').padding(16).borderRadius(18)
            .backgroundColor(cardSurfaceBg(this.isDarkTheme, this.glassLevel, this.wallpaperPath !== '', this.wallpaperIsLight))
            .backdropBlur(cardGlassBlur(this.glassLevel, this.wallpaperPath !== ''))
            .linearGradient({ angle: 135, colors: [
              [cardGlassGradient(this.glassLevel, this.wallpaperPath !== '')[0][0], 0],
              [cardGlassGradient(this.glassLevel, this.wallpaperPath !== '')[1][0], 1]
            ] })
            .border({ width: GlassConfig.get(this.glassLevel).borderWidth, color: cardGlassBorder(this.glassLevel, this.wallpaperPath !== '') })
            .shadow({ radius: GlassConfig.get(this.glassLevel).shadowRadius,
              color: GlassConfig.get(this.glassLevel).shadowColor, offsetY: 4 })
            }

            // 灯光 / 动态低音 / 声道反转 / 佩戴检测
            if (this.isFeatureOn('led') || this.isFeatureOn('dynamicBass') ||
                this.isFeatureOn('channelSwap') || this.isFeatureOn('wearDetect')) {
            this.GroupLabel('更多设置')
            Column() {
              if (this.isFeatureOn('led')) {
                Row() {
                  Text('指示灯').fontSize(16).fontColor(this.cardPrimary())
                  Blank()
                  GlassToggle({ isOn: this.isConnected && this.ledOn, enabled2: this.isConnected,
                    onChange2: (v: boolean) => { this.toggleLed(v); } })
                }.width('100%').padding({ top: 12, bottom: 12 })
              }
              if (this.isFeatureOn('led') && this.isFeatureOn('dynamicBass')) {
                Column().width('100%').height(1).backgroundColor(this.cardDivider()).margin({ top: 4, bottom: 4 })
              }
              if (this.isFeatureOn('dynamicBass')) {
                Row() {
                  Text('动态低音').fontSize(16).fontColor(this.cardPrimary())
                  Blank()
                  GlassToggle({ isOn: this.isConnected && this.dynBassOn, enabled2: this.isConnected,
                    onChange2: (v: boolean) => { this.toggleDynamicBass(v); } })
                }.width('100%').padding({ top: 12, bottom: 12 })
              }
              if ((this.isFeatureOn('led') || this.isFeatureOn('dynamicBass')) && this.isFeatureOn('channelSwap')) {
                Column().width('100%').height(1).backgroundColor(this.cardDivider()).margin({ top: 4, bottom: 4 })
              }
              if (this.isFeatureOn('channelSwap')) {
                Row() {
                  Text('左右声道反转').fontSize(16).fontColor(this.cardPrimary())
                  Blank()
                  GlassToggle({ isOn: this.isConnected && this.channelSwapOn, enabled2: this.isConnected,
                    onChange2: (v: boolean) => { this.toggleChannelSwap(v); } })
                }.width('100%').padding({ top: 12, bottom: 12 })
              }
              if ((this.isFeatureOn('led') || this.isFeatureOn('dynamicBass') || this.isFeatureOn('channelSwap')) &&
                  this.isFeatureOn('wearDetect')) {
                Column().width('100%').height(1).backgroundColor(this.cardDivider()).margin({ top: 4, bottom: 4 })
              }
              if (this.isFeatureOn('wearDetect')) {
                Row() {
                  Column() {
                    Text('佩戴检测').fontSize(16).fontColor(this.cardPrimary())
                    Text(this.wearState).fontSize(10).fontColor(this.subColor()).margin({ top: 2 })
                      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                  Text('读取 ›').fontSize(12).fontColor($r('app.color.accent'))
                }.width('100%').padding({ top: 12, bottom: 12 })
                .onClick(() => { this.readWear(); })
              }
            }
            .width('100%').padding(16).borderRadius(18)
            .backgroundColor(cardSurfaceBg(this.isDarkTheme, this.glassLevel, this.wallpaperPath !== '', this.wallpaperIsLight))
            .backdropBlur(cardGlassBlur(this.glassLevel, this.wallpaperPath !== ''))
            .linearGradient({ angle: 135, colors: [
              [cardGlassGradient(this.glassLevel, this.wallpaperPath !== '')[0][0], 0],
              [cardGlassGradient(this.glassLevel, this.wallpaperPath !== '')[1][0], 1]
            ] })
            .border({ width: GlassConfig.get(this.glassLevel).borderWidth, color: cardGlassBorder(this.glassLevel, this.wallpaperPath !== '') })
            .shadow({ radius: GlassConfig.get(this.glassLevel).shadowRadius,
              color: GlassConfig.get(this.glassLevel).shadowColor, offsetY: 4 })
            }

            // 设备信息与关机
            if (this.isFeatureOn('deviceInfo') || this.isFeatureOn('powerOff')) {
            this.GroupLabel('设备与系统')
            Column() {
              if (this.isFeatureOn('deviceInfo')) {
                Row() {
                  Text('设备信息').fontSize(16).fontColor(this.cardPrimary())
                  Blank()
                  Text(this.deviceInfoText).fontSize(10).fontColor(this.subColor())
                    .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1).textAlign(TextAlign.End).margin({ left: 8 })
                }.width('100%').padding({ top: 12, bottom: 12 })
                .onClick(() => { this.readExtendedSettings(); })
              }
              if (this.isFeatureOn('deviceInfo') && this.isFeatureOn('powerOff')) {
                Column().width('100%').height(1).backgroundColor(this.cardDivider()).margin({ top: 4, bottom: 4 })
              }
              if (this.isFeatureOn('powerOff')) {
                Row() {
                  Text('一键关机').fontSize(16).fontColor(this.cardPrimary())
                  Blank()
                  Text('关机 ›').fontSize(12).fontColor($r('app.color.accent'))
                }.width('100%').padding({ top: 12, bottom: 12 })
                .onClick(() => { this.confirmPowerOff(); })
              }
            }
            .width('100%').padding(16).borderRadius(18)
            .backgroundColor(cardSurfaceBg(this.isDarkTheme, this.glassLevel, this.wallpaperPath !== '', this.wallpaperIsLight))
            .backdropBlur(cardGlassBlur(this.glassLevel, this.wallpaperPath !== ''))
            .linearGradient({ angle: 135, colors: [
              [cardGlassGradient(this.glassLevel, this.wallpaperPath !== '')[0][0], 0],
              [cardGlassGradient(this.glassLevel, this.wallpaperPath !== '')[1][0], 1]
            ] })
            .border({ width: GlassConfig.get(this.glassLevel).borderWidth, color: cardGlassBorder(this.glassLevel, this.wallpaperPath !== '') })
            .shadow({ radius: GlassConfig.get(this.glassLevel).shadowRadius,
              color: GlassConfig.get(this.glassLevel).shadowColor, offsetY: 4 })
            }

            if (this.tipText !== '') {
              Text(this.tipText).fontSize(12).fontColor($r('app.color.accent'))
                .width('100%').margin({ top: 12 }).onClick(() => { this.tipText = ''; })
            }
            Column().height(28)
          }
          .width('100%').padding({ left: 16, right: 16, bottom: 56 + this.bottomBarH + 20 })
        }
        .width('100%').height('100%').scrollBar(BarState.Off)
      }
      .title(this.titleText, buildOfficialNavTitleOptions(
        this.glassLevel, this.isDarkTheme, this.wallpaperPath !== '', this.wallpaperTopIsLight))
      .titleMode(NavigationTitleMode.Mini)
      .mode(NavigationMode.Stack)
      .hideBackButton(false)
      .backButtonIcon(new SymbolGlyphModifier($r('sys.symbol.chevron_left'))
        .fontSize(24).fontColor([this.onBgMain()]))
      .hideTitleBar(false)
      .width('100%').height('100%')
      .backgroundColor(Color.Transparent)
      .padding({ top: this.statusBarH + 8 })
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }
    .width('100%').height('100%')
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Up || e.type === TouchType.Cancel) { this.pressedCard = ''; }
    })
  }

  pageTransition() {
    // 官方一镜到底写法：关闭整页转场属性动画，只跑共享元素动画，避免背景透明度闪屏
    PageTransitionEnter({ type: RouteType.None, duration: 0 })
    PageTransitionExit({ type: RouteType.None, duration: 0 })
  }
}

/** 双设备超时选项 */
interface TimeoutOption {
  label: string;
  level: number;
}

interface GainOption {
  label: string;
  code: number;
  icon?: Resource;
}

interface EqPreset {
  id: number;
  name: string;
}

function toAsciiSafe(b: number): string {
  return b >= 32 && b <= 126 ? String.fromCharCode(b) : '';
}
