/**
 * 桌面服务卡片（2×4）：显示当前已连接设备电量
 * 未连接态只留一条引导，不再摆三列空 "--"；
 * 连接态每只耳机一个数字 + 细进度条，图标/设备名随当前品牌切换。
 */
const storage: LocalStorage = new LocalStorage();
storage.setOrCreate('left', '--');
storage.setOrCreate('right', '--');
storage.setOrCreate('caseVal', '--');
storage.setOrCreate('deviceName', '未连接设备');
storage.setOrCreate('statusText', '点击连接读取');
storage.setOrCreate('connected', 'false');
storage.setOrCreate('brand', '');
storage.setOrCreate('formId', '');

@Entry(storage)
@Component
struct BatteryCard {
  @LocalStorageProp('left') left: string = '--';
  @LocalStorageProp('right') right: string = '--';
  @LocalStorageProp('caseVal') caseVal: string = '--';
  @LocalStorageProp('deviceName') deviceName: string = '未连接设备';
  @LocalStorageProp('statusText') statusText: string = '点击连接读取';
  @LocalStorageProp('connected') connected: string = 'false';
  @LocalStorageProp('brand') brand: string = '';
  @LocalStorageProp('formId') formId: string = '';

  /** 把 "85%" / "--" 归一成 0~100 的进度值 */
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
        .fontSize(26).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
        .height(32).maxLines(1)
      Progress({ value: this.level(value), total: 100, type: ProgressType.Linear })
        .width(40).height(4)
        .color('#6EC1FF')
        .backgroundColor('#26FFFFFF')
        .margin({ top: 2 })
      Text(label)
        .fontSize(11).fontColor('#A9B7CA').margin({ top: 4 })
    }.layoutWeight(1).alignItems(HorizontalAlign.Center)
  }

  build() {
    Column() {
      // 标题区：已连接显示品牌图标 + 设备名，未连接显示应用图标 + 固定标题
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
          .fontSize(15).fontWeight(FontWeight.Medium).fontColor('#F2F6FC')
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Circle().width(6).height(6)
          .fill(this.connected === 'true' ? '#4CD964' : '#8C9BB0')
        Text(this.connected === 'true' ? '已连接' : '未连接')
          .fontSize(11).fontColor(this.connected === 'true' ? '#7BE08E' : '#A9B7CA')
      }.width('100%').alignItems(VerticalAlign.Center)

      if (this.connected === 'true') {
        // 已连接：左耳 / 右耳 / 充电仓，数字 + 进度条
        Row() {
          this.BatteryCell(this.left, '左耳')
          Column().width(1).height(40).backgroundColor('#26FFFFFF')
          this.BatteryCell(this.right, '右耳')
          Column().width(1).height(40).backgroundColor('#26FFFFFF')
          this.BatteryCell(this.caseVal, '充电仓')
        }
        .width('100%').layoutWeight(1).alignItems(VerticalAlign.Center)
      } else {
        // 未连接：一条引导即可，三列空电量只会让卡片更空
        Column() {
          Text('耳机未连接')
            .fontSize(15).fontWeight(FontWeight.Medium).fontColor('#F2F6FC')
          Text('点击卡片打开应用连接耳机')
            .fontSize(11).fontColor('#A9B7CA').margin({ top: 4 })
        }
        .width('100%').layoutWeight(1)
        .justifyContent(FlexAlign.Center).alignItems(HorizontalAlign.Center)
      }
    }
    .width('100%').height('100%')
    .padding(14)
    // 不设内容圆角：由桌面系统卡片容器裁剪；渐变色标 0→1 才有效，之前两个色标都写 1 退化成纯色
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