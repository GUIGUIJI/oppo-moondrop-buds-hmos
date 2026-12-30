/**
 * 桌面服务卡片（2×2 正方形 光感版）：透明背板 + 模糊背板，文字色随桌面壁纸明暗反色
 * 收不到宿主 textColor 时自动退回不透明深色卡片，避免浅色文字压在系统白底背板上。
 */
const smallGlassStorage: LocalStorage = new LocalStorage();
smallGlassStorage.setOrCreate('left', '--');
smallGlassStorage.setOrCreate('right', '--');
smallGlassStorage.setOrCreate('caseVal', '--');
smallGlassStorage.setOrCreate('deviceName', '未连接设备');
smallGlassStorage.setOrCreate('statusText', '点击连接读取');
smallGlassStorage.setOrCreate('connected', 'false');
smallGlassStorage.setOrCreate('brand', '');
smallGlassStorage.setOrCreate('formId', '');
smallGlassStorage.setOrCreate('textColor', '');

@Entry(smallGlassStorage)
@Component
struct BatteryCardSmallGlass {
  @LocalStorageProp('left') left: string = '--';
  @LocalStorageProp('right') right: string = '--';
  @LocalStorageProp('caseVal') caseVal: string = '--';
  @LocalStorageProp('deviceName') deviceName: string = '未连接设备';
  @LocalStorageProp('statusText') statusText: string = '点击连接读取';
  @LocalStorageProp('connected') connected: string = 'false';
  @LocalStorageProp('brand') brand: string = '';
  @LocalStorageProp('formId') formId: string = '';
  @LocalStorageProp('textColor') textColor: string = '';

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

  build() {
    Column() {
      Row({ space: 5 }) {
        if (this.connected === 'true' && this.brand === 'oppo') {
          Image($r('app.media.enco_product'))
            .width(16).height(16).objectFit(ImageFit.Contain)
        } else if (this.connected === 'true' && this.brand === 'moondrop') {
          Image($r('app.media.moondrop_product'))
            .width(16).height(16).objectFit(ImageFit.Contain)
        } else {
          Image($r('app.media.startIcon'))
            .width(15).height(15).objectFit(ImageFit.Cover).borderRadius(4)
        }
        Text(this.connected === 'true' ? this.deviceName : '设备电量')
          .fontSize(11).fontWeight(FontWeight.Medium).fontColor(this.mainColor())
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Circle().width(5).height(5)
          .fill(this.connected === 'true' ? '#4CD964' : '#8C9BB0')
      }.width('100%').alignItems(VerticalAlign.Center)

      if (this.connected === 'true') {
        Row() {
          Column() {
            Text(this.left)
              .fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.mainColor())
              .height(28).maxLines(1)
            Text('L').fontSize(10).fontColor(this.mainColor()).opacity(0.68).margin({ top: 1 })
          }.layoutWeight(1).alignItems(HorizontalAlign.Center)
          Column() {
            Text(this.right)
              .fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.mainColor())
              .height(28).maxLines(1)
            Text('R').fontSize(10).fontColor(this.mainColor()).opacity(0.68).margin({ top: 1 })
          }.layoutWeight(1).alignItems(HorizontalAlign.Center)
        }.width('100%').layoutWeight(1).alignItems(VerticalAlign.Center)

        Text('仓 ' + this.caseVal)
          .fontSize(10).fontColor(this.mainColor()).opacity(0.68)
          .width('100%').textAlign(TextAlign.Center)
      } else {
        Column() {
          Text('未连接')
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.mainColor())
          Text('点击卡片连接耳机')
            .fontSize(10).fontColor(this.mainColor()).opacity(0.68).margin({ top: 3 })
        }
        .width('100%').layoutWeight(1)
        .justifyContent(FlexAlign.Center).alignItems(HorizontalAlign.Center)
      }
    }
    .width('100%').height('100%')
    .padding(12)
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