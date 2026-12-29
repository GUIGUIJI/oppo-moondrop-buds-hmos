import { DeviceBrand } from './DeviceCatalog';

/** 单个可选功能及其默认开关状态 */
export interface FeatureCapability {
  key: string;
  label: string;
  defaultOn: boolean;
  /** 协议探测是否确认支持（未确认时仍保留入口，用户可手动关闭） */
  confirmed?: boolean;
}

/**
 * 可控功能基线：所有可下发指令的功能默认显示且默认开启，
 * 避免连接或探测失败时整页功能入口消失；协议探测只做「已确认」标记，
 * 用户可在「功能开关」里按实际耳机支持情况逐项关闭并持久化。
 */
export function baselineOppoCapabilities(): FeatureCapability[] {
  return [
    { key: 'anc', label: '降噪与通透', defaultOn: true },
    { key: 'ancLevel', label: '降噪档位调节', defaultOn: true },
    { key: 'eq', label: 'Enco Master 调音', defaultOn: true },
    { key: 'gameMode', label: '游戏模式', defaultOn: true },
    { key: 'deviceInfo', label: '设备信息与电量刷新', defaultOn: true },
    { key: 'realtimeSync', label: '实时同步（推送）', defaultOn: true },
    { key: 'wearDetect', label: '佩戴检测（协议探测）', defaultOn: true },
    { key: 'touchControl', label: '耳机操控（协议探测）', defaultOn: true },
    { key: 'dualDevice', label: '双设备连接（协议探测）', defaultOn: true }
  ];
}

export function baselineMoondropCapabilities(): FeatureCapability[] {
  return [
    { key: 'gain', label: '增益效果', defaultOn: true },
    { key: 'eq', label: '调音预设', defaultOn: true },
    { key: 'promptTone', label: '提示音', defaultOn: true },
    { key: 'dualDevice', label: '双设备连接', defaultOn: true },
    { key: 'anc', label: '降噪与通透', defaultOn: true },
    { key: 'codec', label: '编解码开关（LDAC/LC3/LHDC）', defaultOn: true },
    { key: 'spatialAudio', label: '空间音频与头部追踪', defaultOn: true },
    { key: 'led', label: '指示灯', defaultOn: true },
    { key: 'dynamicBass', label: '动态低音', defaultOn: true },
    { key: 'wearDetect', label: '佩戴检测', defaultOn: true },
    { key: 'channelSwap', label: '左右声道反转', defaultOn: true },
    { key: 'deviceInfo', label: '设备信息', defaultOn: true },
    { key: 'powerOff', label: '一键关机', defaultOn: true }
  ];
}

/**
 * OPPO / 一加 / realme / DIZO 系列可选能力。
 * 只按型号名推断高置信能力；未识别的新增型号默认全部关闭，
 * 由用户在「功能开关」里按耳机真实支持情况逐项打开，绝不照搬 Enco Air4 Pro。
 */
export function oppoCapabilities(modelName: string): FeatureCapability[] {
  const n: string = modelName.toLowerCase();
  const knownAnc: boolean = n.includes('anc') || n.includes('pro') || n.includes('enco x') ||
    n.includes('buds pro') || n.includes('air 5') || n.includes('air 4') ||
    n.includes('free 4') || n.includes('free 3') || n.includes('air 7');
  const knownEq: boolean = n.includes('enco master') || n.includes('enco x') || knownAnc;
  const knownGame: boolean = n.includes('buds') || n.includes('air') || n.includes('enco x');
  return [
    { key: 'anc', label: '降噪与通透', defaultOn: knownAnc },
    { key: 'ancLevel', label: '降噪档位调节', defaultOn: knownAnc },
    { key: 'eq', label: 'Enco Master 调音', defaultOn: knownEq },
    { key: 'gameMode', label: '游戏模式', defaultOn: knownGame },
    { key: 'spatialAudio', label: '空间音频', defaultOn: n.includes('enco x') }
  ];
}

/** 水月雨 GAIA 系列可选能力；仅 PILL/空间旅行默认开启已验证功能，其余型号由用户逐项开关 */
export function moondropCapabilities(modelName: string): FeatureCapability[] {
  const n: string = modelName.toLowerCase();
  const isPill: boolean = n.includes('pill') || n.includes('空间旅行');
  return [
    { key: 'gain', label: '增益效果', defaultOn: isPill },
    { key: 'eq', label: '调音预设', defaultOn: isPill },
    { key: 'promptTone', label: '提示音', defaultOn: isPill },
    { key: 'dualDevice', label: '双设备连接', defaultOn: isPill },
    { key: 'touch', label: '触控操作', defaultOn: false },
    { key: 'sti', label: 'STI 语音增强', defaultOn: false },
    { key: 'dsp', label: 'DSP 参数', defaultOn: false }
  ];
}

export function capabilitiesOf(brand: DeviceBrand, modelName: string): FeatureCapability[] {
  return brand === 'moondrop' ? moondropCapabilities(modelName) : oppoCapabilities(modelName);
}
