import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { reminderAgentManager } from '@kit.BackgroundTasksKit';
import { notificationManager } from '@kit.NotificationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { FollowUpReminder, MealTiming, MedicationPlan } from '../common/Types';

// API 待真机验证：reminderAgentManager 在模拟器上可能无权限/无提醒服务，全部 system 调用都 try/catch 降级。
const DOMAIN: number = 0x0001;
const TAG: string = 'FhReminder';
const BINDINGS_KEY: string = 'reminderBindings';
const ABILITY_NAME: string = 'EntryAbility';

/** 已发布提醒的记录：用于取消（reminder id 由系统分配，只能自己存）。 */
interface ReminderBinding {
  reminderId: number;
  /** 'dose' | 'followup' */
  kind: string;
  /** dose: planId+HH:mm；followup: followUpId+提前天数 */
  key: string;
}

/**
 * 系统代理提醒（reminderAgentManager）。
 *
 * 为什么不用长时任务：服药提醒必须准点、且不能常驻后台耗电（需求 3.3 功耗）。
 * 设计：
 * - DAILY 计划：每个时间点一个「每日闹钟」（daysOfWeek = 周一..周日），循环由系统托管；
 * - WEEKLY 计划：daysOfWeek 只放开始日期对应的星期；
 * - EVERY_OTHER_DAY：只发未来 7 次「日历提醒」单次实例，App 每次回前台会重新对齐；
 * - 复查提醒：到期前 7 天 / 1 天各一条日历提醒（09:00）。
 *
 * 通知按钮限制（如实记录）：reminderAgentManager 只支持「关闭 / 稍后」两类按钮，
 * 所以「已服」不是在通知上直接写库，而是点通知进 App → 一键确认（Index 消费 pendingTab）。
 */
export class MedicationScheduler {
  /** 把当前所有计划对齐为系统提醒（先全清再重建，避免残留已删除计划的提醒）。 */
  static async syncAllPlans(ctx: common.UIAbilityContext, plans: MedicationPlan[]): Promise<void> {
    if (!ctx) return;
    try {
      await MedicationScheduler.cancelAll(ctx);
      const bindings: ReminderBinding[] = [];
      const today: string = MedicationScheduler.todayStr();
      for (let i = 0; i < plans.length; i++) {
        const plan: MedicationPlan = plans[i];
        if (!plan.isActive) continue;
        if (plan.startDate && plan.startDate > today) continue;
        if (plan.endDate && plan.endDate < today) continue;
        const created: ReminderBinding[] = await MedicationScheduler.publishPlan(ctx, plan);
        for (let j = 0; j < created.length; j++) {
          bindings.push(created[j]);
        }
      }
      await MedicationScheduler.saveBindings(ctx, bindings);
      hilog.info(DOMAIN, TAG, 'synced reminders=%{public}d plans=%{public}d', bindings.length, plans.length);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'syncAllPlans failed: %{public}s', MedicationScheduler.errText(e));
    }
  }

  private static async publishPlan(ctx: common.UIAbilityContext, plan: MedicationPlan): Promise<ReminderBinding[]> {
    const bindings: ReminderBinding[] = [];
    if (plan.frequency === 'EVERY_OTHER_DAY') {
      // 隔日计划：生成未来 7 次单次日历提醒
      const occurrences: number[] = MedicationScheduler.nextOccurrences(plan, 7);
      for (let i = 0; i < occurrences.length; i++) {
        const ts: number = occurrences[i];
        const id: number = await MedicationScheduler.publishCalendar(ctx, ts, plan.drugName,
          `${plan.dosageText} · ${MedicationScheduler.mealText(plan.mealTiming)}`);
        if (id > 0) {
          bindings.push({ reminderId: id, kind: 'dose', key: `${plan.id}_${ts}` });
        }
      }
      return bindings;
    }
    const daysOfWeek: number[] = plan.frequency === 'WEEKLY'
      ? [MedicationScheduler.weekdayIndex(plan.startDate)]
      : [1, 2, 3, 4, 5, 6, 7];
    for (let t = 0; t < plan.scheduleTimes.length; t++) {
      const parts: string[] = plan.scheduleTimes[t].split(':');
      if (parts.length < 2) continue;
      const hour: number = Number.parseInt(parts[0], 10);
      const minute: number = Number.parseInt(parts[1], 10);
      if (!Number.isFinite(hour) || !Number.isFinite(minute)) continue;
      const alarm: reminderAgentManager.ReminderRequestAlarm = {
        reminderType: reminderAgentManager.ReminderType.REMINDER_TYPE_ALARM,
        hour: hour,
        minute: minute,
        daysOfWeek: daysOfWeek,
        title: `服药提醒 · ${plan.drugName}`,
        content: `${plan.dosageText} · ${MedicationScheduler.mealText(plan.mealTiming)}`,
        expiredContent: '已过服药时间，请尽快确认',
        snoozeContent: '稍后提醒',
        ringDuration: 5,
        snoozeTimes: 2,
        timeInterval: 10,
        slotType: notificationManager.SlotType.SOCIAL_COMMUNICATION,
        wantAgent: {
          pkgName: AppConstants.BUNDLE_NAME,
          abilityName: ABILITY_NAME
        },
        actionButton: [
          {
            title: '稍后 10 分钟',
            type: reminderAgentManager.ActionButtonType.ACTION_BUTTON_TYPE_SNOOZE
          },
          {
            title: '知道了',
            type: reminderAgentManager.ActionButtonType.ACTION_BUTTON_TYPE_CLOSE
          }
        ]
      };
      try {
        const id: number = await reminderAgentManager.publishReminder(alarm);
        bindings.push({ reminderId: id, kind: 'dose', key: `${plan.id}_${plan.scheduleTimes[t]}` });
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'publish alarm failed plan=%{public}s: %{public}s',
          plan.id, MedicationScheduler.errText(e));
      }
    }
    return bindings;
  }

  /** 单个计划的提醒重建（savePlan / setPlanActive 之后调用）。 */
  static async reschedulePlan(ctx: common.UIAbilityContext, plan: MedicationPlan): Promise<void> {
    try {
      const all: ReminderBinding[] = await MedicationScheduler.loadBindings(ctx);
      const remain: ReminderBinding[] = [];
      for (let i = 0; i < all.length; i++) {
        if (all[i].kind === 'dose' && all[i].key.startsWith(`${plan.id}_`)) {
          await MedicationScheduler.cancelOne(all[i].reminderId);
        } else {
          remain.push(all[i]);
        }
      }
      if (plan.isActive) {
        const created: ReminderBinding[] = await MedicationScheduler.publishPlan(ctx, plan);
        for (let i = 0; i < created.length; i++) {
          remain.push(created[i]);
        }
      }
      await MedicationScheduler.saveBindings(ctx, remain);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'reschedulePlan failed: %{public}s', MedicationScheduler.errText(e));
    }
  }

  /**
   * 「稍后 10 分钟」：发布一次性日历提醒（不新增每日闹钟，避免叠加）。
   * @returns 是否发布成功（失败只记日志，不影响剂量状态已置 SNOOZED）
   */
  static async scheduleSnooze(ctx: common.UIAbilityContext, drugName: string,
    content: string, delayMinutes: number): Promise<boolean> {
    try {
      const ts: number = Date.now() + (delayMinutes > 0 ? delayMinutes : 10) * 60000;
      const id: number = await MedicationScheduler.publishCalendar(ctx, ts,
        `服药提醒 · ${drugName}`, content);
      if (id <= 0) return false;
      const all: ReminderBinding[] = await MedicationScheduler.loadBindings(ctx);
      all.push({ reminderId: id, kind: 'snooze', key: `snooze_${ts}` });
      await MedicationScheduler.saveBindings(ctx, all);
      return true;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'scheduleSnooze failed: %{public}s', MedicationScheduler.errText(e));
      return false;
    }
  }

  /** 取消单个计划的所有提醒。 */
  static async cancelPlan(ctx: common.UIAbilityContext, planId: string): Promise<void> {
    try {
      const all: ReminderBinding[] = await MedicationScheduler.loadBindings(ctx);
      const remain: ReminderBinding[] = [];
      for (let i = 0; i < all.length; i++) {
        if (all[i].kind === 'dose' && all[i].key.startsWith(`${planId}_`)) {
          await MedicationScheduler.cancelOne(all[i].reminderId);
        } else {
          remain.push(all[i]);
        }
      }
      await MedicationScheduler.saveBindings(ctx, remain);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'cancelPlan failed: %{public}s', MedicationScheduler.errText(e));
    }
  }

  /** 复查提醒：到期前 7 天 / 1 天，09:00。 */
  static async scheduleFollowUp(ctx: common.UIAbilityContext, reminder: FollowUpReminder): Promise<void> {
    if (!ctx || !reminder) return;
    try {
      const all: ReminderBinding[] = await MedicationScheduler.loadBindings(ctx);
      const days: number[] = AppConstants.FOLLOWUP_REMIND_DAYS;
      for (let i = 0; i < days.length; i++) {
        const remindTs: number = MedicationScheduler.followUpRemindTs(reminder.dueDate, days[i]);
        if (remindTs <= Date.now()) continue;
        const key: string = `${reminder.id}_${days[i]}`;
        let already: boolean = false;
        for (let j = 0; j < all.length; j++) {
          if (all[j].kind === 'followup' && all[j].key === key) already = true;
        }
        if (already) continue;
        const title: string = days[i] > 1 ? `${days[i]} 天后复查` : '明天复查';
        const id: number = await MedicationScheduler.publishCalendar(ctx, remindTs,
          title, `${reminder.title} · ${reminder.hospitalName}`);
        if (id > 0) {
          all.push({ reminderId: id, kind: 'followup', key: key });
        }
      }
      await MedicationScheduler.saveBindings(ctx, all);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'scheduleFollowUp failed: %{public}s', MedicationScheduler.errText(e));
    }
  }

  static async cancelFollowUp(ctx: common.UIAbilityContext, followUpId: string): Promise<void> {
    try {
      const all: ReminderBinding[] = await MedicationScheduler.loadBindings(ctx);
      const remain: ReminderBinding[] = [];
      for (let i = 0; i < all.length; i++) {
        if (all[i].kind === 'followup' && all[i].key.startsWith(`${followUpId}_`)) {
          await MedicationScheduler.cancelOne(all[i].reminderId);
        } else {
          remain.push(all[i]);
        }
      }
      await MedicationScheduler.saveBindings(ctx, remain);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'cancelFollowUp failed: %{public}s', MedicationScheduler.errText(e));
    }
  }

  /** 取消全部提醒（抹除数据 / 关闭通知开关时）。 */
  static async cancelAll(ctx: common.UIAbilityContext): Promise<void> {
    try {
      const all: ReminderBinding[] = await MedicationScheduler.loadBindings(ctx);
      for (let i = 0; i < all.length; i++) {
        await MedicationScheduler.cancelOne(all[i].reminderId);
      }
      await MedicationScheduler.saveBindings(ctx, []);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'cancelAll failed: %{public}s', MedicationScheduler.errText(e));
    }
  }

  // ------------------------------------------------------------------ 内部

  private static async publishCalendar(_ctx: common.UIAbilityContext, ts: number,
    title: string, content: string): Promise<number> {
    const d: Date = new Date(ts);
    const request: reminderAgentManager.ReminderRequestCalendar = {
      reminderType: reminderAgentManager.ReminderType.REMINDER_TYPE_CALENDAR,
      dateTime: {
        year: d.getFullYear(),
        month: d.getMonth() + 1,
        day: d.getDate(),
        hour: d.getHours(),
        minute: d.getMinutes(),
        second: 0
      },
      title: title,
      content: content,
      ringDuration: 5,
      snoozeTimes: 1,
      timeInterval: 10,
      slotType: notificationManager.SlotType.SOCIAL_COMMUNICATION,
      wantAgent: {
        pkgName: AppConstants.BUNDLE_NAME,
        abilityName: ABILITY_NAME
      }
    };
    try {
      return await reminderAgentManager.publishReminder(request);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'publish calendar failed: %{public}s', MedicationScheduler.errText(e));
      return -1;
    }
  }

  private static async cancelOne(reminderId: number): Promise<void> {
    if (!Number.isFinite(reminderId) || reminderId <= 0) return;
    try {
      await reminderAgentManager.cancelReminder(reminderId);
    } catch (e) {
      hilog.debug(DOMAIN, TAG, 'cancel reminder %{public}d failed: %{public}s',
        reminderId, MedicationScheduler.errText(e));
    }
  }

  private static async loadBindings(ctx: common.UIAbilityContext): Promise<ReminderBinding[]> {
    try {
      const prefs: preferences.Preferences = await preferences.getPreferences(ctx, AppConstants.PREFS_NAME);
      const raw: string = await prefs.get(BINDINGS_KEY, '[]') as string;
      if (!raw || raw.length === 0) return [];
      const parsed: ReminderBinding[] = JSON.parse(raw) as ReminderBinding[];
      if (!Array.isArray(parsed)) return [];
      return parsed;
    } catch (_e) {
      return [];
    }
  }

  private static async saveBindings(ctx: common.UIAbilityContext, bindings: ReminderBinding[]): Promise<void> {
    try {
      const prefs: preferences.Preferences = await preferences.getPreferences(ctx, AppConstants.PREFS_NAME);
      await prefs.put(BINDINGS_KEY, JSON.stringify(bindings));
      await prefs.flush();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'saveBindings failed: %{public}s', MedicationScheduler.errText(e));
    }
  }

  /** EVERY_OTHER_DAY：从今天起按 48h 步进，取未来 count 次（跳过已过去的时刻）。 */
  private static nextOccurrences(plan: MedicationPlan, count: number): number[] {
    const out: number[] = [];
    const now: number = Date.now();
    for (let day = 0; day <= 30 && out.length < count; day += 2) {
      const dayStart: number = MedicationScheduler.dayStart(day);
      for (let t = 0; t < plan.scheduleTimes.length && out.length < count; t++) {
        const parts: string[] = plan.scheduleTimes[t].split(':');
        if (parts.length < 2) continue;
        const ts: number = dayStart + Number.parseInt(parts[0], 10) * 3600000
          + Number.parseInt(parts[1], 10) * 60000;
        if (ts > now) out.push(ts);
      }
    }
    return out;
  }

  private static followUpRemindTs(dueDate: string, daysBefore: number): number {
    const ts: number = new Date(`${dueDate}T00:00:00`).getTime();
    if (!Number.isFinite(ts)) return 0;
    const d: Date = new Date(ts);
    d.setDate(d.getDate() - daysBefore);
    d.setHours(9, 0, 0, 0);
    return d.getTime();
  }

  private static dayStart(offsetDays: number): number {
    const d: Date = new Date();
    d.setHours(0, 0, 0, 0);
    d.setDate(d.getDate() + offsetDays);
    return d.getTime();
  }

  private static todayStr(): string {
    const d: Date = new Date();
    return `${d.getFullYear()}-${MedicationScheduler.pad2(d.getMonth() + 1)}-${MedicationScheduler.pad2(d.getDate())}`;
  }

  private static pad2(n: number): string {
    return n < 10 ? `0${n}` : `${n}`;
  }

  /** JS getDay: 0=周日..6=周六 → reminder daysOfWeek: 1=周一..7=周日 */
  private static weekdayIndex(dateStr: string): number {
    const ts: number = new Date(`${dateStr}T00:00:00`).getTime();
    const d: Date = Number.isFinite(ts) ? new Date(ts) : new Date();
    const jsDay: number = d.getDay();
    return jsDay === 0 ? 7 : jsDay;
  }

  private static mealText(timing: MealTiming): string {
    if (timing === 'BEFORE_MEAL') return '餐前';
    if (timing === 'AFTER_MEAL') return '餐后';
    if (timing === 'BEDTIME') return '睡前';
    return '随时';
  }

  private static errText(e: Object): string {
    if (e instanceof Error) return e.message;
    return JSON.stringify(e);
  }
}
