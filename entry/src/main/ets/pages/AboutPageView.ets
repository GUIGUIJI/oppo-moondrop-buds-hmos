import { SegmentButton, SegmentButtonOptions, SegmentButtonTextItem, ItemRestriction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { pasteboard, BusinessError } from '@kit.BasicServicesKit';
import { APP_LOG_KEY, appendAppLog, clearAppLog } from '../common/AppLog';
import {
  cardGlassBorder, glassInsetBg, onBgMainColor, onBgSubColor, TOP_BAR_SPACING, topFadeOpacity
} from '../common/ImmersiveGlass';
import { OPPO_MODEL_NAMES, MOONDROP_MODEL_NAMES } from '../common/DeviceCatalog';
import { loadArtworkKey, saveArtworkKey } from '../common/DeviceStore';
import { CompatSection, OssProject } from '../common/HomeTypes';
import { GlassCard } from '../components/GlassCard';

const OSS_PROJECTS: OssProject[] = [
  { name: 'MiuixMoondrop', desc: '水月雨 GAIA over BLE 协议参考（huime180/MiuixMoondrop）' },
  { name: 'FxxkMoondrop', desc: '水月雨 9ECA 服务与 A5 帧协议情报（bqj6666/FxxkMoondrop）' },
  { name: 'oneplus-buds-web', desc: 'OPPO 耳机协议分析参考（HXHGTS/oneplus-buds-web）' },
  { name: 'QuickBuds', desc: 'OPPO/一加/realme 型号表与协议资料（spizganed/QuickBuds）' },
  { name: 'OppoPodsManager', desc: 'OPOv1 帧格式与命令表参考（Zhaoyi-ya/OppoPodsManager）' },
  { name: 'EncoDeck', desc: '降噪掩码帧与型号配置参考（TIANLI0/EncoDeck）' },
  { name: 'BudsDesk', desc: '降噪掩码实测参考（shashank99928/BudsDesk）' },
  { name: 'OppoPods', desc: '官方产品图资源接口参考（Leaf-tk/OppoPods）' }
];

/** 适配清单分组（按品牌/协议族） */
function buildCompatSections(): CompatSection[] {
  const enco: string[] = [];
  const oneplus: string[] = [];
  const realme: string[] = [];
  for (const m of OPPO_MODEL_NAMES) {
    const lower: string = m.toLowerCase();
    if (lower.startsWith('oppo')) { enco.push(m); }
    else if (lower.startsWith('oneplus')) { oneplus.push(m); }
    else { realme.push(m); }
  }
  return [
    { title: 'OPPO Enco 系列（' + enco.length + '）', text: enco.join('、') },
    { title: '一加 Buds / Nord（' + oneplus.length + '）', text: oneplus.join('、') },
    { title: 'realme / DIZO（' + realme.length + '）', text: realme.join('、') },
    { title: '水月雨 GAIA over BLE（' + MOONDROP_MODEL_NAMES.length + '）',
      text: MOONDROP_MODEL_NAMES.join('、') + '；按 GAIA 协议特征识别同类耳机' }
  ];
}

/**
 * 关于页：外观 / 设备与数据 / 关于与日志 三张玻璃卡。
 * 从 HomePage 拆出后单文件职责清晰，父页面只传主题、标题与少量回调。
 */
@Component
export struct AboutPageView {
  @Prop dark: boolean = true;
  @Prop level: number = 3;
  @Prop hasWallpaper: boolean = false;
  @Prop wallpaperIsLight: boolean = true;
  @Prop wallpaperTopIsLight: boolean = false;
  @Prop appVersion: string = '';
  @Prop hasDemoDevices: boolean = false;
  @Prop bottomReserve: number = 0;
  @Prop themeSegOptions: SegmentButtonOptions = this.makeSegOptions();
  @Link selectedTheme: number[];
  @Link customTitle: string;
  @Link topFade: number;
  @StorageLink(APP_LOG_KEY) appLogs: string = '';
  @State compatExpanded: boolean = false;
  @State artworkExpanded: boolean = false;
  @State ossExpanded: boolean = false;
  @State logsExpanded: boolean = false;
  @State artworkKeyInput: string = '';
  onSelectTheme: (dark: boolean) => void = () => {};
  onSaveTitle: () => void = () => {};
  onResetWallpaper: () => void = () => {};
  onPickWallpaper: () => void = () => {};
  onClearDemo: () => void = () => {};
  onOpenAgreement: (isUser: boolean) => void = () => {};
  onTryAutoArtwork: () => void = () => {};
  private aboutScroller: Scroller = new Scroller();
  private ossProjects: OssProject[] = OSS_PROJECTS;
  private compatSectionList: CompatSection[] = buildCompatSections();

  aboutToAppear(): void {
    this.loadKey();
  }

  private async loadKey(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.artworkKeyInput = await loadArtworkKey(ctx);
    } catch (err) { /* 有意忽略 */ }
  }

  private makeSegOptions(): SegmentButtonOptions {
    const buttons: ItemRestriction<SegmentButtonTextItem> = [{ text: '浅色' }, { text: '深色' }];
    return SegmentButtonOptions.tab({
      buttons: buttons,
      fontSize: 13,
      selectedFontSize: 13,
      fontColor: $r('app.color.segment_unselected_text'),
      selectedFontColor: $r('app.color.segment_selected_text')
    });
  }

  private cardPrimary(): string {
    return (!this.dark && !this.hasWallpaper) ? '#1A1A1A' : '#FFFFFF';
  }

  private cardSub(): string {
    if (this.hasWallpaper) { return '#C7FFFFFF'; }
    return !this.dark ? '#5A5E66' : '#D6DCE8';
  }

  private cardDivider(): string {
    return (!this.dark && !this.hasWallpaper) ? '#1A000000' : '#2EFFFFFF';
  }

  private glassBtnBg(): string {
    return this.cardPrimary() === '#FFFFFF' ? '#26FFFFFF' : '#14000000';
  }

  private onBgMain(): string {
    return onBgMainColor(this.hasWallpaper, this.wallpaperTopIsLight, this.dark);
  }

  private onBgSub(): string {
    return onBgSubColor(this.hasWallpaper, this.wallpaperIsLight, this.dark);
  }

  private cardBorderColor(): string {
    return cardGlassBorder(this.level, this.hasWallpaper);
  }

  private showToast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 1500 });
    } catch (e) { /* 有意忽略 */ }
  }

  private copyLogs(): void {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.appLogs);
      pasteboard.getSystemPasteboard().setData(data);
      appendAppLog('日志已复制到剪贴板');
      this.showToast('日志已复制到剪贴板');
    } catch (err) {
      appendAppLog('日志复制失败: ' + (err as BusinessError).message);
    }
  }

  private confirmClearLogs(): void {
    if (this.appLogs === '') {
      this.showToast('暂无日志可清空');
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '清空软件日志',
      message: '清空后无法恢复，需要保留请先复制。',
      primaryButton: {
        value: '取消',
        action: (): void => { /* 有意忽略：取消不处理 */ }
      },
      secondaryButton: {
        value: '清空',
        fontColor: '#EA6668',
        action: (): void => {
          clearAppLog();
          this.showToast('已清空');
        }
      }
    });
  }

  private async clearArtworkKey(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.artworkKeyInput = '';
      await saveArtworkKey(ctx, '');
      this.showToast('已清除');
    } catch (err) { /* 有意忽略 */ }
  }

  private async saveArtworkKeyInput(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await saveArtworkKey(ctx, this.artworkKeyInput);
      this.showToast('已保存到本机');
      appendAppLog('官方素材密钥已' + (this.artworkKeyInput !== '' ? '配置' : '清除'));
      if (this.artworkKeyInput !== '') { this.onTryAutoArtwork(); }
    } catch (err) { /* 有意忽略 */ }
  }

  /** 设置页分组标题（左对齐小标题） */
  @Builder
  SectionHeader(title: string) {
    Text(title).fontSize(13).fontWeight(FontWeight.Medium)
      .fontColor(this.cardSub()).width('100%')
      .margin({ top: 12, bottom: 4 })
  }

  /** 行内分隔线 */
  @Builder
  RowDivider() {
    Column().width('100%').height(1).backgroundColor(this.cardDivider()).margin({ top: 4, bottom: 4 })
  }

  /** 一行带动效果的设置项：右端折叠箭头 */
  @Builder
  FoldChevron(expanded: boolean) {
    SymbolGlyph($r('sys.symbol.chevron_down'))
      .fontSize(16).fontColor([this.cardSub()])
      .rotate({ angle: expanded ? 180 : 0 })
      .animation({ duration: 180, curve: Curve.EaseOut })
  }

  build() {
    Scroll(this.aboutScroller) {
      Column() {
        // 顶部品牌信息
        Column() {
          Image($r('app.media.startIcon')).width(64).height(64).borderRadius(16)
            .objectFit(ImageFit.Cover)
            .shadow({ radius: 14, color: '#33000000', offsetY: 4 })
          Text('音频管家').fontSize(20).fontWeight(FontWeight.Bold)
            .fontColor(this.onBgMain())
            .margin({ top: 8 })
          Text(this.appVersion === '' ? '开发版' : ('版本 ' + this.appVersion)).fontSize(12)
            .fontColor(this.onBgSub())
            .margin({ top: 2 })
        }.width('100%').alignItems(HorizontalAlign.Center).margin({ bottom: 16 })

        // ===== 1. 外观 =====
        GlassCard({
          dark: this.dark, level: this.level, hasWallpaper: this.hasWallpaper,
          wallpaperIsLight: this.wallpaperIsLight
        }) {
          this.SectionHeader('外观')
          Row() {
            Text('主题').fontSize(15).fontColor(this.cardPrimary()).layoutWeight(1)
            SegmentButton({
              options: this.themeSegOptions,
              selectedIndexes: $selectedTheme,
              onItemClicked: (index: number): void => { this.onSelectTheme(index === 1); }
            }).width(180).height(36)
          }.width('100%').height(48).alignItems(VerticalAlign.Center)
          this.RowDivider()
          Row() {
            Text('光感').fontSize(15).fontColor(this.cardPrimary()).layoutWeight(1)
            Text('官方最高通透档').fontSize(13).fontColor(this.cardSub())
          }.width('100%').height(48).alignItems(VerticalAlign.Center)
          this.RowDivider()
          Row() {
            Text('主页标题').fontSize(15).fontColor(this.cardPrimary()).layoutWeight(1)
            TextInput({ text: this.customTitle, placeholder: '默认标题' })
              .width(190).height(36).fontSize(14).textAlign(TextAlign.End)
              .fontColor(this.cardPrimary()).placeholderColor(this.cardSub())
              .backgroundColor(this.glassBtnBg()).borderRadius(12).padding({ left: 10, right: 10 })
              .border({ width: 1, color: this.cardBorderColor() })
              .enterKeyType(EnterKeyType.Done)
              .keyboardAppearance(this.dark ? KeyboardAppearance.DARK_IMMERSIVE : KeyboardAppearance.LIGHT_IMMERSIVE)
              .onChange((v: string) => { this.customTitle = v; })
              .onSubmit(() => { this.onSaveTitle(); this.showToast('标题已保存'); })
              .onBlur(() => { this.onSaveTitle(); })
          }.width('100%').height(52).alignItems(VerticalAlign.Center)
          this.RowDivider()
          Row() {
            Text('壁纸').fontSize(15).fontColor(this.cardPrimary()).layoutWeight(1)
            Button('恢复默认').height(34).fontSize(13).width(96)
              .fontColor(this.cardPrimary()).backgroundColor(this.glassBtnBg())
              .border({ width: 1, color: this.cardBorderColor() })
              .onClick(() => { this.onResetWallpaper(); })
            Button('选择壁纸').height(34).fontSize(13).width(96).margin({ left: 8 })
              .fontColor('#FFFFFF').backgroundColor($r('app.color.accent'))
              .onClick(() => { this.onPickWallpaper(); })
          }.width('100%').height(56).alignItems(VerticalAlign.Center)
        }

        // ===== 2. 设备与数据 =====
        GlassCard({
          dark: this.dark, level: this.level, hasWallpaper: this.hasWallpaper,
          wallpaperIsLight: this.wallpaperIsLight, marginTop: 12
        }) {
          this.SectionHeader('设备与数据')
          Row() {
            Text('适配清单').fontSize(15).fontColor(this.cardPrimary()).layoutWeight(1)
            Text('OPPO 系列 ' + OPPO_MODEL_NAMES.length + ' 款 · 水月雨').fontSize(12)
              .fontColor(this.cardSub()).margin({ right: 8 })
            this.FoldChevron(this.compatExpanded)
          }.width('100%').height(48).alignItems(VerticalAlign.Center)
          .onClick(() => { this.compatExpanded = !this.compatExpanded; })
          if (this.compatExpanded) {
            Column({ space: 14 }) {
              Text('按型号目录与协议能力匹配；未列出的同系列耳机也可能可用，欢迎反馈。')
                .fontSize(12).fontColor(this.cardSub()).width('100%').lineHeight(18)
              if (this.hasDemoDevices) {
                Button('清除演示设备').height(32).fontSize(12).width(120)
                  .fontColor(this.cardPrimary()).backgroundColor(this.glassBtnBg())
                  .onClick(() => { this.onClearDemo(); })
              }
              ForEach(this.compatSectionList, (sec: CompatSection) => {
                Column() {
                  Text(sec.title).fontSize(12).fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.accent')).width('100%').margin({ bottom: 4 })
                  Text(sec.text).fontSize(12).fontColor(this.cardPrimary())
                    .width('100%').lineHeight(18)
                }.width('100%').alignItems(HorizontalAlign.Start)
              }, (sec: CompatSection) => sec.title)
            }
            .width('100%').padding(12).margin({ bottom: 8 })
            .borderRadius(14)
            .backgroundColor(glassInsetBg(this.dark))
            .border({ width: 1, color: this.cardBorderColor() })
          }
          this.RowDivider()
          Row() {
            Text('官方产品图').fontSize(15).fontColor(this.cardPrimary()).layoutWeight(1)
            Text(this.artworkKeyInput === '' ? '未配置' : '已配置').fontSize(12)
              .fontColor(this.artworkKeyInput === '' ? this.cardSub() : $r('app.color.accent'))
              .margin({ right: 8 })
            this.FoldChevron(this.artworkExpanded)
          }.width('100%').height(48).alignItems(VerticalAlign.Center)
          .onClick(() => { this.artworkExpanded = !this.artworkExpanded; })
          if (this.artworkExpanded) {
            Column({ space: 10 }) {
              Text('连接 OPPO 耳机后按产品 ID 自动拉取官方图；密钥只保存在本机，不随源码分发。留空则用内置图。')
                .fontSize(12).fontColor(this.cardSub()).width('100%').lineHeight(18)
              TextInput({ text: this.artworkKeyInput, placeholder: '本地素材密钥（仅存本机）' })
                .type(InputType.Password).width('100%').height(40).fontSize(13)
                .fontColor(this.cardPrimary()).placeholderColor(this.cardSub())
                .backgroundColor(this.glassBtnBg()).borderRadius(12)
                .border({ width: 1, color: this.cardBorderColor() })
                .onChange((v: string) => { this.artworkKeyInput = v; })
              Row({ space: 10 }) {
                Button('清除').height(36).fontSize(13).layoutWeight(1)
                  .fontColor(this.cardPrimary()).backgroundColor(this.glassBtnBg())
                  .border({ width: 1, color: this.cardBorderColor() })
                  .onClick(() => { this.clearArtworkKey(); })
                Button('保存').height(36).fontSize(13).layoutWeight(1)
                  .fontColor('#FFFFFF').backgroundColor($r('app.color.accent'))
                  .onClick(() => { this.saveArtworkKeyInput(); })
              }.width('100%')
            }
            .width('100%').padding(12).margin({ bottom: 8 })
            .borderRadius(14)
            .backgroundColor(glassInsetBg(this.dark))
            .border({ width: 1, color: this.cardBorderColor() })
          }
        }

        // ===== 3. 关于与日志 =====
        GlassCard({
          dark: this.dark, level: this.level, hasWallpaper: this.hasWallpaper,
          wallpaperIsLight: this.wallpaperIsLight, marginTop: 12
        }) {
          this.SectionHeader('关于')
          Row() {
            Text('隐私政策').fontSize(15).fontColor(this.cardPrimary()).layoutWeight(1)
            SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.cardSub()])
          }.width('100%').height(48).alignItems(VerticalAlign.Center)
          .onClick(() => { this.onOpenAgreement(false); })
          this.RowDivider()
          Row() {
            Text('用户协议').fontSize(15).fontColor(this.cardPrimary()).layoutWeight(1)
            SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.cardSub()])
          }.width('100%').height(48).alignItems(VerticalAlign.Center)
          .onClick(() => { this.onOpenAgreement(true); })
          this.RowDivider()
          Row() {
            Text('开源项目声明').fontSize(15).fontColor(this.cardPrimary()).layoutWeight(1)
            this.FoldChevron(this.ossExpanded)
          }.width('100%').height(48).alignItems(VerticalAlign.Center)
          .onClick(() => { this.ossExpanded = !this.ossExpanded; })
          if (this.ossExpanded) {
            Column({ space: 12 }) {
              Text('本应用的实现参考了以下开源项目，在此致谢：').fontSize(12)
                .fontColor(this.cardSub()).width('100%')
              ForEach(this.ossProjects, (item: OssProject) => {
                Column() {
                  Text(item.name).fontSize(13).fontWeight(FontWeight.Medium).fontColor($r('app.color.accent'))
                  Text(item.desc).fontSize(12).fontColor(this.cardSub()).margin({ top: 3 }).lineHeight(17)
                }.width('100%').alignItems(HorizontalAlign.Start)
              }, (item: OssProject) => item.name)
            }
            .width('100%').padding(12).margin({ bottom: 8 })
            .borderRadius(14).backgroundColor(glassInsetBg(this.dark))
          }
          this.RowDivider()
          Row() {
            Text('软件日志').fontSize(15).fontColor(this.cardPrimary()).layoutWeight(1)
            Text('复制').fontSize(13).fontColor($r('app.color.accent'))
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })
              .onClick(() => { this.copyLogs(); })
            Text('清空').fontSize(13).fontColor('#EA6668')
              .padding({ left: 10, right: 4, top: 8, bottom: 8 })
              .onClick(() => { this.confirmClearLogs(); })
            Row() {
              this.FoldChevron(this.logsExpanded)
            }.padding({ left: 4, right: 0, top: 10, bottom: 10 })
            .onClick(() => { this.logsExpanded = !this.logsExpanded; })
          }.width('100%').height(48).alignItems(VerticalAlign.Center)
          if (this.logsExpanded) {
            Text(this.appLogs === '' ? '（暂无日志，进入设备页面操作后会产生日志）' : this.appLogs)
              .fontSize(12).fontFamily('monospace')
              .fontColor(this.cardPrimary())
              .textAlign(TextAlign.Start).padding(12).width('100%')
              .constraintSize({ maxHeight: 220 }).clip(true)
              .margin({ bottom: 8 })
              .borderRadius(14)
              .backgroundColor(glassInsetBg(this.dark))
              .border({ width: 1, color: this.cardBorderColor() })
          }
        }

        // 卡片间距
        Column().height(12)
      }
      .width('100%').padding({ left: 16, right: 16, top: TOP_BAR_SPACING, bottom: this.bottomReserve })
    }
    .width('100%').height('100%').scrollBar(BarState.Off)
    .onDidScroll(() => {
      this.topFade = topFadeOpacity(Math.max(0, this.aboutScroller.currentOffset().yOffset), this.level);
    })
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }
}
