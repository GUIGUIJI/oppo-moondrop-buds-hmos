import { FormExtensionAbility, formBindingData, formInfo, formProvider } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { WidgetBridge } from '../common/WidgetBridge';
import { appendAppLog } from '../common/AppLog';

/** 宿主为背板透明卡片下发的反色文字色（壁纸偏亮给深色字，偏暗给浅色字）；未下发返回空串 */
function readHostTextColor(params: Record<string, Object> | undefined): string {
  if (params === undefined || params === null) {
    return '';
  }
  const raw: Object | undefined = params[formInfo.FormParam.HOST_BG_INVERSE_COLOR_KEY];
  if (raw === undefined || raw === null) {
    return '';
  }
  const rec: Record<string, Object> = raw as Record<string, Object>;
  const c: Object | undefined = rec['mTextColor'];
  return typeof c === 'string' ? (c as string) : '';
}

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
    // 用持久化的最近一次真实电量，而不是扩展进程里全新的默认值
    const d = WidgetBridge.readSnapshotSync(this.context);
    const textColor: string = readHostTextColor(want.parameters as Record<string, Object>);
    if (textColor !== '') {
      WidgetBridge.setHostTextColor(this.context, formId, textColor);
    }
    const obj: Record<string, Object> = {
      'left': d.left,
      'right': d.right,
      'caseVal': d.caseVal,
      'deviceName': d.deviceName,
      'statusText': d.statusText,
      'connected': d.connected ? 'true' : 'false',
      'brand': d.brand,
      'formId': formId,
      'textColor': textColor !== '' ? textColor : WidgetBridge.hostTextColorOf(this.context, formId)
    };
    return formBindingData.createFormBindingData(obj);
  }

  onRemoveForm(formId: string): void {
    WidgetBridge.removeFormId(this.context, formId);
    appendAppLog('桌面卡片已移除: ' + formId);
  }

  onUpdateForm(formId: string, wantParams?: Record<string, Object>): void {
    WidgetBridge.addFormId(this.context, formId);
    const d = WidgetBridge.readSnapshotSync(this.context);
    const freshColor: string = readHostTextColor(wantParams);
    if (freshColor !== '') {
      WidgetBridge.setHostTextColor(this.context, formId, freshColor);
    }
    const obj: Record<string, Object> = {
      'left': d.left,
      'right': d.right,
      'caseVal': d.caseVal,
      'deviceName': d.deviceName,
      'statusText': d.statusText,
      'connected': d.connected ? 'true' : 'false',
      'brand': d.brand,
      'formId': formId,
      'textColor': WidgetBridge.hostTextColorOf(this.context, formId)
    };
    try {
      formProvider.updateForm(formId, formBindingData.createFormBindingData(obj));
    } catch (e) { /* 有意忽略 */ }
  }

  onEvent(formId: string, message: string): void {}
}
