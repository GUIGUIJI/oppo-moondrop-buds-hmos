import { ble, connection } from '@kit.ConnectivityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { preferences } from '@kit.ArkData';
import { appendAppLog } from '../common/AppLog';
import { ConnectionArbiter } from '../common/ConnectionArbiter';
import { WidgetBridge } from '../common/WidgetBridge';
import { parseBleAdvName } from '../common/PureProto';

/**
 * 水月雨（MOONDROP）耳机 试验客户端
 * 协议：Qualcomm GAIA V3 over BLE GATT（参考 MiuixMoondrop 仓库 PROTOCOL.md）
 *
 * 用法：scan() -> connect(deviceId) -> 自动探测版本/能力/电量/ANC
 * 所有收发帧都通过 log 回调输出，便于真机抓包校准。
 */

const GATT_SERVICE = '00001100-d102-11e1-9b23-00025b00a5a5';
const GATT_COMMAND = '00001101-d102-11e1-9b23-00025b00a5a5';
const GATT_RESPONSE = '00001102-d102-11e1-9b23-00025b00a5a5';
const GATT_DATA = '00001103-d102-11e1-9b23-00025b00a5a5';

const VENDOR_QTL_V3 = 0x001D;
const VENDOR_QTL_V1 = 0x000A;

// type
const TYPE_COMMAND = 0;
const TYPE_NOTIFICATION = 1;
const TYPE_RESPONSE = 2;

// feature（参考 MiuixMoondrop PROTOCOL.md）
const F_BASIC = 0x00;           // 基础/版本/能力/设备信息
const F_ANC_V1 = 0x02;          // ANC V1
const F_MUSIC_PROCESSING = 0x05;// 音乐处理/EQ
const F_AUDIO_CURATION = 0x08;  // AudioCuration 降噪/通透
const F_EARBUD_FIT = 0x09;      // 佩戴检测
const F_BATTERY = 0x0D;         // 电量
const F_VOICE = 0x0E;           // 提示音
const F_DAC_GAIN = 0x0F;        // 增益
const F_CODEC_TYPE = 0x10;      // 编解码 LC3/LDAC/LHDC
const F_SPATIAL_AUDIO = 0x12;   // 空间音频
const F_LED = 0x13;             // 指示灯
const F_ONEBRINGTWO = 0x14;     // 双设备连接
const F_POWER_CONTROL = 0x18;   // 电源/关机
const F_DYBASS = 0x1B;          // 动态低音
const F_LR_CHANNEL = 0x1E;      // 左右声道反转
const F_ANC_V2 = 0x20;          // ANC V2

/** GAIA feature 号表（供扩展探测按需快速读取） */
export interface GaiaFeatureMap {
  BASIC: number;
  ANC_V1: number;
  MUSIC_PROCESSING: number;
  AUDIO_CURATION: number;
  EARBUD_FIT: number;
  BATTERY: number;
  VOICE: number;
  DAC_GAIN: number;
  CODEC_TYPE: number;
  SPATIAL_AUDIO: number;
  LED: number;
  ONEBRINGTWO: number;
  POWER_CONTROL: number;
  DYBASS: number;
  LR_CHANNEL: number;
  ANC_V2: number;
}

export const GAIA_FEATURE: GaiaFeatureMap = {
  BASIC: 0x00,
  ANC_V1: 0x02,
  MUSIC_PROCESSING: 0x05,
  AUDIO_CURATION: 0x08,
  EARBUD_FIT: 0x09,
  BATTERY: 0x0D,
  VOICE: 0x0E,
  DAC_GAIN: 0x0F,
  CODEC_TYPE: 0x10,
  SPATIAL_AUDIO: 0x12,
  LED: 0x13,
  ONEBRINGTWO: 0x14,
  POWER_CONTROL: 0x18,
  DYBASS: 0x1B,
  LR_CHANNEL: 0x1E,
  ANC_V2: 0x20
};

/** 通用 GAIA 读写结果 */
export interface GaiaValue {
  ok: boolean;
  hex: string;      // 原始回包 hex
  bytes: number[];  // 原始回包字节
}

export interface GaiaLog {
  onLine: (line: string) => void;
}

export interface ScanDevice {
  deviceId: string;
  name: string;
  rssi: number;
}

/** 电量结果 */
export interface GaiaBattery {
  raw: string;       // 原始 hex
  left: number;      // -1=无
  right: number;
  caseVal: number;
  single: number;    // type 0 整机
}

/** 应用级实时状态（连接上后持续刷新，页面进出只解绑 UI 不重连） */
export interface GaiaLiveState {
  connected: boolean;
  deviceId: string;
  deviceName: string;
  battery: GaiaBattery;
  lastUpdate: number;
}

export class GaiaClient {
  private log: GaiaLog;
  private device: ble.GattClientDevice | null = null;
  private cmdChar: ble.BLECharacteristic | null = null;
  private allServices: Array<ble.GattService> = [];
  private scanCallback: (devices: ScanDevice[]) => void = () => {};
  private scanFindCallback: ((results: Array<ble.ScanResult>) => void) | null = null;
  private scanTimerId: number = -1;
  private devices: Map<string, ScanDevice> = new Map();
  private connected: boolean = false;
  private connecting: boolean = false;
  private lastFailedAddr: string = '';
  private failCountForAddr: number = 0;
  private lastBatteryPayload: number[] = [];
  private lastAncPayload: number[] = [];
  private caseFromBle: number = -1;   // 标准 BLE 0x2A19 通知/读取到的电量（疑似充电盒）
  // 收到的响应/通知按 cmd 值暂存，request 等待用
  private waiters: Map<number, (payload: number[]) => void> = new Map();

  constructor(log: GaiaLog) {
    this.log = log;
  }

  /** 全应用共享同一个 GAIA 客户端，避免「查找设备」与详情页各建一条 GATT 链路互相挤掉 */
  private static sharedInstance: GaiaClient | null = null;
  static shared(): GaiaClient {
    if (GaiaClient.sharedInstance === null) {
      GaiaClient.sharedInstance = new GaiaClient({ onLine: (line: string): void => { appendAppLog(line); } });
    }
    return GaiaClient.sharedInstance;
  }

  setLog(log: GaiaLog): void {
    this.log = log;
  }

  /** 应用级实时状态与监控（只要进程存活就保持 GATT 连接并轻量刷新） */
  private liveState: GaiaLiveState = {
    connected: false,
    deviceId: '',
    deviceName: '',
    battery: { raw: '', left: -1, right: -1, caseVal: -1, single: -1 },
    lastUpdate: 0
  };
  /** 连接方告知当前设备名（扫描结果/路由参数），用于主页卡片与桌面卡片标题 */
  setDeviceName(name: string): void {
    if (name !== '') { this.liveState.deviceName = name; }
  }
  private liveCallback: ((state: GaiaLiveState) => void) | null = null;
  private liveTimer: number = -1;
  private liveRefreshing: boolean = false;
  private static readonly LIVE_INTERVAL_MS: number = 4000;
  // 断链自动重连：进程存活期间持续尝试，仅应用退出/主动断开才停止
  private autoReconnectTimer: number = -1;
  private reconnectDelay: number = 3000;
  private suppressAutoReconnect: boolean = false;
  private lastConnectedAddr: string = '';

  getConnectedDeviceId(): string {
    return this.connected ? this.liveState.deviceId : '';
  }

  getLiveState(): GaiaLiveState {
    return this.liveState;
  }

  /** 供主页电量卡片主动点击刷新：已连接时发一帧电量读取并立即回传 */
  async refreshBatteryNow(): Promise<GaiaBattery> {
    if (!this.connected) {
      return this.liveState.battery;
    }
    return await this.readBattery();
  }

  /** 页面进入时绑定 UI 回调并立即同步当前状态；不会触发连接 */
  attachPage(log: GaiaLog, onState: (state: GaiaLiveState) => void): void {
    this.log = log;
    this.liveCallback = onState;
    if (this.connected) {
      this.startLiveMonitor();
      onState(this.liveState);
    }
  }

  /** 页面退出时只解绑 UI，绝不调用 disconnect，保证跨页面进出不重连 */
  detachPage(): void {
    this.liveCallback = null;
    this.log = GaiaClient.NOOP_LOG;
  }

  private static readonly NOOP_LOG: GaiaLog = { onLine: (_line: string): void => {} };

  /** 断链后启动退避自动重连（3s → 6s → 12s 上限） */
  private scheduleAutoReconnect(): void {
    if (this.suppressAutoReconnect || this.autoReconnectTimer !== -1 || this.connected) {
      return;
    }
    this.log.onLine('链路已断开，' + (this.reconnectDelay / 1000).toString() + ' 秒后自动重连（应用保持运行）');
    this.autoReconnectTimer = setTimeout(() => {
      this.autoReconnectTimer = -1;
      this.tryAutoReconnect();
    }, this.reconnectDelay);
  }

  private stopAutoReconnect(): void {
    if (this.autoReconnectTimer !== -1) {
      clearTimeout(this.autoReconnectTimer);
      this.autoReconnectTimer = -1;
    }
  }

  private async tryAutoReconnect(): Promise<void> {
    if (this.suppressAutoReconnect || this.connected) { return; }
    if (ConnectionArbiter.isBlocked()) {
      this.reconnectDelay = Math.min(12000, Math.max(4000, this.reconnectDelay));
      this.scheduleAutoReconnect();
      return;
    }
    const cached: string = AppStorage.get<string>('pillBleAddr') ?? '';
    const target: string = cached !== '' ? cached : this.lastConnectedAddr;
    if (target !== '') {
      await this.connect(target);
    } else {
      // 缓存地址已失效时扫描一次真实 BLE 地址
      await this.autoConnectByName('pill', 2500);
    }
    if (this.connected) {
      this.reconnectDelay = 3000;
      this.log.onLine('✓ 自动重连成功，实时刷新已恢复');
    } else {
      this.reconnectDelay = Math.min(12000, this.reconnectDelay * 2);
      this.scheduleAutoReconnect();
    }
  }

  private emitLive(): void {
    this.liveState.lastUpdate = Date.now();
    if (this.liveCallback !== null) {
      this.liveCallback(this.liveState);
    }
    // 直接推送桌面卡片，不依赖主页定时器（应用退到桌面时仍能刷新）
    const b: GaiaBattery = this.liveState.battery;
    const name: string = this.liveState.deviceName !== '' ? this.liveState.deviceName : 'MOONDROP PILL';
    WidgetBridge.pushLive(
      b.left >= 0 ? (b.left + '%') : '--',
      b.right >= 0 ? (b.right + '%') : '--',
      b.caseVal >= 0 ? (b.caseVal + '%') : '--',
      this.connected ? name : '未连接设备',
      this.connected ? 'moondrop' : '',
      this.connected
    );
  }

  private startLiveMonitor(): void {
    if (this.liveTimer !== -1 || !this.connected) { return; }
    this.liveTimer = setInterval(() => { this.refreshLive(); }, GaiaClient.LIVE_INTERVAL_MS);
  }

  private stopLiveMonitor(): void {
    if (this.liveTimer !== -1) {
      clearInterval(this.liveTimer);
      this.liveTimer = -1;
    }
  }

  /** 轻量定时刷新：只发一帧电量查询，走串行队列，不干扰用户操作 */
  private async refreshLive(): Promise<void> {
    if (!this.connected || this.liveRefreshing) { return; }
    this.liveRefreshing = true;
    try {
      const p: number[] = await this.request(F_BATTERY, 0x01, [0x01, 0x02, 0x03], VENDOR_QTL_V3, 600);
      if (p.length >= 2) {
        this.lastBatteryPayload = p;
        this.liveState.battery = this.parseBattery();
        this.emitLive();
      }
    } finally {
      this.liveRefreshing = false;
    }
  }

  /** 缓存 BLE 地址失效（耳机随机地址轮换/换机）时清除，避免每次启动都拿死地址重试 */
  clearCachedAddress(addr: string = ''): void {
    try {
      const cur: string = AppStorage.get<string>('pillBleAddr') ?? '';
      if (addr === '' || cur === addr) {
        AppStorage.setOrCreate('pillBleAddr', '');
      }
    } catch (e) { /* 有意忽略 */ }
    try {
      const store = AppStorage.get<preferences.Preferences>('kvStore');
      if (store !== null && store !== undefined) {
        store.putSync('pillBleAddr', '');
        store.flushSync();
      }
    } catch (e) { /* 有意忽略 */ }
    this.log.onLine('已清除失效的缓存 BLE 地址，请点「查找设备」重新扫描配对');
  }

  /** 连接状态变化回调（供 UI @State 同步） */
  private connectionCallback: ((connected: boolean) => void) | null = null;
  setConnectionCallback(cb: ((connected: boolean) => void) | null): void {
    this.connectionCallback = cb;
  }

  isConnected(): boolean {
    return this.connected;
  }

  /** 供 9ECA 模块复用同一 GATT 连接 */
  getDevice(): ble.GattClientDevice | null {
    return this.device;
  }

  getServices(): Array<ble.GattService> {
    return this.allServices;
  }

  /**
   * 在系统已配对设备里找水月雨耳机（无需手动扫描）。
   * 匹配规则：名称含 pill / moondrop / 水月雨 / gaia。
   * 返回 { id, name }，找不到返回 null。
   */
  static findPairedPill(): ScanDevice | null {
    try {
      const ids: string[] = connection.getPairedDevices();
      for (const id of ids) {
        let name: string = '';
        try { name = connection.getRemoteDeviceName(id); } catch (e) { continue; }
        const lower: string = name.toLowerCase();
        if (lower.includes('pill') || lower.includes('moondrop') ||
            lower.includes('水月雨') || lower.includes('gaia')) {
          return { deviceId: id, name: name, rssi: 0 };
        }
      }
    } catch (e) {
      // 无权限或未开启蓝牙时返回 null
    }
    return null;
  }

  /** 停止扫描并注销 BLEDeviceFind 回调，防止重复扫描叠加监听器 */
  stopScan(): void {
    if (this.scanTimerId !== -1) {
      clearTimeout(this.scanTimerId);
      this.scanTimerId = -1;
    }
    try { ble.stopBLEScan(); } catch (e) { /* 有意忽略 */ }
    if (this.scanFindCallback !== null) {
      try { ble.off('BLEDeviceFind', this.scanFindCallback); } catch (e) { /* 有意忽略 */ }
      this.scanFindCallback = null;
    }
  }

  /** 扫描 BLE 设备（5 秒内通过回调持续更新列表） */
  scan(onDevices: (devices: ScanDevice[]) => void): void {
    this.stopScan();
    this.devices.clear();
    this.scanCallback = onDevices;
    try {
      const onScanFind = (results: Array<ble.ScanResult>): void => {
        for (const r of results) {
          // 优先用系统已解析的设备名（含扫描响应里的名字），手动解析仅兜底
          let name: string = r.deviceName ?? '';
          if (name === '') {
            try { name = this.parseName(r.data); } catch (e) { name = ''; }
          }
          if (name === '') { name = '(未知设备)'; }
          const d: ScanDevice = { deviceId: r.deviceId, name: name, rssi: r.rssi };
          this.devices.set(r.deviceId, d);
        }
        this.scanCallback(Array.from(this.devices.values()));
      };
      this.scanFindCallback = onScanFind;
      ble.on('BLEDeviceFind', onScanFind);
      // 空 filter + 完整 options（鸿蒙要求 options 字段完整，否则 401）
      const filters: Array<ble.ScanFilter> = [{}];
      const options: ble.ScanOptions = {
        interval: 0,
        dutyMode: ble.ScanDuty.SCAN_MODE_LOW_POWER,
        matchMode: ble.MatchMode.MATCH_MODE_AGGRESSIVE,
        phyType: ble.PhyType.PHY_LE_ALL_SUPPORTED
      };
      ble.startBLEScan(filters, options);
      this.log.onLine('BLE 扫描已启动（5 秒）');
      this.scanTimerId = setTimeout(() => {
        this.scanTimerId = -1;
        const count: number = this.devices.size;
        this.stopScan();
        this.log.onLine('BLE 扫描已停止，共发现 ' + count + ' 台');
      }, 5000);
    } catch (err) {
      this.stopScan();
      const e: BusinessError = err as BusinessError;
      this.log.onLine('扫描失败: ' + e.message);
    }
  }

  /**
   * 自动连接：BLE 扫描找到水月雨 PILL 的真实 BLE 地址再连。
   * 注意：经典蓝牙配对列表里的虚拟MAC无法建GAIA GATT，必须用扫描到的BLE地址。
   * @param matchName 名称匹配关键字（小写），默认 pill
   * @param scanMs 扫描时长
   */
  async autoConnectByName(matchName: string = 'pill', scanMs: number = 6000): Promise<ScanDevice | null> {
    // 优先用上次成功的地址直连（免扫描，秒连）
    const cached: string = AppStorage.get<string>('pillBleAddr') ?? '';
    if (cached !== '') {
      this.log.onLine('用已记住的 BLE 地址直连: ' + cached);
      await this.connect(cached);
      if (this.isConnected()) {
        return { deviceId: cached, name: 'MOONDROP PILL', rssi: 0 };
      }
      this.log.onLine('直连失败，清除失效缓存并回退到扫描');
      this.clearCachedAddress(cached);
    }
    this.log.onLine('=== 自动扫描 GAIA 设备 ===');
    this.stopScan();
    let found: ScanDevice | null = null;
    const keys: string[] = [matchName, 'moondrop', '水月雨', 'gaia', 'pill'];
    const onFind = (results: Array<ble.ScanResult>): void => {
      if (found !== null) { return; }
      for (const r of results) {
        let name: string = r.deviceName ?? '';
        if (name === '') {
          try { name = this.parseName(r.data); } catch (e) { name = ''; }
        }
        const lower = name.toLowerCase();
        for (const k of keys) {
          if (lower.includes(k.toLowerCase())) {
            found = { deviceId: r.deviceId, name: name || k, rssi: r.rssi };
            this.log.onLine('自动匹配到设备: ' + (name || '(广播无名)') + ' | ' + r.deviceId);
            break;
          }
        }
        if (found !== null) { break; }
      }
    };
    try {
      ble.on('BLEDeviceFind', onFind);
      const filters: Array<ble.ScanFilter> = [{}];
      const options: ble.ScanOptions = {
        interval: 0,
        dutyMode: ble.ScanDuty.SCAN_MODE_LOW_POWER,
        matchMode: ble.MatchMode.MATCH_MODE_AGGRESSIVE,
        phyType: ble.PhyType.PHY_LE_ALL_SUPPORTED
      };
      ble.startBLEScan(filters, options);
      // 轮询：匹配到就立即停止，不等满 scanMs
      const t0: number = Date.now();
      while (found === null && Date.now() - t0 < scanMs) {
        await this.delay(150);
      }
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.log.onLine('自动扫描失败: ' + err.message);
    } finally {
      try { ble.stopBLEScan(); } catch (e) { /* 有意忽略 */ }
      try { ble.off('BLEDeviceFind', onFind); } catch (e) { /* 有意忽略 */ }
    }
    if (found === null) {
      this.log.onLine('自动扫描未发现名称含 ' + matchName + ' 的 BLE 设备');
      return null;
    }
    const target: ScanDevice = found as ScanDevice;
    this.log.onLine('自动发现 GAIA 设备: ' + target.name + ' | ' + target.deviceId);
    await this.connect(target.deviceId);
    return target;
  }

  /** 从广播 data 中解析设备名（AD 结构解析在 common/PureProto.parseBleAdvName） */
  private parseName(buf: ArrayBuffer): string {
    const view: Uint8Array = new Uint8Array(buf);
    const bytes: number[] = [];
    for (let i: number = 0; i < view.length; i++) {
      bytes.push(view[i]);
    }
    return parseBleAdvName(bytes);
  }

  /** 全局 GATT 串行锁：页面与查找弹窗各有 GaiaClient 实例，必须跨实例互斥，否则并发建链互相挤掉 */
  private static activeClient: GaiaClient | null = null;

  async connect(deviceId: string): Promise<void> {
    // 占位卡 ID 不是合法 BLE 地址，直接拒绝，避免 401 反复刷屏
    if (deviceId === '' || deviceId === 'default_moondrop' || deviceId === 'default_oppo') {
      this.log.onLine('跳过连接：' + deviceId + ' 是默认占位卡，不是真实蓝牙地址，请先「查找设备」配对');
      return;
    }
    if (this.connected) {
      this.log.onLine('已连接，跳过重复连接');
      return;
    }
    if (ConnectionArbiter.isBlocked()) {
      this.log.onLine('系统蓝牙拒绝连接（2900099）冷却中，跳过本次 BLE 建链；请确认耳机未被其他设备/欢律占用，或开关一次手机蓝牙');
      return;
    }
    await ConnectionArbiter.run(async (): Promise<void> => {
      // 上一个实例仍占用链路时先释放，避免双 GATT 竞争导致 getServices() Operation failed
      if (GaiaClient.activeClient !== null && GaiaClient.activeClient !== this) {
        this.log.onLine('释放上一实例占用的 GATT 链路');
        GaiaClient.activeClient.disconnect();
      }
      await this.connectInternal(deviceId);
      if (this.connected) {
        GaiaClient.activeClient = this;
        this.lastFailedAddr = '';
        this.failCountForAddr = 0;
      } else if (GaiaClient.activeClient === this) {
        GaiaClient.activeClient = null;
      }
    });
  }

  /** 单实例连接实现：最多 2 轮，链路失败立即停止本轮服务发现 */
  private async connectInternal(deviceId: string): Promise<void> {
    if (this.connecting) {
      this.log.onLine('连接中，跳过重复连接');
      return;
    }
    this.connecting = true;
    // 用户主动发起的连接应当重新允许后续自动重连：
    // disconnect() 置位的 suppressAutoReconnect 不能一直挂着，否则这次连失败后再也不会自动重连。
    this.suppressAutoReconnect = false;
    let ok: boolean = false;
    let lastReason: string = '链路未建立';
    for (let round = 1; round <= 2 && !ok; round++) {
      try {
        this.log.onLine('=== 连接 BLE (第 ' + round + ' 次): ' + deviceId + ' ===');
        // 重试前清理上一轮 device 的订阅和连接，避免 RX 重复回调
        if (this.device !== null) {
          try { this.device.off('BLECharacteristicChange'); } catch (e) { /* 有意忽略 */ }
          try { this.device.off('BLEConnectionStateChange'); } catch (e) { /* 有意忽略 */ }
          try { this.device.disconnect(); } catch (e) { /* 有意忽略 */ }
          try { this.device.close(); } catch (e) { /* 有意忽略 */ }
          this.device = null;
        }
        this.connected = false;
        this.cmdChar = null;
        let linkState: number = -1;
        const dev: ble.GattClientDevice = ble.createGattClientDevice(deviceId);
        this.device = dev;
        dev.on('BLEConnectionStateChange', (state: ble.BLEConnectionChangeState) => {
          this.log.onLine('GATT 状态: ' + state.state + ' (0断开1连接中2已连接3失败)');
          linkState = state.state;
          if (state.state === 0 || state.state === 3) {
            this.connected = false;
            this.stopLiveMonitor();
            this.liveState.connected = false;
            this.emitLive();
            this.scheduleAutoReconnect();
            if (this.connectionCallback !== null) { this.connectionCallback(false); }
          }
          if (state.state === 2) {
            this.connected = true;
            this.liveState.connected = true;
            this.emitLive();
            if (this.connectionCallback !== null) { this.connectionCallback(true); }
          }
        });
        dev.on('BLECharacteristicChange', (char: ble.BLECharacteristic) => {
          this.onCharacteristicChange(char);
        });
        await dev.connect();
        // connect() 返回不代表链路已建立：等待状态 2，遇 3/0 立即中止，不做无意义服务发现
        const t0: number = Date.now();
        while (linkState !== 2 && linkState !== 3 && linkState !== 0 && Date.now() - t0 < 1500) {
          await this.delay(100);
        }
        if (linkState === 3 || linkState === 0) {
          lastReason = 'GATT 连接被拒绝（状态 ' + linkState + '）';
          this.log.onLine('⚠ ' + lastReason + '，立即停止本轮服务发现与重试');
          try { dev.disconnect(); dev.close(); } catch (e) { /* 有意忽略 */ }
          break;
        }
        if (linkState !== 2) {
          lastReason = '等待链路建立超时';
          this.log.onLine('⚠ ' + lastReason + '，停止本轮');
          try { dev.disconnect(); dev.close(); } catch (e) { /* 有意忽略 */ }
          break;
        }
        await this.delay(250);

        // device 可能被框架置空，用局部 dev 发现服务
        let services: Array<ble.GattService> = [];
        let discoveryOk: boolean = false;
        for (let attempt = 1; attempt <= 2; attempt++) {
          try {
            services = await dev.getServices();
            this.allServices = services;
            discoveryOk = true;
            this.log.onLine('服务发现成功，共 ' + services.length + ' 个服务（第 ' + attempt + ' 次）');
            break;
          } catch (err) {
            this.log.onLine('服务发现第 ' + attempt + ' 次失败: ' + (err as BusinessError).message);
            if (attempt < 2) { await this.delay(600); }
          }
        }
        if (!discoveryOk) {
          lastReason = 'GATT 服务发现失败';
          try { dev.disconnect(); dev.close(); } catch (e) { /* 有意忽略 */ }
          continue;
        }

        let gaiaSvc: ble.GattService | null = null;
        for (const svc of services) {
          if (svc.serviceUuid.toLowerCase() === GATT_SERVICE.toLowerCase()) { gaiaSvc = svc; }
        }
        if (gaiaSvc === null) {
          lastReason = '未发现 GAIA 服务（可能不是水月雨 BLE 地址或设备已被占用）';
          this.log.onLine('⚠ ' + lastReason);
          try { dev.disconnect(); dev.close(); } catch (e) { /* 有意忽略 */ }
          await this.delay(400);
          continue;
        }
        // 只订阅 GAIA 的 response/data 特征，串行
        for (const ch of gaiaSvc.characteristics) {
          const u = ch.characteristicUuid.toLowerCase();
          if (u === GATT_COMMAND.toLowerCase()) {
            this.cmdChar = ch;
          } else if (u === GATT_RESPONSE.toLowerCase() || u === GATT_DATA.toLowerCase()) {
            try {
              await dev.setCharacteristicChangeNotification(ch, true);
              this.log.onLine('✓ 订阅通知: ' + ch.characteristicUuid);
            } catch (e) {
              try {
                await dev.setCharacteristicChangeIndication(ch, true);
                this.log.onLine('✓ 订阅指示: ' + ch.characteristicUuid);
              } catch (e2) { /* 有意忽略 */ }
            }
          }
        }
        if (this.cmdChar === null) {
          lastReason = '未发现 GAIA 写特征';
          this.log.onLine('⚠ ' + lastReason);
          try { dev.disconnect(); dev.close(); } catch (e) { /* 有意忽略 */ }
          await this.delay(400);
          continue;
        }
        this.log.onLine('✓ GAIA 服务就绪');
        this.lastConnectedAddr = deviceId;
        this.suppressAutoReconnect = false;
        this.liveState.deviceId = deviceId;
        this.liveState.connected = true;
        this.emitLive();
        this.startLiveMonitor();
        // 记住成功的 BLE 地址到本地存储，重启 App 也能直接连接免扫描
        try {
          AppStorage.setOrCreate('pillBleAddr', deviceId);
          const store = AppStorage.get<preferences.Preferences>('kvStore');
          if (store) {
            store.putSync('pillBleAddr', deviceId);
            store.flushSync();
          }
          this.log.onLine('已保存 BLE 地址到本地: ' + deviceId);
        } catch (e) { /* 有意忽略 */ }
        ok = true;
      } catch (err) {
        const e: BusinessError = err as BusinessError;
        lastReason = e.message;
        this.log.onLine('连接失败: ' + e.message + ' (code=' + e.code + ')');
        try { this.device?.disconnect(); this.device?.close(); } catch (e2) { /* 有意忽略 */ }
        // 401 属于参数非法，重试不会再成功，立即停止重试
        if (e.code === 401) {
          this.log.onLine('参数无效，终止重试；请重新扫描获取真实蓝牙地址');
          break;
        }
        await this.delay(600);
      }
    }
    if (!ok) {
      if (this.lastFailedAddr === deviceId) {
        this.failCountForAddr++;
      } else {
        this.lastFailedAddr = deviceId;
        this.failCountForAddr = 1;
      }
      // 缓存地址连续失败两次即判定失效（BLE 随机地址会轮换），自动清掉避免每次启动死循环
      if (this.failCountForAddr >= 2 && (AppStorage.get<string>('pillBleAddr') ?? '') === deviceId) {
        this.clearCachedAddress(deviceId);
      }
      this.log.onLine('连接失败（' + lastReason + '）：请确认耳机已开机、已配对且未被其他设备占用，或开关一次手机蓝牙');
      this.device = null;
      this.cmdChar = null;
      this.connected = false;
    }
    this.connecting = false;
  }

  /** 延时工具 */
  private delay(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => { setTimeout(resolve, ms); });
  }

  /**
   * 读取标准 BLE 电量服务（0x180F / 特征 0x2A19）——很多耳机走这个，比 GAIA 更通用
   * 返回 -1 表示没有该服务
   */
  async readStandardBattery(): Promise<number> {
    if (this.device === null) { return -1; }
    try {
      const services = await this.device.getServices();
      for (const svc of services) {
        if (svc.serviceUuid.toLowerCase().indexOf('180f') >= 0) {
          for (const ch of svc.characteristics) {
            // 重试 2 次读取
            for (let attempt = 0; attempt < 2; attempt++) {
              try {
                const r = await this.device.readCharacteristicValue(ch);
                const bytes = new Uint8Array(r.characteristicValue);
                if (bytes.length > 0) {
                  const level = bytes[0];
                  if (level <= 100) {
                    this.caseFromBle = level;
                    this.log.onLine('标准BLE电量(盒?) ' + ch.characteristicUuid + ': ' + level + '%');
                    return level;
                  }
                }
              } catch (e) {
                if (attempt === 1) { this.log.onLine('2A19 读取失败: ' + (e as BusinessError).message); }
              }
              await this.delay(300);
            }
          }
        }
      }
    } catch (e) {
      this.log.onLine('标准电量读取失败: ' + (e as BusinessError).message);
    }
    // 返回之前通知推来的值
    if (this.caseFromBle >= 0) {
      this.log.onLine('使用 2A19 通知缓存值: ' + this.caseFromBle + '%');
      return this.caseFromBle;
    }
    this.log.onLine('未获取到标准 BLE 电量（充电盒可能不上报）');
    return -1;
  }

  /** 收到特征通知/指示：解析 GAIA 帧 */
  /** 外部模块(如9ECA)可注册通知回调，接收所有特征变化 */
  private externalNotify: ((uuid: string, bytes: number[]) => void) | null = null;
  setExternalNotify(cb: ((uuid: string, bytes: number[]) => void) | null): void {
    this.externalNotify = cb;
  }

  private onCharacteristicChange(char: ble.BLECharacteristic): void {
    const bytes = Array.from(new Uint8Array(char.characteristicValue));
    const hex = bytes.map((b: number) => b.toString(16).padStart(2, '0').toUpperCase()).join(' ');
    const uuid = char.characteristicUuid.toLowerCase();
    // 9ECA 帧(A5 01)优先交给外部模块，不当 GAIA 解析
    if (bytes.length >= 2 && bytes[0] === 0xA5 && bytes[1] === 0x01 && this.externalNotify !== null) {
      this.externalNotify(uuid, bytes);
      this.log.onLine('RX[9ECA/外部]: ' + hex);
      return;
    }
    if (this.externalNotify !== null) {
      this.externalNotify(uuid, bytes);
    }
    // 标准 BLE 电量特征 0x2A19：单字节值，通常是充电盒
    if (uuid.indexOf('2a19') >= 0 && bytes.length === 1) {
      this.caseFromBle = bytes[0];
      this.log.onLine('RX[2A19/盒?]: ' + hex + ' -> ' + bytes[0] + '%');
      return;
    }
    this.log.onLine('RX: ' + hex);
    this.parseResponse(bytes);
  }

  /** 解析 GAIA 响应帧，提取 payload，唤醒等待者 */
  private parseResponse(bytes: number[]): void {
    if (bytes.length < 4) { return; }
    const vendor = (bytes[0] << 8) | bytes[1];
    const cmdValue = (bytes[2] << 8) | bytes[3];
    const payload = bytes.slice(4);
    const feature = (cmdValue >> 9) & 0x7F;
    const type = (cmdValue >> 7) & 0x03;
    const cmd = cmdValue & 0x7F;
    this.log.onLine('  -> vendor=0x' + vendor.toString(16) + ' feature=0x' + feature.toString(16) +
      ' type=' + type + ' cmd=' + cmd + ' payload=' + payload.map((b: number) => b.toString(16).padStart(2, '0')).join(' '));
    if (feature === F_BATTERY && payload.length >= 2) {
      this.lastBatteryPayload = payload;
      // 耳机主动推送或轮询回包到达即实时刷新电量，不等进页面重读
      this.liveState.battery = this.parseBattery();
      this.emitLive();
    }
    if (feature === F_AUDIO_CURATION && payload.length >= 1) {
      this.lastAncPayload = payload;
    }
    // 唤醒等待（用 cmdValue 低 7 位 + feature 组合做 key）
    const key = (feature << 8) | cmd;
    const waiter = this.waiters.get(key);
    if (waiter !== undefined) {
      this.waiters.delete(key);
      waiter(payload);
    }
  }

  /** 构造 GAIA COMMAND 帧: [vendor BE][cmdValue BE][payload] */
  private frame(vendor: number, feature: number, cmd: number, payload: number[] = []): number[] {
    const cmdValue = (feature << 9) | (TYPE_COMMAND << 7) | (cmd & 0x7F);
    return [
      (vendor >> 8) & 0xFF, vendor & 0xFF,
      (cmdValue >> 8) & 0xFF, cmdValue & 0xFF,
      ...payload
    ];
  }

  // 串行锁：GATT 写必须等上一次回调完成，否则报 "previous callback has been completed"
  private reqChain: Promise<number[]> = Promise.resolve([]);

  /** 写一帧并等待响应（超时 2 秒）——所有请求串行，且与上一帧间隔 120ms */
  private async request(feature: number, cmd: number, payload: number[] = [],
    vendor: number = VENDOR_QTL_V3, timeoutMs: number = 2500): Promise<number[]> {
    const next = this.reqChain.then(() => this.doRequest(feature, cmd, payload, vendor, timeoutMs));
    this.reqChain = next.catch(() => [] as number[]);
    return next;
  }

  /** 实际的单帧收发 */
  private async doRequest(feature: number, cmd: number, payload: number[], vendor: number,
    timeoutMs: number): Promise<number[]> {
    // 帧间隔：等上一次写回调彻底结束
    await this.delay(120);
    if (this.cmdChar === null || this.device === null) { return []; }
    const bytes = this.frame(vendor, feature, cmd, payload);
    const hex = bytes.map((b: number) => b.toString(16).padStart(2, '0').toUpperCase()).join(' ');
    this.log.onLine('TX: ' + hex);
    const key = (feature << 8) | cmd;
    let done: boolean = false;
    let timer: number = -1;
    const result = new Promise<number[]>((resolve) => {
      timer = setTimeout(() => {
        if (done) { return; }
        done = true;
        this.waiters.delete(key);
        resolve([]);
      }, timeoutMs);
      this.waiters.set(key, (p: number[]) => {
        if (done) { return; }
        done = true;
        clearTimeout(timer);
        this.waiters.delete(key);
        resolve(p);
      });
    });
    const ch: ble.BLECharacteristic = {
      serviceUuid: GATT_SERVICE,
      characteristicUuid: GATT_COMMAND,
      characteristicValue: new Uint8Array(bytes).buffer,
      descriptors: []
    };
    try {
      await this.device.writeCharacteristicValue(ch, ble.GattWriteType.WRITE);
    } catch (err) {
      this.log.onLine('写特征失败: ' + (err as BusinessError).message);
      // 写失败必须同时停掉本帧定时器并标记完成：否则迟到的定时器会删掉同一 key 的后续等待者
      done = true;
      if (timer !== -1) { clearTimeout(timer); }
      this.waiters.delete(key);
      return [];
    }
    return await result;
  }

  /** 自动探测：版本 -> 能力 -> 电量 -> ANC */
  async detect(): Promise<void> {
    this.log.onLine('=== GAIA 自动探测 ===');
    // 版本探测 V1/V2
    const ver = await this.request(0x00, 0x00, [], VENDOR_QTL_V1);
    // 注意：版本探测帧是 00 0A 03 00，用 feature=0/cmd=3
    if (ver.length === 0) {
      const ver2 = await this.requestRaw([0x00, 0x0A, 0x03, 0x00]);
      this.log.onLine('版本探测回包: ' + this.hex(ver2));
    }
    // 能力位图
    const caps = await this.request(F_BASIC, 0x01);
    this.log.onLine('能力位图: ' + this.hex(caps));
    // 电量：先查支持哪些 type (cmd 0)
    const types = await this.request(F_BATTERY, 0x00);
    this.log.onLine('支持电池类型: ' + this.hex(types));
    // 查询全部电量 (cmd 1, 无 payload 老固件)
    await this.readBattery();
    // ANC: AudioCuration 读当前模式 (cmd 3)
    const anc = await this.request(F_AUDIO_CURATION, 0x03);
    this.log.onLine('ANC 当前: ' + this.hex(anc));
  }

  /** 原始帧写入（用于版本探测等特殊帧） */
  private async requestRaw(bytes: number[]): Promise<number[]> {
    if (this.cmdChar === null || this.device === null) { return []; }
    this.log.onLine('TX: ' + this.hex(bytes));
    const ch: ble.BLECharacteristic = {
      serviceUuid: GATT_SERVICE,
      characteristicUuid: GATT_COMMAND,
      characteristicValue: new Uint8Array(bytes).buffer,
      descriptors: []
    };
    try {
      await this.device.writeCharacteristicValue(ch, ble.GattWriteType.WRITE);
    } catch (e) { /* 有意忽略 */ }
    await new Promise<void>((r: () => void) => setTimeout(r, 600));
    return this.lastBatteryPayload;
  }

  /** 读电量 */
  async readBattery(): Promise<GaiaBattery> {
    // cmd 1 + payload [1,2,3] (左/右/盒)
    const p: number[] = await this.request(F_BATTERY, 0x01, [0x01, 0x02, 0x03]);
    if (p.length >= 2) { this.lastBatteryPayload = p; }
    await new Promise<void>((r: () => void) => setTimeout(r, 400));
    const b: GaiaBattery = this.parseBattery();
    // 主动读取也同步应用级实时状态并推卡片：仅靠通知回调时，回包若走 request 通道不会刷新主页/桌面卡片
    this.liveState.battery = b;
    if (this.connected) { this.emitLive(); }
    return b;
  }

  /** 解析最近一次电量 payload */
  parseBattery(): GaiaBattery {
    const p = this.lastBatteryPayload;
    const res: GaiaBattery = {
      raw: this.hex(p), left: -1, right: -1, caseVal: -1, single: -1
    };
    for (let i = 0; i + 1 < p.length; i += 2) {
      const type = p[i];
      const raw = p[i + 1];
      if (raw === 0xFF || raw === 0x00) { continue; }
      const level = raw & 0x7F;
      if (type === 0) { res.single = level; }
      else if (type === 1) { res.left = level; }
      else if (type === 2) { res.right = level; }
      else if (type === 3) { res.caseVal = level; }
    }
    // 单设备电量兜底左右耳
    if (res.single >= 0) {
      if (res.left < 0) { res.left = res.single; }
      if (res.right < 0) { res.right = res.single; }
    }
    // 充电盒兜底：2A19 标准 BLE 电量（Pill 的 GAIA 只上报 type1/2，盒走 180F）
    if (res.caseVal < 0 && this.caseFromBle >= 0) {
      res.caseVal = this.caseFromBle;
    }
    return res;
  }

  /** 设置 ANC 档位: modeCode 来自机型档案（Pill 推断为 1=关 2=降噪 4=通透 3=抗风） */
  async setAnc(modeCode: number): Promise<void> {
    await this.request(F_AUDIO_CURATION, 0x04, [modeCode & 0xFF]);
    await new Promise<void>((r: () => void) => setTimeout(r, 400));
    const anc = await this.request(F_AUDIO_CURATION, 0x03);
    this.log.onLine('ANC 设置后回读: ' + this.hex(anc));
  }

  // ============ 以下为参考 MiuixMoondrop 扩展的 GAIA 能力 ============

  /** 通用读：发 COMMAND 帧无 payload，返回回包（可选探测建议 timeoutMs=600） */
  async query(feature: number, cmd: number, timeoutMs: number = 2500): Promise<GaiaValue> {
    const p = await this.request(feature, cmd, [], VENDOR_QTL_V3, timeoutMs);
    return { ok: p.length > 0, hex: this.hex(p), bytes: p };
  }

  /** 通用写：发 COMMAND 帧带 payload，返回回包 */
  async write(feature: number, cmd: number, payload: number[], timeoutMs: number = 2500): Promise<GaiaValue> {
    const p = await this.request(feature, cmd, payload, VENDOR_QTL_V3, timeoutMs);
    return { ok: p.length > 0, hex: this.hex(p), bytes: p };
  }

  /** 设备信息：应用版本号（BASIC cmd 5） */
  async getAppVersion(): Promise<GaiaValue> { return this.query(F_BASIC, 0x05); }
  /** 设备信息：序列号（BASIC cmd 3） */
  async getSerialNumber(): Promise<GaiaValue> { return this.query(F_BASIC, 0x03); }
  /** 设备信息：机型变体（BASIC cmd 4） */
  async getVariant(): Promise<GaiaValue> { return this.query(F_BASIC, 0x04); }
  /** 设备信息：耳塞颜色（BASIC cmd 18） */
  async getEarbudColor(): Promise<GaiaValue> { return this.query(F_BASIC, 18); }
  /** 设备信息：语言（BASIC cmd 19） */
  async getEarbudLang(): Promise<GaiaValue> { return this.query(F_BASIC, 19); }
  /** 设备信息：左耳 SN（BASIC cmd 20） */
  async getSnLeft(): Promise<GaiaValue> { return this.query(F_BASIC, 20); }
  /** 设备信息：右耳 SN（BASIC cmd 21） */
  async getSnRight(): Promise<GaiaValue> { return this.query(F_BASIC, 21); }
  /** 设备信息：TWS 连接状态（BASIC cmd 22） */
  async getTwsStatus(): Promise<GaiaValue> { return this.query(F_BASIC, 22); }
  /** 能力位图翻页（BASIC cmd 2） */
  async getFeaturesNext(): Promise<GaiaValue> { return this.query(F_BASIC, 0x02); }
  /** 注册/取消通知（BASIC cmd 7/8, payload=feature） */
  async registerNotification(feature: number): Promise<GaiaValue> { return this.write(F_BASIC, 0x07, [feature]); }
  async cancelNotification(feature: number): Promise<GaiaValue> { return this.write(F_BASIC, 0x08, [feature]); }

  /** 提示音配置（VOICE 0x0E cmd 1读 / 2写 [enabled,volume0-100,index]） */
  async getVoiceConf(): Promise<GaiaValue> { return this.query(F_VOICE, 0x01); }
  async setVoiceConf(enabled: number, volume: number, index: number = 1): Promise<GaiaValue> {
    const v = Math.max(0, Math.min(100, volume));
    return this.write(F_VOICE, 0x02, [enabled & 1, v, index]);
  }

  /** 增益 DAC（0x0F cmd 1读 / 2写 [deviceCode]） */
  async getGain(): Promise<GaiaValue> { return this.query(F_DAC_GAIN, 0x01); }
  async setGain(deviceCode: number): Promise<GaiaValue> { return this.write(F_DAC_GAIN, 0x02, [deviceCode & 0xFF]); }

  /** 编解码（0x10）：LC3 cmd1/3、LDAC cmd2/4、LHDC cmd5/6 */
  async getLc3(): Promise<GaiaValue> { return this.query(F_CODEC_TYPE, 0x01); }
  async setLc3(on: number): Promise<GaiaValue> { return this.write(F_CODEC_TYPE, 0x03, [on & 1]); }
  async getLdac(): Promise<GaiaValue> { return this.query(F_CODEC_TYPE, 0x02); }
  async setLdac(on: number): Promise<GaiaValue> { return this.write(F_CODEC_TYPE, 0x04, [on & 1]); }
  async getLhdc(): Promise<GaiaValue> { return this.query(F_CODEC_TYPE, 0x05); }
  async setLhdc(on: number): Promise<GaiaValue> { return this.write(F_CODEC_TYPE, 0x06, [on & 1]); }

  /** 空间音频（0x12 cmd1读 / 2写[0/1]，头动 cmd4） */
  async getSpatialAudio(): Promise<GaiaValue> { return this.query(F_SPATIAL_AUDIO, 0x01); }
  async setSpatialAudio(on: number): Promise<GaiaValue> { return this.write(F_SPATIAL_AUDIO, 0x02, [on & 1]); }
  async setHeadTracking(on: number): Promise<GaiaValue> { return this.write(F_SPATIAL_AUDIO, 0x04, [on & 1]); }

  /** LED 指示灯（0x13 cmd1读 / 2写[0/1]） */
  async getLed(): Promise<GaiaValue> { return this.query(F_LED, 0x01); }
  async setLed(on: number): Promise<GaiaValue> { return this.write(F_LED, 0x02, [on & 1]); }

  /** 双设备连接（0x14）：状态1/2、超时3/4、设备列表5/6、断开7 */
  async getMultiPoint(): Promise<GaiaValue> { return this.query(F_ONEBRINGTWO, 0x01); }
  async setMultiPoint(on: number): Promise<GaiaValue> { return this.write(F_ONEBRINGTWO, 0x02, [on & 1]); }
  async getMultiPointTimeout(): Promise<GaiaValue> { return this.query(F_ONEBRINGTWO, 0x03); }
  /** 超时：真机证实设备要的是档位码(0=关1=5min2=10min3=30min4=60min)，不是秒数 */
  async setMultiPointTimeoutLevel(level: number): Promise<GaiaValue> {
    return this.write(F_ONEBRINGTWO, 0x04, [level & 0xFF]);
  }
  /** 兼容旧调用（秒数转档位） */
  async setMultiPointTimeout(seconds: number): Promise<GaiaValue> {
    const map: Map<number, number> = new Map([[0, 0], [300, 1], [600, 2], [1800, 3], [3600, 4]]);
    return this.setMultiPointTimeoutLevel(map.get(seconds) ?? 1);
  }
  async getMultiPointDevices(): Promise<GaiaValue> { return this.query(F_ONEBRINGTWO, 0x05); }

  /** ANC V2（0x20 cmd3读 / 4写[mode]，切换配置 41读/42写） */
  async getAncV2Mode(): Promise<GaiaValue> { return this.query(F_ANC_V2, 0x03); }
  async setAncV2Mode(mode: number): Promise<GaiaValue> { return this.write(F_ANC_V2, 0x04, [mode & 0xFF]); }
  async getAncSwitchConf(): Promise<GaiaValue> { return this.query(F_ANC_V2, 41); }
  async setAncSwitchConf(conf: number[]): Promise<GaiaValue> { return this.write(F_ANC_V2, 42, conf); }

  /** ANC V1（0x02 cmd1读状态 / 2写[0/1]） */
  async getAncV1(): Promise<GaiaValue> { return this.query(F_ANC_V1, 0x01); }
  async setAncV1(on: number): Promise<GaiaValue> { return this.write(F_ANC_V1, 0x02, [on & 1]); }

  /** 关机（0x18 cmd1） */
  async powerOff(): Promise<GaiaValue> { return this.query(F_POWER_CONTROL, 0x01); }
  /** 动态低音（0x1B cmd1读 / 2写） */
  async getDynamicBass(): Promise<GaiaValue> { return this.query(F_DYBASS, 0x01); }
  async setDynamicBass(on: number): Promise<GaiaValue> { return this.write(F_DYBASS, 0x02, [on & 1]); }
  /** 左右声道反转（0x1E cmd1读 / 2写[0/1]） */
  async getChannelSwap(): Promise<GaiaValue> { return this.query(F_LR_CHANNEL, 0x01); }
  async setChannelSwap(on: number): Promise<GaiaValue> { return this.write(F_LR_CHANNEL, 0x02, [on & 1]); }
  /** 佩戴检测（0x09） */
  async getWearDetect(): Promise<GaiaValue> { return this.query(F_EARBUD_FIT, 0x01); }
  /** 音乐处理/EQ feature（0x05）原始查询，供抓包校准 */
  async getMusicProcessing(cmd: number): Promise<GaiaValue> { return this.query(F_MUSIC_PROCESSING, cmd); }

  /**
   * GAIA Feature 0x05 EQ 调音（Pill 能力位图含 05 01）
   * 读当前预设: cmd 2 → 回包 payload[0]=预设ID
   * 切换预设:   cmd 3 + [预设ID]
   * 注册通知:   BASIC cmd 7 + [0x05]，通知 0A81
   * 预设ID(官方): 0=Reference/均衡 1=Basshead/澎湃低音 2=Monitor/监听 ...
   */
  async getEqPreset(): Promise<GaiaValue> {
    return this.query(F_MUSIC_PROCESSING, 0x02);
  }

  async setEqPreset(presetId: number): Promise<GaiaValue> {
    return this.write(F_MUSIC_PROCESSING, 0x03, [presetId & 0xFF]);
  }

  /** 注册 EQ 通知，便于切换后收到 0A81 确认 */
  async registerEqNotification(): Promise<GaiaValue> {
    return this.write(F_BASIC, 0x07, [F_MUSIC_PROCESSING]);
  }

  /**
   * 读 EQ 预设 ID 列表（cmd 1）
   * 真机回包: 06 00 01 02 03 04 3F → 首个字节=数量6，其后为ID(注意第6个是0x3F非5)
   */
  async getEqPresetList(): Promise<number[]> {
    const v: GaiaValue = await this.query(F_MUSIC_PROCESSING, 0x01);
    // 注意：query 返回的 bytes 已是纯 payload（parseResponse 里 waiter(payload)），不要再 slice!
    if (!v.ok || v.bytes.length < 2) { return []; }
    const count: number = Math.min(v.bytes[0], v.bytes.length - 1);
    const ids: number[] = [];
    for (let i = 1; i <= count && i < v.bytes.length; i++) { ids.push(v.bytes[i]); }
    return ids;
  }

  /** 探测 EQ feature 的全部相关 cmd（只读） */
  async probeEq(): Promise<GaiaValue[]> {
    const results: GaiaValue[] = [];
    for (const cmd of [0, 1, 2, 3, 4, 5]) {
      results.push(await this.query(F_MUSIC_PROCESSING, cmd));
    }
    return results;
  }

  private hex(bytes: number[]): string {
    return bytes.map((b: number) => b.toString(16).padStart(2, '0').toUpperCase()).join(' ');
  }

  /** 真正断开链路：仅应用退出或用户主动断开时调用，页面离开不得调用 */
  disconnect(): void {
    this.suppressAutoReconnect = true;
    this.stopAutoReconnect();
    this.stopScan();
    this.stopLiveMonitor();
    if (this.device !== null) {
      try { this.device.off('BLECharacteristicChange'); } catch (e) { /* 有意忽略 */ }
      try { this.device.off('BLEConnectionStateChange'); } catch (e) { /* 有意忽略 */ }
      try { this.device.disconnect(); this.device.close(); } catch (e) { /* 有意忽略 */ }
    }
    this.device = null;
    this.cmdChar = null;
    this.connected = false;
    this.liveState.connected = false;
    this.liveState.deviceId = '';
    this.liveState.deviceName = '';
    this.emitLive();
    this.connecting = false;
    if (GaiaClient.activeClient === this) {
      GaiaClient.activeClient = null;
    }
  }
}
