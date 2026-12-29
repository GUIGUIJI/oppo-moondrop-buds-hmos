/**
 * 华为官方桌面服务卡片（2×4）：显示当前已连接设备电量
 * 按天气「多场景天气」服务卡片的设计语言：大圆角、分级字号、标题/数据/操作三段式；
 * 图标与设备名随当前连接设备动态切换（OPPO / 水月雨），点击卡片拉起应用自动连接并实时回推。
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

  build() {
    Column() {
      // 标题区：随已连接设备切换品牌图标
      Row({ space: 6 }) {
        if (this.brand === 'oppo') {
          Image($r('app.media.enco_product'))
            .width(22).height(22).objectFit(ImageFit.Contain)
        } else if (this.brand === 'moondrop') {
          Image($r('app.media.moondrop_product'))
            .width(22).height(22).objectFit(ImageFit.Contain)
        } else {
          Image($r('app.media.layered_image'))
            .width(22).height(22).objectFit(ImageFit.Contain)
        }
        Text('设备电量').fontSize(12).fontWeight(FontWeight.Medium)
          .fontColor('#E6EDF8')
        Blank()
        Row({ space: 4 }) {
          Circle().width(5).height(5)
            .fill(this.connected === 'true' ? '#4CD964' : '#93A2B8')
          Text(this.statusText).fontSize(10).fontColor('#D2DCEC')
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }.width('100%')

      // 数据区：左耳 / 右耳 / 充电仓
      Row() {
        Column() {
          Text(this.left).fontSize(28).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
            .height(36).maxLines(1)
          Text('左耳').fontSize(11).fontColor('#C6D3E6').margin({ top: 2 })
        }.layoutWeight(1).alignItems(HorizontalAlign.Center)
        Column().width(1).height(46).backgroundColor('#3DFFFFFF')
        Column() {
          Text(this.right).fontSize(28).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
            .height(36).maxLines(1)
          Text('右耳').fontSize(11).fontColor('#C6D3E6').margin({ top: 2 })
        }.layoutWeight(1).alignItems(HorizontalAlign.Center)
        Column().width(1).height(46).backgroundColor('#3DFFFFFF')
        Column() {
          Text(this.caseVal).fontSize(28).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
            .height(36).maxLines(1)
          Text('充电仓').fontSize(11).fontColor('#C6D3E6').margin({ top: 2 })
        }.layoutWeight(1).alignItems(HorizontalAlign.Center)
      }.width('100%').margin({ top: 10, bottom: 10 })

      // 操作区：当前已连接设备名 + 点击指引
      Row() {
        Text(this.deviceName).fontSize(10).fontColor('#C6D3E6')
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(this.connected === 'true' ? '实时刷新中' : '点击连接 ›')
          .fontSize(10).fontColor('#8AB4FF')
      }.width('100%')
    }
    .width('100%').height('100%')
    .padding(14)
    // 不设内容圆角：由桌面系统卡片容器按自身圆角裁剪， opaque 背景铺满，避免白色底板从四角/底边透出
    .backgroundColor('#2C374A')
    .linearGradient({
      angle: 135,
      colors: [['#45536B', 1], ['#2C374A', 1]]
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
