/**
 * 全局常量。改这里之前先确认 docs/architecture.md 里对应说明。
 */
export class AppConstants {
  static readonly BUNDLE_NAME: string = 'tech.zhongbei.familyhealth';
  static readonly APP_LABEL: string = '家康档';
  static readonly APP_LABEL_EN: string = 'FamilyHealth';
  static readonly VERSION_NAME: string = '1.0.0';
  static readonly VERSION_CODE: number = 1000000;
  static readonly ICP: string = '粤ICP备2026058800号-1A';

  static readonly PREFS_NAME: string = 'familyhealth_prefs';
  static readonly DB_NAME: string = 'familyhealth.db';
  static readonly DB_VERSION: number = 1;
  /** 报告原图加密目录（相对 filesDir） */
  static readonly IMAGE_DIR: string = 'reports';
  /** 卡片快照 / 实况窗快照 key */
  static readonly CARD_SNAPSHOT_KEY: string = 'cardSnapshot';
  static readonly LIVE_SNAPSHOT_KEY: string = 'liveSnapshot';
  /** 演示数据版本：升到新版本时 AppStore 会补种缺失的演示数据 */
  static readonly SEED_VERSION: number = 3;

  /** 免费版 / Pro 成员上限 */
  static readonly FREE_MEMBER_LIMIT: number = 2;
  static readonly PRO_MEMBER_LIMIT: number = 10;

  /** 漏服宽限可选值（分钟） */
  static readonly GRACE_OPTIONS: number[] = [15, 30, 60];
  /** 复查提醒提前天数 */
  static readonly FOLLOWUP_REMIND_DAYS: number[] = [7, 1];

  /** 应用市场详情页（上架后替换为审核通过的 appId，与 bundleName 一致） */
  static readonly STORE_URI: string =
    'store://appgallery.huawei.com/app/detail?id=tech.zhongbei.familyhealth';
  static readonly STORE_HTTP: string =
    'https://appgallery.huawei.com/app/detail?id=tech.zhongbei.familyhealth';

  /** Pro 商品（需在 AGC 后台配置自动续期订阅，商品 ID 保持一致） */
  static readonly IAP_PRODUCT_MONTHLY: string = 'familyhealth_pro_monthly';
  static readonly IAP_PRODUCT_YEARLY: string = 'familyhealth_pro_yearly';
  static readonly PRO_PRICE_TEXT_MONTHLY: string = '¥12 / 月';
  static readonly PRO_PRICE_TEXT_YEARLY: string = '¥68 / 年（首年早鸟）';

  /** 隐私合规声明（多处常驻展示，禁止改写成诊断口径） */
  static readonly DISCLAIMER: string = '本应用为个人健康信息记录工具，不提供诊断与治疗建议；指标参考区间取自报告原文，请以医生意见为准。';
  static readonly DISCLAIMER_SHORT: string = '数据仅供健康归档参考';

  /** 端侧加密说明（锁图标 bindSheet 内容） */
  static readonly ENCRYPT_NOTE: string =
    '报告原图与指标数据全部保存在本机应用沙箱，数据库使用系统加密存储（S3 安全等级）。扫描与识别全程端侧完成，不上传云端，不接入广告与第三方统计 SDK。';

  /** 联系方式 */
  static readonly FEEDBACK_EMAIL: string = 'support@zhongbei.tech';

  /** 演示数据成员主键，seed 时固定，用户删除后不再重建 */
  static readonly DEMO_SELF_ID: string = 'member_self';
  static readonly DEMO_FATHER_ID: string = 'member_father';
  static readonly DEMO_MOTHER_ID: string = 'member_mother';
}

/** AppStorage key 统一放这里，避免各处拼错字符串 */
export class StorageKeys {
  static readonly IS_DARK: string = 'fh_isDark';
  static readonly ELDER_SCALE: string = 'fh_elderScale';
  static readonly THEME_MODE: string = 'fh_themeMode';
  static readonly BREAKPOINT: string = 'fh_breakpoint';
  static readonly WINDOW_WIDTH: string = 'fh_windowWidthVp';
  static readonly WINDOW_HEIGHT: string = 'fh_windowHeightVp';
  static readonly ACTIVE_TAB: string = 'fh_activeTab';
}
