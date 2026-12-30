import { FeatureCapability } from '../common/DeviceCapabilities';

/** 按型号能力逐项开关的官方 CustomDialog（原生 Toggle，深浅色自适应） */
@CustomDialog
@Component
export struct FeatureSwitchDialog {
  controller?: CustomDialogController;
  onRequestClose: () => void = () => {};
  @Prop titleText: string = '功能开关';
  @Prop features: FeatureCapability[] = [];
  @Prop states: Record<string, boolean> = {};
  onToggle: (key: string, on: boolean) => void = () => {};

  build() {
    Column() {
      Row() {
        Text(this.titleText).fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary')).layoutWeight(1)
        Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(16).fontColor([$r('app.color.text_primary')])
        }
        .width(32).height(32)
        .backgroundColor($r('app.color.chip_bg'))
        .accessibilityText('关闭')
        .onClick(() => { this.onRequestClose(); })
      }
      .width('100%').height(52).padding({ left: 16, right: 12 })

      Scroll() {
        Column() {
          ForEach(this.features, (item: FeatureCapability) => {
            Row() {
              Column() {
                Text(item.label).fontSize(15).fontColor($r('app.color.text_primary')).width('100%')
                Text(item.confirmed === true ? '协议探测已确认，可按需关闭'
                  : '连接后自动识别，可按需关闭').fontSize(12)
                  .fontColor($r('app.color.text_secondary')).width('100%').margin({ top: 2 })
              }
              .layoutWeight(1).alignItems(HorizontalAlign.Start)
              Toggle({ type: ToggleType.Switch, isOn: this.states[item.key] === true })
                .onChange((on: boolean) => { this.onToggle(item.key, on); })
            }
            .width('100%').height(56).padding({ left: 16, right: 16 })
          }, (item: FeatureCapability) => item.key)
        }
        .width('100%')
      }
      .layoutWeight(1).width('100%')
    }
    .width('100%').height(420)
    .backgroundColor($r('app.color.card_bg'))
  }
}
