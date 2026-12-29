import { router, SymbolGlyphModifier } from '@kit.ArkUI';
import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { connection } from '@kit.ConnectivityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { EncoSppClient, BatteryCell, EncoLog } from '../spp/EncoSppClient';
import { OppoSession, OppoPush } from '../spp/OppoSession';
import { HdsNavigation, HdsNavigationTitleMode, ScrollEffectType, hdsMaterial } from '@kit.UIDesignKit';
import { SegmentButton, SegmentButtonOptions, SegmentButtonTextItem, ItemRestriction } from '@kit.ArkUI';
import uiMaterial from '@ohos.arkui.uiMaterial';
import { EqDialog } from '../dialog/EqDialog';
import { OptionDialog } from '../dialog/OptionDialog';
import { CaseBatteryIcon } from '../common/CaseIcon';
import { buildOfficialNavTitleOptions } from '../common/ImmersiveGlass';
import { GlassConfig, GlassToggle, glassBlurStyle, glassBlurOptions, glassInsetBg, themeCardBg, cardSurfaceBg, cardGlassBlur, cardGlassBorder, cardGlassGradient, themeCardBorder, pageSubColor, onBgMainColor, onBgSubColor } from '../common/ImmersiveGlass';
import { loadSettings, saveSetting, loadFeatureSwitches, saveFeatureSwitch } from '../common/SettingsStore';
import { OppoLiveCache } from '../common/OppoLiveCache';
import { FeatureCapability, baselineOppoCapabilities } from '../common/DeviceCapabilities';
import { FeatureSwitchDialog } from '../dialog/FeatureSwitchDialog';
import { appendAppLog } from '../common/AppLog';
import { isOppoFamily, canonicalModelName, modelNameByProductId } from '../common/DeviceCatalog';
import { updateDeviceImage, clearDeviceImage } from '../common/DeviceStore';
import { pickProductImage } from '../common/ProductImagePicker';

@Entry
@Component
struct Index {
  @StorageLink('globalWallpaper') wallpaperPath: string = '';
  @StorageLink('dark_theme') isDarkTheme: boolean = true;
  @StorageLink('wallpaper_is_light') wallpaperIsLight: boolean = true;
  @StorageLink('wallpaper_top_is_light') wallpaperTopIsLight: boolean = false;
  @StorageLink('status_bar_h') statusBarH: number = 36;
  @StorageLink('bottom_bar_h') bottomBarH: number = 16;
  @StorageLink('glass_level') glassLevel: number = 2;   // 全局光感档位
  @State deviceName: string = 'OPPO Enco Air4 Pro';
  @State sharedId: string = 'card_oppo';
  @State imagePath: string = '';   // 自定义或官方缓存的产品图
  @State demoMode: boolean = false;    // 演示模式：模拟电量/降噪/EQ，不连接真实耳机
  private demoSavedEq: number = 0;     // 演示前记忆值，退出时还原
  private demoSavedGame: boolean = false;
  @State deviceId: string = '';
  @State status: string = '初始化中...';
  @State logs: string = '';
  @State leftText: string = '--';
  @State rightText: string = '--';
  @State caseText: string = '--';
  @State leftVal: string = '--';   // 左耳电量
  @State rightVal: string = '--';  // 右耳电量
  @State caseVal: string = '--';   // 充电仓电量
  @State connectedText: string = '未连接';
  @State busy: boolean = false;
  @State ancText: string = '未读取';
  @State ancBusy: boolean = false;
  @State infoText: string = '未读取';
  @State eqText: string = '未读取';
  @State gameText: string = '未读取';
  @State syncText: string = '未开启';
  @StorageLink('k_syncOn') syncOn: boolean = false;
  @State miscBusy: boolean = false;
  @State currentTab: number = 0; // 保留字段（UI 已不用 Tab）
  @State eqExpanded: boolean = false;
  @StorageLink('k_eqSelected') eqSelected: number = 0;    // 音效预设（记忆）
  @StorageLink('k_gameOn') gameOn: boolean = false;
  @State featureCaps: FeatureCapability[] = [];
  @State featureStates: Record<string, boolean> = {};
  @State floatUp: boolean = false;      // 产品图呼吸浮动
  @State pressedMode: number = -1;      // 圆钮按压反馈（-1=无）
  @State pressedCard: string = '';      // 当前按压中的卡片 key，抬手/Cancel 必须归零
  @State wearState: string = '未探测';
  @State touchState: string = '未探测';
  @State touchOn: boolean = false;
  @State dualState: string = '未探测';
  @State dualOn: boolean = false;
  @State ancMode: number = -1;          // ANC 模式（设备实时状态，不记忆；未连接=-1不选择）
  @State selectedAnc: number[] = [];    // 降噪档位 SegmentButton 选中索引
  private segmentMaterial: uiMaterial.ImmersiveMaterial =
    new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.REGULAR, interactive: true, colorInvert: true });
  @State ancSliderVal: number = 0;      // 降噪档位当前值(0-3)
  private ancPanStart: number = 0;      // 手势起始档位
  private ancButtons: ItemRestriction<SegmentButtonTextItem> = [
    { text: '深度' }, { text: '中度' }, { text: '轻度' }, { text: '智能' }
  ];
  private ancLevels: number[] = [0x10, 0x20, 0x40, 0x80];

  private ancLevelName(v: number): string {
    return ['深度', '中度', '轻度', '智能'][Math.round(v)];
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

  /** 从记忆的 ANC 模式恢复滑块值 */
  private syncAncSelectionFromMemory(): void {
    const i: number = this.ancLevels.indexOf(this.ancMode);
    this.ancSliderVal = i >= 0 ? i : 0;
    this.syncAncSelection();
  }

  /** 同步降噪档位选中态 */
  private syncAncSelection(): void {
    const i: number = this.ancLevels.indexOf(this.ancMode);
    this.selectedAnc = i >= 0 ? [i] : [];
    this.ancSliderVal = i >= 0 ? i : 0;
  }

  private discoveryTimer: number = -1;
  private floatTimer: number = -1;
  private scroller: Scroller = new Scroller();
  // 官方自定义弹窗控制器（Enco Master 调音单选）
  private eqDialogController: CustomDialogController = new CustomDialogController({
    builder: EqDialog({
      current: $eqSelected,
      onSelect: (index: number): void => { this.setEq(index); }
    }),
    autoCancel: true,
    alignment: DialogAlignment.Center,
    customStyle: false
  });
  // 降噪档位单选弹窗（官方 SelectDialog）
  private ancDialogController: CustomDialogController = new CustomDialogController({
    builder: OptionDialog({
      titleText: '降噪档位',
      current: $ancSliderVal,
      labels: ['深度降噪', '中度降噪', '轻度降噪', '智能切换'],
      onSelect: (index: number): void => { this.setAncLevel(this.ancLevels[index]); }
    }),
    autoCancel: true,
    alignment: DialogAlignment.Center,
    customStyle: false
  });
  // 实时同步用的长连接会话
  private liveSession: OppoSession | null = null;
  private liveLogger: EncoLog | null = null;

  aboutToDisappear(): void {
    if (this.discoveryTimer !== -1) {
      clearTimeout(this.discoveryTimer);
      this.discoveryTimer = -1;
    }
    try {
      connection.stopBluetoothDiscovery();
      connection.off('bluetoothDeviceFind', this.onDeviceFind);
    } catch (err) {}
    if (this.demoMode) {
      // 演示模式不污染真实耳机的记忆设置
      this.eqSelected = this.demoSavedEq;
      this.gameOn = this.demoSavedGame;
    }
    if (this.floatTimer !== -1) {
      clearInterval(this.floatTimer);
      this.floatTimer = -1;
    }
    // 只解绑推送回调，保持应用级长连接，进出详情页不重连
    OppoLiveCache.attachPush(null);
    this.liveSession = null;
    this.liveLogger = null;
  }

  /** 产品图呼吸浮动：定时器翻转状态，配合组件 .animation() 属性动画（官方 API） */
  private startFloatAnimation(): void {
    this.floatTimer = setInterval(() => {
      this.floatUp = !this.floatUp;
    }, 1600);
  }

  /** 圆钮是否处于降噪激活态（四档之一） */
  private isAncActive(): boolean {
    return this.ancMode === 0x10 || this.ancMode === 0x20 || this.ancMode === 0x40 || this.ancMode === 0x80;
  }

  /** 档位按钮：立即高亮选中档位，再发命令（回读错位不冲掉高亮） */
  private setAncLevel(mask: number): void {
    this.ancMode = mask;
    this.syncAncSelection();
    this.anc(mask);
  }

  /** 未连接时静默拦截（按钮已禁用，此为准入兜底）；返回 true 表示已连接 */
  private guardConnected(): boolean {
    return this.connectedText === '已连接';
  }

  /** 圆钮点击反馈：缩放后复位，再执行命令 */
  private pressFeedback(index: number, target: number): void {
    if (!this.guardConnected()) { return; }
    // 1) 按下：缩放反馈（此时图标仍是灰底旧状态）
    this.pressedMode = index;
    // 2) 180ms 后：松开复位 + 切成蓝底图标（选中态）+ 发命令
    setTimeout(() => {
      this.pressedMode = -1;
      if (target >= 0) {
        this.ancMode = target;
        this.syncAncSelection();
      }
      this.anc(target);
    }, 180);
  }

  aboutToAppear(): void {
    // 读取主页传入的设备参数（查找设备后新增的任意 OPPO 系列型号）
    try {
      const params: ESObject = router.getParams();
      if (params !== undefined && params !== null) {
        if (typeof params['deviceId'] === 'string') { this.deviceId = params['deviceId'] as string; }
        if (typeof params['deviceName'] === 'string') { this.deviceName = params['deviceName'] as string; }
        if (typeof params['sharedId'] === 'string') { this.sharedId = params['sharedId'] as string; }
        if (typeof params['demo'] === 'boolean') { this.demoMode = params['demo'] as boolean; }
        if (typeof params['imagePath'] === 'string') { this.imagePath = params['imagePath'] as string; }
      }
    } catch (err) {}
    // 先载入可控功能基线与用户已保存的开关，保证未连接/探测失败时功能入口仍然可见
    this.initBaselineFeatures();
    if (this.demoMode) {
      this.applyDemoState();
      return;
    }
    // 已有应用级 OPPO 连接：直接同步缓存状态，不重连、不全量重读
    if (OppoLiveCache.isConnected() &&
        (this.deviceId === '' || OppoLiveCache.snapshot.deviceId === this.deviceId)) {
      this.syncFromOppoCache();
      this.addLog('复用应用级 OPPO 长连接，实时状态后台持续刷新');
      return;
    }
    loadSettings(this.getUIContext().getHostContext() as common.UIAbilityContext).then(() => {
      this.syncAncSelectionFromMemory();
    });
    this.ensurePermissions().then((ok: boolean) => {
      if (ok) {
        if (this.deviceId !== '' && this.deviceId !== 'default_oppo') {
          this.autoReadOnConnect();
        } else {
          // 默认 OPPO 占位卡走系统已配对列表自动识别，不再拿占位 ID 去连 SPP
          this.loadPairedDevices();
        }
      } else {
        this.status = '权限未授予，无法使用蓝牙';
      }
    });
  }

  /** 从应用级缓存恢复界面状态，不做任何蓝牙读写 */
  private syncFromOppoCache(): void {
    const s = OppoLiveCache.snapshot;
    this.connectedText = '已连接';
    this.leftVal = s.leftVal;
    this.rightVal = s.rightVal;
    this.caseVal = s.caseVal;
    this.leftText = s.leftText;
    this.rightText = s.rightText;
    this.caseText = s.caseText;
    this.ancMode = s.ancMode;
    this.syncAncSelection();
    this.ancText = s.ancText;
    this.gameOn = s.gameOn;
    this.eqSelected = s.eqSelected;
    this.eqText = s.eqText;
    this.infoText = s.infoText;
    this.syncOn = s.syncOn;
    this.syncText = s.syncText;
    this.status = '已连接，实时刷新中';
    this.liveSession = OppoLiveCache.getSession();
    OppoLiveCache.attachPush((push: OppoPush): void => { this.handlePush(push); });
    OppoLiveCache.startLiveRefresh(
      (payload: number[]): void => { this.applyBatteryPayload(payload); },
      (payload: number[]): void => {
        const mask: number = this.ancMaskOf(payload);
        if (mask >= 0) {
          this.ancMode = mask;
          this.syncAncSelection();
          this.ancText = '当前: ' + this.ancMaskName(mask);
        }
      }
    );
  }

  /** 功能开关使用的持久化设备键 */
  private featureDevKey(): string {
    return this.deviceId !== '' ? this.deviceId : this.deviceName;
  }

  /** 页面出现即载入全部可控功能与用户记忆的开关，绝不因连接失败而隐藏入口 */
  private async initBaselineFeatures(): Promise<void> {
    const base: FeatureCapability[] = baselineOppoCapabilities();
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const states: Record<string, boolean> = await loadFeatureSwitches(ctx, this.featureDevKey(), base);
    this.featureCaps = base;
    this.featureStates = states;
  }

  /** 协议探测只做能力确认与日志，不再决定功能入口是否显示 */
  private async applyDetectedCapabilities(ancResp: number[], gameResp: number[],
    eqResp: number[], capResp: number[]): Promise<void> {
    const confirmed: Set<string> = new Set<string>();
    if (ancResp.length >= 2) {
      confirmed.add('anc');
      confirmed.add('ancLevel');
    }
    if (eqResp.length >= 2) { confirmed.add('eq'); }
    if (gameResp.length >= 2) { confirmed.add('gameMode'); }
    const base: FeatureCapability[] = baselineOppoCapabilities();
    const detected: FeatureCapability[] = base.map((c: FeatureCapability): FeatureCapability => {
      return { key: c.key, label: c.label, defaultOn: c.defaultOn, confirmed: confirmed.has(c.key) };
    });
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const states: Record<string, boolean> = await loadFeatureSwitches(ctx, this.featureDevKey(), detected);
    this.featureCaps = detected;
    this.featureStates = states;
    this.addLog('=== 功能开关 (' + confirmed.size + ' 项协议已确认 / 共 ' + detected.length + ' 项) ===');
    for (const c of detected) {
      this.addLog((c.confirmed ? '✓ ' : '○ ') + c.label + (states[c.key] ? '（开启）' : '（已关闭）'));
    }
    if (capResp.length > 1) {
      this.addLog('能力位图: ' + capResp.join(', '));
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
        titleText: this.deviceName + ' 功能开关',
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

  /** 演示模式：填充模拟数据，页面与真实连接完全一致 */
  private applyDemoState(): void {
    this.connectedText = '已连接';
    this.leftVal = '82%';
    this.rightVal = '76%';
    this.caseVal = '94%';
    this.leftText = '82%';
    this.rightText = '76%';
    this.caseText = '94%';
    this.ancMode = 0x80;
    this.syncAncSelection();
    this.ancText = '当前: 智能切换 (0x80)';
    this.demoSavedEq = this.eqSelected;
    this.demoSavedGame = this.gameOn;
    this.gameOn = false;
    this.eqSelected = 0;
    this.eqText = '均衡';
    this.status = '演示模式 · 模拟数据，仅展示界面';
    this.addLog('=== 演示模式已开启（不发送真实蓝牙指令）===');
  }

  /** 当前设备在主页列表中的 ID（默认卡用 default_oppo） */
  private imageDevId(): string {
    return this.deviceId !== '' ? this.deviceId : 'default_oppo';
  }

  /** 从相册更换产品图 / 恢复内置图 */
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

  /** 演示模式下的按钮反馈 */
  private demoToast(action: string): void {
    this.getUIContext().getPromptAction().showToast({ message: '演示模式：' + action + '（界面模拟）', duration: 1500 });
    this.addLog('演示操作: ' + action);
  }

  /** 运行时申请蓝牙权限（API 26 下扫描也只需此权限） */
  private async ensurePermissions(): Promise<boolean> {
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const atManager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
    const perms: Array<Permissions> = [
      'ohos.permission.ACCESS_BLUETOOTH'
    ];
    try {
      const result = await atManager.requestPermissionsFromUser(context, perms);
      let allGranted: boolean = true;
      for (let i: number = 0; i < result.authResults.length; i++) {
        if (result.authResults[i] !== 0) {
          allGranted = false;
        }
      }
      return allGranted;
    } catch (err) {
      const e: BusinessError = err as BusinessError;
      this.addLog('权限申请异常 code=' + e.code);
      return false;
    }
  }

  /** 自动读取配对设备列表，按通用型号目录匹配 OPPO / 一加 / realme / DIZO 耳机 */
  private loadPairedDevices(): void {
    try {
      const ids: string[] = connection.getPairedDevices();
      this.addLog('已配对设备数: ' + ids.length);
      let pickedId: string = '';
      let pickedName: string = '';
      let matches: number = 0;
      for (const id of ids) {
        let name: string = '';
        try {
          name = connection.getRemoteDeviceName(id);
        } catch (err) {
          name = '(名称未知)';
        }
        this.addLog('PAIRED: ' + name + ' | ' + id);
        if (isOppoFamily(name)) {
          matches++;
          if (pickedId === '') {
            pickedId = id;
            pickedName = canonicalModelName(name);
          }
        }
      }
      if (pickedId !== '') {
        this.deviceId = pickedId;
        this.deviceName = pickedName;
        this.initBaselineFeatures();
        this.status = '已自动识别耳机';
        if (matches > 1) {
          this.addLog('发现 ' + matches + ' 个匹配设备，使用第一个');
        }
        // 连接后自动读取电量与 ANC，无需手动点击
        this.autoReadOnConnect();
      } else {
        this.deviceId = '';
        this.deviceName = '未找到 OPPO 耳机';
        this.status = '配对列表中未找到 OPPO 系列耳机，可在主页「查找设备」添加';
      }
    } catch (err) {
      const e: BusinessError = err as BusinessError;
      this.status = '读取配对列表失败 code=' + e.code;
      this.addLog('ERROR getPairedDevices: ' + e.message);
    }
  }

  /** 可选：扫描附近设备，仅把名称和虚拟 MAC 打到日志供肉眼确认 */
  private startDiscovery(): void {
    if (this.discoveryTimer !== -1) {
      clearTimeout(this.discoveryTimer);
      this.discoveryTimer = -1;
    }
    try {
      connection.off('bluetoothDeviceFind', this.onDeviceFind);
    } catch (err) {}
    try {
      connection.on('bluetoothDeviceFind', this.onDeviceFind);
      connection.startBluetoothDiscovery();
      this.addLog('开始扫描附近设备（10 秒）...');
      this.discoveryTimer = setTimeout(() => {
        this.discoveryTimer = -1;
        try {
          connection.stopBluetoothDiscovery();
          connection.off('bluetoothDeviceFind', this.onDeviceFind);
        } catch (err) {
          // 忽略停止时的异常
        }
        this.addLog('扫描结束');
      }, 10000);
    } catch (err) {
      const e: BusinessError = err as BusinessError;
      this.addLog('扫描启动失败 code=' + e.code);
    }
  }

  private onDeviceFind: (ids: string[]) => void = (ids: string[]): void => {
    for (const id of ids) {
      let name: string = '';
      try {
        name = connection.getRemoteDeviceName(id);
      } catch (err) {
        name = '(名称未知)';
      }
      this.addLog('FOUND: ' + name + ' | ' + id);
      if (this.deviceId === '' && isOppoFamily(name)) {
        this.deviceId = id;
        this.deviceName = canonicalModelName(name);
        this.status = '扫描已识别耳机';
      }
    }
  };

  /** 连接后自动读取：一次连接内读 ANC(010C) + 电量(0106) */
  private async autoReadOnConnect(): Promise<void> {
    if (this.deviceId === '' || this.miscBusy) {
      return;
    }
    this.miscBusy = true;
    const session: OppoSession = new OppoSession();
    const logger: EncoLog = { onLine: (line: string): void => { this.addLog(line); } };
    try {
      logger.onLine('=== 连接后自动读取 ===');
      await session.connectAny(this.deviceId, logger, 0);
      this.connectedText = '已连接';
      // 三条只读查询并发发出（OppoSession 按 cmd+seq 匹配响应），一次 RTT 拿齐状态
      const results: number[][] = await Promise.all([
        session.request(0x010C, [0x01, 0x01], 1800).catch((): number[] => { logger.onLine('自动读取 ANC 失败'); return []; }),
        session.request(0x010D, [0x01, 0x06], 1800).catch((): number[] => { logger.onLine('自动读取游戏模式失败'); return []; }),
        session.request(0x0106, [], 1800).catch((): number[] => { logger.onLine('自动读取电量失败'); return []; }),
        session.request(0x010F, [], 1800).catch((): number[] => { logger.onLine('自动读取 EQ 失败'); return []; }),
        session.request(0x0100, [], 1800).catch((): number[] => { logger.onLine('自动读取能力位失败'); return []; })
      ]);
      const p: number[] = results[0];
      const g: number[] = results[1];
      const b: number[] = results[2];
      const e: number[] = results[3];
      const capsResp: number[] = results[4];
      await this.applyDetectedCapabilities(p, g, e, capsResp);
      if (p.length > 0) {
        const mask: number = this.ancMaskOf(p);
        this.ancMode = mask;
        this.syncAncSelection();
        this.ancText = '当前: ' + this.ancMaskName(mask);
      }
      if (g.length > 0) {
        let gv: number = -1;
        for (let i: number = 0; i + 1 < g.length; i++) {
          if (g[i] === 0x06) { gv = g[i + 1]; }
        }
        this.gameOn = (gv === 1);
      }
      if (b.length > 0) {
        this.applyBatteryToThree(b);
      }
      this.status = '已自动读取电量与降噪状态';
      // 保持长连接并启动轻量实时刷新，直到应用退出才关闭
      OppoLiveCache.setSession(session, this.deviceId);
      OppoLiveCache.attachPush((push: OppoPush): void => { this.handlePush(push); });
      OppoLiveCache.startLiveRefresh(
        (payload: number[]): void => { this.applyBatteryPayload(payload); },
        (payload: number[]): void => {
          const mask: number = this.ancMaskOf(payload);
          if (mask >= 0) {
            this.ancMode = mask;
            this.syncAncSelection();
            this.ancText = '当前: ' + this.ancMaskName(mask);
          }
        }
      );
      this.syncOppoCache();
    } catch (err) {
      logger.onLine('自动读取连接失败');
      session.close();
    } finally {
      this.miscBusy = false;
    }
  }

  /** 把当前页面状态写入应用级缓存，供下次进出页面直接恢复 */
  private syncOppoCache(): void {
    const s = OppoLiveCache.snapshot;
    s.leftVal = this.leftVal;
    s.rightVal = this.rightVal;
    s.caseVal = this.caseVal;
    s.leftText = this.leftText;
    s.rightText = this.rightText;
    s.caseText = this.caseText;
    s.ancMode = this.ancMode;
    s.ancText = this.ancText;
    s.gameOn = this.gameOn;
    s.eqSelected = this.eqSelected;
    s.eqText = this.eqText;
    s.infoText = this.infoText;
    s.syncOn = this.syncOn;
    s.syncText = this.syncText;
  }

  /** 解析电量 payload 并分三格显示：[status][count][idx,raw]... */
  private applyBatteryToThree(payload: number[]): void {
    if (payload.length < 2 || payload[0] !== 0) { return; }
    const count: number = payload[1];
    this.leftVal = '--';
    this.rightVal = '--';
    this.caseVal = '--';
    for (let i: number = 0; i < count && (2 + i * 2 + 1) < payload.length; i++) {
      const idx: number = payload[2 + i * 2];
      const raw: number = payload[3 + i * 2];
      const text: string = (raw === 0 ? '--' : (raw & 0x7F) + '%');
      if (idx === 1) { this.leftVal = text; }
      else if (idx === 2) { this.rightVal = text; }
      else if (idx === 3) { this.caseVal = text; }
    }
  }

  /** 查电量：自动识别 -> SPP 连接 -> 查询 -> 解析 -> 显示 */
  private async queryBattery(): Promise<void> {
    if (this.busy) {
      return;
    }
    if (this.deviceId === '') {
      this.loadPairedDevices();
      if (this.deviceId === '') {
        this.status = '请先在系统设置中配对耳机';
        return;
      }
    }
    this.busy = true;
    this.status = '查询中...';
    this.leftText = '--';
    this.rightText = '--';
    this.caseText = '--';
    const client: EncoSppClient = new EncoSppClient();
    const logger: EncoLog = {
      onLine: (line: string): void => {
        this.addLog(line);
      }
    };
    try {
      const cells: BatteryCell[] = await client.queryBattery(this.deviceId, logger);
      if (cells.length === 0) {
        this.status = '未解析出电量数据（检查日志）';
      } else {
        for (const cell of cells) {
          const text: string = (cell.level < 0 ? '未上报' : cell.level + '%') + (cell.charging ? ' ⚡充电中' : '');
          const num: string = cell.level < 0 ? '--' : cell.level + '%';
          if (cell.idx === 1) {
            this.leftText = text;
            this.leftVal = num;
          } else if (cell.idx === 2) {
            this.rightText = text;
            this.rightVal = num;
          } else if (cell.idx === 3) {
            this.caseText = text;
            this.caseVal = num;
          }
        }
        this.status = '查询完成';
      }
    } catch (err) {
      const e: BusinessError = err as BusinessError;
      this.status = '查询失败: ' + (e.message !== undefined ? e.message : JSON.stringify(err));
      this.addLog('ERROR: ' + this.status);
    } finally {
      this.busy = false;
    }
  }

  /**
   * ANC 设置：写入后回读确认。
   * target 为目标掩码：-1=只读, 0=关闭, 0x10=深度, 0x20=中度, 0x40=轻度, 0x80=智能切换, 0x04=通透
   */
  private async anc(target: number): Promise<void> {
    if (this.demoMode) {
      this.demoToast('降噪切换 ' + this.ancMaskName(target));
      return;
    }
    if (this.busy || this.ancBusy) {
      return;
    }
    if (this.deviceId === '') {
      this.loadPairedDevices();
      if (this.deviceId === '') {
        this.status = '请先在系统设置中配对耳机';
        return;
      }
    }
    this.ancBusy = true;
    const session: OppoSession = new OppoSession();
    const logger: EncoLog = {
      onLine: (line: string): void => {
        this.addLog(line);
      }
    };
    try {
      logger.onLine('=== ANC ' + (target < 0 ? '读取' : '设置 ' + this.ancMaskName(target)) + ' 开始 ===');
      await session.connectAny(this.deviceId, logger, 0);

      // 先读当前状态：010C payload = 01 01，响应 payload[3..4] 为 ANC 位掩码（LE16）
      const before: number[] = await session.request(0x010C, [0x01, 0x01], 2500);
      const beforeMask: number = this.ancMaskOf(before);
      // 纯读取才更新高亮；带写入操作时高亮由用户点击乐观驱动，不被回读覆盖
      if (target < 0) {
        this.ancMode = beforeMask;
        this.syncAncSelection();
      }
      this.ancText = '当前: ' + this.ancMaskName(beforeMask);
      logger.onLine('ANC 当前状态: ' + this.ancMaskName(beforeMask) + ' raw=' + before.join(','));

      if (target >= 0) {
        // 统一用 BudsDesk 实测的 4 字节掩码帧：[01][01][maskLo][maskHi]
        const writePayload: number[] = [0x01, 0x01, target & 0xFF, (target >> 8) & 0xFF];
        try {
          const ack: number[] = await session.request(0x0404, writePayload, 2500);
          logger.onLine('ANC 写入 ACK: status=' + (ack.length > 0 ? ack[0].toString() : '?'));
        } catch (ackErr) {
          logger.onLine('ANC 写入未收到 ACK（继续回读确认）');
        }
        // 给耳机一点时间应用设置
        await new Promise<void>((resolve: () => void) => {
          setTimeout(() => {
            resolve();
          }, 500);
        });
        const after: number[] = await session.request(0x010C, [0x01, 0x01], 2500);
        const afterMask: number = this.ancMaskOf(after);
        logger.onLine('ANC 回读状态: ' + this.ancMaskName(afterMask) + ' raw=' + after.join(','));
        if (target === 0x80) {
          // 智能切换：自动识别耳机实际运行的档位，高亮对应档位
          this.ancMode = afterMask;
          this.syncAncSelection();
        } else if (afterMask === target || (target === 0 && afterMask === 0x08)) {
          this.ancMode = target;
          this.syncAncSelection();
        }
        // 否则保持用户点击的选中态（回读有延迟/错位）
      }
      this.status = 'ANC 操作完成';
    } catch (err) {
      const e: BusinessError = err as BusinessError;
      this.status = 'ANC 失败: ' + (e.message !== undefined ? e.message : JSON.stringify(err));
      this.ancText = '失败: ' + this.status;
      this.addLog('ERROR ANC: ' + this.status);
    } finally {
      session.close();
      this.ancBusy = false;
    }
  }

  /** 从 010C 回包 payload 取 ANC 掩码：payload=[status][count][idx][maskLo][maskHi?] */
  private ancMaskOf(payload: number[]): number {
    if (payload.length < 4) {
      return -1;
    }
    if (payload.length >= 5) {
      return payload[3] | (payload[4] << 8);
    }
    return payload[3];
  }

  /** Air4 Pro 的 ANC 掩码命名（对齐欢律里的四档 + 关闭/通透） */
  private ancMaskName(mask: number): string {
    if (mask === -1) {
      return '未读到';
    }
    if (mask === 0 || mask === 0x08) {
      return '关闭 (0x' + mask.toString(16) + ')';
    }
    if (mask === 0x10) {
      return '深度降噪 (0x10)';
    }
    if (mask === 0x20) {
      return '中度降噪 (0x20)';
    }
    if (mask === 0x40) {
      return '轻度降噪 (0x40)';
    }
    if (mask === 0x80) {
      return '智能切换 (0x80)';
    }
    if (mask === 0x04 || mask === 0x01 || mask === 0x100) {
      return '通透 (0x' + mask.toString(16) + ')';
    }
    if (mask === 0x800) {
      return '自适应 (0x800)';
    }
    return '未知掩码 (0x' + mask.toString(16) + ')';
  }

  /** 只读四件套：产品ID(0103) / 固件(0105) / 能力位(0100) / EQ预设(010F) */
  private async readDeviceInfo(): Promise<void> {
    if (this.busy || this.ancBusy || this.miscBusy) {
      return;
    }
    if (this.deviceId === '') {
      this.loadPairedDevices();
      if (this.deviceId === '') {
        this.status = '请先在系统设置中配对耳机';
        return;
      }
    }
    this.miscBusy = true;
    this.status = '读取设备信息中...';
    const session: OppoSession = new OppoSession();
    const logger: EncoLog = { onLine: (line: string): void => { this.addLog(line); } };
    try {
      logger.onLine('=== 读取设备信息开始 ===');
      await session.connectAny(this.deviceId, logger, 0);

      // 产品 ID：payload = [status][id0][id1][id2]，小端
      let product: string = '?';
      try {
        const p: number[] = await session.request(0x0103, [], 2500);
        if (p.length >= 4) {
          const id: number = (p[1] | (p[2] << 8) | (p[3] << 16)) >>> 0;
          product = '0x' + id.toString(16).toUpperCase().padStart(6, '0');
          const named: string = modelNameByProductId(product);
          if (named !== '') {
            this.deviceName = named;
          }
        }
        logger.onLine('产品ID raw=' + p.join(','));
      } catch (err) { logger.onLine('产品ID读取失败'); }

      // 固件版本：payload = [status][ASCII...]
      let fw: string = '?';
      try {
        const f: number[] = await session.request(0x0105, [], 2500);
        let s: string = '';
        for (let i: number = 1; i < f.length; i++) {
          if (f[i] > 31 && f[i] < 127) {
            s += String.fromCharCode(f[i]);
          }
        }
        fw = s.length > 0 ? s : '?';
        logger.onLine('固件 raw=' + f.join(','));
      } catch (err) { logger.onLine('固件读取失败'); }

      // 能力位图：payload = [status][bits...]
      let caps: string = '?';
      try {
        const c: number[] = await session.request(0x0100, [], 2500);
        let h: string = '';
        for (let i: number = 1; i < c.length && i <= 9; i++) {
          h += (c[i] < 16 ? '0' : '') + c[i].toString(16).toUpperCase();
        }
        caps = h.length > 0 ? h : '空';
        logger.onLine('能力位 raw=' + c.join(','));
      } catch (err) { logger.onLine('能力位读取失败'); }

      // EQ 预设：payload = [status][preset]
      let eq: string = '?';
      try {
        const e: number[] = await session.request(0x010F, [], 2500);
        eq = e.length >= 2 ? this.eqName(e[1]) : '?';
        this.eqText = eq;
        if (e.length >= 2 && e[1] >= 0 && e[1] <= 3) { this.eqSelected = e[1]; }
        logger.onLine('EQ raw=' + e.join(','));
      } catch (err) { logger.onLine('EQ读取失败'); }

      this.infoText = 'ID:' + product + ' 固件:' + fw + ' 能力:' + caps;
      this.status = '设备信息读取完成';
    } catch (err) {
      const e: BusinessError = err as BusinessError;
      this.status = '读取失败: ' + e.message;
      this.addLog('ERROR 设备信息: ' + this.status);
    } finally {
      session.close();
      this.miscBusy = false;
    }
  }

  private eqName(v: number): string {
    if (v === 0) { return '均衡'; }
    if (v === 1) { return '低音'; }
    if (v === 2) { return '人声'; }
    if (v === 3) { return '饱满'; }
    return '未知(' + v + ')';
  }

  /** EQ 切换：010F 读 → 0406 写 → 010F 回读 */
  private async setEq(v: number): Promise<void> {
    if (this.demoMode) {
      this.eqSelected = v;
      this.eqText = this.eqName(v);
      this.demoToast('EQ 切换 ' + this.eqName(v));
      return;
    }
    saveSetting(this.getUIContext().getHostContext() as common.UIAbilityContext, 'k_eqSelected', v);
    if (this.busy || this.ancBusy || this.miscBusy) { return; }
    this.miscBusy = true;
    const session: OppoSession = new OppoSession();
    const logger: EncoLog = { onLine: (line: string): void => { this.addLog(line); } };
    try {
      logger.onLine('=== EQ 设置 ' + this.eqName(v) + ' 开始 ===');
      await session.connectAny(this.deviceId, logger, 0);
      await session.request(0x0406, [v], 2500);
      await new Promise<void>((resolve: () => void) => { setTimeout(() => { resolve(); }, 400); });
      const after: number[] = await session.request(0x010F, [], 2500);
      const got: number = after.length >= 2 ? after[1] : -1;
      logger.onLine('EQ 回读=' + this.eqName(got));
      this.eqText = got === v ? '✅ ' + this.eqName(v) : '⚠ 写入' + this.eqName(v) + ' 回读' + this.eqName(got);
      this.eqSelected = (got >= 0 && got <= 3) ? got : v;  // 同步弹窗选中项
      this.status = 'EQ 操作完成';
    } catch (err) {
      const e: BusinessError = err as BusinessError;
      this.status = 'EQ 失败: ' + e.message;
      this.addLog('ERROR EQ: ' + this.status);
    } finally {
      session.close();
      this.miscBusy = false;
    }
  }

  /** 游戏模式：010D 读 → 0403 写 [06,00/01] → 010D 回读 */
  private async setGame(on: boolean): Promise<void> {
    if (this.demoMode) {
      this.gameOn = on;
      this.demoToast('游戏模式 ' + (on ? '开' : '关'));
      return;
    }
    saveSetting(this.getUIContext().getHostContext() as common.UIAbilityContext, 'k_gameOn', on);
    if (this.busy || this.ancBusy || this.miscBusy) { return; }
    this.miscBusy = true;
    const session: OppoSession = new OppoSession();
    const logger: EncoLog = { onLine: (line: string): void => { this.addLog(line); } };
    try {
      logger.onLine('=== 游戏模式 ' + (on ? '开' : '关') + ' 开始 ===');
      await session.connectAny(this.deviceId, logger, 0);
      await session.request(0x0403, [0x06, on ? 0x01 : 0x00], 2500);
      await new Promise<void>((resolve: () => void) => { setTimeout(() => { resolve(); }, 400); });
      // 回读开关：请求 id 0x06
      const after: number[] = await session.request(0x010D, [0x01, 0x06], 2500);
      let val: number = -1;
      for (let i: number = 0; i + 1 < after.length; i++) {
        if (after[i] === 0x06) { val = after[i + 1]; }
      }
      logger.onLine('游戏模式回读 raw=' + after.join(',') + ' val=' + val);
      this.gameOn = (val === 1);
      this.gameText = val < 0 ? '已写入(回读未知)' : (val === 1 ? '✅ 开' : '✅ 关');
      this.status = '游戏模式操作完成';
    } catch (err) {
      const e: BusinessError = err as BusinessError;
      this.status = '游戏模式失败: ' + e.message;
      this.addLog('ERROR 游戏模式: ' + this.status);
    } finally {
      session.close();
      this.miscBusy = false;
    }
  }

  /** 通用 OPPO 只读探测：无响应返回空数组，原始帧写入日志 */
  private async oppoRead(cmd: number, payload: number[], timeoutMs: number = 1500): Promise<number[]> {
    if (this.demoMode || this.deviceId === '') { return []; }
    const session: OppoSession = new OppoSession();
    const logger: EncoLog = { onLine: (line: string): void => { this.addLog(line); } };
    try {
      logger.onLine('=== 探测读 0x' + cmd.toString(16).padStart(4, '0') + ' ===');
      await session.connectAny(this.deviceId, logger, 0);
      return await session.request(cmd, payload, timeoutMs);
    } catch (err) {
      logger.onLine('探测 0x' + cmd.toString(16).padStart(4, '0') + ' 无响应');
      return [];
    } finally {
      session.close();
    }
  }

  /** 通用 OPPO 写入探测：收到响应返回 true，失败记录日志 */
  private async oppoWrite(cmd: number, payload: number[], timeoutMs: number = 1500): Promise<boolean> {
    if (this.demoMode || this.deviceId === '') { return false; }
    const session: OppoSession = new OppoSession();
    const logger: EncoLog = { onLine: (line: string): void => { this.addLog(line); } };
    try {
      logger.onLine('=== 探测写 0x' + cmd.toString(16).padStart(4, '0') + ' ===');
      await session.connectAny(this.deviceId, logger, 0);
      const resp: number[] = await session.request(cmd, payload, timeoutMs);
      logger.onLine('探测写响应: ' + resp.join(' '));
      return true;
    } catch (err) {
      logger.onLine('探测写 0x' + cmd.toString(16).padStart(4, '0') + ' 无响应');
      return false;
    } finally {
      session.close();
    }
  }

  private async probeWearDetect(): Promise<void> {
    if (this.demoMode) {
      this.wearState = '演示：已佩戴';
      return;
    }
    const r: number[] = await this.oppoRead(0x0109, []);
    this.wearState = r.length > 0 ? ('已响应 · ' + r.join(' ')) : '无响应（此型号不支持或未开放）';
    this.tip('佩戴检测：' + this.wearState);
  }

  private async probeTouchControl(): Promise<void> {
    if (this.demoMode) {
      this.touchState = '演示：已响应';
      return;
    }
    const r: number[] = await this.oppoRead(0x0108, []);
    this.touchState = r.length > 0 ? ('已响应 · ' + r.join(' ')) : '无响应（此型号不支持或未开放）';
    this.tip('耳机操控：' + this.touchState);
  }

  private async setTouchControl(on: boolean): Promise<void> {
    if (this.demoMode) {
      this.touchOn = on;
      this.demoToast('耳机操控 ' + (on ? '开' : '关'));
      return;
    }
    const ok: boolean = await this.oppoWrite(0x0401, [on ? 0x01 : 0x00]);
    if (ok) { this.touchOn = on; }
    this.tip(ok ? '耳机操控已下发' : '耳机操控无响应，详见日志');
  }

  private async probeDualDevice(): Promise<void> {
    if (this.demoMode) {
      this.dualState = '演示：已响应';
      return;
    }
    const r: number[] = await this.oppoRead(0x0112, []);
    this.dualState = r.length > 0 ? ('已响应 · ' + r.join(' ')) : '无响应（此型号不支持或未开放）';
    this.tip('双设备连接：' + this.dualState);
  }

  private async setDualDevice(on: boolean): Promise<void> {
    if (this.demoMode) {
      this.dualOn = on;
      this.demoToast('双设备连接 ' + (on ? '开' : '关'));
      return;
    }
    const ok: boolean = await this.oppoWrite(0x0429, [on ? 0x01 : 0x00]);
    if (ok) { this.dualOn = on; }
    this.tip(ok ? '双设备连接已下发' : '双设备连接无响应，详见日志');
  }

  private tip(msg: string): void {
    this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2000 });
  }

  /** 解析推送帧：0204 电量/订阅数据，更新 UI */
  private handlePush(push: OppoPush): void {
    const p: number[] = push.payload;
    if (p.length < 2) { return; }
    // 电量推送：payload = [topic=01][count][idx,raw]...
    if (p[0] === 0x01) {
      const count: number = p[1];
      for (let i: number = 0; i < count && (2 + i * 2 + 1) < p.length; i++) {
        const idx: number = p[2 + i * 2];
        const raw: number = p[3 + i * 2];
        const text: string = (raw === 0 ? '未上报' : (raw & 0x7F) + '%') + ((raw & 0x80) !== 0 ? ' ⚡充电中' : '');
        const num: string = raw === 0 ? '--' : (raw & 0x7F) + '%';
        if (idx === 1) { this.leftText = text; this.leftVal = num; }
        else if (idx === 2) { this.rightText = text; this.rightVal = num; }
        else if (idx === 3) { this.caseText = text; this.caseVal = num; }
      }
    }
    // ANC 推送：payload 末字节为掩码（实时更新档位状态）
    if (p[0] === 0x03 && p.length >= 2) {
      const mask: number = p[p.length - 1];
      this.ancMode = mask;
      this.syncAncSelection();
      this.ancText = '推送: ' + this.ancMaskName(mask);
    }
    this.syncOppoCache();
  }

  /** 开启实时同步：长连接 + 订阅 0205，收到推送自动更新 */
  private async startSync(): Promise<void> {
    if (this.syncOn || this.miscBusy) { return; }
    if (this.deviceId === '') {
      this.loadPairedDevices();
      if (this.deviceId === '') { this.status = '请先配对耳机'; return; }
    }
    this.miscBusy = true;
    const session: OppoSession = new OppoSession();
    const logger: EncoLog = { onLine: (line: string): void => { this.addLog(line); } };
    try {
      logger.onLine('=== 开启实时同步 ===');
      await session.connectAny(this.deviceId, logger, 0);
      // 读支持的事件列表
      let codes: number[] = [];
      try {
        const ev: number[] = await session.request(0x0200, [], 2500);
        const count: number = ev.length >= 2 ? ev[1] : 0;
        for (let i: number = 0; i < count && (2 + i) < ev.length; i++) {
          codes.push(ev[2 + i]);
        }
        logger.onLine('支持事件: ' + codes.join(','));
      } catch (err) { logger.onLine('事件列表读取失败，使用缺省订阅'); }
      if (codes.length === 0) { codes = [0x01, 0x02, 0x03, 0x04, 0x08, 0x0B, 0xF1, 0xF2, 0xF3]; }
      // 注册订阅 [count][codes...]。注意：部分型号对 0205 无 ACK，
      // 与 oneplus-buds-web 握手一致（catch 后忽略），失败也继续监听推送。
      const reg: number[] = [codes.length];
      for (const c of codes) { reg.push(c); }
      try {
        await session.request(0x0205, reg, 1800);
        logger.onLine('事件订阅已注册');
      } catch (regErr) {
        logger.onLine('事件订阅无 ACK（不影响推送监听，继续保持连接）');
      }
      // 设置推送回调并保持连接
      session.setPushHandler((push: OppoPush): void => { this.handlePush(push); });
      OppoLiveCache.setSession(session, this.deviceId);
      OppoLiveCache.attachPush((push: OppoPush): void => { this.handlePush(push); });
      OppoLiveCache.startLiveRefresh(
        (payload: number[]): void => { this.applyBatteryPayload(payload); },
        (payload: number[]): void => {
          const mask: number = this.ancMaskOf(payload);
          if (mask >= 0) {
            this.ancMode = mask;
            this.syncAncSelection();
            this.ancText = '当前: ' + this.ancMaskName(mask);
          }
        }
      );
      this.liveSession = session;
      this.liveLogger = logger;
      this.syncOn = true;
      this.syncText = '已连接，推送中（电量/ANC 自动更新）';
      this.status = '实时同步已开启';
      // 立即刷新一次电量
      const b: number[] = await session.request(0x0106, [], 2500);
      this.applyBatteryPayload(b);
    } catch (err) {
      const e: BusinessError = err as BusinessError;
      session.close();
      this.status = '实时同步失败: ' + e.message;
      this.addLog('ERROR 同步: ' + this.status);
    } finally {
      this.miscBusy = false;
    }
  }

  /** 关闭实时同步 */
  private stopSync(): void {
    OppoLiveCache.closeAll();
    this.liveSession = null;
    this.liveLogger = null;
    this.syncOn = false;
    this.syncText = '已关闭';
    this.status = '实时同步已关闭';
  }

  /** 从 0106 回包 payload 应用电量（含 status 前缀） */
  private applyBatteryPayload(payload: number[]): void {
    this.applyBatteryToThree(payload);
    if (payload.length < 2 || payload[0] !== 0) { return; }
    const count: number = payload[1];
    for (let i: number = 0; i < count && (2 + i * 2 + 1) < payload.length; i++) {
      const idx: number = payload[2 + i * 2];
      const raw: number = payload[3 + i * 2];
      const text: string = (raw === 0 ? '未上报' : (raw & 0x7F) + '%') + ((raw & 0x80) !== 0 ? ' ⚡充电中' : '');
      if (idx === 1) { this.leftText = text; }
      else if (idx === 2) { this.rightText = text; }
      else if (idx === 3) { this.caseText = text; }
    }
    this.syncOppoCache();
  }

  /** 把日志复制到剪贴板，便于直接粘贴反馈 */
  private copyLogs(): void {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.logs);
      pasteboard.getSystemPasteboard().setData(data);
      this.addLog('日志已复制到剪贴板');
    } catch (err) {
      const e: BusinessError = err as BusinessError;
      this.addLog('复制日志失败 code=' + e.code);
    }
  }

  private addLog(line: string): void {
    const time: string = new Date().toLocaleTimeString();
    const next: string = '[' + time + '] ' + line + '\n' + this.logs;
    this.logs = next.length > 4000 ? next.substring(0, 4000) : next;
    appendAppLog(line);  // 同步到全局日志
  }
  // ============ UI 渲染（深浅色自适应，参考华为官方耳机设置页） ============

  private subColor(): string { return (!this.isDarkTheme && this.wallpaperPath === '') ? '#5A5E66' : '#D6DCE8'; }
  private cardPrimary(): string { return (!this.isDarkTheme && this.wallpaperPath === '') ? '#1A1A1A' : '#FFFFFF'; }
  private cardDivider(): string { return (!this.isDarkTheme && this.wallpaperPath === '') ? '#1A000000' : '#40FFFFFF'; }
  private onBgMain(): string { return onBgMainColor(this.wallpaperPath !== '', this.wallpaperTopIsLight, this.isDarkTheme); }
  private onBgSub(): string { return onBgSubColor(this.wallpaperPath !== '', this.wallpaperIsLight, this.isDarkTheme); }

  @Builder GroupLabel(text: string) {
    Text(text).fontSize(14).fontWeight(FontWeight.Medium)
      .fontColor(this.cardPrimary())
      .width('100%').textAlign(TextAlign.Center)
      .margin({ top: 16, bottom: 8 })
  }

  /** 降噪圆钮：官方双态图标（蓝=选中/灰=未选中），按下缩放反馈 */
  @Builder ModeButton(label: string, grayIcon: Resource, blueIcon: Resource,
    selected: boolean, pressed: boolean, onClick: () => void) {
    Button() {
      Column() {
        Image(selected ? blueIcon : grayIcon)
          .width(72).height(72).objectFit(ImageFit.Contain)
          .scale({ x: pressed ? 0.82 : 1.0, y: pressed ? 0.82 : 1.0 })
          .animation({ duration: 160, curve: Curve.EaseOut })
        Text(label).fontSize(13).margin({ top: 8 })
      }
    }
    .layoutWeight(1).height(120)
    .buttonStyle(selected ? ButtonStyleMode.EMPHASIZED : ButtonStyleMode.NORMAL)
    .onClick(onClick)
  }

  /** 音效档位胶囊（选中高亮） */
  @Builder Chip(text: string, active: boolean, onClick: () => void) {
    Button(text)
      .fontSize(12)
      .padding({ left: 16, right: 16 })
      .buttonStyle(active ? ButtonStyleMode.EMPHASIZED : ButtonStyleMode.NORMAL)
      .onClick(onClick)
  }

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

            // 产品图：一镜到底共享元素（自定义 / 官方图优先，否则内置图）
            if (this.imagePath !== '') {
              Image(this.imagePath)
                .width(280).height(228).objectFit(ImageFit.Contain)
                .margin({ bottom: 4 })
                .sharedTransition(this.sharedId, { duration: 400, curve: Curve.Friction })
            } else {
              Image($r('app.media.enco_product'))
                .width(280).height(228).objectFit(ImageFit.Contain)
                .margin({ bottom: 4 })
                .sharedTransition(this.sharedId, { duration: 400, curve: Curve.Friction })
            }
            Text(this.imagePath !== '' ? '恢复默认图' : '更换产品图')
              .fontSize(11).fontColor(this.subColor())
              .width('100%').textAlign(TextAlign.Center)
              .margin({ bottom: 8 })
              .onClick(() => { this.changeProductImage(); })

            // 连接状态 + 电量（左耳 L / 右耳 R / 充电仓 图标，三格独立显示）
            Column() {
              Row() {
                Text('连接状态').fontSize(16).fontColor(this.cardPrimary())
                Blank()
                Text('• ' + this.connectedText).fontSize(12).fontColor($r('app.color.accent'))
              }.width('100%').margin({ bottom: 12 })
              Row() {
                // 左耳
                Column() {
                  Text(this.leftVal).fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.cardPrimary())
                    .height(30).maxLines(1)
                  Row() {
                    Text('L').fontSize(12).fontColor(this.subColor()).textAlign(TextAlign.Center)
                  }.width('100%').height(20).justifyContent(FlexAlign.Center).margin({ top: 4 })
                }.layoutWeight(1).alignItems(HorizontalAlign.Center)
                Column().width(1).height(44).backgroundColor(this.cardDivider())
                // 右耳
                Column() {
                  Text(this.rightVal).fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.cardPrimary())
                    .height(30).maxLines(1)
                  Row() {
                    Text('R').fontSize(12).fontColor(this.subColor()).textAlign(TextAlign.Center)
                  }.width('100%').height(20).justifyContent(FlexAlign.Center).margin({ top: 4 })
                }.layoutWeight(1).alignItems(HorizontalAlign.Center)
                Column().width(1).height(44).backgroundColor(this.cardDivider())
                // 充电仓（矢量图标）
                Column() {
                  Text(this.caseVal).fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.cardPrimary())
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

            // 本型号功能开关入口：新增耳机按实际支持逐项开启，不照搬 Air4 Pro
            Row() {
              Text('功能开关（' + this.deviceName + '）').fontSize(14).fontColor(this.cardPrimary())
                .layoutWeight(1)
              Text(this.featureCaps.length === 0 ? '连接后自动识别 ›' :
                ('已识别 ' + this.featureCaps.length + ' 项 · 已开启 ' +
                  this.featureCaps.filter((c: FeatureCapability) => this.isFeatureOn(c.key)).length.toString() + ' 项 ›'))
                .fontSize(12).fontColor($r('app.color.accent'))
            }.width('100%').padding({ left: 16, right: 16, top: 10, bottom: 10 })
            .onClick(() => { this.openFeatureDialog(); })

            // 声音（官方样式：标题 + 三个立体圆钮）
            this.GroupLabel('声音')
            if (this.isFeatureOn('anc')) {
            Column() {
              Row() {
                Text('降噪效果').fontSize(16).fontColor(this.cardPrimary())
              }.width('100%').margin({ bottom: 16 })
              // 三个模式按钮内联：直接读 this.ancMode，确保 @State 变化必然刷新高亮
              Row() {
                // 关闭
                Column() {
                  Image(this.ancMode === 0x00 ? $r('app.media.ic_off_blue') : $r('app.media.ic_off_glyph_gray'))
                    .width(60).height(60).objectFit(ImageFit.Contain)
                    .scale({ x: this.pressedMode === 0 ? 0.82 : 1.0, y: this.pressedMode === 0 ? 0.82 : 1.0 })
                    .animation({ duration: 160, curve: Curve.EaseOut })
                  Text('关闭').fontSize(13)
                    .fontColor(this.ancMode === 0x00 ? $r('app.color.accent') : $r('app.color.text_secondary'))
                    .margin({ top: 8 })
                }.layoutWeight(1).enabled(this.connectedText === '已连接')
                .opacity(this.connectedText === '已连接' ? 1.0 : 0.4)
                .onClick(() => { this.pressFeedback(0, 0x00); })
                // 降噪
                Column() {
                  Image((this.ancMode === 0x10 || this.ancMode === 0x20 || this.ancMode === 0x40 || this.ancMode === 0x80)
                    ? $r('app.media.ic_anc_blue') : $r('app.media.ic_anc_glyph_gray'))
                    .width(60).height(60).objectFit(ImageFit.Contain)
                    .scale({ x: this.pressedMode === 1 ? 0.82 : 1.0, y: this.pressedMode === 1 ? 0.82 : 1.0 })
                    .animation({ duration: 160, curve: Curve.EaseOut })
                  Text('降噪').fontSize(13)
                    .fontColor((this.ancMode === 0x10 || this.ancMode === 0x20 || this.ancMode === 0x40 || this.ancMode === 0x80)
                      ? $r('app.color.accent') : $r('app.color.text_secondary'))
                    .margin({ top: 8 })
                }.layoutWeight(1).enabled(this.connectedText === '已连接')
                .opacity(this.connectedText === '已连接' ? 1.0 : 0.4)
                .onClick(() => { this.pressFeedback(1, 0x80); })
                // 通透
                Column() {
                  Image(this.ancMode === 0x04 ? $r('app.media.ic_trans_blue') : $r('app.media.ic_trans_glyph_gray'))
                    .width(60).height(60).objectFit(ImageFit.Contain)
                    .scale({ x: this.pressedMode === 2 ? 0.82 : 1.0, y: this.pressedMode === 2 ? 0.82 : 1.0 })
                    .animation({ duration: 160, curve: Curve.EaseOut })
                  Text('通透').fontSize(13)
                    .fontColor(this.ancMode === 0x04 ? $r('app.color.accent') : $r('app.color.text_secondary'))
                    .margin({ top: 8 })
                }.layoutWeight(1).enabled(this.connectedText === '已连接')
                .opacity(this.connectedText === '已连接' ? 1.0 : 0.4)
                .onClick(() => { this.pressFeedback(2, 0x04); })
              }.width('100%')
              // 仅在降噪档位（或尚未读取）时显示；关闭/通透时隐藏
              if (this.isFeatureOn('ancLevel') && (this.ancMode === -1 || this.ancMode === 0x10 ||
                  this.ancMode === 0x20 || this.ancMode === 0x40 || this.ancMode === 0x80)) {
                Row() {
                  Text('降噪档位').fontSize(14).fontColor(this.subColor())
                }.width('100%').margin({ top: 16, bottom: 8 })
                Row() {
                  Text('当前: ' + (this.connectedText !== '已连接' ? '未连接' : (this.ancMode >= 0 ? this.ancLevelName(this.ancSliderVal) : '未选择'))).fontSize(14)
                    .fontColor(this.cardPrimary()).layoutWeight(1)
                  Text('选择 ›').fontSize(12).fontColor($r('app.color.accent'))
                }.width('100%').padding(14).margin({ bottom: 10 }).borderRadius(12)
                .backgroundColor(this.cardPrimary() === '#FFFFFF' ? '#1AFFFFFF' : 'rgba(0,0,0,0.05)')
                                .enabled(this.connectedText === '已连接')
                .opacity(this.connectedText === '已连接' ? 1.0 : 0.4)
                .onClick(() => { this.ancDialogController.open(); })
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
            .scale({ x: this.pressScale('sound'), y: this.pressScale('sound') })
            .brightness(this.pressBright('sound'))
            .animation({ duration: 160, curve: Curve.EaseOut })
            .onTouch((e: TouchEvent) => { this.onCardTouch('sound', e); })
            }

            // 音效（官方样式：列表行 + 展开选择）
            this.GroupLabel('音效')
            Column() {
              // Enco Master 调音行（点击打开官方自定义弹窗）
              if (this.isFeatureOn('eq')) {
              Row() {
                Text('Enco Master 调音').fontSize(16).fontColor(this.cardPrimary())
                Blank()
                Text(this.eqText + ' ›').fontSize(14).fontColor(this.subColor())
              }.width('100%').padding({ top: 12, bottom: 12 })
              .enabled(this.connectedText === '已连接')
              .opacity(this.connectedText === '已连接' ? 1.0 : 0.4)
              .onClick(() => {
                // 打开前同步当前选中项，避免弹窗显示与实际不符
                if (this.eqText.includes('低音')) { this.eqSelected = 1; }
                else if (this.eqText.includes('人声')) { this.eqSelected = 2; }
                else { this.eqSelected = 0; }
                this.eqDialogController.open();
              })
              }
              if (this.isFeatureOn('eq') && this.isFeatureOn('gameMode')) {
                Column().width('100%').height(1).backgroundColor(this.cardDivider()).margin({ top: 8, bottom: 8 })
              }
              // 游戏模式行（官方 Toggle 开关）
              if (this.isFeatureOn('gameMode')) {
              Row() {
                Text('游戏模式').fontSize(16).fontColor(this.cardPrimary())
                Blank()
                GlassToggle({ isOn: this.connectedText === '已连接' && this.gameOn,
                  enabled2: this.connectedText === '已连接',
                  onChange2: (isOn: boolean): void => { this.setGame(isOn); } })
              }.width('100%').padding({ top: 12, bottom: 12 })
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

            // 设备信息 + 电量刷新（0x0103 / 0x0105 / 0x0100 / 0x0106），样式与「音效」卡完全一致
            if (this.isFeatureOn('deviceInfo')) {
            this.GroupLabel('设备信息')
            Column() {
              Row() {
                Text('产品与固件').fontSize(16).fontColor(this.cardPrimary())
                Blank()
                Text(this.infoText === '未读取' ? '读取 ›' : (this.infoText + ' ›'))
                  .fontSize(14).fontColor(this.subColor())
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1).textAlign(TextAlign.End).margin({ left: 8 })
              }.width('100%').padding({ top: 12, bottom: 12 })
              .onClick(() => { this.readDeviceInfo(); })
              Column().width('100%').height(1).backgroundColor(this.cardDivider()).margin({ top: 8, bottom: 8 })
              Row() {
                Text('刷新电量').fontSize(16).fontColor(this.cardPrimary())
                Blank()
                Text('L / R / 充电仓 ›').fontSize(14).fontColor(this.subColor())
              }.width('100%').padding({ top: 12, bottom: 12 })
              .onClick(() => { this.queryBattery(); })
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
            .scale({ x: this.pressScale('info'), y: this.pressScale('info') })
            .brightness(this.pressBright('info'))
            .animation({ duration: 160, curve: Curve.EaseOut })
            .onTouch((e: TouchEvent) => { this.onCardTouch('info', e); })
            }

            // 实时同步：0200 读事件 → 0205 订阅 → 0204 推送自动刷新电量/ANC
            if (this.isFeatureOn('realtimeSync')) {
            this.GroupLabel('实时同步')
            Column() {
              Row() {
                Column() {
                  Text('实时同步').fontSize(16).fontColor(this.cardPrimary())
                  Text(this.syncText).fontSize(11).fontColor(this.subColor()).margin({ top: 3 })
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                GlassToggle({ isOn: this.syncOn, enabled2: true,
                  onChange2: (on: boolean): void => {
                    if (on) { this.startSync(); } else { this.stopSync(); }
                  } })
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

            // 更多功能（协议探测）：样式与「音效」卡一致，按真实回包判定支持
            if (this.isFeatureOn('wearDetect') || this.isFeatureOn('touchControl') || this.isFeatureOn('dualDevice')) {
            this.GroupLabel('更多功能（协议探测）')
            Column() {
              if (this.isFeatureOn('wearDetect')) {
                Row() {
                  Column() {
                    Text('佩戴检测').fontSize(16).fontColor(this.cardPrimary())
                    Text(this.wearState).fontSize(11).fontColor(this.subColor()).margin({ top: 3 })
                      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                  Text('探测 ›').fontSize(14).fontColor(this.subColor())
                }.width('100%').padding({ top: 12, bottom: 12 })
                .onClick(() => { this.probeWearDetect(); })
              }
              if (this.isFeatureOn('wearDetect') && (this.isFeatureOn('touchControl') || this.isFeatureOn('dualDevice'))) {
                Column().width('100%').height(1).backgroundColor(this.cardDivider()).margin({ top: 8, bottom: 8 })
              }
              if (this.isFeatureOn('touchControl')) {
                Row() {
                  Column() {
                    Text('耳机操控').fontSize(16).fontColor(this.cardPrimary())
                    Text(this.touchState).fontSize(11).fontColor(this.subColor()).margin({ top: 3 })
                      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                  Text('探测 ›').fontSize(14).fontColor(this.subColor()).padding({ left: 8 })
                    .onClick(() => { this.probeTouchControl(); })
                  GlassToggle({ isOn: this.touchOn, enabled2: true,
                    onChange2: (on: boolean): void => { this.setTouchControl(on); } })
                }.width('100%').padding({ top: 12, bottom: 12 })
              }
              if (this.isFeatureOn('touchControl') && this.isFeatureOn('dualDevice')) {
                Column().width('100%').height(1).backgroundColor(this.cardDivider()).margin({ top: 8, bottom: 8 })
              }
              if (this.isFeatureOn('dualDevice')) {
                Row() {
                  Column() {
                    Text('双设备连接').fontSize(16).fontColor(this.cardPrimary())
                    Text(this.dualState).fontSize(11).fontColor(this.subColor()).margin({ top: 3 })
                      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                  Text('探测 ›').fontSize(14).fontColor(this.subColor()).padding({ left: 8 })
                    .onClick(() => { this.probeDualDevice(); })
                  GlassToggle({ isOn: this.dualOn, enabled2: true,
                    onChange2: (on: boolean): void => { this.setDualDevice(on); } })
                }.width('100%').padding({ top: 12, bottom: 12 })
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

            // 日志已统一挪到主页「日志」Tab，本页不再显示
          }
          .width('100%').padding({ left: 16, right: 16, bottom: 56 + this.bottomBarH + 20 })
        }
        .width('100%').height('100%').scrollBar(BarState.Off)
      }
      .title(this.deviceName, buildOfficialNavTitleOptions(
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
