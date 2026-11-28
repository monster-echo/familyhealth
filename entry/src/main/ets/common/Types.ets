/**
 * 家康档 FamilyHealth 领域模型与页面路由参数。
 *
 * 约定：
 * - 所有持久化实体都是纯 interface（可 JSON 序列化），业务层负责读写 RDB；
 * - 时间字段统一用毫秒时间戳，日期字符串统一 YYYY-MM-DD；
 * - 字符串联合类型直接映射数据库 TEXT 列，避免枚举与库表不一致。
 */

export type ThemeMode = 'system' | 'light' | 'dark';
export type BreakpointType = 'sm' | 'md' | 'lg' | 'xl';
export type ProTier = 'free' | 'monthly' | 'yearly';

export type Relation = 'SELF' | 'FATHER' | 'MOTHER' | 'SPOUSE' | 'CHILD' | 'OTHER';
export type Gender = 'M' | 'F' | 'UNKNOWN';
export type ReportType = 'CHECKUP' | 'LAB' | 'PRESCRIPTION' | 'RECORD' | 'IMAGING';
export type IndicatorFlag = 'NORMAL' | 'HIGH' | 'LOW' | 'CRITICAL' | 'UNKNOWN';
export type VitalType = 'BLOOD_PRESSURE' | 'BLOOD_GLUCOSE' | 'HEART_RATE' | 'WEIGHT';
export type VitalContext = 'FASTING' | 'POST_MEAL' | 'RESTING' | 'MORNING' | 'EVENING';
export type VitalSource = 'MANUAL' | 'HEALTH_KIT' | 'WATCH_QUICK';
export type MealTiming = 'BEFORE_MEAL' | 'AFTER_MEAL' | 'BEDTIME' | 'ANYTIME';
export type MedFrequency = 'DAILY' | 'EVERY_OTHER_DAY' | 'WEEKLY';
export type DoseStatus = 'PENDING' | 'TAKEN' | 'SNOOZED' | 'SKIPPED' | 'MISSED';
export type ConfirmChannel = 'PHONE' | 'WATCH' | 'FORM_CARD' | 'LIVE_VIEW';
export type ShareScope = 'MEDICATION' | 'VITALS' | 'REPORTS';
export type FollowUpStatus = 'UPCOMING' | 'DONE' | 'DISMISSED';
export type DocType = 'agreement' | 'privacy' | 'personal_info' | 'third_party';

/** 家庭成员档案 */
export interface FamilyMember {
  id: string;
  name: string;
  relation: Relation;
  gender: Gender;
  birthDate: string;
  bloodType: string;
  allergies: string[];
  chronicTags: string[];
  /** 头像预设序号 0..5，用几何色块 + 首字渲染，无需图片资源 */
  avatarPreset: number;
  isSharedRemote: boolean;
  updatedAt: number;
}

/** 医疗报告主记录 */
export interface MedicalReport {
  id: string;
  memberId: string;
  reportType: ReportType;
  hospitalName: string;
  department: string;
  examDate: string;
  /** 沙箱内相对路径（加密后的原图） */
  imagePaths: string[];
  followUpDate: string;
  abnormalCount: number;
  indicatorCount: number;
  note: string;
  createdAt: number;
  updatedAt: number;
}

/** 结构化化验/体检指标 */
export interface LabIndicator {
  id: string;
  reportId: string;
  memberId: string;
  /** 标准化编码，如 GLU_FASTING / HBA1C */
  standardCode: string;
  displayName: string;
  valueNumeric: number;
  valueText: string;
  unit: string;
  refLow: number;
  refHigh: number;
  refText: string;
  flag: IndicatorFlag;
  ocrConfidence: number;
  examDate: string;
}

/** 日常体征记录 */
export interface VitalRecord {
  id: string;
  memberId: string;
  vitalType: VitalType;
  primaryValue: number;
  secondaryValue: number;
  unit: string;
  contextTag: string;
  source: VitalSource;
  measuredAt: number;
}

/** 用药计划 */
export interface MedicationPlan {
  id: string;
  memberId: string;
  drugName: string;
  dosageText: string;
  mealTiming: MealTiming;
  /** 每日服药时间 HH:mm 列表 */
  scheduleTimes: string[];
  frequency: MedFrequency;
  startDate: string;
  endDate: string;
  graceMinutes: number;
  isActive: boolean;
  note: string;
  createdAt: number;
}

/** 单次服药执行记录 */
export interface DoseRecord {
  id: string;
  planId: string;
  memberId: string;
  plannedTime: number;
  status: DoseStatus;
  confirmedAt: number;
  confirmChannel: string;
  alertSent: boolean;
}

/** 家庭共享授权（本地记录，端到端加密协议见 docs/architecture.md） */
export interface FamilyShareGrant {
  grantId: string;
  ownerMemberId: string;
  guardianName: string;
  scopes: ShareScope[];
  inviteCode: string;
  status: string;
  createdAt: number;
}

/** 复查提醒 */
export interface FollowUpReminder {
  id: string;
  memberId: string;
  reportId: string;
  hospitalName: string;
  title: string;
  dueDate: string;
  status: FollowUpStatus;
  remindDays: number;
}

/** 应用设置（整体替换以触发 @Trace 更新） */
export interface AppSettings {
  themeMode: ThemeMode;
  elderMode: boolean;
  liveViewEnabled: boolean;
  notificationEnabled: boolean;
  appLockEnabled: boolean;
  appLockPin: string;
  lastMemberId: string;
  proTier: ProTier;
  privacyAccepted: boolean;
  onboarded: boolean;
  seedVersion: number;
}

/** OCR 草稿：解析流水线输出，确认后才落库 */
export interface ParsedIndicator {
  name: string;
  standardCode: string;
  valueText: string;
  valueNumeric: number;
  unit: string;
  refText: string;
  refLow: number;
  refHigh: number;
  flag: IndicatorFlag;
  confidence: number;
}

export interface ParsedReportDraft {
  reportType: ReportType;
  hospitalName: string;
  department: string;
  examDate: string;
  followUpDate: string;
  patientName: string;
  confidence: number;
  rawText: string;
  indicators: ParsedIndicator[];
}

/** 单指标趋势点 */
export interface IndicatorPoint {
  indicatorId: string;
  reportId: string;
  date: string;
  value: number;
  flag: IndicatorFlag;
  valueText: string;
}

/** 指标汇总（医档列表一行） */
export interface IndicatorSummary {
  standardCode: string;
  displayName: string;
  unit: string;
  latest: LabIndicator;
  series: IndicatorPoint[];
  abnormalCount: number;
}

/** 今日待服药的组合行 */
export interface DoseItem {
  dose: DoseRecord;
  plan: MedicationPlan;
}

/** 成员统计（今日页 / 设置页用） */
export interface MemberStats {
  taken: number;
  total: number;
  adherence: number;
  abnormalCount: number;
  reportCount: number;
  vitalCount: number;
}

/** 趋势时间范围 */
export interface VitalSeriesPoint {
  measuredAt: number;
  value: number;
  secondary: number;
}

/** 设置页权限清单行 */
export interface PermissionRow {
  title: string;
  desc: string;
  state: string;
}

/** 邀请信息 */
export interface InviteInfo {
  code: string;
  memberId: string;
  memberName: string;
  scopes: ShareScope[];
  createdAt: number;
  expiresAt: number;
}

/** —— 路由参数 —— */
export interface ReportDetailParams {
  reportId: string;
}

export interface TrendParams {
  memberId: string;
  standardCode: string;
}

export interface MemberEditParams {
  memberId: string;
}

export interface PlanEditParams {
  memberId: string;
  planId: string;
}

export interface LegalDocParams {
  docType: DocType;
}

export interface SummaryParams {
  memberId: string;
}

export interface FamilyShareParams {
  memberId: string;
}

export interface VitalRecordParams {
  memberId: string;
  vitalType: VitalType;
}
