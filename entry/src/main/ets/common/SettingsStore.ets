import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { FeatureCapability } from './DeviceCapabilities';

/**
 * 全局设置存储：AppStorage 内存态 + preferences 持久化。
 * 所有用户选项通过 @StorageLink('key') 绑定，设置后调用 save 持久化，
 * App 重启时 load 读回，实现"状态记忆"。
 */
const PREF_NAME: string = 'app_settings';

/** 记忆的蓝牙设备信息 */
export interface PairedDevice {
  id: string;
  name: string;
}

/** 只需记忆的用户设置项（设备实时状态不在此列） */
export const SETTING_KEYS: string[] = [
  'k_blurLevel', 'k_customTitle', 'k_darkTheme', 'k_wallpaper',
  'k_syncOn', 'k_gameOn', 'k_eqSelected', 'k_ancMode',
  'k_voiceOn', 'k_voiceVol', 'k_multiOn', 'k_multiTimeout',
  'k_gainLevel', 'k_eqPreset'
];

/** 应用启动时从 preferences 读回所有设置到 AppStorage */
export async function loadSettings(ctx: common.UIAbilityContext): Promise<void> {
  try {
    const pref = await preferences.getPreferences(ctx, PREF_NAME);
    for (const key of SETTING_KEYS) {
      const val = await pref.get(key, null);
      if (val !== null) {
        AppStorage.setOrCreate(key, val);
      }
    }
  } catch (err) {
    console.error('loadSettings failed: ' + (err as BusinessError).message);
  }
}

/** 保存单个设置项（AppStorage + preferences 双写） */
export async function saveSetting(ctx: common.UIAbilityContext, key: string, value: preferences.ValueType): Promise<void> {
  AppStorage.setOrCreate(key, value);
  try {
    const pref = await preferences.getPreferences(ctx, PREF_NAME);
    await pref.put(key, value);
    await pref.flush();
  } catch (err) {
    console.error('saveSetting failed: ' + (err as BusinessError).message);
  }
}

/** 记忆已连接的蓝牙设备（id + name），重启后可直接选择连接 */
export async function savePairedDevice(ctx: common.UIAbilityContext, id: string, name: string): Promise<void> {
  try {
    const pref = await preferences.getPreferences(ctx, PREF_NAME);
    await pref.put('k_pairedDeviceId', id);
    await pref.put('k_pairedDeviceName', name);
    await pref.flush();
    console.info('savePairedDevice: ' + name + ' | ' + id);
  } catch (err) {
    console.error('savePairedDevice failed: ' + (err as BusinessError).message);
  }
}

/** 按型号读取功能开关（首次使用该型号能力表的默认状态） */
export async function loadFeatureSwitches(ctx: common.UIAbilityContext, deviceId: string,
  caps: FeatureCapability[]): Promise<Record<string, boolean>> {
  const states: Record<string, boolean> = {};
  for (const c of caps) {
    states[c.key] = c.defaultOn;
  }
  try {
    const pref = await preferences.getPreferences(ctx, PREF_NAME);
    const raw = await pref.get('k_features_' + deviceId, '') as string;
    if (raw !== '') {
      const saved: Record<string, boolean> = JSON.parse(raw) as Record<string, boolean>;
      for (const c of caps) {
        if (typeof saved[c.key] === 'boolean') {
          states[c.key] = saved[c.key];
        }
      }
    }
  } catch (err) { /* 有意忽略 */ }
  return states;
}

/** 保存某个型号的功能开关 */
export async function saveFeatureSwitch(ctx: common.UIAbilityContext, deviceId: string,
  key: string, on: boolean): Promise<void> {
  try {
    const pref = await preferences.getPreferences(ctx, PREF_NAME);
    const raw = await pref.get('k_features_' + deviceId, '') as string;
    const states: Record<string, boolean> = raw !== '' ? JSON.parse(raw) as Record<string, boolean> : {};
    states[key] = on;
    await pref.put('k_features_' + deviceId, JSON.stringify(states));
    await pref.flush();
  } catch (err) { /* 有意忽略 */ }
}

/** 读取记忆的已连接设备，返回 { id, name } 或 null */
export async function loadPairedDevice(ctx: common.UIAbilityContext): Promise<PairedDevice | null> {
  try {
    const pref = await preferences.getPreferences(ctx, PREF_NAME);
    const id = await pref.get('k_pairedDeviceId', '') as string;
    const name = await pref.get('k_pairedDeviceName', '') as string;
    if (id !== '') {
      const dev: PairedDevice = { id: id, name: name };
      return dev;
    }
  } catch (err) {
    console.error('loadPairedDevice failed: ' + (err as BusinessError).message);
  }
  return null;
}
