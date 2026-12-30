import { OppoSession, OppoPush } from '../spp/OppoSession';
import { EncoLog } from '../spp/EncoSppClient';
import { ConnectionArbiter } from './ConnectionArbiter';
import { connection } from '@kit.ConnectivityKit';
import { appendAppLog } from './AppLog';
import { WidgetBridge } from './WidgetBridge';

/** OPPO 应用级实时状态缓存：连接上后跨页面复用，断链自动重连，不因进出详情页重连 */
export interface OppoSnapshot {
  connected: boolean;
  deviceId: string;
  deviceName: string;
  leftVal: string;
  rightVal: string;
  caseVal: string;
  leftText: string;
  rightText: string;
  caseText: string;
  ancMode: number;
  ancText: string;
  gameOn: boolean;
  eqSelected: number;
  eqText: string;
  infoText: string;
  syncOn: boolean;
  syncText: string;
}

export class OppoLiveCache {
  private static session: OppoSession | null = null;
  private static timer: number = -1;
  private static pushHandler: ((push: OppoPush) => void) | null = null;
  private static lastDeviceId: string = '';
  private static onBattery: ((payload: number[]) => void) | null = null;
  private static onAnc: ((payload: number[]) => void) | null = null;
  private static reconnectTimer: number = -1;
  private static reconnectDelay: number = 3000;
  private static suppressReconnect: boolean = false;
  private static rebooting: boolean = false;
  private static readonly logger: EncoLog = { onLine: (line: string): void => { appendAppLog(line); } };

  static snapshot: OppoSnapshot = {
    connected: false,
    deviceId: '',
    deviceName: 'OPPO 耳机',
    leftVal: '--',
    rightVal: '--',
    caseVal: '--',
    leftText: '--',
    rightText: '--',
    caseText: '--',
    ancMode: -1,
    ancText: '当前: 未读取',
    gameOn: false,
    eqSelected: 0,
    eqText: '未读取',
    infoText: '未读取',
    syncOn: false,
    syncText: '未开启'
  };

  static isConnected(): boolean {
    return OppoLiveCache.snapshot.connected && OppoLiveCache.session !== null;
  }

  static getSession(): OppoSession | null {
    return OppoLiveCache.session;
  }

  /** 供主页电量卡片点击连接：未连接时建立应用级长连接并读取电量，成功后持续刷新 */
  static async connectDevice(deviceId: string, onBattery: (payload: number[]) => void,
    onAnc: (payload: number[]) => void): Promise<boolean> {
    if (deviceId === '' || OppoLiveCache.isConnected()) {
      return OppoLiveCache.isConnected();
    }
    if (ConnectionArbiter.isBlocked()) {
      OppoLiveCache.logger.onLine('系统蓝牙冷却中，稍后自动重连');
      return false;
    }
    const session: OppoSession = new OppoSession();
    try {
      OppoLiveCache.logger.onLine('=== 电量卡片连接 OPPO: ' + deviceId + ' ===');
      await session.connectAny(deviceId, OppoLiveCache.logger, 0);
      OppoLiveCache.setSession(session, deviceId);
      OppoLiveCache.startLiveRefresh(onBattery, onAnc);
      const b: number[] = await session.request(0x0106, [], 1800);
      onBattery(b);
      return true;
    } catch (err) {
      session.close();
      OppoLiveCache.logger.onLine('电量卡片连接失败，将自动重试');
      return false;
    }
  }

  /** 解析 0106 电量回包写入快照：不依赖任何页面回调，页面不在时桌面卡片同样能刷新 */
  static applyBatteryToSnapshot(payload: number[]): void {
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
  }

  /** 供主页电量卡片点击刷新：已连接时立即读取一次电量 */
  static async refreshNow(): Promise<void> {
    const s: OppoSession | null = OppoLiveCache.session;
    if (s === null || !s.isConnected()) { return; }
    try {
      const p: number[] = await s.request(0x0106, [], 1500);
      OppoLiveCache.applyBatteryToSnapshot(p);
      OppoLiveCache.pushWidget();
      const cb: ((payload: number[]) => void) | null = OppoLiveCache.onBattery;
      if (cb !== null) { cb(p); }
    } catch (err) { /* 有意忽略 */ }
  }

  static setSession(session: OppoSession | null, deviceId: string): void {
    const old: OppoSession | null = OppoLiveCache.session;
    if (old !== null && old !== session) {
      // 旧会话必须显式关闭：否则 socket 句柄泄漏，且同一耳机出现两条 RFCOMM 连接，
      // 会抢链路触发 2900099 并让轮询与临时请求互相打断。
      try {
        old.setPushHandler(null);
        old.close();
      } catch (e) { /* 有意忽略 */ }
    }
    OppoLiveCache.session = session;
    OppoLiveCache.snapshot.connected = session !== null;
    OppoLiveCache.snapshot.deviceId = deviceId;
    if (deviceId !== '') {
      try {
        const n: string = connection.getRemoteDeviceName(deviceId);
        if (n !== '') { OppoLiveCache.snapshot.deviceName = n; }
      } catch (e) { /* 有意忽略 */ }
    }
    if (session !== null && deviceId !== '') {
      OppoLiveCache.lastDeviceId = deviceId;
      OppoLiveCache.suppressReconnect = false;
      OppoLiveCache.reconnectDelay = 3000;
      OppoLiveCache.stopAutoReconnect();
    }
    OppoLiveCache.pushWidget();
  }

  private static pushWidget(): void {
    const s = OppoLiveCache.snapshot;
    WidgetBridge.pushLive(s.leftVal, s.rightVal, s.caseVal,
      s.connected ? s.deviceName : '未连接设备',
      s.connected ? 'oppo' : '', s.connected);
  }

  static attachPush(handler: ((push: OppoPush) => void) | null): void {
    OppoLiveCache.pushHandler = handler;
    if (OppoLiveCache.session !== null) {
      OppoLiveCache.session.setPushHandler(handler);
    }
  }

  /** 应用级轻量轮询：每 4 秒只读电量与 ANC；断链自动进入重连流程
   *  轮询闭包里不直接捕获 UI 回调，每轮都从静态字段读取，
   *  这样页面离开后调用 detachUi() 就能立即断开对已销毁页面的引用。 */
  static startLiveRefresh(onBattery: (payload: number[]) => void, onAnc: (payload: number[]) => void): void {
    OppoLiveCache.onBattery = onBattery;
    OppoLiveCache.onAnc = onAnc;
    if (OppoLiveCache.timer !== -1) { return; }
    OppoLiveCache.timer = setInterval(() => {
      const s: OppoSession | null = OppoLiveCache.session;
      if (s === null || !s.isConnected()) {
        OppoLiveCache.stopLiveRefresh();
        OppoLiveCache.snapshot.connected = false;
        OppoLiveCache.scheduleAutoReconnect();
        return;
      }
      s.request(0x0106, [], 800).then((p: number[]) => {
        OppoLiveCache.applyBatteryToSnapshot(p);
        const cb: ((payload: number[]) => void) | null = OppoLiveCache.onBattery;
        if (cb !== null) { cb(p); }
        OppoLiveCache.pushWidget();
      }).catch(() => {});
      s.request(0x010C, [0x01, 0x01], 800).then((p: number[]) => {
        const cb: ((payload: number[]) => void) | null = OppoLiveCache.onAnc;
        if (cb !== null) { cb(p); }
      }).catch(() => {});
    }, 4000);
  }

  /** 页面销毁时调用：断开 UI 回调，连接与轮询继续为桌面卡片服务 */
  static detachUi(): void {
    OppoLiveCache.onBattery = null;
    OppoLiveCache.onAnc = null;
  }

  static stopLiveRefresh(): void {
    if (OppoLiveCache.timer !== -1) {
      clearInterval(OppoLiveCache.timer);
      OppoLiveCache.timer = -1;
    }
  }

  private static scheduleAutoReconnect(): void {
    if (OppoLiveCache.suppressReconnect || OppoLiveCache.reconnectTimer !== -1 ||
        OppoLiveCache.isConnected() || OppoLiveCache.lastDeviceId === '') {
      return;
    }
    OppoLiveCache.logger.onLine('OPPO 链路断开，' + (OppoLiveCache.reconnectDelay / 1000).toString() +
      ' 秒后自动重连');
    OppoLiveCache.reconnectTimer = setTimeout(() => {
      OppoLiveCache.reconnectTimer = -1;
      OppoLiveCache.tryAutoReconnect();
    }, OppoLiveCache.reconnectDelay);
  }

  private static stopAutoReconnect(): void {
    if (OppoLiveCache.reconnectTimer !== -1) {
      clearTimeout(OppoLiveCache.reconnectTimer);
      OppoLiveCache.reconnectTimer = -1;
    }
  }

  private static async tryAutoReconnect(): Promise<void> {
    if (OppoLiveCache.suppressReconnect || OppoLiveCache.isConnected() ||
        OppoLiveCache.rebooting || OppoLiveCache.lastDeviceId === '') {
      return;
    }
    if (ConnectionArbiter.isBlocked()) {
      OppoLiveCache.reconnectDelay = Math.min(12000, Math.max(4000, OppoLiveCache.reconnectDelay));
      OppoLiveCache.scheduleAutoReconnect();
      return;
    }
    OppoLiveCache.rebooting = true;
    const session: OppoSession = new OppoSession();
    try {
      OppoLiveCache.logger.onLine('=== OPPO 自动重连: ' + OppoLiveCache.lastDeviceId + ' ===');
      await session.connectAny(OppoLiveCache.lastDeviceId, OppoLiveCache.logger, 0);
      OppoLiveCache.setSession(session, OppoLiveCache.lastDeviceId);
      OppoLiveCache.attachPush(OppoLiveCache.pushHandler);
      if (OppoLiveCache.onBattery !== null && OppoLiveCache.onAnc !== null) {
        OppoLiveCache.startLiveRefresh(OppoLiveCache.onBattery, OppoLiveCache.onAnc);
      }
      // 重连后立即刷新一次电量与 ANC
      session.request(0x0106, [], 1500).then((p: number[]) => {
        if (OppoLiveCache.onBattery !== null) { OppoLiveCache.onBattery(p); }
      }).catch(() => {});
      session.request(0x010C, [0x01, 0x01], 1500).then((p: number[]) => {
        if (OppoLiveCache.onAnc !== null) { OppoLiveCache.onAnc(p); }
      }).catch(() => {});
      OppoLiveCache.reconnectDelay = 3000;
      OppoLiveCache.logger.onLine('✓ OPPO 自动重连成功，实时刷新已恢复');
    } catch (err) {
      session.close();
      OppoLiveCache.reconnectDelay = Math.min(12000, OppoLiveCache.reconnectDelay * 2);
      OppoLiveCache.scheduleAutoReconnect();
    } finally {
      OppoLiveCache.rebooting = false;
    }
  }

  /** 仅应用退出或用户主动关闭实时同步时调用 */
  static closeAll(): void {
    OppoLiveCache.suppressReconnect = true;
    OppoLiveCache.stopAutoReconnect();
    OppoLiveCache.stopLiveRefresh();
    OppoLiveCache.attachPush(null);
    if (OppoLiveCache.session !== null) {
      OppoLiveCache.session.close();
      OppoLiveCache.session = null;
    }
    OppoLiveCache.onBattery = null;
    OppoLiveCache.onAnc = null;
    OppoLiveCache.snapshot.connected = false;
  }
}
