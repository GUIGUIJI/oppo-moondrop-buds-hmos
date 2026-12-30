/**
 * 桌面服务卡片（2×4 光感版）：透明背板 + 模糊背板，文字色随桌面壁纸明暗反色
 * - form_config 配 transparencyEnabled + enableBlurBackground 后，宿主透出/模糊壁纸；
 * - 宿主通过 want.parameters[HOST_BG_INVERSE_COLOR_KEY].mTextColor 下发反色文字色；
 * - 收不到 textColor（未申请能力/机型不支持）时自动退回不透明深色卡片，避免白字压白底。
 */
const glassStorage: LocalStorage = new LocalStorage();
glassStorage.setOrCreate('left', '--');
glassStorage.setOrCreate('right', '--');
glassStorage.setOrCreate('caseVal', '--');
glassStorage.setOrCreate('deviceName', '未连接设备');
glassStorage.setOrCreate('statusText', '点击连接读取');
glassStorage.setOrCreate('connected', 'false');
glassStorage.setOrCreate('brand', '');
glassStorage.setOrCreate('formId', '');
glassStorage.setOrCreate('textColor', '');

@Entry(glassStorage)
@Component
struct BatteryCardGlass {
  @LocalStorageProp('left') left: string = '--';
  @LocalStorageProp('right') right: string = '--';
  @LocalStorageProp('caseVal') caseVal: string = '--';
  @LocalStorageProp('deviceName') deviceName: string = '未连接设备';
  @LocalStorageProp('statusText') statusText: string = '点击连接读取';
  @LocalStorageProp('connected') connected: string = 'false';
  @LocalStorageProp('brand') brand: string = '';
  @LocalStorageProp('formId') formId: string = '';
  @LocalStorageProp('textColor') textColor: string = '';

  /** 是否拿到了宿主反色信息：拿到 = 透明背板生效，拿不到 = 退回不透明卡片 */
  private isGlass(): boolean {
    return this.textColor !== '';
  }

  private mainColor(): string {
    return this.isGlass() ? this.textColor : '#FFFFFF';
  }

  private bgColors(): Array<[ResourceColor, number]> {
    return this.isGlass()
      ? [['#1FFFFFFF', 0], ['#0AFFFFFF', 1]]
      : [['#3B4B66', 0], ['#1E2736', 1]];
  }

  private level(v: string): number {
    const n: number = parseInt(v, 10);
    if (isNaN(n) || n < 0) {
      return 0;
    }
    return n > 100 ? 100 : n;
  }

  @Builder
  BatteryCell(value: string, label: string) {
    Column() {
      Text(value)
        .fontSize(26).fontWeight(FontWeight.Bold).fontColor(this.mainColor())
        .height(32).maxLines(1)
      Progress({ value: this.level(value), total: 100, type: ProgressType.Linear })
        .width(40).height(4)
        .color(this.mainColor())
        .margin({ top: 2 })
      Text(label)
        .fontSize(11).fontColor(this.mainColor()).opacity(0.72).margin({ top: 4 })
    }.layoutWeight(1).alignItems(HorizontalAlign.Center)
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        if (this.connected === 'true' && this.brand === 'oppo') {
          Image($r('app.media.enco_product'))
            .width(24).height(24).objectFit(ImageFit.Contain)
        } else if (this.connected === 'true' && this.brand === 'moondrop') {
          Image($r('app.media.moondrop_product'))
            .width(24).height(24).objectFit(ImageFit.Contain)
        } else {
          Image($r('app.media.startIcon'))
            .width(22).height(22).objectFit(ImageFit.Cover).borderRadius(6)
        }
        Text(this.connected === 'true' ? this.deviceName : '设备电量')
          .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.mainColor())
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Circle().width(6).height(6)
          .fill(this.connected === 'true' ? '#4CD964' : '#8C9BB0')
        Text(this.connected === 'true' ? '已连接' : '未连接')
          .fontSize(11).fontColor(this.mainColor()).opacity(0.72)
      }.width('100%').alignItems(VerticalAlign.Center)

      if (this.connected === 'true') {
        Row() {
          this.BatteryCell(this.left, '左耳')
          Column().width(1).height(40).backgroundColor(this.mainColor()).opacity(0.22)
          this.BatteryCell(this.right, '右耳')
          Column().width(1).height(40).backgroundColor(this.mainColor()).opacity(0.22)
          this.BatteryCell(this.caseVal, '充电仓')
        }
        .width('100%').layoutWeight(1).alignItems(VerticalAlign.Center)
      } else {
        Column() {
          Text('耳机未连接')
            .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.mainColor())
          Text('点击卡片打开应用连接耳机')
            .fontSize(11).fontColor(this.mainColor()).opacity(0.72).margin({ top: 4 })
        }
        .width('100%').layoutWeight(1)
        .justifyContent(FlexAlign.Center).alignItems(HorizontalAlign.Center)
      }
    }
    .width('100%').height('100%')
    .padding(14)
    .backgroundColor(this.isGlass() ? Color.Transparent : '#1F2837')
    .linearGradient({ angle: 135, colors: this.bgColors() })
    .onClick(() => {
      postCardAction(this, {
        action: 'router',
        abilityName: 'EntryAbility',
        params: { fromWidget: 'battery', formId: this.formId }
      });
    })
  }
}