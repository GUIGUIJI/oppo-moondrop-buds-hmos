import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { preferences } from '@kit.ArkData';
import { GaiaClient } from '../ble/GaiaClient';
import { OppoLiveCache } from '../common/OppoLiveCache';
import { WidgetBridge } from '../common/WidgetBridge';

const DOMAIN: number = 0x0000;
const TAG: string = 'EncoBattery';

export default class EntryAbility extends UIAbility {
  private darkThemeEnabled: boolean = true;

  private applyColorMode(dark: boolean): void {
    this.darkThemeEnabled = dark;
    AppStorage.setOrCreate('dark_theme', dark);
    try {
      this.context.getApplicationContext().setColorMode(dark
        ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
        : ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'setColorMode failed');
    }
  }

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.checkWidgetLaunch(want);
    WidgetBridge.setAppContext(this.context);
    // 读取用户深浅色偏好，让应用 colorMode 与界面底色/文字色完全同步
    let dark: boolean = true;
    try {
      const hp: preferences.Preferences = preferences.getPreferencesSync(this.context, { name: 'home_settings' });
      dark = hp.getSync('dark_theme', true) as boolean;
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'read dark_theme failed');
    }
    this.applyColorMode(dark);
    // 初始化本地 KV 存储：持久化耳机 BLE 地址，实现重启后秒连
    try {
      const store: preferences.Preferences = preferences.getPreferencesSync(this.context, { name: 'audio_manager_store' });
      AppStorage.setOrCreate('kvStore', store);
      const addr: string = store.getSync('pillBleAddr', '') as string;
      AppStorage.setOrCreate('pillBleAddr', addr);
      hilog.info(DOMAIN, TAG, 'init kv store, cached addr=' + addr);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'init kv store failed');
    }
    hilog.info(DOMAIN, TAG, 'Ability onCreate');
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.checkWidgetLaunch(want);
  }

  /** 桌面电量卡片点击后拉起应用，交由主页自动连接并读取电量 */
  private checkWidgetLaunch(want: Want): void {
    try {
      const params: Record<string, Object> = want.parameters as Record<string, Object>;
      if (params !== null && params !== undefined && params['fromWidget'] === 'battery') {
        const id: string = params['formId'] as string;
        if (id !== undefined && id !== '') {
          WidgetBridge.addFormId(this.context, id);
        }
        WidgetBridge.markWidgetLaunch();
      }
    } catch (e) { /* 有意忽略 */ }
  }

  onDestroy(): void {
    // 仅应用退出时释放应用级蓝牙长连接；进出页面均保持连接
    GaiaClient.shared().disconnect();
    OppoLiveCache.closeAll();
    hilog.info(DOMAIN, TAG, 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, 'Ability onWindowStageCreate');
    windowStage.loadContent('pages/HomePage', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load content: %{public}s', JSON.stringify(err));
        return;
      }
      try {
        const win: window.Window = windowStage.getMainWindowSync();
        // 全屏布局：壁纸延伸到状态栏与手势条后方，系统栏背景透明
        win.setWindowLayoutFullScreen(true).catch((err: Error) => {
          hilog.warn(DOMAIN, TAG, 'setWindowLayoutFullScreen failed: ' + err.message);
        });
        this.applyWindowBars(win);
        this.syncAvoidArea(win);
        win.on('avoidAreaChange', (options: window.AvoidAreaOptions) => {
          if (options.type !== window.AvoidAreaType.TYPE_KEYBOARD) {
            this.syncAvoidArea(win);
          }
        });
      } catch (e) { /* 有意忽略 */ }
      hilog.info(DOMAIN, TAG, 'Content loaded');
    });
  }

  /** 透明系统栏 + 状态栏/导航条图标随主题或壁纸明暗反色 */
  private applyWindowBars(win: window.Window): void {
    try {
      const dark: boolean = AppStorage.get<boolean>('dark_theme') ?? this.darkThemeEnabled;
      const hasWallpaper: boolean = (AppStorage.get<string>('globalWallpaper') ?? '') !== '';
      const topLight: boolean = AppStorage.get<boolean>('wallpaper_top_is_light') ?? true;
      const bottomLight: boolean = AppStorage.get<boolean>('wallpaper_is_light') ?? true;
      const topDarkIcons: boolean = hasWallpaper ? !topLight : dark;
      const bottomDarkIcons: boolean = hasWallpaper ? !bottomLight : dark;
      win.setWindowSystemBarProperties({
        statusBarColor: '#00000000',
        navigationBarColor: '#00000000',
        statusBarContentColor: topDarkIcons ? '#FFFFFF' : '#000000',
        navigationBarContentColor: bottomDarkIcons ? '#FFFFFF' : '#000000'
      });
    } catch (e) { /* 有意忽略 */ }
  }

  /** 把状态栏/底部手势条实际高度写入全局 Storage，供页面精确避让；变化时同步系统栏 */
  private syncAvoidArea(win: window.Window): void {
    try {
      const sys: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const nav: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      const topVp: number = px2vp(sys.topRect.height);
      const bottomVp: number = px2vp(nav.bottomRect.height);
      AppStorage.setOrCreate('status_bar_h', topVp > 0 ? topVp : 36);
      AppStorage.setOrCreate('bottom_bar_h', bottomVp > 0 ? bottomVp : 16);
      this.applyWindowBars(win);
    } catch (e) { /* 有意忽略 */ }
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, TAG, 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, 'Ability onForeground');
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, 'Ability onBackground');
  }
}
