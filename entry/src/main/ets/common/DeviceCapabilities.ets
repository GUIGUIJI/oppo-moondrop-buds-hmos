import { DeviceBrand } from './DeviceCatalog';

/** 单个可选功能及其默认开关状态 */
export interface FeatureCapability {
  key: string;
  label: string;
  defaultOn: boolean;
  /** 协议探测是否确认支持（未确认时仍保留入口，用户可手动关闭） */
  confirmed?: boolean;
}

/** 型号名归一化：小写、去空格与连字符，兼容 "Enco Air4 Pro" / "Enco Air 4 Pro" 两种写法 */
function slug(modelName: string): string {
  return modelName.toLowerCase().replace(/[\s\-_]+/g, '');
}

/**
 * OPPO / 一加 / realme / DIZO 型号能力推断。
 * 原则：只对公开资料明确支持的系列默认开启；拿不准的一律默认关闭，
 * 用户在「功能开关」里可随时手动打开，避免老型号（如 Enco X / Enco Air）一上来就暴露不支持的指令。
 */
export interface OppoModelTraits {
  anc: boolean;
  ancLevel: boolean;
  eq: boolean;
  game: boolean;
  wear: boolean;
  touch: boolean;
  dual: boolean;
}

export function oppoModelTraits(modelName: string): OppoModelTraits {
  const n: string = slug(modelName);
  const isPro: boolean = n.includes('pro');
  const isX: boolean = n.includes('encox');
  const isNeo: boolean = n.includes('neo');
  const isWirelessLike: boolean = n.includes('wireless') || n.includes('classic') || n.includes('cobble') ||
    n.includes('star100') || n.includes('speaker');
  // 明确带主动降噪：Pro 后缀全系、Enco X 全系、Enco W51、Enco Free2(非 2i)/Free3/Free4、
  // 一加 Buds 3/4、realme Air 2/3/5/6/7(非 Neo)、DIZO GoPods(非 D)
  const anc: boolean = !isWirelessLike && (
    isPro || isX || n.includes('w51') || n.includes('anc') ||
    (n.includes('encofree2') && !n.includes('free2i')) ||
    n.includes('encofree3') || n.includes('encofree4') ||
    n.includes('oneplusbuds3') || n.includes('oneplusbuds4') ||
    (!isNeo && (n.includes('realme') && (n.includes('air2') || n.includes('air3') ||
      n.includes('air5') || n.includes('air6') || n.includes('air7')))) ||
    (n.includes('dizogopods') && !n.includes('gopodsd'))
  );
  // 降噪档位细分（强/中/弱）只有 Pro / X 系列有
  const ancLevel: boolean = anc && (isPro || isX);
  // Enco Master 大师调音：Pro / X 系列与 Enco Master 型号
  const eq: boolean = !isWirelessLike && (isPro || isX || n.includes('encomaster'));
  // 游戏模式（低延迟）：几乎所有 TWS 都有，排除纯无线/有线系列
  const game: boolean = !isWirelessLike;
  // 以下三项依赖协议探测的扩展能力，只在 Pro / X / 新款 Free 上默认开
  const wear: boolean = anc && (isPro || isX || n.includes('encofree3') || n.includes('encofree4'));
  const touch: boolean = isPro || isX || n.includes('encofree');
  const dual: boolean = isPro || isX;
  return { anc: anc, ancLevel: ancLevel, eq: eq, game: game, wear: wear, touch: touch, dual: dual };
}

/**
 * OPPO 侧可控功能基线：按型号推断默认开关，入口始终保留，用户可在「功能开关」里覆盖并持久化。
 * 传入空型号（未知设备）时只默认开最保守的三项（设备信息、实时同步、游戏模式），其余默认关闭。
 */
export function baselineOppoCapabilities(modelName: string = ''): FeatureCapability[] {
  const known: boolean = modelName.trim() !== '';
  const t: OppoModelTraits = known ? oppoModelTraits(modelName) : {
    anc: false, ancLevel: false, eq: false, game: false, wear: false, touch: false, dual: false
  };
  return [
    { key: 'anc', label: '降噪与通透', defaultOn: t.anc },
    { key: 'ancLevel', label: '降噪档位调节', defaultOn: t.ancLevel },
    { key: 'eq', label: 'Enco Master 调音', defaultOn: t.eq },
    { key: 'gameMode', label: '游戏模式', defaultOn: t.game },
    { key: 'deviceInfo', label: '设备信息与电量刷新', defaultOn: true },
    { key: 'realtimeSync', label: '实时同步（推送）', defaultOn: true },
    { key: 'wearDetect', label: '佩戴检测（协议探测）', defaultOn: t.wear },
    { key: 'touchControl', label: '耳机操控（协议探测）', defaultOn: t.touch },
    { key: 'dualDevice', label: '双设备连接（协议探测）', defaultOn: t.dual }
  ];
}

/**
 * 水月雨 GAIA 系列基线：PILL 默认全开；Space Travel 默认开 ANC/EQ/提示音，其余关；
 * 其他型号（Chu II / KATO 等）保守只开设备信息与关机。
 */
export function baselineMoondropCapabilities(modelName: string = ''): FeatureCapability[] {
  const n: string = slug(modelName);
  const isPill: boolean = n.includes('pill') || n.includes('空间旅行');
  const isTravel: boolean = n.includes('spacetravel') || n.includes('空间旅行') || isPill;
  const isGaiaKnown: boolean = isPill || n.includes('spacetravel');
  const flags: Record<string, boolean> = {
    'gain': isPill,
    'eq': isPill || n.includes('spacetravel'),
    'promptTone': isPill || n.includes('spacetravel'),
    'dualDevice': isPill,
    'anc': isTravel,
    'codec': isPill,
    'spatialAudio': isPill,
    'led': isPill,
    'dynamicBass': isPill,
    'wearDetect': isGaiaKnown,
    'channelSwap': isPill,
    'deviceInfo': isGaiaKnown || modelName.trim() === '',
    'powerOff': isGaiaKnown
  };
  return [
    { key: 'gain', label: '增益效果', defaultOn: flags['gain'] },
    { key: 'eq', label: '调音预设', defaultOn: flags['eq'] },
    { key: 'promptTone', label: '提示音', defaultOn: flags['promptTone'] },
    { key: 'dualDevice', label: '双设备连接', defaultOn: flags['dualDevice'] },
    { key: 'anc', label: '降噪与通透', defaultOn: flags['anc'] },
    { key: 'codec', label: '编解码开关（LDAC/LC3/LHDC）', defaultOn: flags['codec'] },
    { key: 'spatialAudio', label: '空间音频与头部追踪', defaultOn: flags['spatialAudio'] },
    { key: 'led', label: '指示灯', defaultOn: flags['led'] },
    { key: 'dynamicBass', label: '动态低音', defaultOn: flags['dynamicBass'] },
    { key: 'wearDetect', label: '佩戴检测', defaultOn: flags['wearDetect'] },
    { key: 'channelSwap', label: '左右声道反转', defaultOn: flags['channelSwap'] },
    { key: 'deviceInfo', label: '设备信息', defaultOn: flags['deviceInfo'] },
    { key: 'powerOff', label: '一键关机', defaultOn: flags['powerOff'] }
  ];
}

/**
 * OPPO / 一加 / realme / DIZO 系列可选能力（保留给外部按型号查询，与基线同源）。
 */
export function oppoCapabilities(modelName: string): FeatureCapability[] {
  return baselineOppoCapabilities(modelName);
}

/** 水月雨 GAIA 系列可选能力（与基线同源）。 */
export function moondropCapabilities(modelName: string): FeatureCapability[] {
  return baselineMoondropCapabilities(modelName);
}

export function capabilitiesOf(brand: DeviceBrand, modelName: string): FeatureCapability[] {
  return brand === 'moondrop' ? moondropCapabilities(modelName) : oppoCapabilities(modelName);
}