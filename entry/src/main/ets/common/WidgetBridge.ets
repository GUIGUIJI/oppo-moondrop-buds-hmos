import { formBindingData, formProvider } from '@kit.FormKit';
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { appendAppLog } from './AppLog';

/** 桌面服务卡片数据快照 */
export interface WidgetBatteryData {
  left: string;
  right: string;
  caseVal: string;
  deviceName: string;
  statusText: string;
  connected: boolean;
  brand: string;
}

const STORE_NAME: string = 'widget_store';
const KEY_FORM_IDS: string = 'form_ids';
const KEY_SNAPSHOT: string = 'snapshot';
const KEY_TEXT_COLOR_PREFIX: string = 'text_color_';

/** 桌面卡片桥接：发现所有桌面卡片 formId，把应用级实时电量推送到桌面 */
export class WidgetBridge {
  private static formIds: string[] = [];
  private static lastData: WidgetBatteryData = {
    left: '--', right: '--', caseVal: '--',
    deviceName: '未连接设备', statusText: '点击连接读取', connected: false, brand: ''
  };
  /** 正在推送时到达的最新数据：本轮结束后补推，保证不会旧数据后到覆盖新数据 */
  private static pendingData: WidgetBatteryData | null = null;
  private static pushing: boolean = false;
  private static loaded: boolean = false;
  private static launching: boolean = false;
  private static appContext: common.Context | null = null;
  private static lastDiscoveredAt: number = 0;
  private static lastQueryFailedAt: number = 0;
  private static lastPushLogAt: number = 0;
  /** 光感卡片：桌面宿主按卡片背后壁纸明暗下发的反色文字色，按 formId 缓存 */
  private static hostTextColors: Record<string, string> = {};

  static setHostTextColor(ctx: common.Context, formId: string, color: string): void {
    if (formId === '' || color === '') { return; }
    WidgetBridge.hostTextColors[formId] = color;
    try {
      const store = preferences.getPreferencesSync(ctx, { name: STORE_NAME });
      store.putSync(KEY_TEXT_COLOR_PREFIX + formId, color);
      store.flushSync();
    } catch (e) { /* 有意忽略 */ }
  }

  /** 先读本进程缓存，再读持久化值（UI 进程与卡片扩展进程不共享内存） */
  static hostTextColorOf(ctx: common.Context, formId: string): string {
    const c: string | undefined = WidgetBridge.hostTextColors[formId];
    if (c !== undefined && c !== '') { return c; }
    try {
      const store = preferences.getPreferencesSync(ctx, { name: STORE_NAME });
      const saved: string = store.getSync(KEY_TEXT_COLOR_PREFIX + formId, '') as string;
      if (saved !== '') {
        WidgetBridge.hostTextColors[formId] = saved;
        return saved;
      }
    } catch (e) { /* 有意忽略 */ }
    return '';
  }

  private static same(a: WidgetBatteryData, b: WidgetBatteryData): boolean {
    return a.left === b.left && a.right === b.right && a.caseVal === b.caseVal &&
      a.deviceName === b.deviceName && a.statusText === b.statusText &&
      a.connected === b.connected && a.brand === b.brand;
  }

  private static saveSnapshot(ctx: common.Context, data: WidgetBatteryData): void {
    try {
      const store = preferences.getPreferencesSync(ctx, { name: STORE_NAME });
      store.putSync(KEY_SNAPSHOT, JSON.stringify(data));
      store.flushSync();
    } catch (e) { /* 有意忽略 */ }
  }

  /** 卡片扩展进程 onAddForm / onUpdateForm 同步读取最近一次真实电量，避免用内存默认值把卡片刷成未连接 */
  static readSnapshotSync(ctx: common.Context): WidgetBatteryData {
    try {
      const store = preferences.getPreferencesSync(ctx, { name: STORE_NAME });
      const raw: string = store.getSync(KEY_SNAPSHOT, '') as string;
      if (raw !== '') {
        const p = JSON.parse(raw) as WidgetBatteryData;
        if (p !== null && p !== undefined && typeof p.left === 'string' && typeof p.deviceName === 'string') {
          return p;
        }
      }
    } catch (e) { /* 有意忽略 */ }
    return WidgetBridge.lastData;
  }

  static setAppContext(ctx: common.Context): void {
    WidgetBridge.appContext = ctx;
  }

  static defaultData(): WidgetBatteryData {
    return WidgetBridge.lastData;
  }

  /** 由 BLE/SPP 实时状态回调直接推送，应用退到桌面也能更新卡片，不依赖主页定时器 */
  static async pushLive(left: string, right: string, caseVal: string,
    deviceName: string, brand: string, connected: boolean): Promise<void> {
    if (WidgetBridge.appContext === null) { return; }
    const data: WidgetBatteryData = {
      left: left,
      right: right,
      caseVal: caseVal,
      deviceName: deviceName,
      statusText: connected ? '已连接 · 实时刷新' : '点击连接读取',
      connected: connected,
      brand: brand
    };
    await WidgetBridge.updateAll(WidgetBridge.appContext, data);
  }

  static markWidgetLaunch(): void {
    WidgetBridge.launching = true;
  }

  static consumeWidgetLaunch(): boolean {
    const v: boolean = WidgetBridge.launching;
    WidgetBridge.launching = false;
    return v;
  }

  /** 由 EntryFormAbility 在 onAddForm / onRemoveForm 中维护 */
  static async addFormId(ctx: common.Context, formId: string): Promise<void> {
    const ids: string[] = await WidgetBridge.readIds(ctx);
    if (ids.indexOf(formId) < 0) { ids.push(formId); }
    await WidgetBridge.writeIds(ctx, ids);
    WidgetBridge.formIds = ids;
    WidgetBridge.loaded = true;
  }

  static async removeFormId(ctx: common.Context, formId: string): Promise<void> {
    const ids: string[] = await WidgetBridge.readIds(ctx);
    const next: string[] = ids.filter((id: string) => id !== formId);
    await WidgetBridge.writeIds(ctx, next);
    WidgetBridge.formIds = next;
    WidgetBridge.loaded = true;
  }

  private static async readIds(ctx: common.Context): Promise<string[]> {
    try {
      const store = await preferences.getPreferences(ctx, STORE_NAME);
      const raw = await store.get(KEY_FORM_IDS, '[]') as string;
      return JSON.parse(raw) as string[];
    } catch (e) {
      return [];
    }
  }

  private static async writeIds(ctx: common.Context, ids: string[]): Promise<void> {
    try {
      const store = await preferences.getPreferences(ctx, STORE_NAME);
      await store.put(KEY_FORM_IDS, JSON.stringify(ids));
      await store.flush();
    } catch (e) { /* 有意忽略 */ }
  }

  /** 合并 preferences 中的 formId 与系统运行列表（系统接口不可用时降级本地记录） */
  private static async discoverFormIds(ctx: common.Context): Promise<string[]> {
    const ids: string[] = await WidgetBridge.readIds(ctx);
    const now: number = Date.now();
    // 部分机型 getPublishedRunningFormInfos 返回 16500100，失败时 60 秒才重试一次避免刷屏
    if (now - WidgetBridge.lastQueryFailedAt > 60000) {
      try {
        const running = await formProvider.getPublishedRunningFormInfos();
        for (const info of running) {
          if (info.formId !== '' && ids.indexOf(info.formId) < 0) { ids.push(info.formId); }
        }
      } catch (e) {
        WidgetBridge.lastQueryFailedAt = now;
        appendAppLog('桌面卡片列表查询不可用，改用本地 formId（' + ids.length + ' 个）');
      }
    }
    for (const id of WidgetBridge.formIds) {
      if (id !== '' && ids.indexOf(id) < 0) { ids.push(id); }
    }
    WidgetBridge.formIds = ids;
    WidgetBridge.loaded = true;
    return ids;
  }

  /** 数据有变化才推送，避免频繁 IPC；串行化推送并合并最新数据，杜绝并发竞态旧值覆盖新值 */
  static async updateAll(ctx: common.Context, data: WidgetBatteryData): Promise<void> {
    if (WidgetBridge.pushing) {
      const latest: WidgetBatteryData = WidgetBridge.pendingData !== null ? WidgetBridge.pendingData : WidgetBridge.lastData;
      if (!WidgetBridge.same(latest, data)) {
        WidgetBridge.pendingData = data;
      }
      return;
    }
    WidgetBridge.pushing = true;
    let next: WidgetBatteryData | null = data;
    try {
      while (next !== null) {
        if (!WidgetBridge.same(WidgetBridge.lastData, next)) {
          await WidgetBridge.pushOne(ctx, next);
        }
        next = WidgetBridge.pendingData;
        WidgetBridge.pendingData = null;
      }
    } finally {
      WidgetBridge.pushing = false;
    }
    // 退出临界区瞬间又到的新数据，继续补推
    const rest: WidgetBatteryData | null = WidgetBridge.pendingData;
    if (rest !== null) {
      WidgetBridge.pendingData = null;
      if (!WidgetBridge.same(WidgetBridge.lastData, rest)) {
        await WidgetBridge.updateAll(ctx, rest);
      }
    }
  }

  private static async pushOne(ctx: common.Context, data: WidgetBatteryData): Promise<void> {
    const now: number = Date.now();
    if (WidgetBridge.formIds.length === 0 || now - WidgetBridge.lastDiscoveredAt > 15000) {
      WidgetBridge.formIds = await WidgetBridge.discoverFormIds(ctx);
      WidgetBridge.lastDiscoveredAt = now;
    }
    // 列表暂不可得：不记 lastData，留给下一次定时器重试，避免「已连接但永远不再推送」
    if (WidgetBridge.formIds.length === 0) { return; }
    let pushedCount: number = 0;
    for (const id of WidgetBridge.formIds) {
      try {
        // 每张卡片单独带 textColor：光感卡片据此反色；UI 进程没有扩展进程内存，改为读持久化值
        const textColor: string = WidgetBridge.hostTextColorOf(ctx, id);
        const obj: Record<string, Object> = {
          'left': data.left,
          'right': data.right,
          'caseVal': data.caseVal,
          'deviceName': data.deviceName,
          'statusText': data.statusText,
          'connected': data.connected ? 'true' : 'false',
          'brand': data.brand,
          'textColor': textColor
        };
        await formProvider.updateForm(id, formBindingData.createFormBindingData(obj));
        pushedCount++;
      } catch (e) {
        appendAppLog('桌面卡片更新失败: ' + (e as Error).message);
      }
    }
    if (pushedCount === 0) {
      // 全部失败：强制下次重新发现 formId 并重试
      WidgetBridge.formIds = [];
      WidgetBridge.lastDiscoveredAt = 0;
      return;
    }
    WidgetBridge.lastData = data;
    WidgetBridge.saveSnapshot(ctx, data);
    if (Date.now() - WidgetBridge.lastPushLogAt > 30000) {
      WidgetBridge.lastPushLogAt = Date.now();
      appendAppLog('桌面卡片已推送: ' + data.deviceName + ' ' + data.left + '/' + data.right + '/' + data.caseVal +
        '（formId ' + pushedCount + ' 个）');
    }
  }

}
