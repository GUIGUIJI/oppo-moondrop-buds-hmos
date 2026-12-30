/**
 * 桌面服务卡片（2×2 小尺寸）：只保留最关键的左右耳电量
 * 未连接时收缩为一句引导；已连接时左右耳大号数字并排，底部一行显示充电仓。
 */
const smallStorage: LocalStorage = new LocalStorage();
smallStorage.setOrCreate('left', '--');
smallStorage.setOrCreate('right', '--');
smallStorage.setOrCreate('caseVal', '--');
smallStorage.setOrCreate('deviceName', '未连接设备');
smallStorage.setOrCreate('statusText', '点击连接读取');
smallStorage.setOrCreate('connected', 'false');
smallStorage.setOrCreate('brand', '');
smallStorage.setOrCreate('formId', '');

@Entry(smallStorage)
@Component
struct BatteryCardSmall {
  @LocalStorageProp('left') left: string = '--';
  @LocalStorageProp('right') right: string = '--';
  @LocalStorageProp('caseVal') caseVal: string = '--';
  @LocalStorageProp('deviceName') deviceName: string = '未连接设备';
  @LocalStorageProp('statusText') statusText: string = '点击连接读取';
  @LocalStorageProp('connected') connected: string = 'false';
  @LocalStorageProp('brand') brand: string = '';
  @LocalStorageProp('formId') formId: string = '';

  build() {
    Column() {
      // 标题行：图标 + 设备名（未连接固定标题）+ 状态点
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
          .fontSize(11).fontWeight(FontWeight.Medium).fontColor('#E6EDF8')
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Circle().width(5).height(5)
          .fill(this.connected === 'true' ? '#4CD964' : '#8C9BB0')
      }.width('100%').alignItems(VerticalAlign.Center)

      if (this.connected === 'true') {
        // 已连接：左右耳并排大数字，底部一行充电仓
        Row() {
          Column() {
            Text(this.left)
              .fontSize(22).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
              .height(28).maxLines(1)
            Text('L').fontSize(10).fontColor('#A9B7CA').margin({ top: 1 })
          }.layoutWeight(1).alignItems(HorizontalAlign.Center)
          Column() {
            Text(this.right)
              .fontSize(22).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
              .height(28).maxLines(1)
            Text('R').fontSize(10).fontColor('#A9B7CA').margin({ top: 1 })
          }.layoutWeight(1).alignItems(HorizontalAlign.Center)
        }.width('100%').layoutWeight(1).alignItems(VerticalAlign.Center)

        Text('仓 ' + this.caseVal)
          .fontSize(10).fontColor('#A9B7CA').width('100%').textAlign(TextAlign.Center)
      } else {
        // 未连接：一句引导，不摆空占位
        Column() {
          Text('未连接').fontSize(14).fontWeight(FontWeight.Medium).fontColor('#F2F6FC')
          Text('点击卡片连接耳机').fontSize(10).fontColor('#A9B7CA').margin({ top: 3 })
        }
        .width('100%').layoutWeight(1)
        .justifyContent(FlexAlign.Center).alignItems(HorizontalAlign.Center)
      }
    }
    .width('100%').height('100%')
    .padding(12)
    // 不设内容圆角：由桌面系统卡片容器裁剪
    .backgroundColor('#1F2837')
    .linearGradient({
      angle: 135,
      colors: [['#3B4B66', 0], ['#1E2736', 1]]
    })
    .onClick(() => {
      postCardAction(this, {
        action: 'router',
        abilityName: 'EntryAbility',
        params: { fromWidget: 'battery', formId: this.formId }
      });
    })
  }
}