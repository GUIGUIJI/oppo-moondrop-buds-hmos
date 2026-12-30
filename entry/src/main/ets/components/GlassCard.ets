import { GlassConfig, cardSurfaceBg, cardGlassBlur, cardGlassBorder, cardGlassGradient } from '../common/ImmersiveGlass';

/**
 * 统一玻璃卡片容器：底色 + 背景模糊 + 135° 高光渐变 + 1vp 描边 + 投影。
 * 各页面不再手写 cardSurfaceBg / cardGlassBlur / cardGlassBorder / cardGlassGradient 组合。
 */
@Component
export struct GlassCard {
  @Prop dark: boolean = true;
  @Prop level: number = 3;
  @Prop hasWallpaper: boolean = false;
  @Prop wallpaperIsLight: boolean = true;
  @Prop radius: number = 24;
  @Prop padLeft: number = 16;
  @Prop padRight: number = 16;
  @Prop padTop: number = 4;
  @Prop padBottom: number = 8;
  @Prop marginTop: number = 0;
  onTap: () => void = () => {};
  @BuilderParam content: () => void = this.emptyContent;

  @Builder
  emptyContent() {
    Column() {}
  }

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: this.padLeft, right: this.padRight, top: this.padTop, bottom: this.padBottom })
    .margin({ top: this.marginTop })
    .borderRadius(this.radius)
    .backgroundColor(cardSurfaceBg(this.dark, this.level, this.hasWallpaper, this.wallpaperIsLight))
    .backdropBlur(cardGlassBlur(this.level, this.hasWallpaper))
    .linearGradient({ angle: 135, colors: cardGlassGradient(this.level, this.hasWallpaper) })
    .border({ width: 1, color: cardGlassBorder(this.level, this.hasWallpaper) })
    .shadow({
      radius: GlassConfig.get(this.level).shadowRadius,
      color: GlassConfig.get(this.level).shadowColor,
      offsetY: 4
    })
    .onClick(() => { this.onTap(); })
  }
}
