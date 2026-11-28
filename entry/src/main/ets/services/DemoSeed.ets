import {
  AppSettings,
  DoseRecord,
  DoseStatus,
  FamilyMember,
  FamilyShareGrant,
  FollowUpReminder,
  IndicatorFlag,
  LabIndicator,
  MedicalReport,
  MedicationPlan,
  VitalRecord
} from '../common/Types';
import { AppConstants } from '../common/Constants';
import { IndicatorDef, IndicatorDictionary } from './IndicatorDictionary';
import { HealthDatabase } from './HealthDatabase';

/** 种子里「一个指标」的输入（value + 报告原文区间），flag 由词典统一计算。 */
interface SeedIndicator {
  code: string;
  value: number;
  refText: string;
  refLow: number;
  refHigh: number;
}

/**
 * 演示家庭数据（首启 / 「恢复演示」时写入）。
 *
 * 数据口径来自 prototype.html 的初始 state + 需求文档验收项：
 * - 本人 陈然 36 岁男；爸爸 陈建国 68 岁（高血压/冠心病）；妈妈 李秀兰 66 岁（2 型糖尿病）；
 * - 4 份报告：2025 年度体检（本人）+ 2026-06/09/11 三次内分泌化验（爸爸）；
 * - 爸爸近 7 天血压/血糖/心率；1 条 2027-03-12 复查提醒；1 条妈妈「用药+体征」共享授权；
 * - 今日服药：爸爸 4 次已服 2 次，妈妈 3 次已服 1 次（与验收「今日 2/4」一致）。
 *
 * 幂等：受 settings.seedVersion 控制（升到 AppConstants.SEED_VERSION 后不再补种）；
 * 每个实体插入前先按固定 id 查一次，重复调用不会产生重复行（「先查再插」）。
 */
export class DemoSeed {
  static async seedIfNeeded(db: HealthDatabase, settings: AppSettings): Promise<AppSettings> {
    const next: AppSettings = CloneSettings(settings);
    if (settings.seedVersion >= AppConstants.SEED_VERSION) {
      // 已是最新演示数据版本：不重复补种（用户删掉的成员也不再重建）
      return next;
    }
    const now: number = Date.now();
    await DemoSeed.seedMembers(db, now);
    await DemoSeed.seedPlans(db, now);
    await DemoSeed.seedDoses(db, now);
    await DemoSeed.seedReports(db);
    await DemoSeed.seedVitals(db, now);
    await DemoSeed.seedFollowUps(db);
    await DemoSeed.seedGrants(db, now);

    next.seedVersion = AppConstants.SEED_VERSION;
    if (!next.lastMemberId || next.lastMemberId.length === 0) {
      // 首启默认落在爸爸的档案上：今日 2/4 的守护视图最有演示价值
      next.lastMemberId = AppConstants.DEMO_FATHER_ID;
    }
    await db.saveSettings(next);
    return next;
  }

  // ------------------------------------------------------------------ 成员

  private static async seedMembers(db: HealthDatabase, now: number): Promise<void> {
    const self: FamilyMember = {
      id: AppConstants.DEMO_SELF_ID,
      name: '陈然',
      relation: 'SELF',
      gender: 'M',
      birthDate: '1990-03-15',
      bloodType: 'A',
      allergies: ['青霉素'],
      chronicTags: [],
      avatarPreset: 0,
      isSharedRemote: false,
      updatedAt: now - 300000
    };
    const father: FamilyMember = {
      id: AppConstants.DEMO_FATHER_ID,
      name: '陈建国',
      relation: 'FATHER',
      gender: 'M',
      birthDate: '1956-06-02',
      bloodType: 'O',
      allergies: [],
      chronicTags: ['高血压', '冠心病'],
      avatarPreset: 1,
      isSharedRemote: false,
      updatedAt: now - 200000
    };
    const mother: FamilyMember = {
      id: AppConstants.DEMO_MOTHER_ID,
      name: '李秀兰',
      relation: 'MOTHER',
      gender: 'F',
      birthDate: '1960-09-18',
      bloodType: 'B',
      allergies: ['磺胺类'],
      chronicTags: ['2 型糖尿病'],
      avatarPreset: 2,
      isSharedRemote: false,
      updatedAt: now - 100000
    };
    await db.upsertMember(self);
    await db.upsertMember(father);
    await db.upsertMember(mother);
  }

  // ------------------------------------------------------------------ 用药计划

  private static async seedPlans(db: HealthDatabase, now: number): Promise<void> {
    const longAgo: string = DemoSeed.dateStrOf(DemoSeed.dayStart(-120));
    const plans: MedicationPlan[] = [
      {
        id: 'plan_father_aml', memberId: AppConstants.DEMO_FATHER_ID,
        drugName: '苯磺酸氨氯地平片', dosageText: '5mg · 1片',
        mealTiming: 'ANYTIME', scheduleTimes: ['07:30'], frequency: 'DAILY',
        startDate: longAgo, endDate: '', graceMinutes: 30, isActive: true,
        note: '晨起降压', createdAt: now - 500000
      },
      {
        id: 'plan_father_asp', memberId: AppConstants.DEMO_FATHER_ID,
        drugName: '阿司匹林肠溶片', dosageText: '100mg · 1片',
        mealTiming: 'AFTER_MEAL', scheduleTimes: ['08:00'], frequency: 'DAILY',
        startDate: longAgo, endDate: '', graceMinutes: 30, isActive: true,
        note: '冠心病抗血小板', createdAt: now - 490000
      },
      {
        id: 'plan_father_met', memberId: AppConstants.DEMO_FATHER_ID,
        drugName: '盐酸二甲双胍片', dosageText: '0.5g · 1片',
        mealTiming: 'AFTER_MEAL', scheduleTimes: ['12:00'], frequency: 'DAILY',
        startDate: longAgo, endDate: '', graceMinutes: 30, isActive: true,
        note: '控糖', createdAt: now - 480000
      },
      {
        id: 'plan_father_ator', memberId: AppConstants.DEMO_FATHER_ID,
        drugName: '阿托伐他汀钙片', dosageText: '20mg · 1片',
        mealTiming: 'BEDTIME', scheduleTimes: ['20:00'], frequency: 'DAILY',
        startDate: longAgo, endDate: '', graceMinutes: 60, isActive: true,
        note: '调脂，睡前服', createdAt: now - 470000
      },
      {
        id: 'plan_mother_met', memberId: AppConstants.DEMO_MOTHER_ID,
        drugName: '盐酸二甲双胍片', dosageText: '0.5g · 1片',
        mealTiming: 'AFTER_MEAL', scheduleTimes: ['07:00', '12:30', '19:00'], frequency: 'DAILY',
        startDate: longAgo, endDate: '', graceMinutes: 30, isActive: true,
        note: '三餐后控糖', createdAt: now - 460000
      },
      {
        id: 'plan_self_q10', memberId: AppConstants.DEMO_SELF_ID,
        drugName: '辅酶 Q10 软胶囊', dosageText: '100mg · 1粒',
        mealTiming: 'AFTER_MEAL', scheduleTimes: ['08:30'], frequency: 'DAILY',
        startDate: longAgo, endDate: '', graceMinutes: 30, isActive: true,
        note: '日常补充', createdAt: now - 450000
      },
      {
        id: 'plan_self_d3', memberId: AppConstants.DEMO_SELF_ID,
        drugName: '维生素 D3 滴剂', dosageText: '400IU · 1滴',
        mealTiming: 'BEDTIME', scheduleTimes: ['21:30'], frequency: 'DAILY',
        startDate: longAgo, endDate: '', graceMinutes: 30, isActive: true,
        note: '睡前补充', createdAt: now - 440000
      }
    ];
    for (let i = 0; i < plans.length; i++) {
      const existing: MedicationPlan | null = await db.getPlan(plans[i].id);
      if (!existing) {
        await db.upsertPlan(plans[i]);
      }
    }
  }

  // ------------------------------------------------------------------ 今日 + 近 3 天剂量

  /**
   * 今日每个 plan 的每个时间点生成一条 DoseRecord；近 3 天补历史，让「依从率」「服药历史」
   * 一进应用就有内容。今日的 TAKEN 数量严格按验收要求：爸爸 2/4、妈妈 1/3。
   */
  private static async seedDoses(db: HealthDatabase, now: number): Promise<void> {
    const plans: MedicationPlan[] = await db.listAllPlans();
    for (let p = 0; p < plans.length; p++) {
      const plan: MedicationPlan = plans[p];
      const takenToday: number = DemoSeed.takenCountToday(plan.id);
      for (let dayOffset = 0; dayOffset >= -3; dayOffset--) {
        const dayStart: number = DemoSeed.dayStart(dayOffset);
        for (let t = 0; t < plan.scheduleTimes.length; t++) {
          const plannedTime: number = DemoSeed.tsAt(dayStart, plan.scheduleTimes[t]);
          const id: string = DemoSeed.doseId(plan.id, plannedTime);
          const existing: DoseRecord | null = await db.getDose(id);
          if (existing) continue;
          let status: DoseStatus = 'PENDING';
          let confirmedAt: number = 0;
          let channel: string = '';
          let alertSent: boolean = false;
          if (dayOffset < 0) {
            status = 'TAKEN';
            confirmedAt = plannedTime + 5 * 60000;
            channel = 'PHONE';
            // 前天爸爸睡前那次漏服：历史里保留一条 MISSED，便于展示「未确认」样式
            if (plan.id === 'plan_father_ator' && dayOffset === -2) {
              status = 'MISSED';
              confirmedAt = 0;
              channel = '';
              alertSent = true;
            }
          } else if (t < takenToday) {
            status = 'TAKEN';
            confirmedAt = plannedTime + 3 * 60000;
            channel = t === 0 ? 'WATCH' : 'PHONE';
          } else if (plan.id === 'plan_mother_met' && t === 0) {
            // 对齐原型：妈妈 07:00 左甲状腺素这次未确认（今日用药进度 0/3，成员胶囊点红点）
            status = 'MISSED';
            alertSent = true;
          }
          const dose: DoseRecord = {
            id: id,
            planId: plan.id,
            memberId: plan.memberId,
            plannedTime: plannedTime,
            status: status,
            confirmedAt: confirmedAt,
            confirmChannel: channel,
            alertSent: alertSent
          };
          await db.upsertDose(dose);
        }
      }
    }
  }

  private static takenCountToday(planId: string): number {
    if (planId === 'plan_father_aml' || planId === 'plan_father_asp') return 1;
    if (planId === 'plan_mother_met') return 0;
    if (planId === 'plan_self_q10') return 1;
    return 0;
  }

  // ------------------------------------------------------------------ 报告 + 指标

  private static async seedReports(db: HealthDatabase): Promise<void> {
    // 1) 本人 2025 年度体检
    await DemoSeed.insertReport(db, {
      id: 'rep_self_2025', memberId: AppConstants.DEMO_SELF_ID,
      reportType: 'CHECKUP', hospitalName: '深圳市第一人民医院', department: '体检科',
      examDate: '2025-11-20', imagePaths: [], followUpDate: '',
      note: '年度体检，血脂与尿酸轻度偏离',
      indicators: [
        DemoSeed.ind('GLU_FASTING', 5.1, '3.90-6.10', 3.9, 6.1),
        DemoSeed.ind('TC', 5.02, '2.80-5.20', 2.8, 5.2),
        DemoSeed.ind('TG', 1.86, '0.40-1.70', 0.4, 1.7),
        DemoSeed.ind('ALT', 24, '9-50', 9, 50),
        DemoSeed.ind('UA', 448, '208-428', 208, 428),
        DemoSeed.ind('HGB', 152, '130-175', 130, 175),
        DemoSeed.ind('WBC', 6.1, '3.50-9.50', 3.5, 9.5)
      ]
    });

    // 2) 爸爸 2026-06 内分泌化验
    await DemoSeed.insertReport(db, {
      id: 'rep_dad_2026_06', memberId: AppConstants.DEMO_FATHER_ID,
      reportType: 'LAB', hospitalName: '深圳市第一人民医院', department: '内分泌科',
      examDate: '2026-06-15', imagePaths: [], followUpDate: '2026-09-15',
      note: '血糖与甘油三酯偏高',
      indicators: [
        DemoSeed.ind('GLU_FASTING', 6.5, '3.90-6.10', 3.9, 6.1),
        DemoSeed.ind('HBA1C', 6.4, '4.00-6.00', 4.0, 6.0),
        DemoSeed.ind('TC', 4.9, '2.80-5.20', 2.8, 5.2),
        DemoSeed.ind('TG', 1.92, '0.40-1.70', 0.4, 1.7),
        DemoSeed.ind('LDL_C', 3.1, '1.50-3.37', 1.5, 3.37),
        DemoSeed.ind('HDL_C', 1.18, '1.04-1.55', 1.04, 1.55)
      ]
    });

    // 3) 爸爸 2026-09 复查
    await DemoSeed.insertReport(db, {
      id: 'rep_dad_2026_09', memberId: AppConstants.DEMO_FATHER_ID,
      reportType: 'LAB', hospitalName: '深圳市第一人民医院', department: '内分泌科',
      examDate: '2026-09-18', imagePaths: [], followUpDate: '2026-12-18',
      note: '糖化持续偏高，调整用药',
      indicators: [
        DemoSeed.ind('GLU_FASTING', 7.1, '3.90-6.10', 3.9, 6.1),
        DemoSeed.ind('HBA1C', 6.7, '4.00-6.00', 4.0, 6.0),
        DemoSeed.ind('TC', 4.72, '2.80-5.20', 2.8, 5.2),
        DemoSeed.ind('TG', 2.05, '0.40-1.70', 0.4, 1.7),
        DemoSeed.ind('ALT', 32, '9-50', 9, 50),
        DemoSeed.ind('CREA', 76, '57-111', 57, 111),
        DemoSeed.ind('UA', 402, '208-428', 208, 428)
      ]
    });

    // 4) 爸爸 2026-11 复查（带 2027-03-12 复查日期 → 生成复查提醒）
    await DemoSeed.insertReport(db, {
      id: 'rep_dad_2026_11', memberId: AppConstants.DEMO_FATHER_ID,
      reportType: 'LAB', hospitalName: '深圳市第一人民医院', department: '内分泌科',
      examDate: '2026-11-25', imagePaths: [], followUpDate: '2027-03-12',
      note: '建议 3-6 个月复查糖化与血脂',
      indicators: [
        DemoSeed.ind('GLU_FASTING', 6.8, '3.90-6.10', 3.9, 6.1),
        DemoSeed.ind('HBA1C', 6.5, '4.00-6.00', 4.0, 6.0),
        DemoSeed.ind('TC', 4.72, '2.80-5.20', 2.8, 5.2),
        DemoSeed.ind('TG', 1.98, '0.40-1.70', 0.4, 1.7),
        DemoSeed.ind('LDL_C', 3.26, '1.50-3.37', 1.5, 3.37),
        DemoSeed.ind('HDL_C', 1.18, '1.04-1.55', 1.04, 1.55),
        DemoSeed.ind('ALT', 35, '9-50', 9, 50),
        DemoSeed.ind('UA', 418, '208-428', 208, 428),
        DemoSeed.ind('CREA', 78, '57-111', 57, 111),
        DemoSeed.ind('HGB', 148, '130-175', 130, 175)
      ]
    });
  }

  private static async insertReport(db: HealthDatabase, seed: SeedReport): Promise<void> {
    const existing: MedicalReport | null = await db.getReport(seed.id);
    if (existing) return;
    const abnormal: number = DemoSeed.countAbnormal(seed.indicators);
    const now: number = Date.now();
    const report: MedicalReport = {
      id: seed.id,
      memberId: seed.memberId,
      reportType: seed.reportType,
      hospitalName: seed.hospitalName,
      department: seed.department,
      examDate: seed.examDate,
      imagePaths: seed.imagePaths,
      followUpDate: seed.followUpDate,
      abnormalCount: abnormal,
      indicatorCount: seed.indicators.length,
      note: seed.note,
      createdAt: now,
      updatedAt: now
    };
    await db.upsertReport(report);
    const rows: LabIndicator[] = [];
    for (let i = 0; i < seed.indicators.length; i++) {
      const item: SeedIndicator = seed.indicators[i];
      const def: IndicatorDef | null = IndicatorDictionary.byCode(item.code);
      const flag: IndicatorFlag = IndicatorDictionary.flagOf(item.value, item.refLow, item.refHigh, true);
      rows.push({
        id: `ind_${seed.id}_${item.code}`,
        reportId: seed.id,
        memberId: seed.memberId,
        standardCode: item.code,
        displayName: def ? def.displayName : item.code,
        valueNumeric: item.value,
        valueText: DemoSeed.formatValue(item.value),
        unit: def ? def.unit : '',
        refLow: item.refLow,
        refHigh: item.refHigh,
        refText: item.refText,
        flag: flag,
        ocrConfidence: 0.97,
        examDate: seed.examDate
      });
    }
    await db.upsertIndicators(rows);
  }

  // ------------------------------------------------------------------ 体征（爸爸近 7 天）

  private static async seedVitals(db: HealthDatabase, _now: number): Promise<void> {
    const sys: number[] = [142, 138, 136, 134, 130, 132, 128];
    const dia: number[] = [90, 88, 86, 85, 84, 82, 82];
    const glucose: number[] = [7.2, 7.1, 6.9, 6.8, 6.6, 6.5, 6.4];
    const heart: number[] = [78, 76, 74, 73, 71, 75, 72];
    for (let i = 0; i < 7; i++) {
      const dayOffset: number = -6 + i;
      const dayStart: number = DemoSeed.dayStart(dayOffset);
      const bpTime: number = DemoSeed.tsAt(dayStart, '07:45');
      const gluTime: number = DemoSeed.tsAt(dayStart, '07:40');
      const hrTime: number = DemoSeed.tsAt(dayStart, '09:20');
      await DemoSeed.insertVital(db, {
        id: `vit_bp_${dayOffset}`, memberId: AppConstants.DEMO_FATHER_ID,
        vitalType: 'BLOOD_PRESSURE', primary: sys[i], secondary: dia[i],
        unit: 'mmHg', contextTag: 'MORNING', source: 'HEALTH_KIT', measuredAt: bpTime
      });
      await DemoSeed.insertVital(db, {
        id: `vit_glu_${dayOffset}`, memberId: AppConstants.DEMO_FATHER_ID,
        vitalType: 'BLOOD_GLUCOSE', primary: glucose[i], secondary: 0,
        unit: 'mmol/L', contextTag: 'FASTING', source: 'MANUAL', measuredAt: gluTime
      });
      await DemoSeed.insertVital(db, {
        id: `vit_hr_${dayOffset}`, memberId: AppConstants.DEMO_FATHER_ID,
        vitalType: 'HEART_RATE', primary: heart[i], secondary: 0,
        unit: 'bpm', contextTag: 'RESTING', source: 'HEALTH_KIT', measuredAt: hrTime
      });
    }
  }

  private static async insertVital(db: HealthDatabase, seed: SeedVital): Promise<void> {
    const record: VitalRecord = {
      id: seed.id,
      memberId: seed.memberId,
      vitalType: seed.vitalType,
      primaryValue: seed.primary,
      secondaryValue: seed.secondary,
      unit: seed.unit,
      contextTag: seed.contextTag,
      source: seed.source,
      measuredAt: seed.measuredAt
    };
    // 体征表没有直接 getter：用 member 的全量列表判重（首启数据量很小）
    const existing: VitalRecord[] = await db.listVitals(seed.memberId);
    for (let i = 0; i < existing.length; i++) {
      if (existing[i].id === seed.id) return;
    }
    await db.upsertVital(record);
  }

  // ------------------------------------------------------------------ 复查提醒

  private static async seedFollowUps(db: HealthDatabase): Promise<void> {
    const reminder: FollowUpReminder = {
      id: 'fu_dad_2026_11',
      memberId: AppConstants.DEMO_FATHER_ID,
      reportId: 'rep_dad_2026_11',
      hospitalName: '深圳市第一人民医院',
      title: '内分泌复查（血糖 / 血脂 / 糖化）',
      dueDate: '2027-03-12',
      status: 'UPCOMING',
      remindDays: 7
    };
    const existing: FollowUpReminder | null = await db.getFollowUp(reminder.id);
    if (!existing) {
      await db.upsertFollowUp(reminder);
    }
  }

  // ------------------------------------------------------------------ 家庭共享授权

  private static async seedGrants(db: HealthDatabase, now: number): Promise<void> {
    const grant: FamilyShareGrant = {
      grantId: 'grant_mother_001',
      ownerMemberId: AppConstants.DEMO_MOTHER_ID,
      guardianName: '陈然',
      scopes: ['MEDICATION', 'VITALS'],
      inviteCode: 'K7M2QX',
      status: 'ACTIVE',
      createdAt: now - 3 * 86400000
    };
    const existing: FamilyShareGrant | null = await db.getGrant(grant.grantId);
    if (!existing) {
      await db.upsertGrant(grant);
    }
  }

  // ------------------------------------------------------------------ 工具

  private static ind(code: string, value: number, refText: string,
    refLow: number, refHigh: number): SeedIndicator {
    const item: SeedIndicator = {
      code: code, value: value, refText: refText, refLow: refLow, refHigh: refHigh
    };
    return item;
  }

  private static countAbnormal(indicators: SeedIndicator[]): number {
    let n: number = 0;
    for (let i = 0; i < indicators.length; i++) {
      const flag: IndicatorFlag = IndicatorDictionary.flagOf(
        indicators[i].value, indicators[i].refLow, indicators[i].refHigh, true);
      if (flag === 'HIGH' || flag === 'LOW' || flag === 'CRITICAL') n++;
    }
    return n;
  }

  private static formatValue(value: number): string {
    if (Number.isInteger(value)) return `${value}`;
    return `${Math.round(value * 1000) / 1000}`;
  }

  private static dayStart(offsetDays: number): number {
    const d: Date = new Date();
    d.setHours(0, 0, 0, 0);
    d.setDate(d.getDate() + offsetDays);
    return d.getTime();
  }

  private static dateStrOf(ts: number): string {
    const d: Date = new Date(ts);
    return `${d.getFullYear()}-${DemoSeed.pad2(d.getMonth() + 1)}-${DemoSeed.pad2(d.getDate())}`;
  }

  private static pad2(n: number): string {
    return n < 10 ? `0${n}` : `${n}`;
  }

  private static tsAt(dayStartMs: number, hhmm: string): number {
    const parts: string[] = hhmm.split(':');
    const hour: number = parts.length > 0 ? Number.parseInt(parts[0], 10) : 8;
    const minute: number = parts.length > 1 ? Number.parseInt(parts[1], 10) : 0;
    return dayStartMs + hour * 3600000 + minute * 60000;
  }

  private static doseId(planId: string, plannedTime: number): string {
    const d: Date = new Date(plannedTime);
    return `dose_${planId}_${d.getFullYear()}${DemoSeed.pad2(d.getMonth() + 1)}${DemoSeed.pad2(d.getDate())}_${DemoSeed.pad2(d.getHours())}${DemoSeed.pad2(d.getMinutes())}`;
  }
}

/** 演示种子用的局部结构（避免往 Types.ets / 契约里加类型）。 */
interface SeedReport {
  id: string;
  memberId: string;
  reportType: 'CHECKUP' | 'LAB' | 'PRESCRIPTION' | 'RECORD' | 'IMAGING';
  hospitalName: string;
  department: string;
  examDate: string;
  imagePaths: string[];
  followUpDate: string;
  note: string;
  indicators: SeedIndicator[];
}

interface SeedVital {
  id: string;
  memberId: string;
  vitalType: 'BLOOD_PRESSURE' | 'BLOOD_GLUCOSE' | 'HEART_RATE' | 'WEIGHT';
  primary: number;
  secondary: number;
  unit: string;
  contextTag: string;
  source: 'MANUAL' | 'HEALTH_KIT' | 'WATCH_QUICK';
  measuredAt: number;
}

function CloneSettings(source: AppSettings): AppSettings {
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
