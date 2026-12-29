import { SelectDialog } from '@kit.ArkUI';

/**
 * 通用单选列表弹窗（鸿蒙官方 SelectDialog）
 * 系统内置列表单选 + 勾选 + 取消按钮，用于降噪档位、双连接超时等设置。
 */
@CustomDialog
export struct OptionDialog {
  controller?: CustomDialogController;
  titleText: string = '';
  @Link current: number;
  labels: string[] = [];
  onSelect: (index: number) => void = () => {};

  private buildRadioContent(): SheetInfo[] {
    const items: SheetInfo[] = [];
    for (let idx = 0; idx < this.labels.length; idx++) {
      const label: string = this.labels[idx];
      items.push({
        title: label,
        action: () => {
          this.onSelect(idx);
          if (this.controller !== undefined) {
            this.controller.close();
          }
        }
      });
    }
    return items;
  }

  build() {
    SelectDialog({
      title: this.titleText,
      selectedIndex: this.current,
      radioContent: this.buildRadioContent(),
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
