import { relationalStore, preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import {
  AppSettings,
  DoseRecord,
  DoseStatus,
  FamilyMember,
  FamilyShareGrant,
  FollowUpReminder,
  FollowUpStatus,
  Gender,
  IndicatorFlag,
  LabIndicator,
  MealTiming,
  MedFrequency,
  MedicalReport,
  MedicationPlan,
  Relation,
  ReportType,
  ShareScope,
  VitalRecord,
  VitalSource,
  VitalType
} from '../common/Types';

const DOMAIN: number = 0x0001;
const TAG: string = 'FhDatabase';
const SETTINGS_KEY: string = 'appSettingsJson';

/** 默认设置（首启 / 读取失败时的兜底）。AppStore 也用它初始化 @Trace settings。 */
export function defaultSettings(): AppSettings {
  return {
    themeMode: 'system',
    elderMode: false,
    liveViewEnabled: true,
    notificationEnabled: true,
    appLockEnabled: false,
    appLockPin: '',
    lastMemberId: '',
    proTier: 'free',
    privacyAccepted: false,
    onboarded: false,
    seedVersion: 0
  };
}

/**
 * 本地加密数据库（RelationalStore，securityLevel = S3 + encrypt = true）。
 *
 * 表：member / report / indicator / vital / medication_plan / dose_record / family_grant / follow_up。
 * 两个关键约束（ArkTS + RDB 方言）：
 * 1. `ValuesBucket` 只收 string / number；**数组一律 JSON.stringify 成 TEXT，boolean 一律 0/1**；
 * 2. 读行时逐列 getString/getLong/getDouble 且先判 isColumnNull，绝不整行反序列化。
 *
 * settings 只走 preferences（JSON 单键），因为它是「开关集合」而不是关系数据；
 * 同时镜像 themeMode / elderMode 两个独立键，供 EntryAbility 在首帧前同步读取。
 */
export class HealthDatabase {
  private rdb: relationalStore.RdbStore | null = null;
  private prefs: preferences.Preferences | null = null;
  private storeEncrypted: boolean = false;

  async init(context: common.UIAbilityContext): Promise<void> {
    if (!this.prefs) {
      this.prefs = await preferences.getPreferences(context, AppConstants.PREFS_NAME);
    }
    if (this.rdb) return;
    try {
      const encryptedConfig: relationalStore.StoreConfig = {
        name: AppConstants.DB_NAME,
        securityLevel: relationalStore.SecurityLevel.S3,
        encrypt: true
      };
      this.rdb = await relationalStore.getRdbStore(context, encryptedConfig);
      this.storeEncrypted = true;
    } catch (e) {
      // 极少数模拟器/被裁剪镜像不支持 S3 加密库：降级为非加密库保证功能可用（真机不会走这里）
      hilog.warn(DOMAIN, TAG, 'encrypted store failed, fallback to plain: %{public}s', HealthDatabase.errText(e));
      const plainConfig: relationalStore.StoreConfig = {
        name: AppConstants.DB_NAME,
        securityLevel: relationalStore.SecurityLevel.S1
      };
      this.rdb = await relationalStore.getRdbStore(context, plainConfig);
      this.storeEncrypted = false;
    }
    await this.createTables();
    hilog.info(DOMAIN, TAG, 'db ready encrypted=%{public}s', `${this.storeEncrypted}`);
  }

  isEncrypted(): boolean {
    return this.storeEncrypted;
  }

  private async createTables(): Promise<void> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return;
    await store.executeSql(`CREATE TABLE IF NOT EXISTS member (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      relation TEXT NOT NULL,
      gender TEXT NOT NULL,
      birth_date TEXT NOT NULL DEFAULT '',
      blood_type TEXT NOT NULL DEFAULT '',
      allergies_json TEXT NOT NULL DEFAULT '[]',
      chronic_json TEXT NOT NULL DEFAULT '[]',
      avatar_preset INTEGER NOT NULL DEFAULT 0,
      is_shared_remote INTEGER NOT NULL DEFAULT 0,
      updated_at INTEGER NOT NULL DEFAULT 0
    )`);
    await store.executeSql(`CREATE TABLE IF NOT EXISTS report (
      id TEXT PRIMARY KEY,
      member_id TEXT NOT NULL,
      report_type TEXT NOT NULL,
      hospital_name TEXT NOT NULL DEFAULT '',
      department TEXT NOT NULL DEFAULT '',
      exam_date TEXT NOT NULL DEFAULT '',
      image_paths_json TEXT NOT NULL DEFAULT '[]',
      follow_up_date TEXT NOT NULL DEFAULT '',
      abnormal_count INTEGER NOT NULL DEFAULT 0,
      indicator_count INTEGER NOT NULL DEFAULT 0,
      note TEXT NOT NULL DEFAULT '',
      created_at INTEGER NOT NULL DEFAULT 0,
      updated_at INTEGER NOT NULL DEFAULT 0
    )`);
    await store.executeSql(`CREATE TABLE IF NOT EXISTS indicator (
      id TEXT PRIMARY KEY,
      report_id TEXT NOT NULL,
      member_id TEXT NOT NULL,
      standard_code TEXT NOT NULL,
      display_name TEXT NOT NULL,
      value_numeric REAL NOT NULL DEFAULT 0,
      value_text TEXT NOT NULL DEFAULT '',
      unit TEXT NOT NULL DEFAULT '',
      ref_low REAL NOT NULL DEFAULT 0,
      ref_high REAL NOT NULL DEFAULT 0,
      ref_text TEXT NOT NULL DEFAULT '',
      flag TEXT NOT NULL DEFAULT 'UNKNOWN',
      ocr_confidence REAL NOT NULL DEFAULT 0,
      exam_date TEXT NOT NULL DEFAULT ''
    )`);
    await store.executeSql(`CREATE TABLE IF NOT EXISTS vital (
      id TEXT PRIMARY KEY,
      member_id TEXT NOT NULL,
      vital_type TEXT NOT NULL,
      primary_value REAL NOT NULL DEFAULT 0,
      secondary_value REAL NOT NULL DEFAULT 0,
      unit TEXT NOT NULL DEFAULT '',
      context_tag TEXT NOT NULL DEFAULT '',
      source TEXT NOT NULL DEFAULT 'MANUAL',
      measured_at INTEGER NOT NULL DEFAULT 0
    )`);
    await store.executeSql(`CREATE TABLE IF NOT EXISTS medication_plan (
      id TEXT PRIMARY KEY,
      member_id TEXT NOT NULL,
      drug_name TEXT NOT NULL,
      dosage_text TEXT NOT NULL DEFAULT '',
      meal_timing TEXT NOT NULL DEFAULT 'ANYTIME',
      schedule_times_json TEXT NOT NULL DEFAULT '[]',
      frequency TEXT NOT NULL DEFAULT 'DAILY',
      start_date TEXT NOT NULL DEFAULT '',
      end_date TEXT NOT NULL DEFAULT '',
      grace_minutes INTEGER NOT NULL DEFAULT 30,
      is_active INTEGER NOT NULL DEFAULT 1,
      note TEXT NOT NULL DEFAULT '',
      created_at INTEGER NOT NULL DEFAULT 0
    )`);
    await store.executeSql(`CREATE TABLE IF NOT EXISTS dose_record (
      id TEXT PRIMARY KEY,
      plan_id TEXT NOT NULL,
      member_id TEXT NOT NULL,
      planned_time INTEGER NOT NULL DEFAULT 0,
      status TEXT NOT NULL DEFAULT 'PENDING',
      confirmed_at INTEGER NOT NULL DEFAULT 0,
      confirm_channel TEXT NOT NULL DEFAULT '',
      alert_sent INTEGER NOT NULL DEFAULT 0
    )`);
    await store.executeSql(`CREATE TABLE IF NOT EXISTS family_grant (
      grant_id TEXT PRIMARY KEY,
      owner_member_id TEXT NOT NULL,
      guardian_name TEXT NOT NULL DEFAULT '',
      scopes_json TEXT NOT NULL DEFAULT '[]',
      invite_code TEXT NOT NULL DEFAULT '',
      status TEXT NOT NULL DEFAULT 'ACTIVE',
      created_at INTEGER NOT NULL DEFAULT 0
    )`);
    await store.executeSql(`CREATE TABLE IF NOT EXISTS follow_up (
      id TEXT PRIMARY KEY,
      member_id TEXT NOT NULL,
      report_id TEXT NOT NULL DEFAULT '',
      hospital_name TEXT NOT NULL DEFAULT '',
      title TEXT NOT NULL DEFAULT '',
      due_date TEXT NOT NULL DEFAULT '',
      status TEXT NOT NULL DEFAULT 'UPCOMING',
      remind_days INTEGER NOT NULL DEFAULT 7
    )`);
    // 高频查询索引：按成员取档案、按成员+指标取趋势、按成员取今日剂量
    await store.executeSql('CREATE INDEX IF NOT EXISTS idx_report_member ON report(member_id, exam_date)');
    await store.executeSql('CREATE INDEX IF NOT EXISTS idx_indicator_member ON indicator(member_id, standard_code)');
    await store.executeSql('CREATE INDEX IF NOT EXISTS idx_indicator_report ON indicator(report_id)');
    await store.executeSql('CREATE INDEX IF NOT EXISTS idx_vital_member ON vital(member_id, measured_at)');
    await store.executeSql('CREATE INDEX IF NOT EXISTS idx_dose_member ON dose_record(member_id, planned_time)');
    await store.executeSql('CREATE INDEX IF NOT EXISTS idx_dose_plan ON dose_record(plan_id, planned_time)');
    await store.executeSql('CREATE INDEX IF NOT EXISTS idx_followup_member ON follow_up(member_id, due_date)');
  }

  // ================================================================ settings

  async loadSettings(): Promise<AppSettings> {
    const fallback: AppSettings = defaultSettings();
    if (!this.prefs) return fallback;
    try {
      const raw: string = await this.prefs.get(SETTINGS_KEY, '') as string;
      if (!raw || raw.length === 0) return fallback;
      const parsed: AppSettings = JSON.parse(raw) as AppSettings;
      if (!parsed) return fallback;
      return HealthDatabase.normalizeSettings(parsed, fallback);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'loadSettings failed: %{public}s', HealthDatabase.errText(e));
      return fallback;
    }
  }

  private static normalizeSettings(parsed: AppSettings, fallback: AppSettings): AppSettings {
    const theme: string = typeof parsed.themeMode === 'string' ? parsed.themeMode : fallback.themeMode;
    const pro: string = typeof parsed.proTier === 'string' ? parsed.proTier : fallback.proTier;
    return {
      themeMode: theme === 'light' || theme === 'dark' || theme === 'system' ? theme : 'system',
      elderMode: parsed.elderMode === true,
      liveViewEnabled: parsed.liveViewEnabled !== false,
      notificationEnabled: parsed.notificationEnabled !== false,
      appLockEnabled: parsed.appLockEnabled === true,
      appLockPin: typeof parsed.appLockPin === 'string' ? parsed.appLockPin : '',
      lastMemberId: typeof parsed.lastMemberId === 'string' ? parsed.lastMemberId : '',
      proTier: pro === 'monthly' || pro === 'yearly' ? pro : 'free',
      privacyAccepted: parsed.privacyAccepted === true,
      onboarded: parsed.onboarded === true,
      seedVersion: typeof parsed.seedVersion === 'number' ? parsed.seedVersion : 0
    };
  }

  async saveSettings(settings: AppSettings): Promise<void> {
    if (!this.prefs) return;
    try {
      await this.prefs.put(SETTINGS_KEY, JSON.stringify(settings));
      // 镜像给 EntryAbility 首帧同步读（applySavedPrefsEarly）
      await this.prefs.put('themeMode', settings.themeMode);
      await this.prefs.put('elderMode', settings.elderMode);
      await this.prefs.put('lastMemberId', settings.lastMemberId);
      await this.prefs.flush();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'saveSettings failed: %{public}s', HealthDatabase.errText(e));
    }
  }

  // ================================================================ 通用偏好

  async getStringPref(key: string, fallback: string): Promise<string> {
    if (!this.prefs) return fallback;
    try {
      const value: preferences.ValueType = await this.prefs.get(key, fallback);
      return typeof value === 'string' ? value : fallback;
    } catch (_e) {
      return fallback;
    }
  }

  async setStringPref(key: string, value: string): Promise<void> {
    if (!this.prefs) return;
    try {
      await this.prefs.put(key, value);
      await this.prefs.flush();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'setStringPref(%{public}s) failed: %{public}s', key, HealthDatabase.errText(e));
    }
  }

  async removePref(key: string): Promise<void> {
    if (!this.prefs) return;
    try {
      await this.prefs.delete(key);
      await this.prefs.flush();
    } catch (_e) {
      // 删除失败不阻塞
    }
  }

  // ================================================================ member

  async listMembers(): Promise<FamilyMember[]> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return [];
    const predicates = new relationalStore.RdbPredicates('member');
    predicates.orderByAsc('updated_at');
    const rs: relationalStore.ResultSet = await store.query(predicates);
    const out: FamilyMember[] = [];
    try {
      while (rs.goToNextRow()) {
        out.push({
          id: HealthDatabase.str(rs, 'id'),
          name: HealthDatabase.str(rs, 'name'),
          relation: HealthDatabase.relation(rs, 'relation'),
          gender: HealthDatabase.gender(rs, 'gender'),
          birthDate: HealthDatabase.str(rs, 'birth_date'),
          bloodType: HealthDatabase.str(rs, 'blood_type'),
          allergies: HealthDatabase.strArray(rs, 'allergies_json'),
          chronicTags: HealthDatabase.strArray(rs, 'chronic_json'),
          avatarPreset: HealthDatabase.num(rs, 'avatar_preset'),
          isSharedRemote: HealthDatabase.bool(rs, 'is_shared_remote'),
          updatedAt: HealthDatabase.num(rs, 'updated_at')
        });
      }
    } finally {
      rs.close();
    }
    // 本人永远排第一，其余按录入顺序
    const selfs: FamilyMember[] = out.filter((m: FamilyMember) => m.relation === 'SELF');
    const others: FamilyMember[] = out.filter((m: FamilyMember) => m.relation !== 'SELF');
    return selfs.concat(others);
  }

  async getMember(id: string): Promise<FamilyMember | null> {
    const list: FamilyMember[] = await this.listMembers();
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === id) return list[i];
    }
    return null;
  }

  async upsertMember(member: FamilyMember): Promise<void> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return;
    const bucket: relationalStore.ValuesBucket = {
      'id': member.id,
      'name': member.name,
      'relation': member.relation,
      'gender': member.gender,
      'birth_date': member.birthDate,
      'blood_type': member.bloodType,
      'allergies_json': JSON.stringify(member.allergies ? member.allergies : []),
      'chronic_json': JSON.stringify(member.chronicTags ? member.chronicTags : []),
      'avatar_preset': member.avatarPreset,
      'is_shared_remote': member.isSharedRemote ? 1 : 0,
      'updated_at': member.updatedAt
    };
    await store.insert('member', bucket, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async deleteMemberCascade(memberId: string): Promise<void> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return;
    const memberPred = new relationalStore.RdbPredicates('member');
    memberPred.equalTo('id', memberId);
    await store.delete(memberPred);
    const reportPred = new relationalStore.RdbPredicates('report');
    reportPred.equalTo('member_id', memberId);
    await store.delete(reportPred);
    const indicatorPred = new relationalStore.RdbPredicates('indicator');
    indicatorPred.equalTo('member_id', memberId);
    await store.delete(indicatorPred);
    const vitalPred = new relationalStore.RdbPredicates('vital');
    vitalPred.equalTo('member_id', memberId);
    await store.delete(vitalPred);
    const planPred = new relationalStore.RdbPredicates('medication_plan');
    planPred.equalTo('member_id', memberId);
    await store.delete(planPred);
    const dosePred = new relationalStore.RdbPredicates('dose_record');
    dosePred.equalTo('member_id', memberId);
    await store.delete(dosePred);
    const followPred = new relationalStore.RdbPredicates('follow_up');
    followPred.equalTo('member_id', memberId);
    await store.delete(followPred);
    const grantPred = new relationalStore.RdbPredicates('family_grant');
    grantPred.equalTo('owner_member_id', memberId);
    await store.delete(grantPred);
  }

  // ================================================================ report

  async listReports(memberId: string): Promise<MedicalReport[]> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return [];
    const predicates = new relationalStore.RdbPredicates('report');
    predicates.equalTo('member_id', memberId);
    predicates.orderByDesc('exam_date');
    predicates.orderByDesc('created_at');
    const rs: relationalStore.ResultSet = await store.query(predicates);
    const out: MedicalReport[] = [];
    try {
      while (rs.goToNextRow()) {
        out.push({
          id: HealthDatabase.str(rs, 'id'),
          memberId: HealthDatabase.str(rs, 'member_id'),
          reportType: HealthDatabase.reportType(rs, 'report_type'),
          hospitalName: HealthDatabase.str(rs, 'hospital_name'),
          department: HealthDatabase.str(rs, 'department'),
          examDate: HealthDatabase.str(rs, 'exam_date'),
          imagePaths: HealthDatabase.strArray(rs, 'image_paths_json'),
          followUpDate: HealthDatabase.str(rs, 'follow_up_date'),
          abnormalCount: HealthDatabase.num(rs, 'abnormal_count'),
          indicatorCount: HealthDatabase.num(rs, 'indicator_count'),
          note: HealthDatabase.str(rs, 'note'),
          createdAt: HealthDatabase.num(rs, 'created_at'),
          updatedAt: HealthDatabase.num(rs, 'updated_at')
        });
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async getReport(id: string): Promise<MedicalReport | null> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return null;
    const predicates = new relationalStore.RdbPredicates('report');
    predicates.equalTo('id', id);
    const rs: relationalStore.ResultSet = await store.query(predicates);
    let found: MedicalReport | null = null;
    try {
      if (rs.goToNextRow()) {
        found = {
          id: HealthDatabase.str(rs, 'id'),
          memberId: HealthDatabase.str(rs, 'member_id'),
          reportType: HealthDatabase.reportType(rs, 'report_type'),
          hospitalName: HealthDatabase.str(rs, 'hospital_name'),
          department: HealthDatabase.str(rs, 'department'),
          examDate: HealthDatabase.str(rs, 'exam_date'),
          imagePaths: HealthDatabase.strArray(rs, 'image_paths_json'),
          followUpDate: HealthDatabase.str(rs, 'follow_up_date'),
          abnormalCount: HealthDatabase.num(rs, 'abnormal_count'),
          indicatorCount: HealthDatabase.num(rs, 'indicator_count'),
          note: HealthDatabase.str(rs, 'note'),
          createdAt: HealthDatabase.num(rs, 'created_at'),
          updatedAt: HealthDatabase.num(rs, 'updated_at')
        };
      }
    } finally {
      rs.close();
    }
    return found;
  }

  async upsertReport(report: MedicalReport): Promise<void> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return;
    const bucket: relationalStore.ValuesBucket = {
      'id': report.id,
      'member_id': report.memberId,
      'report_type': report.reportType,
      'hospital_name': report.hospitalName,
      'department': report.department,
      'exam_date': report.examDate,
      'image_paths_json': JSON.stringify(report.imagePaths ? report.imagePaths : []),
      'follow_up_date': report.followUpDate,
      'abnormal_count': report.abnormalCount,
      'indicator_count': report.indicatorCount,
      'note': report.note,
      'created_at': report.createdAt,
      'updated_at': report.updatedAt
    };
    await store.insert('report', bucket, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async deleteReportCascade(reportId: string): Promise<void> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return;
    const reportPred = new relationalStore.RdbPredicates('report');
    reportPred.equalTo('id', reportId);
    await store.delete(reportPred);
    const indicatorPred = new relationalStore.RdbPredicates('indicator');
    indicatorPred.equalTo('report_id', reportId);
    await store.delete(indicatorPred);
    const followPred = new relationalStore.RdbPredicates('follow_up');
    followPred.equalTo('report_id', reportId);
    await store.delete(followPred);
  }

  // ================================================================ indicator

  async listIndicators(memberId: string): Promise<LabIndicator[]> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return [];
    const predicates = new relationalStore.RdbPredicates('indicator');
    predicates.equalTo('member_id', memberId);
    predicates.orderByDesc('exam_date');
    const rs: relationalStore.ResultSet = await store.query(predicates);
    return HealthDatabase.readIndicators(rs);
  }

  async listIndicatorsByReport(reportId: string): Promise<LabIndicator[]> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return [];
    const predicates = new relationalStore.RdbPredicates('indicator');
    predicates.equalTo('report_id', reportId);
    const rs: relationalStore.ResultSet = await store.query(predicates);
    return HealthDatabase.readIndicators(rs);
  }

  async getIndicator(id: string): Promise<LabIndicator | null> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return null;
    const predicates = new relationalStore.RdbPredicates('indicator');
    predicates.equalTo('id', id);
    const rs: relationalStore.ResultSet = await store.query(predicates);
    const list: LabIndicator[] = HealthDatabase.readIndicators(rs);
    return list.length > 0 ? list[0] : null;
  }

  private static readIndicators(rs: relationalStore.ResultSet): LabIndicator[] {
    const out: LabIndicator[] = [];
    try {
      while (rs.goToNextRow()) {
        out.push({
          id: HealthDatabase.str(rs, 'id'),
          reportId: HealthDatabase.str(rs, 'report_id'),
          memberId: HealthDatabase.str(rs, 'member_id'),
          standardCode: HealthDatabase.str(rs, 'standard_code'),
          displayName: HealthDatabase.str(rs, 'display_name'),
          valueNumeric: HealthDatabase.decimal(rs, 'value_numeric'),
          valueText: HealthDatabase.str(rs, 'value_text'),
          unit: HealthDatabase.str(rs, 'unit'),
          refLow: HealthDatabase.decimal(rs, 'ref_low'),
          refHigh: HealthDatabase.decimal(rs, 'ref_high'),
          refText: HealthDatabase.str(rs, 'ref_text'),
          flag: HealthDatabase.flag(rs, 'flag'),
          ocrConfidence: HealthDatabase.decimal(rs, 'ocr_confidence'),
          examDate: HealthDatabase.str(rs, 'exam_date')
        });
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async upsertIndicator(indicator: LabIndicator): Promise<void> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return;
    await store.insert('indicator', HealthDatabase.indicatorBucket(indicator),
      relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async upsertIndicators(indicators: LabIndicator[]): Promise<void> {
    for (let i = 0; i < indicators.length; i++) {
      await this.upsertIndicator(indicators[i]);
    }
  }

  async deleteIndicator(id: string): Promise<void> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return;
    const pred = new relationalStore.RdbPredicates('indicator');
    pred.equalTo('id', id);
    await store.delete(pred);
  }

  async updateIndicatorsExamDate(reportId: string, examDate: string): Promise<void> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return;
    const bucket: relationalStore.ValuesBucket = { 'exam_date': examDate };
    const pred = new relationalStore.RdbPredicates('indicator');
    pred.equalTo('report_id', reportId);
    await store.update(bucket, pred);
  }

  private static indicatorBucket(indicator: LabIndicator): relationalStore.ValuesBucket {
    const bucket: relationalStore.ValuesBucket = {
      'id': indicator.id,
      'report_id': indicator.reportId,
      'member_id': indicator.memberId,
      'standard_code': indicator.standardCode,
      'display_name': indicator.displayName,
      'value_numeric': indicator.valueNumeric,
      'value_text': indicator.valueText,
      'unit': indicator.unit,
      'ref_low': indicator.refLow,
      'ref_high': indicator.refHigh,
      'ref_text': indicator.refText,
      'flag': indicator.flag,
      'ocr_confidence': indicator.ocrConfidence,
      'exam_date': indicator.examDate
    };
    return bucket;
  }

  // ================================================================ vital

  async listVitals(memberId: string): Promise<VitalRecord[]> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return [];
    const predicates = new relationalStore.RdbPredicates('vital');
    predicates.equalTo('member_id', memberId);
    predicates.orderByDesc('measured_at');
    const rs: relationalStore.ResultSet = await store.query(predicates);
    const out: VitalRecord[] = [];
    try {
      while (rs.goToNextRow()) {
        out.push({
          id: HealthDatabase.str(rs, 'id'),
          memberId: HealthDatabase.str(rs, 'member_id'),
          vitalType: HealthDatabase.vitalType(rs, 'vital_type'),
          primaryValue: HealthDatabase.decimal(rs, 'primary_value'),
          secondaryValue: HealthDatabase.decimal(rs, 'secondary_value'),
          unit: HealthDatabase.str(rs, 'unit'),
          contextTag: HealthDatabase.str(rs, 'context_tag'),
          source: HealthDatabase.vitalSource(rs, 'source'),
          measuredAt: HealthDatabase.num(rs, 'measured_at')
        });
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async upsertVital(vital: VitalRecord): Promise<void> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return;
    const bucket: relationalStore.ValuesBucket = {
      'id': vital.id,
      'member_id': vital.memberId,
      'vital_type': vital.vitalType,
      'primary_value': vital.primaryValue,
      'secondary_value': vital.secondaryValue,
      'unit': vital.unit,
      'context_tag': vital.contextTag,
      'source': vital.source,
      'measured_at': vital.measuredAt
    };
    await store.insert('vital', bucket, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async deleteVital(id: string): Promise<void> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return;
    const pred = new relationalStore.RdbPredicates('vital');
    pred.equalTo('id', id);
    await store.delete(pred);
  }

  // ================================================================ medication_plan

  async listPlans(memberId: string): Promise<MedicationPlan[]> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return [];
    const predicates = new relationalStore.RdbPredicates('medication_plan');
    predicates.equalTo('member_id', memberId);
    predicates.orderByDesc('is_active');
    predicates.orderByDesc('created_at');
    const rs: relationalStore.ResultSet = await store.query(predicates);
    return HealthDatabase.readPlans(rs);
  }

  async listAllPlans(): Promise<MedicationPlan[]> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return [];
    const predicates = new relationalStore.RdbPredicates('medication_plan');
    predicates.orderByAsc('member_id');
    predicates.orderByAsc('created_at');
    const rs: relationalStore.ResultSet = await store.query(predicates);
    return HealthDatabase.readPlans(rs);
  }

  async getPlan(id: string): Promise<MedicationPlan | null> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return null;
    const predicates = new relationalStore.RdbPredicates('medication_plan');
    predicates.equalTo('id', id);
    const rs: relationalStore.ResultSet = await store.query(predicates);
    const list: MedicationPlan[] = HealthDatabase.readPlans(rs);
    return list.length > 0 ? list[0] : null;
  }

  private static readPlans(rs: relationalStore.ResultSet): MedicationPlan[] {
    const out: MedicationPlan[] = [];
    try {
      while (rs.goToNextRow()) {
        out.push({
          id: HealthDatabase.str(rs, 'id'),
          memberId: HealthDatabase.str(rs, 'member_id'),
          drugName: HealthDatabase.str(rs, 'drug_name'),
          dosageText: HealthDatabase.str(rs, 'dosage_text'),
          mealTiming: HealthDatabase.mealTiming(rs, 'meal_timing'),
          scheduleTimes: HealthDatabase.strArray(rs, 'schedule_times_json'),
          frequency: HealthDatabase.frequency(rs, 'frequency'),
          startDate: HealthDatabase.str(rs, 'start_date'),
          endDate: HealthDatabase.str(rs, 'end_date'),
          graceMinutes: HealthDatabase.num(rs, 'grace_minutes'),
          isActive: HealthDatabase.bool(rs, 'is_active'),
          note: HealthDatabase.str(rs, 'note'),
          createdAt: HealthDatabase.num(rs, 'created_at')
        });
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async upsertPlan(plan: MedicationPlan): Promise<void> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return;
    const bucket: relationalStore.ValuesBucket = {
      'id': plan.id,
      'member_id': plan.memberId,
      'drug_name': plan.drugName,
      'dosage_text': plan.dosageText,
      'meal_timing': plan.mealTiming,
      'schedule_times_json': JSON.stringify(plan.scheduleTimes ? plan.scheduleTimes : []),
      'frequency': plan.frequency,
      'start_date': plan.startDate,
      'end_date': plan.endDate,
      'grace_minutes': plan.graceMinutes,
      'is_active': plan.isActive ? 1 : 0,
      'note': plan.note,
      'created_at': plan.createdAt
    };
    await store.insert('medication_plan', bucket, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async deletePlanCascade(planId: string): Promise<void> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return;
    const planPred = new relationalStore.RdbPredicates('medication_plan');
    planPred.equalTo('id', planId);
    await store.delete(planPred);
    const dosePred = new relationalStore.RdbPredicates('dose_record');
    dosePred.equalTo('plan_id', planId);
    await store.delete(dosePred);
  }

  // ================================================================ dose_record

  async listDosesRange(memberId: string, fromMs: number, toMs: number): Promise<DoseRecord[]> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return [];
    const predicates = new relationalStore.RdbPredicates('dose_record');
    predicates.equalTo('member_id', memberId);
    predicates.greaterThanOrEqualTo('planned_time', fromMs);
    predicates.lessThan('planned_time', toMs);
    predicates.orderByAsc('planned_time');
    const rs: relationalStore.ResultSet = await store.query(predicates);
    return HealthDatabase.readDoses(rs);
  }

  async listDosesBefore(memberId: string, fromMs: number, toMs: number): Promise<DoseRecord[]> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return [];
    const predicates = new relationalStore.RdbPredicates('dose_record');
    predicates.equalTo('member_id', memberId);
    predicates.greaterThanOrEqualTo('planned_time', fromMs);
    predicates.lessThan('planned_time', toMs);
    predicates.orderByDesc('planned_time');
    const rs: relationalStore.ResultSet = await store.query(predicates);
    return HealthDatabase.readDoses(rs);
  }

  async listDosesByPlan(planId: string): Promise<DoseRecord[]> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return [];
    const predicates = new relationalStore.RdbPredicates('dose_record');
    predicates.equalTo('plan_id', planId);
    predicates.orderByDesc('planned_time');
    const rs: relationalStore.ResultSet = await store.query(predicates);
    return HealthDatabase.readDoses(rs);
  }

  async getDose(id: string): Promise<DoseRecord | null> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return null;
    const predicates = new relationalStore.RdbPredicates('dose_record');
    predicates.equalTo('id', id);
    const rs: relationalStore.ResultSet = await store.query(predicates);
    const list: DoseRecord[] = HealthDatabase.readDoses(rs);
    return list.length > 0 ? list[0] : null;
  }

  /** 同 plan + 同计划时间只有一个剂量实例（今日剂量生成时用于复用）。 */
  async findDose(planId: string, plannedTime: number): Promise<DoseRecord | null> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return null;
    const predicates = new relationalStore.RdbPredicates('dose_record');
    predicates.equalTo('plan_id', planId);
    predicates.equalTo('planned_time', plannedTime);
    const rs: relationalStore.ResultSet = await store.query(predicates);
    const list: DoseRecord[] = HealthDatabase.readDoses(rs);
    return list.length > 0 ? list[0] : null;
  }

  private static readDoses(rs: relationalStore.ResultSet): DoseRecord[] {
    const out: DoseRecord[] = [];
    try {
      while (rs.goToNextRow()) {
        out.push({
          id: HealthDatabase.str(rs, 'id'),
          planId: HealthDatabase.str(rs, 'plan_id'),
          memberId: HealthDatabase.str(rs, 'member_id'),
          plannedTime: HealthDatabase.num(rs, 'planned_time'),
          status: HealthDatabase.doseStatus(rs, 'status'),
          confirmedAt: HealthDatabase.num(rs, 'confirmed_at'),
          confirmChannel: HealthDatabase.str(rs, 'confirm_channel'),
          alertSent: HealthDatabase.bool(rs, 'alert_sent')
        });
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async upsertDose(dose: DoseRecord): Promise<void> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return;
    await store.insert('dose_record', HealthDatabase.doseBucket(dose),
      relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async upsertDoses(doses: DoseRecord[]): Promise<void> {
    for (let i = 0; i < doses.length; i++) {
      await this.upsertDose(doses[i]);
    }
  }

  private static doseBucket(dose: DoseRecord): relationalStore.ValuesBucket {
    const bucket: relationalStore.ValuesBucket = {
      'id': dose.id,
      'plan_id': dose.planId,
      'member_id': dose.memberId,
      'planned_time': dose.plannedTime,
      'status': dose.status,
      'confirmed_at': dose.confirmedAt,
      'confirm_channel': dose.confirmChannel,
      'alert_sent': dose.alertSent ? 1 : 0
    };
    return bucket;
  }

  /** 重排今日剂量：只清掉还没被确认的实例，保留 TAKEN/SKIPPED/MISSED 的历史。 */
  async deletePendingDosesByPlan(planId: string): Promise<void> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return;
    const pred = new relationalStore.RdbPredicates('dose_record');
    pred.equalTo('plan_id', planId);
    pred.equalTo('status', 'PENDING');
    await store.delete(pred);
    const snoozed = new relationalStore.RdbPredicates('dose_record');
    snoozed.equalTo('plan_id', planId);
    snoozed.equalTo('status', 'SNOOZED');
    await store.delete(snoozed);
  }

  async deleteDose(id: string): Promise<void> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return;
    const pred = new relationalStore.RdbPredicates('dose_record');
    pred.equalTo('id', id);
    await store.delete(pred);
  }

  // ================================================================ family_grant

  async listGrants(): Promise<FamilyShareGrant[]> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return [];
    const predicates = new relationalStore.RdbPredicates('family_grant');
    predicates.orderByDesc('created_at');
    const rs: relationalStore.ResultSet = await store.query(predicates);
    const out: FamilyShareGrant[] = [];
    try {
      while (rs.goToNextRow()) {
        out.push({
          grantId: HealthDatabase.str(rs, 'grant_id'),
          ownerMemberId: HealthDatabase.str(rs, 'owner_member_id'),
          guardianName: HealthDatabase.str(rs, 'guardian_name'),
          scopes: HealthDatabase.scopeArray(rs, 'scopes_json'),
          inviteCode: HealthDatabase.str(rs, 'invite_code'),
          status: HealthDatabase.str(rs, 'status'),
          createdAt: HealthDatabase.num(rs, 'created_at')
        });
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async getGrant(grantId: string): Promise<FamilyShareGrant | null> {
    const list: FamilyShareGrant[] = await this.listGrants();
    for (let i = 0; i < list.length; i++) {
      if (list[i].grantId === grantId) return list[i];
    }
    return null;
  }

  async upsertGrant(grant: FamilyShareGrant): Promise<void> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return;
    const bucket: relationalStore.ValuesBucket = {
      'grant_id': grant.grantId,
      'owner_member_id': grant.ownerMemberId,
      'guardian_name': grant.guardianName,
      'scopes_json': JSON.stringify(grant.scopes ? grant.scopes : []),
      'invite_code': grant.inviteCode,
      'status': grant.status,
      'created_at': grant.createdAt
    };
    await store.insert('family_grant', bucket, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async deleteGrant(grantId: string): Promise<void> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return;
    const pred = new relationalStore.RdbPredicates('family_grant');
    pred.equalTo('grant_id', grantId);
    await store.delete(pred);
  }

  // ================================================================ follow_up

  async listFollowUps(memberId: string): Promise<FollowUpReminder[]> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return [];
    // UPCOMING 优先（CASE 排在 ORDER BY 里，不能用 RdbPredicates 的字典序）
    const sql: string = `SELECT * FROM follow_up WHERE member_id = ?
      ORDER BY CASE WHEN status = 'UPCOMING' THEN 0 ELSE 1 END, due_date ASC`;
    const rs: relationalStore.ResultSet = await store.querySql(sql, [memberId]);
    const out: FollowUpReminder[] = [];
    try {
      while (rs.goToNextRow()) {
        out.push({
          id: HealthDatabase.str(rs, 'id'),
          memberId: HealthDatabase.str(rs, 'member_id'),
          reportId: HealthDatabase.str(rs, 'report_id'),
          hospitalName: HealthDatabase.str(rs, 'hospital_name'),
          title: HealthDatabase.str(rs, 'title'),
          dueDate: HealthDatabase.str(rs, 'due_date'),
          status: HealthDatabase.followStatus(rs, 'status'),
          remindDays: HealthDatabase.num(rs, 'remind_days')
        });
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async upsertFollowUp(item: FollowUpReminder): Promise<void> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return;
    const bucket: relationalStore.ValuesBucket = {
      'id': item.id,
      'member_id': item.memberId,
      'report_id': item.reportId,
      'hospital_name': item.hospitalName,
      'title': item.title,
      'due_date': item.dueDate,
      'status': item.status,
      'remind_days': item.remindDays
    };
    await store.insert('follow_up', bucket, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async getFollowUp(id: string): Promise<FollowUpReminder | null> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return null;
    const pred = new relationalStore.RdbPredicates('follow_up');
    pred.equalTo('id', id);
    const rs: relationalStore.ResultSet = await store.query(pred);
    let found: FollowUpReminder | null = null;
    try {
      if (rs.goToNextRow()) {
        found = {
          id: HealthDatabase.str(rs, 'id'),
          memberId: HealthDatabase.str(rs, 'member_id'),
          reportId: HealthDatabase.str(rs, 'report_id'),
          hospitalName: HealthDatabase.str(rs, 'hospital_name'),
          title: HealthDatabase.str(rs, 'title'),
          dueDate: HealthDatabase.str(rs, 'due_date'),
          status: HealthDatabase.followStatus(rs, 'status'),
          remindDays: HealthDatabase.num(rs, 'remind_days')
        };
      }
    } finally {
      rs.close();
    }
    return found;
  }

  // ================================================================ 抹除

  async clearBusinessData(): Promise<void> {
    const store: relationalStore.RdbStore | null = this.rdb;
    if (!store) return;
    const tables: string[] = [
      'dose_record', 'medication_plan', 'follow_up', 'indicator', 'report', 'vital', 'family_grant', 'member'
    ];
    for (let i = 0; i < tables.length; i++) {
      try {
        const pred = new relationalStore.RdbPredicates(tables[i]);
        await store.delete(pred);
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'clear %{public}s failed: %{public}s', tables[i], HealthDatabase.errText(e));
      }
    }
    hilog.info(DOMAIN, TAG, 'business data cleared');
  }

  // ================================================================ 行读取工具

  private static str(rs: relationalStore.ResultSet, column: string): string {
    const idx: number = rs.getColumnIndex(column);
    if (idx < 0) return '';
    if (rs.isColumnNull(idx)) return '';
    return rs.getString(idx);
  }

  private static num(rs: relationalStore.ResultSet, column: string): number {
    const idx: number = rs.getColumnIndex(column);
    if (idx < 0) return 0;
    if (rs.isColumnNull(idx)) return 0;
    return rs.getLong(idx);
  }

  private static decimal(rs: relationalStore.ResultSet, column: string): number {
    const idx: number = rs.getColumnIndex(column);
    if (idx < 0) return 0;
    if (rs.isColumnNull(idx)) return 0;
    return rs.getDouble(idx);
  }

  private static bool(rs: relationalStore.ResultSet, column: string): boolean {
    return HealthDatabase.num(rs, column) === 1;
  }

  private static strArray(rs: relationalStore.ResultSet, column: string): string[] {
    const raw: string = HealthDatabase.str(rs, column);
    if (!raw || raw.length === 0) return [];
    try {
      const parsed: string[] = JSON.parse(raw) as string[];
      if (!Array.isArray(parsed)) return [];
      const out: string[] = [];
      for (let i = 0; i < parsed.length; i++) {
        if (typeof parsed[i] === 'string') out.push(parsed[i]);
      }
      return out;
    } catch (_e) {
      return [];
    }
  }

  private static scopeArray(rs: relationalStore.ResultSet, column: string): ShareScope[] {
    const raw: string[] = HealthDatabase.strArray(rs, column);
    const out: ShareScope[] = [];
    for (let i = 0; i < raw.length; i++) {
      if (raw[i] === 'MEDICATION' || raw[i] === 'VITALS' || raw[i] === 'REPORTS') {
        out.push(raw[i] as ShareScope);
      }
    }
    return out;
  }

  private static relation(rs: relationalStore.ResultSet, column: string): Relation {
    const raw: string = HealthDatabase.str(rs, column);
    if (raw === 'SELF' || raw === 'FATHER' || raw === 'MOTHER' || raw === 'SPOUSE' || raw === 'CHILD') {
      return raw;
    }
    return 'OTHER';
  }

  private static gender(rs: relationalStore.ResultSet, column: string): Gender {
    const raw: string = HealthDatabase.str(rs, column);
    if (raw === 'M' || raw === 'F') return raw;
    return 'UNKNOWN';
  }

  private static reportType(rs: relationalStore.ResultSet, column: string): ReportType {
    const raw: string = HealthDatabase.str(rs, column);
    if (raw === 'CHECKUP' || raw === 'LAB' || raw === 'PRESCRIPTION' || raw === 'RECORD' || raw === 'IMAGING') {
      return raw;
    }
    return 'LAB';
  }

  private static flag(rs: relationalStore.ResultSet, column: string): IndicatorFlag {
    const raw: string = HealthDatabase.str(rs, column);
    if (raw === 'NORMAL' || raw === 'HIGH' || raw === 'LOW' || raw === 'CRITICAL') return raw;
    return 'UNKNOWN';
  }

  private static vitalType(rs: relationalStore.ResultSet, column: string): VitalType {
    const raw: string = HealthDatabase.str(rs, column);
    if (raw === 'BLOOD_PRESSURE' || raw === 'BLOOD_GLUCOSE' || raw === 'HEART_RATE' || raw === 'WEIGHT') {
      return raw;
    }
    return 'BLOOD_PRESSURE';
  }

  private static vitalSource(rs: relationalStore.ResultSet, column: string): VitalSource {
    const raw: string = HealthDatabase.str(rs, column);
    if (raw === 'HEALTH_KIT' || raw === 'WATCH_QUICK') return raw;
    return 'MANUAL';
  }

  private static mealTiming(rs: relationalStore.ResultSet, column: string): MealTiming {
    const raw: string = HealthDatabase.str(rs, column);
    if (raw === 'BEFORE_MEAL' || raw === 'AFTER_MEAL' || raw === 'BEDTIME') return raw;
    return 'ANYTIME';
  }

  private static frequency(rs: relationalStore.ResultSet, column: string): MedFrequency {
    const raw: string = HealthDatabase.str(rs, column);
    if (raw === 'EVERY_OTHER_DAY' || raw === 'WEEKLY') return raw;
    return 'DAILY';
  }

  private static doseStatus(rs: relationalStore.ResultSet, column: string): DoseStatus {
    const raw: string = HealthDatabase.str(rs, column);
    if (raw === 'TAKEN' || raw === 'SNOOZED' || raw === 'SKIPPED' || raw === 'MISSED') return raw;
    return 'PENDING';
  }

  private static followStatus(rs: relationalStore.ResultSet, column: string): FollowUpStatus {
    const raw: string = HealthDatabase.str(rs, column);
    if (raw === 'DONE' || raw === 'DISMISSED') return raw;
    return 'UPCOMING';
  }

  static newId(prefix: string): string {
    return `${prefix}_${util.generateRandomUUID(true)}`;
  }

  private static errText(e: Object): string {
    if (e instanceof Error) return e.message;
    return JSON.stringify(e);
  }
}
