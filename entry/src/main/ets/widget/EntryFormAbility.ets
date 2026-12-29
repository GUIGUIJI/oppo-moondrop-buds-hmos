import { FormExtensionAbility, formBindingData, formInfo, formProvider } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { WidgetBridge } from '../common/WidgetBridge';
import { appendAppLog } from '../common/AppLog';

/** 桌面服务卡片扩展：管理 formId 并提供初始数据，数据由应用级实时刷新推送 */
export default class EntryFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    let formId: string = '';
    try {
      const params: Record<string, Object> = want.parameters as Record<string, Object>;
      formId = params[formInfo.FormParam.IDENTITY_KEY] as string;
      if (formId !== undefined && formId !== '') {
        WidgetBridge.addFormId(this.context, formId);
        appendAppLog('桌面卡片已添加: ' + formId);
      }
    } catch (e) {
      appendAppLog('桌面卡片 onAddForm 解析失败: ' + (e as Error).message);
    }
    const d = WidgetBridge.defaultData();
    const obj: Record<string, Object> = {
      'left': d.left,
      'right': d.right,
      'caseVal': d.caseVal,
      'deviceName': d.deviceName,
      'statusText': d.statusText,
      'connected': d.connected ? 'true' : 'false',
      'brand': d.brand,
      'formId': formId
    };
    return formBindingData.createFormBindingData(obj);
  }

  onRemoveForm(formId: string): void {
    WidgetBridge.removeFormId(this.context, formId);
    appendAppLog('桌面卡片已移除: ' + formId);
  }

  onUpdateForm(formId: string): void {
    WidgetBridge.addFormId(this.context, formId);
    const d = WidgetBridge.defaultData();
    const obj: Record<string, Object> = {
      'left': d.left,
      'right': d.right,
      'caseVal': d.caseVal,
      'deviceName': d.deviceName,
      'statusText': d.statusText,
      'connected': d.connected ? 'true' : 'false',
      'brand': d.brand,
      'formId': formId
    };
    try {
      formProvider.updateForm(formId, formBindingData.createFormBindingData(obj));
    } catch (e) {}
  }

  onEvent(formId: string, message: string): void {}
}
