/**
 * 充电仓线性矢量图标
 * 外框与开盖线用官方 Path 组件绘制；LED 圆点用 Circle 相对 Stack 中心偏移定位，保证水平居中不偏位
 */
@Component
export struct CaseBatteryIcon {
  @Prop color: ResourceColor = '#D6DCE8';

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Path()
        .width(20)
        .height(18.5)
        .commands('M 6 2.5 L 14 2.5 Q 17.5 2.5 17.5 6 L 17.5 12.5 Q 17.5 16 14 16 L 6 16 Q 2.5 16 2.5 12.5 L 2.5 6 Q 2.5 2.5 6 2.5 Z M 2.5 7.2 L 17.5 7.2')
        .stroke(this.color)
        .strokeWidth(1.5)
        .strokeLineCap(LineCapStyle.Round)
        .strokeLineJoin(LineJoinStyle.Round)
        .fillOpacity(0)
      Circle()
        .width(2.2)
        .height(2.2)
        .fill(this.color)
        .offset({ x: 0, y: 2.2 })
    }
    .width(20)
    .height(18.5)
  }
}
