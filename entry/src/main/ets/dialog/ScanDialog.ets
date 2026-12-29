import { SelectDialog } from '@kit.ArkUI';
import { ScanDevice } from '../ble/GaiaClient';

/**
 * 扫描结果单选弹窗（鸿蒙官方 SelectDialog）
 * 系统内置列表单选 + 勾选 + 取消按钮，选择设备后连接。
 */
@CustomDialog
export struct ScanDialog {
  controller?: CustomDialogController;
  @Link devices: ScanDevice[];
  onSelect: (device: ScanDevice) => void = () => {};

  private buildRadio(): SheetInfo[] {
    const items: SheetInfo[] = [];
    for (const d of this.devices) {
      items.push({
        title: d.name + '  ' + d.deviceId,
        action: () => {
          this.onSelect(d);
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
      title: '扫描结果',
      radioContent: this.buildRadio(),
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
