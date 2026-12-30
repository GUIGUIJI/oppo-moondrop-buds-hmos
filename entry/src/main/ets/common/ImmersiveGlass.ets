import { uiMaterial, TextModifier } from '@kit.ArkUI';

// ============================================================
// 沉浸光感档位：0=关闭 1=轻 2=中 3=强（PersistentStorage 持久化）
// ============================================================
export const GLASS_LEVEL: number = 3;
/** 统一材质厚度：THIN 为官方推荐的底部悬浮栏/搜索框样式，通透与折射扭曲兼顾（ULTRA_THIN 折射最弱） */
export const GLASS_STYLE: uiMaterial.ImmersiveStyle = uiMaterial.ImmersiveStyle.THIN;

PersistentStorage.persistProp('glass_level', GLASS_LEVEL);
// 光感档位已取消：强制覆盖旧版本持久化的 0~2 档，全应用固定最高档
AppStorage.setOrCreate('glass_level', GLASS_LEVEL);
PersistentStorage.persistProp('dark_theme', true);
PersistentStorage.persistProp('wallpaper_is_light', true);
PersistentStorage.persistProp('wallpaper_top_is_light', false);

/** 玻璃叠色（22%~35% 透明，壁纸和毛玻璃自然透出；光感关闭时用高不透明度兜底） */
export function themeCardBg(dark: boolean, _level: number): string {
  // 固定最高通透档：深色 17% 墨蓝 / 浅色 18% 白
  return dark ? '#2B121620' : '#2EFFFFFF';
}

/** 玻璃内嵌小行底色（低 alpha 不挡模糊） */
export function glassInsetBg(dark: boolean): string {
  return dark ? '#1AFFFFFF' : '#14000000';
}

/** 直接压在壁纸/页面底色上的主文字颜色 */
export function onBgMainColor(hasWallpaper: boolean, wallpaperIsLight: boolean, dark: boolean): string {
  if (hasWallpaper) { return wallpaperIsLight ? '#1A1A1A' : '#FFFFFF'; }
  return dark ? '#FFFFFF' : '#1A1A1A';
}

/** 直接压在壁纸/页面底色上的副文字颜色 */
export function onBgSubColor(hasWallpaper: boolean, wallpaperIsLight: boolean, dark: boolean): string {
  if (hasWallpaper) { return wallpaperIsLight ? '#4A4E55' : '#D5DAE3'; }
  return dark ? '#C8CDD6' : '#5A5E66';
}

/** 最高通透档的卡片视觉参数（档位已取消，仅保留一份） */
export interface GlassLevelConfig {
  blurRadius: number;       // 无壁纸时的背景模糊半径
  gradStart: string;        // 135° 高光渐变起点
  gradEnd: string;          // 135° 高光渐变终点
  borderWidth: number;      // 卡片描边宽度
  borderColor: string;      // 无壁纸时的描边色
  shadowRadius: number;     // 投影半径
  shadowColor: string;      // 投影颜色
}

/** 全局档位配置：始终返回最高通透档 */
export class GlassConfig {
  private static readonly CARD: GlassLevelConfig = {
    blurRadius: 16,
    gradStart: '#1FFFFFFF',
    gradEnd: '#00FFFFFF',
    borderWidth: 1,
    borderColor: '#2BFFFFFF',
    shadowRadius: 26,
    shadowColor: '#26000000'
  };

  static get(_level: number): GlassLevelConfig {
    return GlassConfig.CARD;
  }
}

// ============================================================
// 光感开关：轨道清晰 + 滑块高光阴影
// ============================================================
@Component
export struct GlassToggle {
  @StorageLink('glass_level') glassLevel: number = GLASS_LEVEL;
  @Prop isOn: boolean = false;
  @Prop enabled2: boolean = true;
  onChange2: (value: boolean) => void = () => {};

  build() {
    Toggle({ type: ToggleType.Switch, isOn: this.isOn })
      .selectedColor('#CC2E7CF6')
      .switchStyle({ pointColor: Color.White, unselectedColor: '#668E8E93' })
      .shadow({ radius: 8, color: this.isOn ? '#442E7CF6' : '#22000000', offsetY: 2 })
      .enabled(this.enabled2)
      .opacity(disabledOpacity(this.enabled2))
      .onChange((v: boolean) => { this.onChange2(v); })
  }
}

/** 官方沉浸光感材质（仅限托管区域使用）：Navigation 标题栏与横向 Tabs 底部 TabBar */
function officialNavMaterial(_level: number): uiMaterial.Material {
  // 校验机型支持已按需求移除：统一 GLASS_STYLE（THIN），材质底色全透明，光效/形变/阴影全开
  const opts: uiMaterial.ImmersiveOptions = {
    style: GLASS_STYLE,
    interactive: true,
    colorInvert: false,
    applyShadow: true,
    lightEffect: {}
  };
  return new uiMaterial.ImmersiveMaterial(opts);
}

/** 卡片表面色：默认主题保持干净不加厚遮罩；自定义壁纸按明暗自动叠足够 scrim 保证文字对比 */
export function cardSurfaceBg(dark: boolean, level: number,
  hasWallpaper: boolean, _wallpaperIsLight: boolean): string {
  if (!hasWallpaper) {
    // 默认纯色主题：保持干净表面色，不加厚重遮罩
    return themeCardBg(dark, level);
  }
  // 最高通透档：壁纸模式下只铺 18% 墨蓝薄纱，主要靠模糊与边框维持可读
  return '#2E121620';
}

/** 卡片高斯模糊半径：内容区不在官方托管范围，降级近似用更强模糊（30~34vp） */
export function cardGlassBlur(level: number, hasWallpaper: boolean): number {
  if (!hasWallpaper) { return GlassConfig.get(level).blurRadius; }
  return [20, 26, 30, 34][Math.max(0, Math.min(3, Math.round(level)))];
}

/** 卡片边缘高光：壁纸模式取柔和 1vp 内描边，形成玻璃边缘光感而不冲淡文字 */
export function cardGlassBorder(level: number, hasWallpaper: boolean): string {
  return hasWallpaper ? '#59FFFFFF' : GlassConfig.get(level).borderColor;
}

/** 卡片渐变高光：壁纸模式仅保留极轻左上高光，避免把深色玻璃洗白 */
export function cardGlassGradient(level: number, hasWallpaper: boolean): Array<[ResourceColor, number]> {
  if (!hasWallpaper) {
    return [[GlassConfig.get(level).gradStart, 0], [GlassConfig.get(level).gradEnd, 1]];
  }
  return [['#1FFFFFFF', 0], ['#00FFFFFF', 1]];
}

/** 标题栏文字色：壁纸模式按顶部明暗反色，默认主题按深浅色反色 */
export function navTitleColor(hasWallpaper: boolean, wallpaperTopIsLight: boolean, dark: boolean): ResourceColor {
  if (hasWallpaper) { return wallpaperTopIsLight ? '#1A1A1A' : '#FFFFFF'; }
  return dark ? '#FFFFFF' : '#1A1A1A';
}

/** 官方标题栏主标题颜色修饰器（保证星空/雪山壁纸下标题高对比） */
export class NavTitleColorModifier extends TextModifier {
  private titleColorValue: ResourceColor;

  constructor(color: ResourceColor) {
    super();
    this.titleColorValue = color;
  }

  applyNormalAttribute(instance: TextAttribute): void {
    instance.fontColor(this.titleColorValue);
  }
}

/** 官方 Navigation 标题栏选项：托管区域内挂 ImmersiveMaterial，不与手动 backgroundColor/模糊混用 */
export function buildOfficialNavTitleOptions(level: number, dark: boolean,
  hasWallpaper: boolean = false, wallpaperTopIsLight: boolean = false): NavigationTitleOptions {
  const titleModifier = new NavTitleColorModifier(navTitleColor(hasWallpaper, wallpaperTopIsLight, dark));
  try {
    // STACK：标题栏悬浮，滚动内容从栏下经过，官方材质才有东西可模糊
    const opts: NavigationTitleOptions = {
      barStyle: BarStyle.STACK,
      systemMaterial: officialNavMaterial(level),
      mainTitleModifier: titleModifier
    };
    return opts;
  } catch (e) {
    // 极端兜底：材质构造失败时才退透明底 + 细模糊
    const fallback: NavigationTitleOptions = {
      barStyle: BarStyle.STACK,
      backgroundColor: Color.Transparent,
      backgroundBlurStyle: BlurStyle.Thin,
      mainTitleModifier: titleModifier
    };
    return fallback;
  }
}

/** 标题栏下方内容需要留出的顶部偏移（标题栏 56 + 8 间距） */
export const TOP_BAR_SPACING: number = 64;

/** 禁用态统一透明度：保留形状与轨道可辨，不再压到几乎看不见 */
export function disabledOpacity(enabled: boolean): number {
  return enabled ? 1.0 : 0.62;
}

/** 连接状态语义色：已连接绿、未连接次级灰（蓝色留给可点击操作） */
export function connectionStatusColor(connected: boolean, dark: boolean): string {
  if (connected) { return '#30C95B'; }
  return dark ? '#9AA3B2' : '#6B7280';
}

/** 顶部渐变遮罩基色：浅色壁纸用白，其余用深色，默认主题跟随明暗 */
export function topFadeScrim(dark: boolean, hasWallpaper: boolean, wallpaperTopIsLight: boolean): string {
  if (hasWallpaper) { return wallpaperTopIsLight ? '#F5F7FB' : '#0B0D14'; }
  return dark ? '#0B0D14' : '#EFF3FF';
}

/** 顶部渐变三停靠点：顶实 -> 半透 -> 全透 */
export function topFadeColors(scrim: string): Array<[ResourceColor, number]> {
  return [[scrim + 'E6', 0], [scrim + '80', 0.55], [scrim + '00', 1]];
}

/** 滚动距离到遮罩不透明度：0 处全透，滚过 96vp 到上限；官方材质生效时只轻叠一层 */
export function topFadeOpacity(offsetY: number, _level: number): number {
  const t: number = Math.max(0, Math.min(1, offsetY / 96));
  const max: number = 0.35;
  return t * max;
}

/** 顶部渐变遮罩：压在标题栏区域之上，不拦截手势 */
@Component
export struct ImmersiveTopFade {
  @Prop topHeight: number = 100;
  @Prop scrim: string = '#0B0D14';
  @Prop ratio: number = 0;

  build() {
    Column()
      .width('100%')
      .height(this.topHeight)
      .linearGradient({ angle: 180, colors: topFadeColors(this.scrim) })
      .opacity(this.ratio)
      .hitTestBehavior(HitTestMode.None)
  }
}
