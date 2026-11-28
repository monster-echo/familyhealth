import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants, StorageKeys } from '../common/Constants';
import { Formatters } from '../common/Formatters';
import { ThemeManager } from '../common/ThemeManager';
import {
  AppSettings,
  BreakpointType,
  ConfirmChannel,
  DocType,
  DoseItem,
  DoseRecord,
  DoseStatus,
  FamilyMember,
  FamilyShareGrant,
  FollowUpReminder,
  Gender,
  IndicatorFlag,
  IndicatorPoint,
  IndicatorSummary,
  InviteInfo,
  LabIndicator,
  MedicalReport,
  MedicationPlan,
  MemberStats,
  ParsedIndicator,
  ParsedReportDraft,
  ProTier,
  Relation,
  ReportType,
  ShareScope,
  ThemeMode,
  VitalRecord,
  VitalSeriesPoint,
  VitalSource,
  VitalType
} from '../common/Types';
import { AppLockService } from './AppLockService';
import { CardData, CardSnapshot } from './CardSnapshot';
import { CryptoVault } from './CryptoVault';
import { DemoSeed } from './DemoSeed';
import { FamilyShareService } from './FamilyShareService';
import { HealthDatabase, defaultSettings } from './HealthDatabase';
import { IndicatorDictionary } from './IndicatorDictionary';
import { MedicationScheduler } from './MedicationScheduler';

const DOMAIN: number = 0x0001;
const TAG: string = 'FhAppStore';
const PENDING_INVITE_KEY: string = 'pendingInviteJson';
const HISTORY_DAYS: number = 90;

/** 就诊摘要里的指标行（契约 4.1 的匿名对象在 ArkTS 里必须具名）。 */
export interface SummaryIndicatorRow {
  name: string;
  valueText: string;
  unit: string;
  refText: string;
  flag: IndicatorFlag;
  date: string;
}

export interface SummaryFollowUpRow {
  title: string;
  dueDate: string;
}

/** 契约 4.1：一页就诊摘要（定义放这里，Types.ets 未包含，页面从本文件 import）。 */
export interface SummaryData {
  memberName: string;
  relation: string;
  ageText: string;
  genderText: string;
  bloodType: string;
  allergies: string[];
  chronicTags: string[];
  meds: string[];
  latestIndicators: SummaryIndicatorRow[];
  followUps: SummaryFollowUpRow[];
  generatedAt: number;
}

/** 成员统计缓存项（memberStats(id) 是同步接口，只能读缓存）。 */
interface MemberStatsEntry {
  memberId: string;
  stats: MemberStats;
}

/** 导出备份的 JSON 结构（`.fhb`，明文 JSON + 提示，不做真实加密备份）。 */
interface BackupPayload {
  app: string;
  version: string;
  exportedAt: number;
  note: string;
  settings: AppSettings;
  members: FamilyMember[];
  reports: MedicalReport[];
  indicators: LabIndicator[];
  vitals: VitalRecord[];
  plans: MedicationPlan[];
  doses: DoseRecord[];
  followUps: FollowUpReminder[];
  grants: FamilyShareGrant[];
}

/**
 * 全局单例数据/状态中心（ArkUI 状态管理 V2：@ObservedV2 + @Trace）。
 *
 * 约定：
 * - 页面只读 `@Trace` 字段与 getter，所有写操作走本类 async 方法；
 * - 每次写库后**重新装载**受影响的列表（对象整体替换，保证 @Trace 触发刷新）；
 * - 任何数据变化都会重写卡片快照（主进程是唯一写快照的人，卡片进程只读）。
 */
@ObservedV2
export class AppStore {
  private static instance: AppStore | null = null;

  static getInstance(): AppStore {
    if (!AppStore.instance) {
      AppStore.instance = new AppStore();
    }
    return AppStore.instance;
  }

  private db: HealthDatabase = new HealthDatabase();
  private context: common.UIAbilityContext | null = null;
  private lastBackgroundAt: number = 0;
  private reminderSynced: boolean = false;
  private initStarted: boolean = false;

  @Trace initialized: boolean = false;
  /** 本地数据库是否真的启用了 S3 加密（false = 设备降级为普通库，设置页会明示） */
  @Trace dbEncrypted: boolean = false;
  @Trace privacyAccepted: boolean = false;
  @Trace settings: AppSettings = defaultSettings();
  @Trace members: FamilyMember[] = [];
  @Trace currentMemberId: string = '';
  @Trace reports: MedicalReport[] = [];
  @Trace indicators: LabIndicator[] = [];
  @Trace vitals: VitalRecord[] = [];
  @Trace plans: MedicationPlan[] = [];
  @Trace todayDoses: DoseItem[] = [];
  @Trace doseHistory: DoseRecord[] = [];
  @Trace followUps: FollowUpReminder[] = [];
  @Trace grants: FamilyShareGrant[] = [];
  @Trace invite: InviteInfo | null = null;
  @Trace pendingConfirmDoseId: string = '';
  @Trace appLocked: boolean = false;

  /** 今日有漏服（已过点 + 宽限）的成员 id，供今日页红点。 */
  @Trace alertMemberIds: string[] = [];
  /** 各成员统计缓存（memberStats 是同步接口）。 */
  @Trace memberStatsCache: MemberStatsEntry[] = [];

  // ---- 供 EntryAbility / Index 使用的补充状态（契约 v1.1 第 9 节）----
  @Trace currentBreakpoint: BreakpointType = 'sm';
  @Trace windowWidthVp: number = 360;
  @Trace windowHeightVp: number = 780;
  @Trace pendingTab: string = '';
  @Trace pendingAction: string = '';

  // ================================================================ getter

  get currentMember(): FamilyMember {
    const found: FamilyMember | null = this.getMember(this.currentMemberId);
    if (found) return found;
    if (this.members.length > 0) return this.members[0];
    return AppStore.emptyMember();
  }

  get isPro(): boolean {
    return this.settings.proTier !== 'free';
  }

  get memberLimit(): number {
    return this.isPro ? AppConstants.PRO_MEMBER_LIMIT : AppConstants.FREE_MEMBER_LIMIT;
  }

  get todayTaken(): number {
    let n: number = 0;
    for (let i = 0; i < this.todayDoses.length; i++) {
      if (this.todayDoses[i].dose.status === 'TAKEN') n++;
    }
    return n;
  }

  get todayTotal(): number {
    return this.todayDoses.length;
  }

  get todayProgress(): number {
    const total: number = this.todayTotal;
    if (total <= 0) return 0;
    return this.todayTaken / total;
  }

  get isDark(): boolean {
    const stored: boolean | undefined = AppStorage.get<boolean>(StorageKeys.IS_DARK);
    return stored === true;
  }

  get elderMode(): boolean {
    return this.settings.elderMode;
  }

  // ================================================================ 生命周期

  async init(context: common.UIAbilityContext): Promise<void> {
    if (this.initialized || this.initStarted) return;
    this.initStarted = true;
    this.context = context;
    try {
      await this.db.init(context);
      this.dbEncrypted = this.db.isEncrypted();
      this.settings = await this.db.loadSettings();
      this.privacyAccepted = this.settings.privacyAccepted;
      this.applyThemeAndElder();
      this.appLocked = this.settings.appLockEnabled;
      if (this.privacyAccepted) {
        await this.loadAll(true);
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'init failed: %{public}s', AppStore.errText(e));
    }
    this.initialized = true;
    hilog.info(DOMAIN, TAG, 'initialized privacy=%{public}s members=%{public}d',
      `${this.privacyAccepted}`, this.members.length);
  }

  /** 同意隐私政策：落库 → 载入演示家庭数据。 */
  async acceptPrivacy(): Promise<void> {
    try {
      const next: AppSettings = this.copySettings();
      next.privacyAccepted = true;
      await this.applySettings(next);
      await this.loadAll(true);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'acceptPrivacy failed: %{public}s', AppStore.errText(e));
    }
  }

  /** 建档本人：复用 / 创建 SELF 成员，并标记 onboarded。 */
  async finishOnboarding(name: string, _relation: Relation, gender: Gender, birthDate: string): Promise<void> {
    try {
      let self: FamilyMember | null = null;
      for (let i = 0; i < this.members.length; i++) {
        if (this.members[i].relation === 'SELF') self = this.members[i];
      }
      const now: number = Date.now();
      const member: FamilyMember = {
        id: self ? self.id : AppConstants.DEMO_SELF_ID,
        name: name && name.length > 0 ? name : (self ? self.name : '我'),
        relation: 'SELF',
        gender: gender,
        birthDate: birthDate,
        bloodType: self ? self.bloodType : '',
        allergies: self ? self.allergies : [],
        chronicTags: self ? self.chronicTags : [],
        avatarPreset: self ? self.avatarPreset : 0,
        isSharedRemote: false,
        updatedAt: now
      };
      await this.db.upsertMember(member);
      const next: AppSettings = this.copySettings();
      next.onboarded = true;
      if (this.members.length <= 1) {
        // 只有本人一个新成员时才切过去；已有演示家庭时保持在当前成员，避免首屏进度变 1/2
        next.lastMemberId = member.id;
      }
      await this.applySettings(next);
      this.members = await this.db.listMembers();
      if (this.members.length <= 1) {
        this.currentMemberId = member.id;
      }
      await this.reloadMemberData();
      await this.refreshAlerts();
      await this.refreshCardSnapshot();
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'finishOnboarding failed: %{public}s', AppStore.errText(e));
    }
  }

  async setThemeMode(mode: ThemeMode): Promise<void> {
    const next: AppSettings = this.copySettings();
    next.themeMode = mode;
    ThemeManager.applyMode(mode);
    await this.applySettings(next);
  }

  async setElderMode(on: boolean): Promise<void> {
    const next: AppSettings = this.copySettings();
    next.elderMode = on;
    ThemeManager.applyElderMode(on);
    await this.applySettings(next);
  }

  async setLiveViewEnabled(on: boolean): Promise<void> {
    const next: AppSettings = this.copySettings();
    next.liveViewEnabled = on;
    await this.applySettings(next);
  }

  async setNotificationEnabled(on: boolean): Promise<void> {
    const next: AppSettings = this.copySettings();
    next.notificationEnabled = on;
    await this.applySettings(next);
    if (!on) {
      await MedicationScheduler.cancelAll(this.requireContext());
      this.reminderSynced = false;
    } else {
      await this.syncReminders();
    }
  }

  /** 仅 IAP 成功 / 恢复购买后调用。 */
  async setProTier(tier: ProTier): Promise<void> {
    const next: AppSettings = this.copySettings();
    next.proTier = tier;
    await this.applySettings(next);
  }

  /** 设置 / 关闭应用锁（空字符串 = 关闭）；只存 4 位数字的加盐哈希。 */
  async setAppLock(pin: string): Promise<void> {
    try {
      const next: AppSettings = this.copySettings();
      if (!pin || pin.length === 0) {
        next.appLockEnabled = false;
        next.appLockPin = '';
        this.appLocked = false;
        await this.applySettings(next);
        return;
      }
      if (!AppLockService.isValidPin(pin)) {
        hilog.warn(DOMAIN, TAG, 'setAppLock: invalid pin');
        return;
      }
      const hash: string = await AppLockService.hashPin(pin);
      if (hash.length === 0) {
        hilog.warn(DOMAIN, TAG, 'setAppLock: hash failed');
        return;
      }
      next.appLockEnabled = true;
      next.appLockPin = hash;
      await this.applySettings(next);
      this.appLocked = false;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'setAppLock failed: %{public}s', AppStore.errText(e));
    }
  }

  async verifyAppLock(pin: string): Promise<boolean> {
    if (!this.settings.appLockEnabled) {
      this.appLocked = false;
      return true;
    }
    const ok: boolean = await AppLockService.verifyPin(pin, this.settings.appLockPin);
    if (ok) this.appLocked = false;
    return ok;
  }

  lockNow(): void {
    if (this.settings.appLockEnabled) this.appLocked = true;
  }

  /** 页面 aboutToAppear 兜底同步 AppStorage（主题/大字可能被系统或别处改过）。 */
  refreshElderScale(): void {
    ThemeManager.applyElderMode(this.settings.elderMode);
    AppStorage.setOrCreate(StorageKeys.THEME_MODE, this.settings.themeMode);
    if (this.settings.themeMode === 'light' || this.settings.themeMode === 'dark') {
      AppStorage.setOrCreate(StorageKeys.IS_DARK, this.settings.themeMode === 'dark');
    }
  }

  // ================================================================ 成员

  async selectMember(id: string): Promise<void> {
    if (id === this.currentMemberId) return;
    if (!this.getMember(id)) return;
    this.currentMemberId = id;
    try {
      const next: AppSettings = this.copySettings();
      next.lastMemberId = id;
      await this.applySettings(next);
      await this.reloadMemberData();
      await this.refreshAlerts();
      await this.refreshCardSnapshot();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'selectMember failed: %{public}s', AppStore.errText(e));
    }
  }

  async saveMember(member: FamilyMember): Promise<boolean> {
    try {
      let exists: boolean = false;
      for (let i = 0; i < this.members.length; i++) {
        if (this.members[i].id === member.id) exists = true;
      }
      let otherCount: number = 0;
      for (let i = 0; i < this.members.length; i++) {
        if (this.members[i].relation !== 'SELF') otherCount++;
      }
      if (!exists && otherCount >= this.memberLimit) {
        hilog.info(DOMAIN, TAG, 'saveMember: member limit reached %{public}d', this.memberLimit);
        return false;
      }
      const now: number = Date.now();
      const next: FamilyMember = {
        id: member.id && member.id.length > 0 ? member.id : HealthDatabase.newId('member'),
        name: member.name,
        relation: member.relation,
        gender: member.gender,
        birthDate: member.birthDate,
        bloodType: member.bloodType,
        allergies: member.allergies,
        chronicTags: member.chronicTags,
        avatarPreset: member.avatarPreset,
        isSharedRemote: member.isSharedRemote,
        updatedAt: now
      };
      await this.db.upsertMember(next);
      this.members = await this.db.listMembers();
      if (!exists) {
        this.currentMemberId = next.id;
        const settingsNext: AppSettings = this.copySettings();
        settingsNext.lastMemberId = next.id;
        await this.applySettings(settingsNext);
      }
      await this.reloadMemberData();
      await this.refreshAlerts();
      await this.refreshCardSnapshot();
      return true;
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'saveMember failed: %{public}s', AppStore.errText(e));
      return false;
    }
  }

  async deleteMember(id: string): Promise<boolean> {
    const member: FamilyMember | null = this.getMember(id);
    if (!member) return false;
    if (member.relation === 'SELF') {
      hilog.info(DOMAIN, TAG, 'deleteMember: SELF is protected');
      return false;
    }
    try {
      // 先清掉该成员的提醒与加密原图，再级联删库
      const plans: MedicationPlan[] = await this.db.listPlans(id);
      for (let i = 0; i < plans.length; i++) {
        await MedicationScheduler.cancelPlan(this.requireContext(), plans[i].id);
      }
      const reports: MedicalReport[] = await this.db.listReports(id);
      for (let i = 0; i < reports.length; i++) {
        for (let j = 0; j < reports[i].imagePaths.length; j++) {
          await CryptoVault.deleteImage(this.requireContext(), reports[i].imagePaths[j]);
        }
      }
      const followUps: FollowUpReminder[] = await this.db.listFollowUps(id);
      for (let i = 0; i < followUps.length; i++) {
        await MedicationScheduler.cancelFollowUp(this.requireContext(), followUps[i].id);
      }
      await this.db.deleteMemberCascade(id);
      this.members = await this.db.listMembers();
      if (this.currentMemberId === id) {
        this.currentMemberId = this.members.length > 0 ? this.members[0].id : '';
        const settingsNext: AppSettings = this.copySettings();
        settingsNext.lastMemberId = this.currentMemberId;
        await this.applySettings(settingsNext);
      }
      this.grants = await this.db.listGrants();
      await this.reloadMemberData();
      await this.refreshAlerts();
      await this.refreshCardSnapshot();
      return true;
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'deleteMember failed: %{public}s', AppStore.errText(e));
      return false;
    }
  }

  /** 今日有 PENDING 且已过点 + 宽限的成员（今日页红点）。 */
  membersWithAlert(): string[] {
    return this.alertMemberIds;
  }

  getMember(id: string): FamilyMember | null {
    for (let i = 0; i < this.members.length; i++) {
      if (this.members[i].id === id) return this.members[i];
    }
    return null;
  }

  memberStats(id: string): MemberStats {
    for (let i = 0; i < this.memberStatsCache.length; i++) {
      if (this.memberStatsCache[i].memberId === id) return this.memberStatsCache[i].stats;
    }
    if (id === this.currentMemberId) {
      return this.buildStatsOfCurrent();
    }
    const empty: MemberStats = {
      taken: 0, total: 0, adherence: 0, abnormalCount: 0, reportCount: 0, vitalCount: 0
    };
    return empty;
  }

  // ================================================================ 报告 / 指标 / 趋势

  getReport(id: string): MedicalReport | null {
    for (let i = 0; i < this.reports.length; i++) {
      if (this.reports[i].id === id) return this.reports[i];
    }
    return null;
  }

  reportIndicators(reportId: string): LabIndicator[] {
    const out: LabIndicator[] = [];
    for (let i = 0; i < this.indicators.length; i++) {
      if (this.indicators[i].reportId === reportId) out.push(this.indicators[i]);
    }
    return out;
  }

  async addReport(memberId: string, draft: ParsedReportDraft, encryptedImagePaths: string[]): Promise<MedicalReport> {
    const now: number = Date.now();
    const reportId: string = HealthDatabase.newId('report');
    let abnormal: number = 0;
    for (let i = 0; i < draft.indicators.length; i++) {
      const flag: IndicatorFlag = draft.indicators[i].flag;
      if (flag === 'HIGH' || flag === 'LOW' || flag === 'CRITICAL') abnormal++;
    }
    const report: MedicalReport = {
      id: reportId,
      memberId: memberId,
      reportType: draft.reportType,
      hospitalName: draft.hospitalName,
      department: draft.department,
      examDate: draft.examDate,
      imagePaths: encryptedImagePaths ? encryptedImagePaths : [],
      followUpDate: draft.followUpDate,
      abnormalCount: abnormal,
      indicatorCount: draft.indicators.length,
      note: '',
      createdAt: now,
      updatedAt: now
    };
    try {
      await this.db.upsertReport(report);
      if (!this.getMember(memberId)) {
        hilog.warn(DOMAIN, TAG, 'addReport: unknown member %{public}s', memberId);
      }
      const rows: LabIndicator[] = [];
      for (let i = 0; i < draft.indicators.length; i++) {
        const item: ParsedIndicator = draft.indicators[i];
        const def = IndicatorDictionary.byCode(item.standardCode);
        rows.push({
          id: HealthDatabase.newId('ind'),
          reportId: reportId,
          memberId: memberId,
          standardCode: item.standardCode,
          displayName: item.name,
          valueNumeric: item.valueNumeric,
          valueText: item.valueText,
          unit: item.unit.length > 0 ? item.unit : (def ? def.unit : ''),
          refLow: item.refLow,
          refHigh: item.refHigh,
          refText: item.refText,
          flag: item.flag,
          ocrConfidence: item.confidence,
          examDate: draft.examDate
        });
      }
      await this.db.upsertIndicators(rows);
      if (draft.followUpDate && draft.followUpDate.length > 0) {
        const reminder: FollowUpReminder = {
          id: HealthDatabase.newId('fu'),
          memberId: memberId,
          reportId: reportId,
          hospitalName: draft.hospitalName,
          title: `${Formatters.reportType(draft.reportType)}复查`,
          dueDate: draft.followUpDate,
          status: 'UPCOMING',
          remindDays: AppConstants.FOLLOWUP_REMIND_DAYS[0]
        };
        await this.db.upsertFollowUp(reminder);
        await MedicationScheduler.scheduleFollowUp(this.requireContext(), reminder);
      }
      if (memberId === this.currentMemberId) {
        await this.reloadMemberData();
      }
      await this.refreshAlerts();
      await this.refreshMemberStatsCache();
      await this.refreshCardSnapshot();
      hilog.info(DOMAIN, TAG, 'report archived indicators=%{public}d abnormal=%{public}d',
        rows.length, abnormal);
      return report;
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'addReport failed: %{public}s', AppStore.errText(e));
      return report;
    }
  }

  async updateReportMeta(reportId: string, hospitalName: string, examDate: string, reportType: ReportType): Promise<void> {
    try {
      const current: MedicalReport | null = this.getReport(reportId);
      if (!current) return;
      const next: MedicalReport = {
        id: current.id,
        memberId: current.memberId,
        reportType: current.reportType,
        hospitalName: hospitalName,
        department: current.department,
        examDate: examDate,
        imagePaths: current.imagePaths,
        followUpDate: current.followUpDate,
        abnormalCount: current.abnormalCount,
        indicatorCount: current.indicatorCount,
        note: current.note,
        createdAt: current.createdAt,
        updatedAt: Date.now()
      };
      next.reportType = reportType;
      await this.db.upsertReport(next);
      // 指标冗余了 examDate：报告日期改了要同步，否则趋势图时间轴会错位
      await this.db.updateIndicatorsExamDate(reportId, examDate);
      if (next.memberId === this.currentMemberId) {
        await this.reloadMemberData();
      }
      await this.refreshCardSnapshot();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'updateReportMeta failed: %{public}s', AppStore.errText(e));
    }
  }

  async updateIndicator(indicator: LabIndicator): Promise<void> {
    try {
      await this.db.upsertIndicator(indicator);
      if (indicator.memberId === this.currentMemberId) {
        await this.reloadMemberData();
      }
      await this.refreshMemberStatsCache();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'updateIndicator failed: %{public}s', AppStore.errText(e));
    }
  }

  async deleteReport(reportId: string): Promise<void> {
    try {
      const report: MedicalReport | null = this.getReport(reportId);
      if (!report) return;
      for (let i = 0; i < report.imagePaths.length; i++) {
        await CryptoVault.deleteImage(this.requireContext(), report.imagePaths[i]);
      }
      const followUps: FollowUpReminder[] = await this.db.listFollowUps(report.memberId);
      for (let i = 0; i < followUps.length; i++) {
        if (followUps[i].reportId === reportId) {
          await MedicationScheduler.cancelFollowUp(this.requireContext(), followUps[i].id);
        }
      }
      await this.db.deleteReportCascade(reportId);
      if (report.memberId === this.currentMemberId) {
        await this.reloadMemberData();
      }
      await this.refreshAlerts();
      await this.refreshMemberStatsCache();
      await this.refreshCardSnapshot();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'deleteReport failed: %{public}s', AppStore.errText(e));
    }
  }

  /** 按 standardCode 归并：latest = 最近一次，series 升序，abnormalCount = 异常次数。 */
  indicatorSummaries(): IndicatorSummary[] {
    const codes: string[] = [];
    const groups: LabIndicator[][] = [];
    for (let i = 0; i < this.indicators.length; i++) {
      const item: LabIndicator = this.indicators[i];
      let idx: number = codes.indexOf(item.standardCode);
      if (idx < 0) {
        codes.push(item.standardCode);
        groups.push([]);
        idx = codes.length - 1;
      }
      groups[idx].push(item);
    }
    const out: IndicatorSummary[] = [];
    for (let i = 0; i < codes.length; i++) {
      const list: LabIndicator[] = groups[i];
      list.sort((a: LabIndicator, b: LabIndicator) => a.examDate < b.examDate ? -1 : (a.examDate > b.examDate ? 1 : 0));
      const latest: LabIndicator = list[list.length - 1];
      const series: IndicatorPoint[] = [];
      let abnormal: number = 0;
      for (let j = 0; j < list.length; j++) {
        const one: LabIndicator = list[j];
        series.push({
          indicatorId: one.id,
          reportId: one.reportId,
          date: one.examDate,
          value: one.valueNumeric,
          flag: one.flag,
          valueText: one.valueText
        });
        if (one.flag === 'HIGH' || one.flag === 'LOW' || one.flag === 'CRITICAL') abnormal++;
      }
      out.push({
        standardCode: codes[i],
        displayName: latest.displayName,
        unit: latest.unit,
        latest: latest,
        series: series,
        abnormalCount: abnormal
      });
    }
    out.sort((a: IndicatorSummary, b: IndicatorSummary) =>
      a.latest.examDate < b.latest.examDate ? 1 : (a.latest.examDate > b.latest.examDate ? -1 : 0));
    return out;
  }

  seriesFor(standardCode: string): IndicatorPoint[] {
    const out: IndicatorPoint[] = [];
    for (let i = 0; i < this.indicators.length; i++) {
      const item: LabIndicator = this.indicators[i];
      if (item.standardCode !== standardCode) continue;
      out.push({
        indicatorId: item.id,
        reportId: item.reportId,
        date: item.examDate,
        value: item.valueNumeric,
        flag: item.flag,
        valueText: item.valueText
      });
    }
    out.sort((a: IndicatorPoint, b: IndicatorPoint) => a.date < b.date ? -1 : (a.date > b.date ? 1 : 0));
    return out;
  }

  indicatorById(id: string): LabIndicator | null {
    for (let i = 0; i < this.indicators.length; i++) {
      if (this.indicators[i].id === id) return this.indicators[i];
    }
    return null;
  }

  // ================================================================ 体征

  async addVital(memberId: string, type: VitalType, primary: number, secondary: number,
    contextTag: string, source: VitalSource): Promise<void> {
    try {
      const record: VitalRecord = {
        id: HealthDatabase.newId('vital'),
        memberId: memberId,
        vitalType: type,
        primaryValue: primary,
        secondaryValue: secondary,
        unit: Formatters.vitalUnit(type),
        contextTag: contextTag,
        source: source,
        measuredAt: Date.now()
      };
      await this.db.upsertVital(record);
      if (memberId === this.currentMemberId) {
        await this.reloadMemberData();
      }
      await this.refreshMemberStatsCache();
      await this.refreshCardSnapshot();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'addVital failed: %{public}s', AppStore.errText(e));
    }
  }

  latestVital(memberId: string, type: VitalType): VitalRecord | null {
    if (memberId === this.currentMemberId) {
      for (let i = 0; i < this.vitals.length; i++) {
        if (this.vitals[i].vitalType === type) return this.vitals[i];
      }
      return null;
    }
    return null;
  }

  vitalsFor(memberId: string, type: VitalType): VitalRecord[] {
    const out: VitalRecord[] = [];
    if (memberId !== this.currentMemberId) return out;
    for (let i = 0; i < this.vitals.length; i++) {
      if (this.vitals[i].vitalType === type) out.push(this.vitals[i]);
    }
    return out;
  }

  vitalSeries(memberId: string, type: VitalType): VitalSeriesPoint[] {
    const list: VitalRecord[] = this.vitalsFor(memberId, type);
    const out: VitalSeriesPoint[] = [];
    for (let i = list.length - 1; i >= 0; i--) {
      out.push({
        measuredAt: list[i].measuredAt,
        value: list[i].primaryValue,
        secondary: list[i].secondaryValue
      });
    }
    return out;
  }

  async deleteVital(id: string): Promise<void> {
    try {
      await this.db.deleteVital(id);
      await this.reloadMemberData();
      await this.refreshMemberStatsCache();
      await this.refreshCardSnapshot();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'deleteVital failed: %{public}s', AppStore.errText(e));
    }
  }

  // ================================================================ 用药

  getPlan(id: string): MedicationPlan | null {
    for (let i = 0; i < this.plans.length; i++) {
      if (this.plans[i].id === id) return this.plans[i];
    }
    return null;
  }

  /** 新增/更新计划：重排今日剂量 + 重建系统提醒。 */
  async savePlan(plan: MedicationPlan): Promise<void> {
    try {
      let exists: boolean = false;
      for (let i = 0; i < this.plans.length; i++) {
        if (this.plans[i].id === plan.id) exists = true;
      }
      const next: MedicationPlan = {
        id: plan.id && plan.id.length > 0 ? plan.id : HealthDatabase.newId('plan'),
        memberId: plan.memberId,
        drugName: plan.drugName,
        dosageText: plan.dosageText,
        mealTiming: plan.mealTiming,
        scheduleTimes: plan.scheduleTimes,
        frequency: plan.frequency,
        startDate: plan.startDate,
        endDate: plan.endDate,
        graceMinutes: plan.graceMinutes > 0 ? plan.graceMinutes : 30,
        isActive: plan.isActive,
        note: plan.note,
        createdAt: exists ? plan.createdAt : Date.now()
      };
      await this.db.upsertPlan(next);
      if (exists) {
        // 时间/剂量改了：清掉今天还没确认的旧实例，避免一天出现两条重复剂量
        await this.db.deletePendingDosesByPlan(next.id);
      }
      if (next.memberId === this.currentMemberId) {
        await this.ensureTodayDoses(next.memberId);
        await this.reloadMemberData();
      }
      await this.syncReminders();
      await this.refreshAlerts();
      await this.refreshCardSnapshot();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'savePlan failed: %{public}s', AppStore.errText(e));
    }
  }

  async deletePlan(id: string): Promise<void> {
    try {
      await this.db.deletePlanCascade(id);
      await MedicationScheduler.cancelPlan(this.requireContext(), id);
      if (this.currentMemberId) {
        await this.reloadMemberData();
      }
      await this.refreshAlerts();
      await this.refreshCardSnapshot();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'deletePlan failed: %{public}s', AppStore.errText(e));
    }
  }

  async setPlanActive(id: string, on: boolean): Promise<void> {
    try {
      const plan: MedicationPlan | null = this.getPlan(id);
      if (!plan) return;
      const next: MedicationPlan = {
        id: plan.id,
        memberId: plan.memberId,
        drugName: plan.drugName,
        dosageText: plan.dosageText,
        mealTiming: plan.mealTiming,
        scheduleTimes: plan.scheduleTimes,
        frequency: plan.frequency,
        startDate: plan.startDate,
        endDate: plan.endDate,
        graceMinutes: plan.graceMinutes,
        isActive: on,
        note: plan.note,
        createdAt: plan.createdAt
      };
      await this.db.upsertPlan(next);
      if (on) {
        await this.ensureTodayDoses(next.memberId);
      }
      await MedicationScheduler.reschedulePlan(this.requireContext(), next);
      await this.reloadMemberData();
      await this.refreshAlerts();
      await this.refreshCardSnapshot();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'setPlanActive failed: %{public}s', AppStore.errText(e));
    }
  }

  async confirmDose(doseId: string, channel: ConfirmChannel): Promise<void> {
    try {
      const dose: DoseRecord | null = await this.findDoseById(doseId);
      if (!dose) return;
      const next: DoseRecord = {
        id: dose.id,
        planId: dose.planId,
        memberId: dose.memberId,
        plannedTime: dose.plannedTime,
        status: 'TAKEN',
        confirmedAt: Date.now(),
        confirmChannel: channel,
        alertSent: dose.alertSent
      };
      await this.db.upsertDose(next);
      if (this.pendingConfirmDoseId === doseId) this.pendingConfirmDoseId = '';
      await this.reloadMemberData();
      await this.refreshAlerts();
      await this.refreshMemberStatsCache();
      await this.refreshCardSnapshot();
      hilog.info(DOMAIN, TAG, 'dose taken id=%{public}s channel=%{public}s', doseId, channel);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'confirmDose failed: %{public}s', AppStore.errText(e));
    }
  }

  async snoozeDose(doseId: string): Promise<void> {
    try {
      const dose: DoseRecord | null = await this.findDoseById(doseId);
      if (!dose) return;
      const next: DoseRecord = {
        id: dose.id,
        planId: dose.planId,
        memberId: dose.memberId,
        plannedTime: dose.plannedTime,
        status: 'SNOOZED',
        confirmedAt: 0,
        confirmChannel: '',
        alertSent: dose.alertSent
      };
      await this.db.upsertDose(next);
      const plan: MedicationPlan | null = this.getPlan(dose.planId);
      if (plan) {
        await MedicationScheduler.scheduleSnooze(this.requireContext(), plan.drugName,
          `${plan.dosageText} · 10 分钟后再次提醒`, 10);
      }
      await this.reloadMemberData();
      await this.refreshCardSnapshot();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'snoozeDose failed: %{public}s', AppStore.errText(e));
    }
  }

  async skipDose(doseId: string): Promise<void> {
    try {
      const dose: DoseRecord | null = await this.findDoseById(doseId);
      if (!dose) return;
      const next: DoseRecord = {
        id: dose.id,
        planId: dose.planId,
        memberId: dose.memberId,
        plannedTime: dose.plannedTime,
        status: 'SKIPPED',
        confirmedAt: Date.now(),
        confirmChannel: 'PHONE',
        alertSent: dose.alertSent
      };
      await this.db.upsertDose(next);
      if (this.pendingConfirmDoseId === doseId) this.pendingConfirmDoseId = '';
      await this.reloadMemberData();
      await this.refreshAlerts();
      await this.refreshMemberStatsCache();
      await this.refreshCardSnapshot();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'skipDose failed: %{public}s', AppStore.errText(e));
    }
  }

  /** 0..1：TAKEN / (TAKEN + MISSED + SKIPPED)。 */
  adherence(days: number): number {
    const cutoff: number = Date.now() - days * 86400000;
    let taken: number = 0;
    let denom: number = 0;
    for (let i = 0; i < this.doseHistory.length; i++) {
      const rec: DoseRecord = this.doseHistory[i];
      if (rec.plannedTime < cutoff) continue;
      if (rec.status === 'TAKEN') {
        taken++;
        denom++;
      } else if (rec.status === 'MISSED' || rec.status === 'SKIPPED') {
        denom++;
      }
    }
    return denom > 0 ? taken / denom : 0;
  }

  doseHistoryFor(planId: string): DoseRecord[] {
    const out: DoseRecord[] = [];
    for (let i = 0; i < this.doseHistory.length; i++) {
      if (this.doseHistory[i].planId === planId) out.push(this.doseHistory[i]);
    }
    return out;
  }

  // ================================================================ 复查

  async completeFollowUp(id: string): Promise<void> {
    await this.updateFollowUpStatus(id, 'DONE');
  }

  async dismissFollowUp(id: string): Promise<void> {
    await this.updateFollowUpStatus(id, 'DISMISSED');
  }

  private async updateFollowUpStatus(id: string, status: 'DONE' | 'DISMISSED'): Promise<void> {
    try {
      let target: FollowUpReminder | null = null;
      for (let i = 0; i < this.followUps.length; i++) {
        if (this.followUps[i].id === id) target = this.followUps[i];
      }
      if (!target) return;
      const next: FollowUpReminder = {
        id: target.id,
        memberId: target.memberId,
        reportId: target.reportId,
        hospitalName: target.hospitalName,
        title: target.title,
        dueDate: target.dueDate,
        status: status,
        remindDays: target.remindDays
      };
      await this.db.upsertFollowUp(next);
      await MedicationScheduler.cancelFollowUp(this.requireContext(), id);
      await this.reloadMemberData();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'updateFollowUpStatus failed: %{public}s', AppStore.errText(e));
    }
  }

  // ================================================================ 家庭共享

  async createInvite(memberId: string, scopes: ShareScope[]): Promise<InviteInfo> {
    const member: FamilyMember | null = this.getMember(memberId);
    const info: InviteInfo = await FamilyShareService.createInvite(memberId,
      member ? member.name : '家人', scopes);
    this.invite = info;
    await this.persistInvite(info);
    return info;
  }

  async cancelInvite(): Promise<void> {
    this.invite = null;
    try {
      await this.db.removePref(PENDING_INVITE_KEY);
    } catch (_e) {
      // 清除失败不影响内存态
    }
  }

  /** 演示：校验 6 位码 + 未过期后生成 ACTIVE 授权。 */
  async acceptInvite(code: string): Promise<boolean> {
    try {
      let info: InviteInfo | null = this.invite;
      if (!info) info = await this.loadInvite();
      if (!info) return false;
      if (!FamilyShareService.isValidCode(code)) return false;
      if (info.code.toUpperCase() !== code.trim().toUpperCase()) return false;
      if (FamilyShareService.isExpired(info, Date.now())) return false;
      const wrapped = await FamilyShareService.wrapFamilyKey();
      const grant: FamilyShareGrant = {
        grantId: HealthDatabase.newId('grant'),
        ownerMemberId: info.memberId,
        guardianName: this.currentMember.name,
        scopes: info.scopes,
        inviteCode: info.code,
        status: 'ACTIVE',
        createdAt: Date.now()
      };
      await this.db.upsertGrant(grant);
      this.grants = await this.db.listGrants();
      this.invite = null;
      await this.db.removePref(PENDING_INVITE_KEY);
      hilog.info(DOMAIN, TAG, 'grant accepted wrapped=%{public}d', wrapped.wrappedKey.length);
      return true;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'acceptInvite failed: %{public}s', AppStore.errText(e));
      return false;
    }
  }

  async setGrantScope(grantId: string, scope: ShareScope, on: boolean): Promise<void> {
    try {
      let target: FamilyShareGrant | null = null;
      for (let i = 0; i < this.grants.length; i++) {
        if (this.grants[i].grantId === grantId) target = this.grants[i];
      }
      if (!target) return;
      const scopes: ShareScope[] = [];
      for (let i = 0; i < target.scopes.length; i++) {
        const one: ShareScope = target.scopes[i];
        if (one === scope) {
          if (on) scopes.push(one);
        } else {
          scopes.push(one);
        }
      }
      if (on && scopes.indexOf(scope) < 0) scopes.push(scope);
      const next: FamilyShareGrant = {
        grantId: target.grantId,
        ownerMemberId: target.ownerMemberId,
        guardianName: target.guardianName,
        scopes: scopes,
        inviteCode: target.inviteCode,
        status: target.status,
        createdAt: target.createdAt
      };
      await this.db.upsertGrant(next);
      this.grants = await this.db.listGrants();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'setGrantScope failed: %{public}s', AppStore.errText(e));
    }
  }

  async revokeGrant(grantId: string): Promise<void> {
    try {
      let target: FamilyShareGrant | null = null;
      for (let i = 0; i < this.grants.length; i++) {
        if (this.grants[i].grantId === grantId) target = this.grants[i];
      }
      if (!target) return;
      const next: FamilyShareGrant = {
        grantId: target.grantId,
        ownerMemberId: target.ownerMemberId,
        guardianName: target.guardianName,
        scopes: target.scopes,
        inviteCode: target.inviteCode,
        status: 'REVOKED',
        createdAt: target.createdAt
      };
      await this.db.upsertGrant(next);
      this.grants = await this.db.listGrants();
      FamilyShareService.rotateKey();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'revokeGrant failed: %{public}s', AppStore.errText(e));
    }
  }

  // ================================================================ 就诊摘要 / 数据安全

  buildSummary(memberId: string): SummaryData {
    const member: FamilyMember | null = this.getMember(memberId);
    const name: string = member ? member.name : '';
    const relationText: string = member ? Formatters.relation(member.relation) : '';
    const ageText: string = member ? Formatters.age(member.birthDate) : '';
    const genderText: string = member ? Formatters.genderLabel(member.gender) : '';
    const bloodType: string = member ? member.bloodType : '';
    const allergies: string[] = member ? member.allergies : [];
    const chronicTags: string[] = member ? member.chronicTags : [];

    const meds: string[] = [];
    const plans: MedicationPlan[] = memberId === this.currentMemberId ? this.plans : [];
    for (let i = 0; i < plans.length; i++) {
      const plan: MedicationPlan = plans[i];
      if (!plan.isActive) continue;
      for (let t = 0; t < plan.scheduleTimes.length; t++) {
        meds.push(`${plan.scheduleTimes[t]} ${plan.drugName} ${plan.dosageText}`);
      }
    }

    const latestIndicators: SummaryIndicatorRow[] = [];
    if (memberId === this.currentMemberId) {
      const summaries: IndicatorSummary[] = this.indicatorSummaries();
      for (let i = 0; i < summaries.length && latestIndicators.length < 6; i++) {
        const s: IndicatorSummary = summaries[i];
        latestIndicators.push({
          name: s.displayName,
          valueText: s.latest.valueText,
          unit: s.unit,
          refText: s.latest.refText,
          flag: s.latest.flag,
          date: s.latest.examDate
        });
      }
    }

    const followUps: SummaryFollowUpRow[] = [];
    if (memberId === this.currentMemberId) {
      for (let i = 0; i < this.followUps.length && followUps.length < 3; i++) {
        if (this.followUps[i].status !== 'UPCOMING') continue;
        followUps.push({ title: this.followUps[i].title, dueDate: this.followUps[i].dueDate });
      }
    }

    const summary: SummaryData = {
      memberName: name,
      relation: relationText,
      ageText: ageText,
      genderText: genderText,
      bloodType: bloodType,
      allergies: allergies,
      chronicTags: chronicTags,
      meds: meds,
      latestIndicators: latestIndicators,
      followUps: followUps,
      generatedAt: Date.now()
    };
    return summary;
  }

  async exportSummaryText(memberId: string): Promise<string> {
    try {
      const summary: SummaryData = this.buildSummary(memberId);
      const lines: string[] = [];
      lines.push(`【家康档 · 就诊摘要】${summary.memberName} ${summary.relation}`);
      lines.push(`年龄：${summary.ageText}  性别：${summary.genderText}  血型：${summary.bloodType}`);
      lines.push(`过敏史：${summary.allergies.length > 0 ? summary.allergies.join('、') : '无记录'}`);
      lines.push(`慢病标签：${summary.chronicTags.length > 0 ? summary.chronicTags.join('、') : '无记录'}`);
      lines.push('—— 在用药 ——');
      if (summary.meds.length === 0) {
        lines.push('（暂无）');
      } else {
        for (let i = 0; i < summary.meds.length; i++) lines.push(`· ${summary.meds[i]}`);
      }
      lines.push('—— 近期指标 ——');
      if (summary.latestIndicators.length === 0) {
        lines.push('（暂无）');
      } else {
        for (let i = 0; i < summary.latestIndicators.length; i++) {
          const row: SummaryIndicatorRow = summary.latestIndicators[i];
          const arrow: string = Formatters.flagArrow(row.flag);
          lines.push(`· ${row.name} ${row.valueText}${arrow} ${row.unit}（参考 ${row.refText}，${row.date}）`);
        }
      }
      lines.push('—— 复查计划 ——');
      if (summary.followUps.length === 0) {
        lines.push('（暂无）');
      } else {
        for (let i = 0; i < summary.followUps.length; i++) {
          lines.push(`· ${summary.followUps[i].title} ${summary.followUps[i].dueDate}`);
        }
      }
      lines.push('');
      lines.push(AppConstants.DISCLAIMER);
      return lines.join('\n');
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'exportSummaryText failed: %{public}s', AppStore.errText(e));
      return '';
    }
  }

  /** 导出 .fhb（明文 JSON + 免责提示，真正的加密备份需要额外密钥托管方案）。 */
  async exportBackup(): Promise<string> {
    const ctx: common.UIAbilityContext | null = this.context;
    if (!ctx) return '';
    try {
      const settings: AppSettings = this.copySettings();
      const members: FamilyMember[] = await this.db.listMembers();
      const reports: MedicalReport[] = [];
      const indicators: LabIndicator[] = [];
      const vitals: VitalRecord[] = [];
      const plans: MedicationPlan[] = [];
      const doses: DoseRecord[] = [];
      const followUps: FollowUpReminder[] = [];
      const now: number = Date.now();
      for (let i = 0; i < members.length; i++) {
        const id: string = members[i].id;
        const memberReports: MedicalReport[] = await this.db.listReports(id);
        const memberIndicators: LabIndicator[] = await this.db.listIndicators(id);
        const memberVitals: VitalRecord[] = await this.db.listVitals(id);
        const memberPlans: MedicationPlan[] = await this.db.listPlans(id);
        const memberDoses: DoseRecord[] = await this.db.listDosesRange(id, 0, now + 86400000);
        const memberFollowUps: FollowUpReminder[] = await this.db.listFollowUps(id);
        for (let j = 0; j < memberReports.length; j++) reports.push(memberReports[j]);
        for (let j = 0; j < memberIndicators.length; j++) indicators.push(memberIndicators[j]);
        for (let j = 0; j < memberVitals.length; j++) vitals.push(memberVitals[j]);
        for (let j = 0; j < memberPlans.length; j++) plans.push(memberPlans[j]);
        for (let j = 0; j < memberDoses.length; j++) doses.push(memberDoses[j]);
        for (let j = 0; j < memberFollowUps.length; j++) followUps.push(memberFollowUps[j]);
      }
      const payload: BackupPayload = {
        app: AppConstants.APP_LABEL_EN,
        version: AppConstants.VERSION_NAME,
        exportedAt: now,
        note: '本文件为家康档本地备份（明文 JSON）。请妥善保管，勿随意分享；加密备份能力将在后续版本提供。',
        settings: settings,
        members: members,
        reports: reports,
        indicators: indicators,
        vitals: vitals,
        plans: plans,
        doses: doses,
        followUps: followUps,
        grants: this.grants
      };
      const dir: string = `${ctx.filesDir}/export`;
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir, true);
      }
      const d: Date = new Date(now);
      const stamp: string = `${d.getFullYear()}${AppStore.pad2(d.getMonth() + 1)}${AppStore.pad2(d.getDate())}_${AppStore.pad2(d.getHours())}${AppStore.pad2(d.getMinutes())}`;
      const path: string = `${dir}/familyhealth_${stamp}.fhb`;
      const file: fs.File = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(file.fd, JSON.stringify(payload));
      } finally {
        fs.closeSync(file);
      }
      hilog.info(DOMAIN, TAG, 'backup exported members=%{public}d', members.length);
      return path;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'exportBackup failed: %{public}s', AppStore.errText(e));
      return '';
    }
  }

  /** 抹除全部业务数据，保留 settings，重建空 SELF 成员。 */
  async wipeAllData(): Promise<void> {
    try {
      const ctx: common.UIAbilityContext | null = this.context;
      await this.db.clearBusinessData();
      if (ctx) {
        await CryptoVault.clearAllImages(ctx);
        await CardSnapshot.clearPendingConfirms(ctx);
      }
      await MedicationScheduler.cancelAll(this.requireContext());
      const self: FamilyMember = {
        id: AppConstants.DEMO_SELF_ID,
        name: '我',
        relation: 'SELF',
        gender: 'UNKNOWN',
        birthDate: '',
        bloodType: '',
        allergies: [],
        chronicTags: [],
        avatarPreset: 0,
        isSharedRemote: false,
        updatedAt: Date.now()
      };
      await this.db.upsertMember(self);
      const next: AppSettings = this.copySettings();
      next.seedVersion = 0;
      next.lastMemberId = self.id;
      await this.applySettings(next);
      this.members = await this.db.listMembers();
      this.currentMemberId = self.id;
      this.grants = [];
      this.invite = null;
      this.pendingConfirmDoseId = '';
      await this.reloadMemberData();
      await this.refreshAlerts();
      await this.refreshCardSnapshot();
      hilog.info(DOMAIN, TAG, 'all business data wiped');
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'wipeAllData failed: %{public}s', AppStore.errText(e));
    }
  }

  /** 恢复演示家庭（抹除后重新 seed）。 */
  async restoreDemoData(): Promise<void> {
    try {
      const ctx: common.UIAbilityContext | null = this.context;
      await this.db.clearBusinessData();
      if (ctx) {
        await CryptoVault.clearAllImages(ctx);
        await CardSnapshot.clearPendingConfirms(ctx);
      }
      await MedicationScheduler.cancelAll(this.requireContext());
      const reset: AppSettings = this.copySettings();
      reset.seedVersion = 0;
      await this.applySettings(reset);
      const seeded: AppSettings = await DemoSeed.seedIfNeeded(this.db, this.settings);
      this.members = await this.db.listMembers();
      this.currentMemberId = this.findMemberById(seeded.lastMemberId);
      await this.applySettings(seeded);
      this.grants = await this.db.listGrants();
      this.invite = null;
      await this.reloadMemberData();
      await this.refreshAlerts();
      await this.syncReminders();
      await this.refreshCardSnapshot();
      hilog.info(DOMAIN, TAG, 'demo data restored members=%{public}d', this.members.length);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'restoreDemoData failed: %{public}s', AppStore.errText(e));
    }
  }

  /** 契约：跳转由页面 router 完成，这里不实现导航。 */
  openLegal(docType: DocType): void {
    hilog.debug(DOMAIN, TAG, 'legal doc requested: %{public}s', docType);
  }

  // ================================================================ 外部意图 / 前后台

  /** 外部 want（卡片、通知）到达：通知 UI + 消费卡片待确认剂量。 */
  notifyExternalIntent(): void {
    if (!this.context) return;
    this.consumeCardConfirms().catch((e: Object) => {
      hilog.warn(DOMAIN, TAG, 'consumeCardConfirms failed: %{public}s', AppStore.errText(e));
    });
  }

  /** 回前台：重算今日剂量/漏服、消费卡片待确认、刷新快照。 */
  async onAppForeground(): Promise<void> {
    if (!this.initialized || !this.privacyAccepted) return;
    try {
      // reloadMemberData 内部会先 ensureTodayDoses（跨天/漏服状态重算）
      await this.reloadMemberData();
      await this.refreshAlerts();
      await this.refreshMemberStatsCache();
      await this.consumeCardConfirms();
      await this.refreshCardSnapshot();
      hilog.debug(DOMAIN, TAG, 'foreground refresh done (bg=%{public}d ms)',
        this.lastBackgroundAt);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'onAppForeground failed: %{public}s', AppStore.errText(e));
    }
  }

  onAppBackground(): void {
    this.lastBackgroundAt = Date.now();
  }

  consumePendingTab(): string {
    const value: string = this.pendingTab;
    this.pendingTab = '';
    return value;
  }

  consumePendingAction(): string {
    const value: string = this.pendingAction;
    this.pendingAction = '';
    return value;
  }

  // ================================================================ 内部实现

  private async loadAll(seedIfNeeded: boolean): Promise<void> {
    this.members = await this.db.listMembers();
    // 只在「库里一个成员都没有」时补种：抹除数据后保留了空 member_self，
    // 重启不能再把演示家庭自动种回来（恢复演示必须由用户点「恢复演示」显式触发）。
    if (seedIfNeeded && this.members.length === 0) {
      this.settings = await DemoSeed.seedIfNeeded(this.db, this.settings);
      this.members = await this.db.listMembers();
    }
    if (this.members.length === 0) {
      this.currentMemberId = '';
      await this.reloadMemberData();
      return;
    }
    let id: string = this.currentMemberId;
    if (!id || !this.getMember(id)) id = this.settings.lastMemberId;
    if (!id || !this.getMember(id)) id = this.members[0].id;
    this.currentMemberId = id;
    if (this.settings.lastMemberId !== id) {
      const next: AppSettings = this.copySettings();
      next.lastMemberId = id;
      await this.applySettings(next);
    }
    this.grants = await this.db.listGrants();
    this.invite = await this.loadInvite();
    await this.reloadMemberData();
    await this.refreshAlerts();
    await this.refreshMemberStatsCache();
    await this.syncReminders();
    await this.refreshCardSnapshot();
  }

  private async reloadMemberData(): Promise<void> {
    const memberId: string = this.currentMemberId;
    if (!memberId) {
      this.reports = [];
      this.indicators = [];
      this.vitals = [];
      this.plans = [];
      this.todayDoses = [];
      this.doseHistory = [];
      this.followUps = [];
      return;
    }
    this.reports = await this.db.listReports(memberId);
    this.indicators = await this.db.listIndicators(memberId);
    this.vitals = await this.db.listVitals(memberId);
    this.plans = await this.db.listPlans(memberId);
    await this.ensureTodayDoses(memberId);
    const now: number = Date.now();
    const dayStart: number = AppStore.startOfDay(now);
    const doses: DoseRecord[] = await this.db.listDosesRange(memberId, dayStart, dayStart + 86400000);
    this.todayDoses = AppStore.combineDoses(doses, this.plans);
    this.doseHistory = await this.db.listDosesBefore(memberId, now - HISTORY_DAYS * 86400000,
      dayStart + 86400000);
    this.followUps = await this.db.listFollowUps(memberId);
  }

  /**
   * 今日剂量生成规则：
   * 按 plan.scheduleTimes × frequency 生成今天的实例，已存在则复用；
   * 已过点 + 宽限仍未确认 → MISSED（alertSent 只置一次，保证同一次漏服只告警一次）。
   */
  private async ensureTodayDoses(memberId: string): Promise<void> {
    const plans: MedicationPlan[] = await this.db.listPlans(memberId);
    const now: number = Date.now();
    const dayStart: number = AppStore.startOfDay(now);
    for (let i = 0; i < plans.length; i++) {
      const plan: MedicationPlan = plans[i];
      if (!plan.isActive) continue;
      if (!AppStore.planAppliesOn(plan, dayStart)) continue;
      for (let t = 0; t < plan.scheduleTimes.length; t++) {
        const plannedTime: number = AppStore.timeAt(dayStart, plan.scheduleTimes[t]);
        if (plannedTime <= 0) continue;
        const existing: DoseRecord | null = await this.db.findDose(plan.id, plannedTime);
        const graceMs: number = (plan.graceMinutes > 0 ? plan.graceMinutes : 30) * 60000;
        if (!existing) {
          const overdue: boolean = now > plannedTime + graceMs;
          const created: DoseRecord = {
            id: HealthDatabase.newId('dose'),
            planId: plan.id,
            memberId: memberId,
            plannedTime: plannedTime,
            status: overdue ? 'MISSED' : 'PENDING',
            confirmedAt: 0,
            confirmChannel: '',
            alertSent: overdue
          };
          await this.db.upsertDose(created);
          if (overdue) {
            hilog.info(DOMAIN, TAG, 'dose overdue on create plan=%{public}s', plan.id);
          }
          continue;
        }
        if (existing.status === 'PENDING' && now > plannedTime + graceMs) {
          const missed: DoseRecord = {
            id: existing.id,
            planId: existing.planId,
            memberId: existing.memberId,
            plannedTime: existing.plannedTime,
            status: 'MISSED',
            confirmedAt: existing.confirmedAt,
            confirmChannel: existing.confirmChannel,
            alertSent: true
          };
          await this.db.upsertDose(missed);
          if (!existing.alertSent) {
            // 同一次漏服只发一次提醒（alertSent 落库保证进程重启也不会重复告警）
            hilog.info(DOMAIN, TAG, 'missed dose alert plan=%{public}s member=%{public}s',
              existing.planId, existing.memberId);
          }
        } else if (existing.status === 'SNOOZED' && now > plannedTime + graceMs + 10 * 60000) {
          const missed: DoseRecord = {
            id: existing.id,
            planId: existing.planId,
            memberId: existing.memberId,
            plannedTime: existing.plannedTime,
            status: 'MISSED',
            confirmedAt: 0,
            confirmChannel: '',
            alertSent: true
          };
          await this.db.upsertDose(missed);
        }
      }
    }
  }

  private async refreshAlerts(): Promise<void> {
    const result: string[] = [];
    const now: number = Date.now();
    const dayStart: number = AppStore.startOfDay(now);
    const plans: MedicationPlan[] = await this.db.listAllPlans();
    for (let i = 0; i < this.members.length; i++) {
      const memberId: string = this.members[i].id;
      const doses: DoseRecord[] = await this.db.listDosesRange(memberId, dayStart, dayStart + 86400000);
      let flagged: boolean = false;
      for (let j = 0; j < doses.length; j++) {
        // 已判定漏服（MISSED）与「已过点+宽限仍待服」都算成员需要提醒
        if (doses[j].status === 'MISSED') {
          flagged = true;
          break;
        }
        if (doses[j].status !== 'PENDING') continue;
        const grace: number = AppStore.graceOf(plans, doses[j].planId) * 60000;
        if (now > doses[j].plannedTime + grace) {
          flagged = true;
          break;
        }
      }
      if (flagged) result.push(memberId);
    }
    this.alertMemberIds = result;
  }

  private async refreshMemberStatsCache(): Promise<void> {
    const cache: MemberStatsEntry[] = [];
    const now: number = Date.now();
    const dayStart: number = AppStore.startOfDay(now);
    for (let i = 0; i < this.members.length; i++) {
      const id: string = this.members[i].id;
      const doses: DoseRecord[] = await this.db.listDosesRange(id, dayStart, dayStart + 86400000);
      let taken: number = 0;
      for (let j = 0; j < doses.length; j++) {
        if (doses[j].status === 'TAKEN') taken++;
      }
      const history: DoseRecord[] = await this.db.listDosesBefore(id, now - 30 * 86400000,
        dayStart + 86400000);
      let histTaken: number = 0;
      let histDenom: number = 0;
      for (let j = 0; j < history.length; j++) {
        if (history[j].status === 'TAKEN') {
          histTaken++;
          histDenom++;
        } else if (history[j].status === 'MISSED' || history[j].status === 'SKIPPED') {
          histDenom++;
        }
      }
      const indicators: LabIndicator[] = await this.db.listIndicators(id);
      let abnormal: number = 0;
      for (let j = 0; j < indicators.length; j++) {
        const flag: IndicatorFlag = indicators[j].flag;
        if (flag === 'HIGH' || flag === 'LOW' || flag === 'CRITICAL') {
          abnormal++;
          break;
        }
      }
      const reports: MedicalReport[] = await this.db.listReports(id);
      const vitals: VitalRecord[] = await this.db.listVitals(id);
      const stats: MemberStats = {
        taken: taken,
        total: doses.length,
        adherence: histDenom > 0 ? histTaken / histDenom : 0,
        abnormalCount: abnormal,
        reportCount: reports.length,
        vitalCount: vitals.length
      };
      cache.push({ memberId: id, stats: stats });
    }
    this.memberStatsCache = cache;
  }

  private buildStatsOfCurrent(): MemberStats {
    let abnormal: number = 0;
    const summaries: IndicatorSummary[] = this.indicatorSummaries();
    for (let i = 0; i < summaries.length; i++) {
      const flag: IndicatorFlag = summaries[i].latest.flag;
      if (flag === 'HIGH' || flag === 'LOW' || flag === 'CRITICAL') abnormal++;
    }
    const stats: MemberStats = {
      taken: this.todayTaken,
      total: this.todayTotal,
      adherence: this.adherence(30),
      abnormalCount: abnormal,
      reportCount: this.reports.length,
      vitalCount: this.vitals.length
    };
    return stats;
  }

  private async syncReminders(): Promise<void> {
    if (!this.context) return;
    if (!this.settings.notificationEnabled) {
      await MedicationScheduler.cancelAll(this.context);
      this.reminderSynced = false;
      return;
    }
    try {
      const plans: MedicationPlan[] = await this.db.listAllPlans();
      await MedicationScheduler.syncAllPlans(this.context, plans);
      this.reminderSynced = true;
      const followUps: FollowUpReminder[] = [];
      for (let i = 0; i < this.members.length; i++) {
        const list: FollowUpReminder[] = await this.db.listFollowUps(this.members[i].id);
        for (let j = 0; j < list.length; j++) {
          if (list[j].status === 'UPCOMING') followUps.push(list[j]);
        }
      }
      for (let i = 0; i < followUps.length; i++) {
        await MedicationScheduler.scheduleFollowUp(this.context, followUps[i]);
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'syncReminders failed: %{public}s', AppStore.errText(e));
    }
  }

  /** 卡片快照：只有主进程写，卡片只读。 */
  private async refreshCardSnapshot(): Promise<void> {
    const ctx: common.UIAbilityContext | null = this.context;
    if (!ctx) return;
    try {
      const member: FamilyMember = this.currentMember;
      let vitalLabel: string = '';
      let vitalText: string = '';
      const bp: VitalRecord | null = this.latestVital(member.id, 'BLOOD_PRESSURE');
      if (bp) {
        vitalLabel = '血压';
        vitalText = `${Math.round(bp.primaryValue)}/${Math.round(bp.secondaryValue)}`;
      }
      const data: CardData = CardSnapshot.build(member.name, Formatters.relation(member.relation),
        this.todayDoses, vitalLabel, vitalText, Date.now());
      await CardSnapshot.save(ctx, data);
      await CardSnapshot.push(ctx, data);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'refreshCardSnapshot failed: %{public}s', AppStore.errText(e));
    }
  }

  private async consumeCardConfirms(): Promise<void> {
    const ctx: common.UIAbilityContext | null = this.context;
    if (!ctx) return;
    const doseId: string = await CardSnapshot.takePendingConfirm(ctx);
    if (doseId && doseId.length > 0) {
      this.pendingConfirmDoseId = doseId;
      hilog.info(DOMAIN, TAG, 'pending confirm from card: %{public}s', doseId);
      return;
    }
    // 兜底：由通知（want.action = doseConfirm）点进来但没有 doseId 时，
    // 找今天最早一条逾期待服，让今日页二次确认；普通启动不弹确认，避免打扰。
    if (this.pendingAction === 'doseConfirm' || this.pendingAction === 'confirmDose') {
      const fallback: DoseRecord | null = await this.findEarliestOverduePending();
      if (fallback) this.pendingConfirmDoseId = fallback.id;
    }
  }

  private async findEarliestOverduePending(): Promise<DoseRecord | null> {
    const now: number = Date.now();
    let best: DoseRecord | null = null;
    for (let i = 0; i < this.todayDoses.length; i++) {
      const dose: DoseRecord = this.todayDoses[i].dose;
      if (dose.status !== 'PENDING') continue;
      if (now < dose.plannedTime) continue;
      if (!best || dose.plannedTime < best.plannedTime) best = dose;
    }
    return best;
  }

  private async findDoseById(doseId: string): Promise<DoseRecord | null> {
    for (let i = 0; i < this.todayDoses.length; i++) {
      if (this.todayDoses[i].dose.id === doseId) return this.todayDoses[i].dose;
    }
    return await this.db.getDose(doseId);
  }

  private async persistInvite(info: InviteInfo): Promise<void> {
    try {
      await this.db.setStringPref(PENDING_INVITE_KEY, JSON.stringify(info));
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'persistInvite failed: %{public}s', AppStore.errText(e));
    }
  }

  private async loadInvite(): Promise<InviteInfo | null> {
    try {
      const raw: string = await this.db.getStringPref(PENDING_INVITE_KEY, '');
      if (!raw || raw.length === 0) return null;
      const info: InviteInfo = JSON.parse(raw) as InviteInfo;
      if (!info || !info.code) return null;
      if (FamilyShareService.isExpired(info, Date.now())) return null;
      return info;
    } catch (_e) {
      return null;
    }
  }

  private applyThemeAndElder(): void {
    ThemeManager.applyMode(this.settings.themeMode);
    ThemeManager.applyElderMode(this.settings.elderMode);
    AppStorage.setOrCreate(StorageKeys.THEME_MODE, this.settings.themeMode);
  }

  private async applySettings(next: AppSettings): Promise<void> {
    // 整体替换对象：@Trace 才会通知 UI（禁止原地改字段）
    this.settings = next;
    this.privacyAccepted = next.privacyAccepted;
    await this.db.saveSettings(next);
  }

  private copySettings(): AppSettings {
    const source: AppSettings = this.settings;
    const copy: AppSettings = {
      themeMode: source.themeMode,
      elderMode: source.elderMode,
      liveViewEnabled: source.liveViewEnabled,
      notificationEnabled: source.notificationEnabled,
      appLockEnabled: source.appLockEnabled,
      appLockPin: source.appLockPin,
      lastMemberId: source.lastMemberId,
      proTier: source.proTier,
      privacyAccepted: source.privacyAccepted,
      onboarded: source.onboarded,
      seedVersion: source.seedVersion
    };
    return copy;
  }

  private requireContext(): common.UIAbilityContext {
    if (this.context) return this.context;
    // 理论上不会发生：service 层对 null context 全部自行 try/catch 降级
    throw new Error('AppStore context not ready');
  }

  private findMemberById(id: string): string {
    if (id && this.getMember(id)) return id;
    if (this.members.length > 0) return this.members[0].id;
    return '';
  }

  // ================================================================ 静态工具

  private static emptyMember(): FamilyMember {
    const member: FamilyMember = {
      id: '',
      name: '我',
      relation: 'SELF',
      gender: 'UNKNOWN',
      birthDate: '',
      bloodType: '',
      allergies: [],
      chronicTags: [],
      avatarPreset: 0,
      isSharedRemote: false,
      updatedAt: 0
    };
    return member;
  }

  private static combineDoses(doses: DoseRecord[], plans: MedicationPlan[]): DoseItem[] {
    const items: DoseItem[] = [];
    for (let i = 0; i < doses.length; i++) {
      let plan: MedicationPlan | null = null;
      for (let j = 0; j < plans.length; j++) {
        if (plans[j].id === doses[i].planId) plan = plans[j];
      }
      if (!plan) continue;
      items.push({ dose: doses[i], plan: plan });
    }
    items.sort((a: DoseItem, b: DoseItem) => a.dose.plannedTime - b.dose.plannedTime);
    return items;
  }

  private static graceOf(plans: MedicationPlan[], planId: string): number {
    for (let i = 0; i < plans.length; i++) {
      if (plans[i].id === planId) {
        return plans[i].graceMinutes > 0 ? plans[i].graceMinutes : 30;
      }
    }
    return 30;
  }

  /** 计划在指定日期是否生效：日期范围 + 频次（隔日按 startDate 奇偶、每周按星期）。 */
  private static planAppliesOn(plan: MedicationPlan, dayStartMs: number): boolean {
    const today: string = AppStore.dateStr(dayStartMs);
    if (plan.startDate && plan.startDate.length > 0 && today < plan.startDate) return false;
    if (plan.endDate && plan.endDate.length > 0 && today > plan.endDate) return false;
    if (plan.frequency === 'DAILY') return true;
    const startTs: number = new Date(`${plan.startDate}T00:00:00`).getTime();
    if (!Number.isFinite(startTs)) return true;
    const startDay: number = AppStore.startOfDay(startTs);
    if (plan.frequency === 'EVERY_OTHER_DAY') {
      const diffDays: number = Math.round((dayStartMs - startDay) / 86400000);
      return diffDays % 2 === 0;
    }
    // WEEKLY：与开始日期同一个星期几
    const a: Date = new Date(startDay);
    const b: Date = new Date(dayStartMs);
    return a.getDay() === b.getDay();
  }

  private static startOfDay(ts: number): number {
    const d: Date = new Date(ts);
    d.setHours(0, 0, 0, 0);
    return d.getTime();
  }

  private static timeAt(dayStartMs: number, hhmm: string): number {
    const parts: string[] = hhmm.split(':');
    if (parts.length < 2) return 0;
    const hour: number = Number.parseInt(parts[0], 10);
    const minute: number = Number.parseInt(parts[1], 10);
    if (!Number.isFinite(hour) || !Number.isFinite(minute)) return 0;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return 0;
    return dayStartMs + hour * 3600000 + minute * 60000;
  }

  private static dateStr(ts: number): string {
    const d: Date = new Date(ts);
    return `${d.getFullYear()}-${AppStore.pad2(d.getMonth() + 1)}-${AppStore.pad2(d.getDate())}`;
  }

  private static pad2(n: number): string {
    return n < 10 ? `0${n}` : `${n}`;
  }

  private static errText(e: Object): string {
    if (e instanceof Error) return e.message;
    return JSON.stringify(e);
  }
}

/** 供页面/其他服务判断剂量状态用（re-export 语义，避免各处再 import Types）。 */
export function isDoseFinal(status: DoseStatus): boolean {
  return status === 'TAKEN' || status === 'SKIPPED' || status === 'MISSED';
}
