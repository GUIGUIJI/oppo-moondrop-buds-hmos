import { uiMaterial, TextModifier } from '@kit.ArkUI';

// ============================================================
// 沉浸光感档位：0=关闭 1=轻 2=中 3=强（PersistentStorage 持久化）
// ============================================================
PersistentStorage.persistProp('glass_level', 2);
PersistentStorage.persistProp('dark_theme', true);
PersistentStorage.persistProp('wallpaper_is_light', true);
PersistentStorage.persistProp('wallpaper_top_is_light', false);

/** 正文卡片毛玻璃档位：对应光感 0~3（关闭/轻/中/强），保持通透不使用乳白 Thick */
export function glassBlurStyle(level: number): BlurStyle {
  return level >= 2 ? BlurStyle.Regular : BlurStyle.Thin;
}

/** 系统毛玻璃参数：colorMode 锁定玻璃亮暗色调，不随壁纸平均色跑偏 */
export function glassBlurOptions(dark: boolean): BackgroundBlurStyleOptions {
  return {
    colorMode: dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT,
    adaptiveColor: AdaptiveColor.DEFAULT
  };
}

/** 玻璃叠色（22%~35% 透明，壁纸和毛玻璃自然透出；光感关闭时用高不透明度兜底） */
export function themeCardBg(dark: boolean, level: number): string {
  if (level <= 0) { return dark ? '#E61A1E26' : '#F2FFFFFF'; }
  if (dark) {
    return level === 1 ? '#33141A24' : (level === 2 ? '#47121822' : '#59121822');
  }
  return level === 1 ? '#38FFFFFF' : (level === 2 ? '#40FFFFFF' : '#4DFFFFFF');
}

/** 玻璃边缘高光 */
export function themeCardBorder(dark: boolean): string {
  return dark ? '#38FFFFFF' : '#B8FFFFFF';
}

/** 玻璃内嵌小行底色（低 alpha 不挡模糊） */
export function glassInsetBg(dark: boolean): string {
  return dark ? '#24FFFFFF' : '#1A000000';
}

/** 卡片内副文字：深底浅灰 / 浅底深灰 */
export function pageSubColor(dark: boolean): string {
  return dark ? '#C8CDD6' : '#5A5E66';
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

/** 单档位完整视觉参数（透色优先，冷白极低 alpha） */
export interface GlassLevelConfig {
  style: uiMaterial.ImmersiveStyle;
  blurRadius: number;
  bgColor: string;          // 薄透底：极低 alpha 冷白，绝不乳白厚盖
  topLight: string;         // 左上镜面高光（小范围、快衰减）
  bottomShade: string;      // 右下冷色暗角（玻璃厚度）
  baseBorder: string;       // 低透明基础边框
  edgeLight: string;        // 顶/左高光细线
  shadowNear: string;       // 近距接触阴影
  shadowFar: string;        // 远距扩散阴影
  spotRadius: number;       // 跟手光斑半径
  spotCore: string;         // 光斑亮核
  spotHalo: string;         // 光斑散射晕
  // 兼容别名（页面样式链仍用这些字段名）
  gradStart: string;
  gradEnd: string;
  borderWidth: number;
  borderColor: string;
  shadowRadius: number;
  shadowColor: string;
  interactive: boolean;
  useLightEffect: boolean;
}

/** 全局档位配置 */
export class GlassConfig {
  static readonly LEVELS: GlassLevelConfig[] = [
    // 0 关闭：纯半透明，无模糊无光斑无高光
    {
      style: uiMaterial.ImmersiveStyle.THIN, blurRadius: 0,
      bgColor: '#12F5F7FA', topLight: '#00FFFFFF', bottomShade: '#00FFFFFF',
      baseBorder: '#14FFFFFF', edgeLight: '#00FFFFFF',
      shadowNear: '#0F000000', shadowFar: '#00000000',
      spotRadius: 0, spotCore: '#00FFFFFF', spotHalo: '#00FFFFFF',
      gradStart: '#00FFFFFF', gradEnd: '#00FFFFFF', borderWidth: 1, borderColor: '#14FFFFFF', shadowRadius: 6, shadowColor: '#0F000000',
      interactive: false, useLightEffect: false
    },
    // 1 轻：极低模糊、极淡透底、弱边缘高光、无光斑
    {
      style: uiMaterial.ImmersiveStyle.ULTRA_THIN, blurRadius: 6,
      bgColor: '#10F2F7FF', topLight: '#14FFFFFF', bottomShade: '#0A0A2E5A',
      baseBorder: '#18FFFFFF', edgeLight: '#33FFFFFF',
      shadowNear: '#14000000', shadowFar: '#0A000000',
      spotRadius: 0, spotCore: '#00FFFFFF', spotHalo: '#00FFFFFF',
      gradStart: '#14FFFFFF', gradEnd: '#00FFFFFF', borderWidth: 1, borderColor: '#18FFFFFF', shadowRadius: 10, shadowColor: '#14000000',
      interactive: false, useLightEffect: false
    },
    // 2 中：中模糊 + 通透透色 + 左上镜面高光 + 清晰顶边 + 柔和光斑
    {
      style: uiMaterial.ImmersiveStyle.THIN, blurRadius: 12,
      bgColor: '#14F4F8FF', topLight: '#2EFFFFFF', bottomShade: '#12123A6E',
      baseBorder: '#1FFFFFFF', edgeLight: '#7AFFFFFF',
      shadowNear: '#1C000000', shadowFar: '#14000000',
      spotRadius: 120, spotCore: '#3DFFFFFF', spotHalo: '#12BFE6FF',
      gradStart: '#2EFFFFFF', gradEnd: '#00FFFFFF', borderWidth: 1, borderColor: '#1FFFFFFF', shadowRadius: 18, shadowColor: '#1C000000',
      interactive: true, useLightEffect: true
    },
    // 3 强：不加厚白底，增强折射/边缘高光/光斑亮核+散射晕/层次阴影/暗角
    {
      style: uiMaterial.ImmersiveStyle.REGULAR, blurRadius: 16,
      bgColor: '#16F3F8FF', topLight: '#4DFFFFFF', bottomShade: '#1E143C86',
      baseBorder: '#2BFFFFFF', edgeLight: '#CFFFFFFF',
      shadowNear: '#26000000', shadowFar: '#1E000000',
      spotRadius: 200, spotCore: '#8CFFFFFF', spotHalo: '#2AC8F0FF',
      gradStart: '#4DFFFFFF', gradEnd: '#00FFFFFF', borderWidth: 1, borderColor: '#2BFFFFFF', shadowRadius: 26, shadowColor: '#26000000',
      interactive: true, useLightEffect: true
    }
  ];

  static get(level: number): GlassLevelConfig {
    const i: number = Math.max(0, Math.min(3, Math.round(level)));
    return GlassConfig.LEVELS[i];
  }

  static material(level: number): uiMaterial.ImmersiveMaterial {
    const c = GlassConfig.get(level);
    const opts: uiMaterial.ImmersiveOptions = {
      style: c.style,
      materialColor: Color.Transparent,
      colorInvert: true,
      applyShadow: true,
      interactive: c.interactive
    };
    if (c.useLightEffect) {
      opts.lightEffect = { color: '#FFFFFF' };
    }
    return new uiMaterial.ImmersiveMaterial(opts);
  }
}

// ============================================================
// 沉浸光感卡片：多层光学结构 + @BuilderParam + 跟手光斑
// ============================================================
@Component
export struct ImmersiveGlassCard {
  @BuilderParam content: () => void = this.defaultContent;
  @StorageLink('glass_level') glassLevel: number = 2;
  @Prop cardPadding: Length = 16;
  @Prop radius: Length = 18;
  @Prop useMaterial: boolean = true;
  @State spotX: number = 0;
  @State spotY: number = 0;
  @State spotAlpha: number = 0;

  @Builder defaultContent() {
    Column() {}
  }

  private get cfg(): GlassLevelConfig {
    return GlassConfig.get(this.glassLevel);
  }

  private onSpotTouch(e: TouchEvent): void {
    if (this.glassLevel < 2 || this.cfg.spotRadius <= 0) { return; }
    const t = e.touches[0];
    if (t === undefined) {
      this.getUIContext().animateTo({ duration: 300, curve: Curve.EaseOut }, () => { this.spotAlpha = 0; });
      return;
    }
    const x: number = px2vp(t.x);
    const y: number = px2vp(t.y);
    this.getUIContext().animateTo({ duration: 80, curve: Curve.Linear }, () => {
      this.spotX = x;
      this.spotY = y;
      this.spotAlpha = 1;
    });
  }

  build() {
    Stack() {
      // 1) 官方沉浸材质（系统折射/光效）
      if (this.useMaterial && this.glassLevel > 0) {
        Column().width('100%').height('100%').borderRadius(this.radius)
          .systemMaterial(GlassConfig.material(this.glassLevel))
      }
      // 2) 薄透底 + 实时模糊（透色，不乳白）
      Column().width('100%').height('100%').borderRadius(this.radius)
        .backgroundColor(this.cfg.bgColor)
        .backdropBlur(this.cfg.blurRadius)
      // 3) 左上方向性镜面高光（小范围、快衰减）
      if (this.glassLevel > 0) {
        Column().width('100%').height('100%').borderRadius(this.radius)
          .linearGradient({
            angle: 135,
            colors: [[this.cfg.topLight, 0], ['#00FFFFFF', 0.42], ['#00FFFFFF', 1]]
          })
      }
      // 4) 右下冷色暗角（玻璃厚度/底部压暗）
      if (this.glassLevel >= 2) {
        Column().width('100%').height('100%').borderRadius(this.radius)
          .linearGradient({
            angle: 315,
            colors: [['#00FFFFFF', 0], ['#00FFFFFF', 0.6], [this.cfg.bottomShade, 1]]
          })
      }
      // 5) 跟手光斑：亮核 + 散射晕（强档双层）
      if (this.glassLevel >= 2 && this.cfg.spotRadius > 0) {
        Column().width('100%').height('100%').borderRadius(this.radius)
          .radialGradient({
            center: [`${this.spotX}vp`, `${this.spotY}vp`],
            radius: `${this.cfg.spotRadius}vp`,
            colors: [
              [this.cfg.spotCore, 0],
              [this.cfg.spotHalo, 0.28],
              ['#00FFFFFF', 1]
            ]
          })
          .opacity(this.spotAlpha)
          .hitTestBehavior(HitTestMode.Transparent)
      }
      // 6) 顶/左高光细线（玻璃折射边，替代均匀白描边）
      if (this.glassLevel > 0) {
        Column()
          .width('100%').height(1)
          .linearGradient({
            angle: 90,
            colors: [[this.cfg.edgeLight, 0], [this.cfg.edgeLight, 0.35], ['#00FFFFFF', 1]]
          })
          .alignSelf(ItemAlign.Start)
      }
      // 7) 内容
      Column() { this.content() }
        .width('100%').height('100%')
        .padding(this.cardPadding)
    }
    .width('100%')
    .borderRadius(this.radius)
    .clip(true)
    .border({ width: 1, color: this.cfg.baseBorder })
    .shadow({ radius: 10, color: this.cfg.shadowNear, offsetX: 0, offsetY: 2 })
    .shadow({ radius: 28, color: this.cfg.shadowFar, offsetX: 0, offsetY: 10 })
    .onTouch((e: TouchEvent) => { this.onSpotTouch(e); })
  }
}

// ============================================================
// 光感胶囊：内部条/操作区
// ============================================================
@Component
export struct ImmersiveGlassPill {
  @BuilderParam content: () => void = this.defaultContent;
  @StorageLink('glass_level') glassLevel: number = 2;
  @Prop radius: Length = 18;
  @Prop active: boolean = false;
  @Prop useMaterial: boolean = true;
  @Builder defaultContent() { Column() {} }
  private get cfg(): GlassLevelConfig { return GlassConfig.get(this.glassLevel); }

  build() {
    Stack() {
      if (this.useMaterial && this.glassLevel > 0) {
        Column().width('100%').height('100%').borderRadius(this.radius)
          .systemMaterial(GlassConfig.material(this.glassLevel))
      }
      Column().width('100%').height('100%').borderRadius(this.radius)
        .backgroundColor(this.cfg.bgColor)
        .backdropBlur(this.cfg.blurRadius)
      if (this.glassLevel > 0) {
        Column().width('100%').height('100%').borderRadius(this.radius)
          .linearGradient({ angle: 135, colors: [[this.cfg.topLight, 0], ['#00FFFFFF', 0.55], ['#00FFFFFF', 1]] })
      }
      Column() { this.content() }.width('100%').height('100%')
    }
    .width('100%').borderRadius(this.radius).clip(true)
    .border({ width: 1, color: this.cfg.baseBorder })
  }
}

// ============================================================
// 彩色玻璃按钮：扫描/一键读取/高增益选中态（不再死平实心蓝）
// ============================================================
@Component
export struct GlassButton {
  @Prop label: string = '';
  @StorageLink('glass_level') glassLevel: number = 2;
  @StorageLink('dark_theme') darkTheme: boolean = true;
  @Prop active: boolean = false;          // 选中/强调（蓝玻璃）
  @Prop enabled2: boolean = true;
  @Prop height2: number = 40;
  @Prop fontSize2: number = 13;
  onTap: () => void = () => {};

  build() {
    Stack() {
      // 半透明饱和蓝底（强调态）或随主题的玻璃底（普通态）
      Column().width('100%').height('100%').borderRadius(20)
        .backgroundColor(this.active ? '#E62E7CF6' : (this.darkTheme ? '#2EFFFFFF' : '#E6FFFFFF'))
        .backdropBlur(this.glassLevel > 0 ? (this.glassLevel >= 2 ? 12 : 6) : 0)
      if (this.glassLevel > 0) {
        // 左上高光
        Column().width('100%').height('100%').borderRadius(20)
          .linearGradient({
            angle: 135,
            colors: [[this.active ? '#66FFFFFF' : '#20FFFFFF', 0], ['#00FFFFFF', 0.5], ['#00FFFFFF', 1]]
          })
      }
      Text(this.label)
        .fontSize(this.fontSize2)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.active || this.darkTheme ? '#FFFFFF' : '#1A1A1A')
    }
    .width('100%').height(this.height2)
    .borderRadius(20).clip(true)
    .border({ width: 1, color: this.active ? '#55B8D8FF' : '#1FFFFFFF' })
    .shadow({ radius: this.active ? 14 : 6, color: this.active ? '#442E7CF6' : '#18000000', offsetY: 3 })
    .opacity(this.enabled2 ? 1.0 : 0.4)
    .enabled(this.enabled2)
    .onClick(() => { this.onTap(); })
  }
}

// ============================================================
// 光感开关：轨道清晰 + 滑块高光阴影
// ============================================================
@Component
export struct GlassToggle {
  @StorageLink('glass_level') glassLevel: number = 2;
  @Prop isOn: boolean = false;
  @Prop enabled2: boolean = true;
  onChange2: (value: boolean) => void = () => {};

  build() {
    Toggle({ type: ToggleType.Switch, isOn: this.isOn })
      .selectedColor('#CC2E7CF6')
      .switchStyle({ pointColor: Color.White, unselectedColor: '#663A3A42' })
      .shadow({ radius: 8, color: this.isOn ? '#442E7CF6' : '#22000000', offsetY: 2 })
      .enabled(this.enabled2)
      .opacity(this.enabled2 ? 1.0 : 0.4)
      .onChange((v: boolean) => { this.onChange2(v); })
  }
}

/** 副文字统一提亮（可读白/浅灰，替代发灰的 secondary_on_glass_dark） */
export class GlassText {
  static readonly SUB: string = '#D8DEE9';   // 副文字：浅灰白，清晰可读
  static readonly MAIN: string = '#FFFFFF';  // 主文字：纯白
}

/** 官方沉浸光感材质（仅限托管区域使用）：Navigation 标题栏与横向 Tabs 底部 TabBar */
export function officialNavMaterial(level: number): uiMaterial.Material {
  if (!uiMaterial.isImmersiveMaterialSupported() || level <= 0) {
    return uiMaterial.Material.empty;
  }
  const style: uiMaterial.ImmersiveStyle = level >= 3
    ? uiMaterial.ImmersiveStyle.ULTRA_THIN
    : uiMaterial.ImmersiveStyle.THIN;
  const opts: uiMaterial.ImmersiveOptions = {
    style: style,
    interactive: level >= 2,
    colorInvert: false
  };
  if (level >= 2) {
    opts.lightEffect = {};
  }
  return new uiMaterial.ImmersiveMaterial(opts);
}

/** 卡片表面色：默认主题保持干净不加厚遮罩；自定义壁纸按明暗自动叠足够 scrim 保证文字对比 */
export function cardSurfaceBg(dark: boolean, level: number,
  hasWallpaper: boolean, _wallpaperIsLight: boolean): string {
  if (!hasWallpaper) {
    // 默认纯色主题：保持干净表面色，不加厚重遮罩
    return themeCardBg(dark, level);
  }
  // 自定义壁纸（含明暗不均彩色壁纸）统一深色玻璃 + 白字高对比：
  // 光感档位只调模糊强度与通透度，任何档位都不降低文字对比度
  if (level <= 0) { return '#D6121620'; }
  return level === 1 ? '#B3121620' : (level === 2 ? '#C3121620' : '#D3121620');
}

/** 卡片高斯模糊半径：内容区不在官方托管范围，降级近似用更强模糊（30~34vp） */
export function cardGlassBlur(level: number, hasWallpaper: boolean): number {
  if (!hasWallpaper) { return GlassConfig.get(level).blurRadius; }
  return [20, 26, 30, 34][Math.max(0, Math.min(3, Math.round(level)))];
}

/** 卡片边缘高光：壁纸模式取柔和 1vp 内描边，形成玻璃边缘光感而不冲淡文字 */
export function cardGlassBorder(level: number, hasWallpaper: boolean): string {
  return hasWallpaper ? '#4DFFFFFF' : GlassConfig.get(level).borderColor;
}

/** 卡片渐变高光：壁纸模式仅保留极轻左上高光，避免把深色玻璃洗白 */
export function cardGlassGradient(level: number, hasWallpaper: boolean): Array<[ResourceColor, number]> {
  if (!hasWallpaper) {
    return [[GlassConfig.get(level).gradStart, 0], [GlassConfig.get(level).gradEnd, 1]];
  }
  return [['#24FFFFFF', 0], ['#00FFFFFF', 1]];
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
  if (uiMaterial.isImmersiveMaterialSupported() && level > 0) {
    const opts: NavigationTitleOptions = {
      barStyle: BarStyle.STANDARD,
      systemMaterial: officialNavMaterial(level),
      mainTitleModifier: titleModifier
    };
    return opts;
  }
  // 降级近似，非完整沉浸光感（设备不支持沉浸光感或用户关闭光感档位时启用）
  const fallback: NavigationTitleOptions = {
    barStyle: BarStyle.STANDARD,
    backgroundColor: dark ? '#B3141820' : '#B8FFFFFF',
    backgroundBlurStyle: BlurStyle.Thin,
    mainTitleModifier: titleModifier
  };
  return fallback;
}
