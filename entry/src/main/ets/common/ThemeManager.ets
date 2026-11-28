import { common, Configuration, ConfigurationConstant, EnvironmentCallback } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Ds } from './Design';
import { StorageKeys } from './Constants';
import { ThemeMode } from './Types';

/**
 * 主题与长辈模式管理。
 *
 * 深浅色：写 ApplicationContext.setColorMode，资源限定词（base/dark color.json）自动刷新，
 *        同时把生效结果写 AppStorage.fh_isDark 供 Canvas 等非资源场景取色。
 * 长辈模式：只改 AppStorage.fh_elderScale，页面用 Ds.fs()/Ds.vp() 读取并重排。
 */
export class ThemeManager {
  private static appContext: common.ApplicationContext | null = null;
  private static mainWindow: window.Window | null = null;
  private static effectiveDark: boolean | null = null;

  static init(appContext: common.ApplicationContext, mainWindow: window.Window | null): void {
    ThemeManager.appContext = appContext;
    ThemeManager.mainWindow = mainWindow;
    try {
      const envCallback: EnvironmentCallback = {
        onConfigurationUpdated: (config: Configuration) => {
          hilog.info(0x0001, 'FhTheme', 'config colorMode=%{public}d', config.colorMode ?? -1);
          ThemeManager.onEffectiveModeChanged(config);
        },
        onMemoryLevel: () => {
        }
      };
      appContext.on('environment', envCallback);
    } catch (_e) {
      // 非致命：跟随系统失败时保持浅色
    }
  }

  static applyMode(mode: ThemeMode): void {
    const colorMode = mode === 'light'
      ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
      : mode === 'dark'
        ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
        : ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
    try {
      ThemeManager.appContext?.setColorMode(colorMode);
    } catch (_e) {
      // 非致命
    }
    if (mode === 'light') {
      ThemeManager.effectiveDark = false;
      ThemeManager.applyChrome(false);
      AppStorage.setOrCreate(StorageKeys.IS_DARK, false);
    } else if (mode === 'dark') {
      ThemeManager.effectiveDark = true;
      ThemeManager.applyChrome(true);
      AppStorage.setOrCreate(StorageKeys.IS_DARK, true);
    } else {
      ThemeManager.effectiveDark = null;
      ThemeManager.restoreChrome();
    }
    AppStorage.setOrCreate(StorageKeys.THEME_MODE, mode);
  }

  /** 长辈大字模式：唯一入口，全 UI 依据 AppStorage 缩放 */
  static applyElderMode(enabled: boolean): void {
    AppStorage.setOrCreate(StorageKeys.ELDER_SCALE, enabled ? Ds.ELDER_SCALE : 1);
    ThemeManager.restoreChrome();
  }

  static restoreChrome(): void {
    ThemeManager.applyChrome(ThemeManager.resolveDark());
  }

  private static onEffectiveModeChanged(config: Configuration): void {
    if (config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK) {
      ThemeManager.effectiveDark = true;
      AppStorage.setOrCreate(StorageKeys.IS_DARK, true);
      ThemeManager.applyChrome(true);
    } else if (config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) {
      ThemeManager.effectiveDark = false;
      AppStorage.setOrCreate(StorageKeys.IS_DARK, false);
      ThemeManager.applyChrome(false);
    } else {
      ThemeManager.restoreChrome();
    }
  }

  private static resolveDark(): boolean {
    if (ThemeManager.effectiveDark !== null) return ThemeManager.effectiveDark;
    const rm = ThemeManager.appContext?.resourceManager;
    if (rm) {
      try {
        const argb = rm.getColorSync($r('app.color.bg_page'));
        return argb !== 0xFFF2F2F7;
      } catch (_e) {
        // 忽略
      }
    }
    return false;
  }

  private static applyChrome(dark: boolean): void {
    const win = ThemeManager.mainWindow;
    if (!win) return;
    const bg = dark ? '#000000' : '#F2F2F7';
    const fg = dark ? '#F2F2F7' : '#1C1C1E';
    AppStorage.setOrCreate(StorageKeys.IS_DARK, dark);
    try {
      win.setWindowBackgroundColor(bg);
      win.setWindowSystemBarProperties({
        statusBarColor: bg,
        statusBarContentColor: fg,
        navigationBarColor: bg,
        navigationBarContentColor: fg
      }).catch(() => {
      });
    } catch (_e) {
      // 非致命
    }
  }
}
