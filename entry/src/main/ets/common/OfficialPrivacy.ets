import { privacyManager } from '@kit.AppGalleryKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { appendAppLog } from './AppLog';

export function officialPrivacySupported(): boolean {
  try {
    return canIUse('SystemCapability.AppGalleryService.PrivacyManager');
  } catch (e) {
    return false;
  }
}

/**
 * 启动时检查华为官方托管隐私状态。
 * 开启隐私托管后，系统会在启动阶段自动弹出官方标准弹窗（开发者代码不得再自弹弹窗，否则弹两次会被拒审）。
 * 未上架/未配置托管时 getAppPrivacyResult 抛 1006700003，本地正常放行不阻断。
 */
export function checkOfficialPrivacyOnLaunch(): void {
  if (!officialPrivacySupported()) {
    return;
  }
  try {
    const results: privacyManager.AppPrivacyResult[] = privacyManager.getAppPrivacyResult();
    appendAppLog('官方隐私托管已连接，签署记录 ' + results.length + ' 条');
  } catch (err) {
    const e: BusinessError = err as BusinessError;
    appendAppLog('隐私托管未启用或尚未上架（code=' + e.code + '），使用本地默认流程');
  }
}

/** 主动调起华为官方标准化隐私弹窗（需已开启隐私托管） */
export async function requestOfficialPrivacyConsent(ctx: common.UIAbilityContext): Promise<boolean> {
  const res: privacyManager.ConsentResult = await privacyManager.requestAppPrivacyConsent(ctx);
  for (const item of res.results) {
    if (item.result !== privacyManager.AppPrivacyResultType.FULL_MODE_AGREED) {
      return false;
    }
  }
  return res.results.length > 0;
}

/** 查询官方托管的隐私政策 / 用户协议 URL（未配置托管时返回空数组） */
export function getOfficialAgreementUrls(isUserAgreement: boolean): string[] {
  if (!officialPrivacySupported()) {
    return [];
  }
  try {
    const info: privacyManager.AppPrivacyMgmtInfo = privacyManager.getAppPrivacyMgmtInfo();
    const urls: string[] = [];
    for (const link of info.privacyInfo) {
      const match: boolean = isUserAgreement
        ? link.type === privacyManager.AppPrivacyLinkType.USER_AGREEMENT_LINK
        : link.type === privacyManager.AppPrivacyLinkType.PRIVACY_STATEMENT_LINK;
      if (match && link.url !== undefined && link.url !== '') {
        urls.push(link.url);
      }
    }
    return urls;
  } catch (e) {
    return [];
  }
}

export const PRIVACY_LOCAL_SUMMARY: string =
  '「音频管家」仅在本地处理蓝牙耳机连接所需信息：\n\n' +
  '1. 蓝牙权限：用于扫描、连接 OPPO / 水月雨耳机，读取电量并调节降噪等功能，仅在使用时调用。\n' +
  '2. 本地数据：耳机 MAC 地址、连接记录、设置项与壁纸仅保存在本机私有沙箱，不上传服务器，卸载应用即删除。\n' +
  '3. 相册选图：通过系统安全选择器选择图片，不获取读取整个相册的权限。\n' +
  '4. 网络请求：仅用于从官方 HTTPS 白名单域名下载产品图，不含个人身份信息。\n\n' +
  '提示：在华为开发者中心开启「隐私托管」后，此处将自动展示并跳转官方托管的《隐私政策》原文链接。';

export const AGREEMENT_LOCAL_SUMMARY: string =
  '1. 本应用为第三方独立开发的耳机控制工具，与 OPPO、一加、realme、水月雨等品牌官方无隶属或授权关系。\n' +
  '2. 用户需在遵守法律法规及耳机厂商使用规范的前提下使用本应用。\n' +
  '3. 请在华为开发者中心「协议服务」配置用户协议后，在 AppGallery Connect 关联，应用内即可自动跳转官方协议页面。';
