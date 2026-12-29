import { SelectDialog } from '@kit.ArkUI';

/**
 * Enco Master 调音单选弹窗
 * 使用鸿蒙官方 SelectDialog 组件（系统内置列表单选 + 勾选），不自定义弹窗内容。
 */
@CustomDialog
export struct EqDialog {
  controller?: CustomDialogController;
  @Link current: number;
  onSelect: (index: number) => void = () => {};

  build() {
    SelectDialog({
      title: 'Enco Master 调音',
      selectedIndex: this.current,
      radioContent: [
        { title: '纯粹原音', action: () => { this.onSelect(0); } },
        { title: '脉冲低音', action: () => { this.onSelect(1); } },
        { title: '悠扬人声', action: () => { this.onSelect(2); } }
      ],
      confirm: {
        value: '取消',
        action: () => {
          if (this.controller !== undefined) {
            this.controller.close();
          }
        }
      }
    })
  }
}
