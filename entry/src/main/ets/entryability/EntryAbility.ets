import { AbilityConstant, common, UIAbility, Want } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { display, window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants, StorageKeys } from '../common/Constants';
import { Layout } from '../common/Layout';
import { ThemeManager } from '../common/ThemeManager';
import { BreakpointType, ThemeMode } from '../common/Types';
import { AppStore } from '../services/AppStore';

const DOMAIN = 0x0001;

/**
 * 应用入口。
 *
 * 职责：
 * 1. 首帧前同步读主题/大字模式偏好，避免先白后黑；
 * 2. 窗口断点（sm/md/lg/xl）与系统栏配色；
 * 3. 外部唤起：桌面卡片、快捷方式、通知点「已服」都通过 want.parameters 落到 Index。
 */
export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | null = null;
  private pendingTab: string = '';
  private pendingAction: string = '';

  /**
   * 首帧前同步读 themeMode / elderMode：异步 AppStore.init 落地前，界面会先按系统色渲染一帧。
   */
  private applySavedPrefsEarly(): void {
    try {
      const store = preferences.getPreferencesSync(this.context, { name: AppConstants.PREFS_NAME });
      const theme = store.getSync('themeMode', 'system') as string;
      const elder = store.getSync('elderMode', false) as boolean;
      AppStorage.setOrCreate(StorageKeys.THEME_MODE, theme);
      AppStorage.setOrCreate(StorageKeys.ELDER_SCALE, elder ? 1.2 : 1);
      if (theme === 'light' || theme === 'dark') {
        AppStorage.setOrCreate(StorageKeys.IS_DARK, theme === 'dark');
      }
    } catch (_e) {
      // 首次启动或读取失败：跟随系统
    }
  }

  private updateBreakpoint(widthPx: number, heightPx: number = 0): void {
    try {
      const d = display.getDefaultDisplaySync();
      const density = d.densityPixels > 0 ? d.densityPixels : 2;
      const widthVp = widthPx / density;
      const heightVp = heightPx > 0 ? (heightPx / density) : 0;
      const current: BreakpointType =
        (AppStorage.get<BreakpointType>(StorageKeys.BREAKPOINT) ?? 'sm') as BreakpointType;
      const bp: BreakpointType = Layout.resolveBreakpoint(widthVp, current);
      AppStorage.setOrCreate(StorageKeys.BREAKPOINT, bp);
      AppStorage.setOrCreate(StorageKeys.WINDOW_WIDTH, Math.round(widthVp));
      AppStorage.setOrCreate(StorageKeys.WINDOW_HEIGHT, Math.round(heightVp));
      AppStore.getInstance().currentBreakpoint = bp;
      AppStore.getInstance().windowWidthVp = Math.round(widthVp);
      AppStore.getInstance().windowHeightVp = Math.round(heightVp);
      hilog.debug(DOMAIN, 'FhAbility', 'bp=%{public}s width=%{public}d',
        bp, Math.round(widthVp));
    } catch (_e) {
      AppStorage.setOrCreate(StorageKeys.BREAKPOINT, 'sm');
    }
  }

  private readParam(want: Want, key: string): string {
    if (!want.parameters) return '';
    const value: Object | undefined = want.parameters[key];
    if (typeof value === 'string') return value;
    if (typeof value === 'number') return `${value}`;
    return '';
  }

  private intakeIntent(want: Want): void {
    this.pendingTab = this.readParam(want, 'tab');
    this.pendingAction = this.readParam(want, 'action');
    if (this.pendingTab || this.pendingAction) {
      AppStore.getInstance().pendingTab = this.pendingTab;
      AppStore.getInstance().pendingAction = this.pendingAction;
    }
  }

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'FhAbility', 'onCreate reason=%{public}d', launchParam.launchReason);
    this.applySavedPrefsEarly();
    this.intakeIntent(want);
    const store = AppStore.getInstance();
    store.init(this.context).catch((e: Error) => {
      hilog.error(DOMAIN, 'FhAbility', 'store init failed: %{public}s', e.message);
    });
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.intakeIntent(want);
    AppStore.getInstance().notifyExternalIntent();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'FhAbility', 'loadContent failed: %{public}s', JSON.stringify(err));
        return;
      }
      try {
        this.mainWindow = windowStage.getMainWindowSync();
        ThemeManager.init(this.context.getApplicationContext(), this.mainWindow);
        windowStage.getMainWindowSync().on('windowSizeChange', (size: window.Size) => {
          this.updateBreakpoint(size.width, size.height);
        });
        const rect = this.mainWindow.getWindowProperties().windowRect;
        this.updateBreakpoint(rect.width, rect.height);
        ThemeManager.restoreChrome();
      } catch (e) {
        hilog.error(DOMAIN, 'FhAbility', 'window setup failed: %{public}s', JSON.stringify(e));
      }
    });
  }

  onForeground(): void {
    AppStore.getInstance().onAppForeground();
  }

  onBackground(): void {
    AppStore.getInstance().onAppBackground();
  }

  onWindowStageDestroy(): void {
    this.mainWindow = null;
  }
}
