import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { EarbudDevice, defaultHomeDevices } from './DeviceCatalog';

/**
 * 主页设备列表持久化
 * 默认只显示 OPPO 与水月雨；通过「查找设备」连接成功后，新增到主页列表
 */
const PREF_NAME: string = 'home_settings';
const DEVICES_KEY: string = 'home_devices';
/** 官方素材请求密钥（用户提供，本地保存，不随源码分发） */
const ARTWORK_KEY: string = 'oppo_artwork_key';

/** 读取主页设备列表（首次返回默认 OPPO + 水月雨） */
export async function loadHomeDevices(ctx: common.UIAbilityContext): Promise<EarbudDevice[]> {
  try {
    const pref = await preferences.getPreferences(ctx, PREF_NAME);
    const raw = await pref.get(DEVICES_KEY, '') as string;
    if (raw !== '') {
      const parsed: EarbudDevice[] = JSON.parse(raw) as EarbudDevice[];
      const valid: EarbudDevice[] = [];
      const defaults: EarbudDevice[] = defaultHomeDevices();
      for (const d of parsed) {
        if (d !== null && typeof d.id === 'string' && d.id !== '' &&
            typeof d.name === 'string' && d.name !== '' &&
            (d.brand === 'oppo' || d.brand === 'moondrop')) {
          valid.push(d);
        }
      }
      // 仅当该品牌尚无真实设备卡时才补默认占位卡，防止重复卡与废卡
      for (const def of defaults) {
        const hasReal: boolean = valid.some((d: EarbudDevice) =>
          d.brand === def.brand && d.id !== def.id);
        if (!hasReal && !valid.some((d: EarbudDevice) => d.id === def.id)) {
          valid.unshift(def);
        }
      }
      // 清理旧版本遗留：已有真实品牌卡时移除同品牌的默认占位卡
      const cleaned: EarbudDevice[] = valid.filter((d: EarbudDevice) =>
        !((d.id === 'default_moondrop' && valid.some((x: EarbudDevice) => x.brand === 'moondrop' && x.id !== 'default_moondrop')) ||
          (d.id === 'default_oppo' && valid.some((x: EarbudDevice) => x.brand === 'oppo' && x.id !== 'default_oppo'))));
      if (cleaned.length > 0) {
        if (cleaned.length !== valid.length) {
          await saveHomeDevices(ctx, cleaned);
        }
        return cleaned;
      }
    }
  } catch (err) {
    console.error('loadHomeDevices failed: ' + (err as BusinessError).message);
  }
  return defaultHomeDevices();
}

/** 保存主页设备列表 */
export async function saveHomeDevices(ctx: common.UIAbilityContext, list: EarbudDevice[]): Promise<void> {
  try {
    const pref = await preferences.getPreferences(ctx, PREF_NAME);
    await pref.put(DEVICES_KEY, JSON.stringify(list));
    await pref.flush();
  } catch (err) {
    console.error('saveHomeDevices failed: ' + (err as BusinessError).message);
  }
}

/** 连接成功后新增设备（按 id 去重，已存在则更新名称） */
export async function addHomeDevice(ctx: common.UIAbilityContext, dev: EarbudDevice): Promise<EarbudDevice[]> {
  const list: EarbudDevice[] = await loadHomeDevices(ctx);
  let exists: boolean = false;
  for (let i: number = 0; i < list.length; i++) {
    if (list[i].id === dev.id) {
      // 保留已设置的产品图与配色
      dev.imagePath = dev.imagePath ?? list[i].imagePath;
      dev.officialImagePath = dev.officialImagePath ?? list[i].officialImagePath;
      dev.color = dev.color ?? list[i].color;
      list[i] = dev;
      exists = true;
      break;
    }
  }
  if (!exists) {
    // 首次配对真实设备时，就地替换对应品牌的默认占位卡，避免多出一张重复卡、旧卡作废
    const placeholderId: string = dev.brand === 'moondrop' ? 'default_moondrop' :
      (dev.brand === 'oppo' ? 'default_oppo' : '');
    let replaced: boolean = false;
    if (placeholderId !== '') {
      for (let i: number = 0; i < list.length; i++) {
        if (list[i].id === placeholderId) {
          dev.imagePath = dev.imagePath ?? list[i].imagePath;
          dev.officialImagePath = dev.officialImagePath ?? list[i].officialImagePath;
          dev.color = dev.color ?? list[i].color;
          list[i] = dev;
          replaced = true;
          break;
        }
      }
    }
    if (!replaced) {
      list.push(dev);
    }
  }
  await saveHomeDevices(ctx, list);
  return list;
}

/** 删除已添加的设备（默认两张卡不可删除） */
export async function removeHomeDevice(ctx: common.UIAbilityContext, id: string): Promise<EarbudDevice[]> {
  if (id === 'default_oppo' || id === 'default_moondrop') {
    return loadHomeDevices(ctx);
  }
  const list: EarbudDevice[] = await loadHomeDevices(ctx);
  const next: EarbudDevice[] = list.filter((d: EarbudDevice) => d.id !== id);
  await saveHomeDevices(ctx, next);
  return next;
}

/** 更新单个设备的产品图（custom=用户自定义，official=官方自动获取） */
export async function updateDeviceImage(ctx: common.UIAbilityContext,
  devId: string, field: 'imagePath' | 'officialImagePath', path: string): Promise<EarbudDevice[]> {
  const list: EarbudDevice[] = await loadHomeDevices(ctx);
  for (let i: number = 0; i < list.length; i++) {
    if (list[i].id === devId) {
      if (field === 'imagePath') {
        list[i].imagePath = path;
      } else {
        list[i].officialImagePath = path;
      }
      break;
    }
  }
  await saveHomeDevices(ctx, list);
  return list;
}

/** 更新设备配色编号（0x010B） */
export async function updateDeviceColor(ctx: common.UIAbilityContext,
  devId: string, color: number): Promise<EarbudDevice[]> {
  const list: EarbudDevice[] = await loadHomeDevices(ctx);
  for (let i: number = 0; i < list.length; i++) {
    if (list[i].id === devId) {
      list[i].color = color;
      break;
    }
  }
  await saveHomeDevices(ctx, list);
  return list;
}

/** 读取用户本地配置的官方素材密钥（未配置返回空，源码不含密钥） */
export async function loadArtworkKey(ctx: common.UIAbilityContext): Promise<string> {
  try {
    const pref = await preferences.getPreferences(ctx, PREF_NAME);
    return await pref.get(ARTWORK_KEY, '') as string;
  } catch (err) {
    return '';
  }
}

/** 保存/清除官方素材密钥 */
export async function saveArtworkKey(ctx: common.UIAbilityContext, key: string): Promise<void> {
  try {
    const pref = await preferences.getPreferences(ctx, PREF_NAME);
    await pref.put(ARTWORK_KEY, key);
    await pref.flush();
  } catch (err) {
    console.error('saveArtworkKey failed: ' + (err as BusinessError).message);
  }
}

/** 恢复设备内置产品图（清除自定义与官方缓存） */
export async function clearDeviceImage(ctx: common.UIAbilityContext, devId: string): Promise<EarbudDevice[]> {
  const list: EarbudDevice[] = await loadHomeDevices(ctx);
  for (let i: number = 0; i < list.length; i++) {
    if (list[i].id === devId) {
      list[i].imagePath = '';
      list[i].officialImagePath = '';
      break;
    }
  }
  await saveHomeDevices(ctx, list);
  return list;
}
