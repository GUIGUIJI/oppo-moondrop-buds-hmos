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

/** 桌面卡片桥接：发现所有桌面卡片 formId，把应用级实时电量推送到桌面 */
export class WidgetBridge {
  private static formIds: string[] = [];
  private static lastData: WidgetBatteryData = {
    left: '--', right: '--', caseVal: '--',
    deviceName: '未连接设备', statusText: '点击连接读取', connected: false, brand: ''
  };
  private static loaded: boolean = false;
  private static launching: boolean = false;
  private static appContext: common.Context | null = null;
  private static lastDiscoveredAt: number = 0;
  private static lastQueryFailedAt: number = 0;
  private static lastPushLogAt: number = 0;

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
    } catch (e) {}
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

  /** 数据有变化才推送，避免频繁 IPC；每次发现桌面卡片列表，兼容后装/覆盖安装 */
  static async updateAll(ctx: common.Context, data: WidgetBatteryData): Promise<void> {
    const prev = WidgetBridge.lastData;
    if (prev.left === data.left && prev.right === data.right && prev.caseVal === data.caseVal &&
        prev.deviceName === data.deviceName && prev.statusText === data.statusText &&
        prev.connected === data.connected && prev.brand === data.brand) {
      return;
    }
    WidgetBridge.lastData = data;
    const now: number = Date.now();
    if (WidgetBridge.formIds.length === 0 || now - WidgetBridge.lastDiscoveredAt > 15000) {
      WidgetBridge.formIds = await WidgetBridge.discoverFormIds(ctx);
      WidgetBridge.lastDiscoveredAt = now;
    }
    if (WidgetBridge.formIds.length === 0) { return; }
    const obj: Record<string, Object> = {
      'left': data.left,
      'right': data.right,
      'caseVal': data.caseVal,
      'deviceName': data.deviceName,
      'statusText': data.statusText,
      'connected': data.connected ? 'true' : 'false',
      'brand': data.brand
    };
    const binding = formBindingData.createFormBindingData(obj);
    let pushed: boolean = false;
    for (const id of WidgetBridge.formIds) {
      try {
        await formProvider.updateForm(id, binding);
        pushed = true;
      } catch (e) {
        appendAppLog('桌面卡片更新失败: ' + (e as Error).message);
      }
    }
    if (pushed && Date.now() - WidgetBridge.lastPushLogAt > 30000) {
      WidgetBridge.lastPushLogAt = Date.now();
      appendAppLog('桌面卡片已推送: ' + data.deviceName + ' ' + data.left + '/' + data.right + '/' + data.caseVal +
        '（formId ' + WidgetBridge.formIds.length + ' 个）');
    }
  }
}
