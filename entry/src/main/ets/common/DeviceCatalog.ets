/**
 * 耳机型号目录与品牌识别
 * 覆盖 OPPO / 一加 / realme / DIZO（HeyMelody / OPOv1 RFCOMM 协议族）
 * 以及水月雨 MOONDROP（GAIA over BLE 协议族）
 *
 * 型号名与 productId 参考：QuickBuds、OppoPodsManager、Air5pro 耳机助手、EncoDeck 公开型号表
 */

export type DeviceBrand = 'oppo' | 'moondrop';

export interface EarbudDevice {
  id: string;
  name: string;
  brand: DeviceBrand;
  productId?: string;
  color?: number;              // 0x010B 读数，用于官方素材配色
  imagePath?: string;          // 用户自定义产品图（最高优先级）
  officialImagePath?: string;  // 官方素材自动获取后的本地缓存
}

/** 产品图优先级：自定义 > 官方缓存 > 内置资源 */
export function deviceImageOf(dev: EarbudDevice): string {
  if (dev.imagePath !== undefined && dev.imagePath !== '') {
    return dev.imagePath;
  }
  if (dev.officialImagePath !== undefined && dev.officialImagePath !== '') {
    return dev.officialImagePath;
  }
  return '';
}

/** OPPO / 一加 / realme / DIZO 型号白名单（大小写不敏感匹配） */
export const OPPO_MODEL_NAMES: string[] = [
  // OPPO Enco 系列
  'OPPO Enco X', 'OPPO Enco X2', 'OPPO Enco X3', 'OPPO Enco X3i', 'OPPO Enco X3s', 'OPPO Enco X4',
  'OPPO Enco Free', 'OPPO Enco Free2', 'OPPO Enco Free2i', 'OPPO Enco Free3', 'OPPO Enco Free4',
  'OPPO Enco Air', 'OPPO Enco Air2', 'OPPO Enco Air2 Pro', 'OPPO Enco Air2i', 'OPPO Enco Air3',
  'OPPO Enco Air3 Pro', 'OPPO Enco Air3i', 'OPPO Enco Air4', 'OPPO Enco Air4 Pro', 'OPPO Enco Air4s',
  'OPPO Enco Air5', 'OPPO Enco Air5 Pro',
  'OPPO Enco Buds', 'OPPO Enco Buds2', 'OPPO Enco Buds2 Pro', 'OPPO Enco Buds3',
  'OPPO Enco Buds3 Pro', 'OPPO Enco Buds3 Pro+', 'OPPO Enco W11', 'OPPO Enco W31',
  'OPPO Enco W51', 'OPPO Enco M31', 'OPPO Enco R', 'OPPO Enco R2', 'OPPO Enco R3',
  'OPPO Enco R3 Pro', 'OPPO Enco R4', 'OPPO Enco R5', 'OPPO Enco Clip', 'OPPO Enco Clip2',
  'OPPO Enco Bohr', 'OPPO Enco ohm', 'OPPO Enco ohm DO', 'OPPO Enco ohm EX',
  'OPPO Enco xiapu OF', 'OPPO Enco Master', 'OPPO Enco Air3 新声版', 'OPPO Enco Air4 新声版',
  'OPPO Enco Free4 丹拿版', 'OPPO Enco Air4 Pro 丹拿版',
  // OnePlus Buds / Nord
  'OnePlus Buds', 'OnePlus Buds Z', 'OnePlus Buds Z2', 'OnePlus Buds Pro', 'OnePlus Buds Pro 2',
  'OnePlus Buds Pro 3', 'OnePlus Buds Pro 4', 'OnePlus Buds 3', 'OnePlus Buds 3 Pro',
  'OnePlus Buds 4', 'OnePlus Buds Ace', 'OnePlus Buds Ace 2', 'OnePlus Buds Ace 3',
  'OnePlus Nord Buds', 'OnePlus Nord Buds 2', 'OnePlus Nord Buds 2r', 'OnePlus Nord Buds 3',
  'OnePlus Nord Buds 3 Pro', 'OnePlus Nord Buds 3r', 'OnePlus Nord Buds 4 Pro',
  'OnePlus Nord Buds CE', 'OnePlus Nord Buds CE 2', 'OnePlus Flow Buds',
  'OnePlus Buds Bohr', 'OnePlus Bullets Wireless Z2', 'OnePlus Bullets Wireless Z3',
  // realme Buds
  'realme Buds Air', 'realme Buds Air Neo', 'realme Buds Air 2', 'realme Buds Air 2 Neo',
  'realme Buds Air 3', 'realme Buds Air 3 Neo', 'realme Buds Air 3s', 'realme Buds Air 5',
  'realme Buds Air 5 Pro', 'realme Buds Air 6', 'realme Buds Air 6 Pro', 'realme Buds Air 7',
  'realme Buds Air 7 Pro', 'realme Buds Air 8', 'realme Buds Air Pro',
  'realme Buds Q', 'realme Buds Q2', 'realme Buds Q2s', 'realme Buds T01', 'realme Buds T100',
  'realme Buds T110', 'realme Buds T200', 'realme Buds T200 Lite', 'realme Buds T200x',
  'realme Buds T300', 'realme Buds T310', 'realme Buds Wireless', 'realme Buds Wireless 2',
  'realme Buds Wireless 2 Neo', 'realme Buds Wireless 2S', 'realme Buds Wireless 3',
  'realme Buds Wireless 3 Neo', 'realme Buds Wireless 5 ANC', 'realme Buds Wireless 6 ANC',
  'realme Buds Classic', 'realme Buds Fast Charge', 'realme Cobble Speaker',
  // DIZO
  'DIZO Buds Z', 'DIZO Buds Z Power', 'DIZO GoPods', 'DIZO GoPods D', 'DIZO GoPods D Lite',
  'DIZO Wireless', 'DIZO Wireless Active', 'DIZO Wireless Pro', 'DIZO Star 100'
];

/** 水月雨型号名（GAIA over BLE 系列） */
export const MOONDROP_MODEL_NAMES: string[] = [
  'MOONDROP PILL', 'MOONDROP Space Travel', 'MOONDROP Chu II', 'MOONDROP KATO',
  'MOONDROP Blessing 3', 'MOONDROP Aria 2', 'MOONDROP Illusion', 'MOONDROP Journey',
  'MOONDROP May', 'MOONDROP Chroma', '水月雨 PILL', '水月雨 空间旅行'
];

/** 演示用模拟耳机（无真实硬件时体验扫描→连接→主页新增→详情页流程） */
export const DEMO_DEVICES: EarbudDevice[] = [
  { id: 'demo_oppo_x3', name: 'OPPO Enco X3', brand: 'oppo', productId: '069C10' },
  { id: 'demo_oneplus_buds4', name: 'OnePlus Buds 4', brand: 'oppo', productId: '075410' },
  { id: 'demo_moondrop_pill', name: 'MOONDROP PILL', brand: 'moondrop' }
];

/** 已知 productId → 型号名（十六进制，6 位大写） */
const PRODUCT_ID_NAMES: Map<string, string> = new Map<string, string>([
  ['067C10', 'OPPO Enco Air4 Pro'],
  ['062410', 'OPPO Enco Buds'],
  ['060C12', 'OPPO Enco Buds2'],
  ['064414', 'OnePlus Nord Buds 3 Pro'],
  ['075410', 'OnePlus Buds 4']
]);

/** 品牌关键字（用于快速分类，避免误匹配三星/索尼 Buds） */
const OPPO_KEYS: string[] = [
  'oppo', 'enco', 'oneplus', '一加', 'realme', '真我', 'dizo', 'heymelody', 'nord buds', 'bullets wireless'
];

/** 水月雨品牌/型号关键字 */
const MOONDROP_KEYS: string[] = [
  'moondrop', '水月雨', 'pill', 'gaia', 'space travel', 'chu ii', 'kato', 'blessing', 'aria 2'
];

function norm(name: string): string {
  return name.toLowerCase().replace(/[\s_-]+/g, '').trim();
}

/** 是否 OPPO / 一加 / realme / DIZO 系列耳机 */
export function isOppoFamily(name: string): boolean {
  if (name === '') {
    return false;
  }
  const lower: string = name.toLowerCase();
  for (const k of OPPO_KEYS) {
    if (lower.includes(k)) {
      return true;
    }
  }
  const n: string = norm(name);
  if (n === '') {
    return false; // 归一化后为空（纯符号/空白名）不能参与子串匹配，否则 includes('') 恒真
  }
  for (const m of OPPO_MODEL_NAMES) {
    const mn: string = norm(m);
    if (mn === '') {
      continue;
    }
    if (n.includes(mn) || mn.includes(n)) {
      return true;
    }
  }
  return false;
}

/** 是否水月雨耳机（GAIA over BLE） */
export function isMoondrop(name: string): boolean {
  if (name === '') {
    return false;
  }
  const lower: string = name.toLowerCase();
  for (const k of MOONDROP_KEYS) {
    if (lower.includes(k)) {
      return true;
    }
  }
  return false;
}

/** 默认只显示 OPPO 与水月雨；返回 '' 表示不支持 */
export function deviceBrand(name: string): DeviceBrand | '' {
  if (isOppoFamily(name)) {
    return 'oppo';
  }
  if (isMoondrop(name)) {
    return 'moondrop';
  }
  return '';
}

/** 把模糊的蓝牙名归一化到标准型号名；无匹配时返回原名 */
export function canonicalModelName(name: string): string {
  const n: string = norm(name);
  let best: string = '';
  for (const m of OPPO_MODEL_NAMES) {
    const mn: string = norm(m);
    if (n.includes(mn) && mn.length > best.length) {
      best = m;
    }
  }
  if (best !== '') {
    return best;
  }
  if (isMoondrop(name) && name.toLowerCase().includes('pill')) {
    return 'MOONDROP PILL';
  }
  return name.trim();
}

/** 通过 0x0103 读到的 productId 反查型号名 */
export function modelNameByProductId(productId: string): string {
  return PRODUCT_ID_NAMES.get(productId.toUpperCase().padStart(6, '0')) ?? '';
}

/** 主页默认设备（仅 OPPO 与水月雨） */
export function defaultHomeDevices(): EarbudDevice[] {
  return [
    { id: 'default_oppo', name: 'OPPO Enco Air4 Pro', brand: 'oppo' },
    { id: 'default_moondrop', name: '水月雨 PILL', brand: 'moondrop' }
  ];
}

/** 共享元素 ID：默认两张卡沿用旧 ID 以保持一镜到底动画 */
export function sharedIdOf(dev: EarbudDevice): string {
  if (dev.id === 'default_oppo') {
    return 'card_oppo';
  }
  if (dev.id === 'default_moondrop') {
    return 'card_moondrop';
  }
  let suffix: string = '';
  for (let i: number = 0; i < dev.id.length; i++) {
    const c: string = dev.id[i];
    if ((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')) {
      suffix += c;
    }
  }
  return 'card_' + dev.brand + '_' + suffix.substring(Math.max(0, suffix.length - 12));
}
