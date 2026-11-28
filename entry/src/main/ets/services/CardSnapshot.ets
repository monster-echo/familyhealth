import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { formBindingData, formInfo, formProvider } from '@kit.FormKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { DoseItem, DoseStatus } from '../common/Types';

const DOMAIN: number = 0x0001;
const TAG: string = 'FhCardSnapshot';
/** 卡片「已服」待主进程确认的队列（JSON 字符串数组）。 */
export const PENDING_CONFIRM_KEY: string = 'pendingConfirmDoses';

/** 契约 3.1：卡片上的一条待服清单（2×4 卡片展示用）。 */
export interface CardDose {
  time: string;
  drugName: string;
  dosageText: string;
}

/**
 * 契约 3.1 的卡片快照。
 *
 * 除契约字段外的扩展（只影响卡片，不影响页面契约）：
 * - vitalLabel / vitalText：2×4 卡片展示守护成员最近一次体征（如「血压 128/82」）；
 * - empty 为 true 时会话为空态文案（暂无计划），卡片仍可点击进入 App 添加计划。
 */
export interface CardData {
  memberName: string;
  memberRelation: string;
  nextTime: string;
  nextDrug: string;
  nextDose: string;
  /** 下一条待服剂量 id：卡片「已服」按钮通过 postCardAction 回传给 FormAbility */
  nextDoseId: string;
  taken: number;
  total: number;
  alert: boolean;
  updatedAt: number;
  empty: boolean;
  vitalLabel: string;
  vitalText: string;
}

/** 卡片 FormBindingData 的载荷：只能是简单类型（数组/嵌套对象在卡片侧不可靠）。 */
export interface CardFormPayload {
  empty: boolean;
  memberName: string;
  memberRelation: string;
  nextTime: string;
  nextDrug: string;
  nextDose: string;
  /** 下一条待服剂量 id：卡片「已服」按钮通过 postCardAction 回传给 FormAbility */
  nextDoseId: string;
  taken: number;
  total: number;
  alert: boolean;
  updatedAt: number;
  vitalLabel: string;
  vitalText: string;
  /** 用户刚在卡片点了「已服」，等主进程写库 */
  pending: boolean;
  /** 卡片尺寸：2×4 用宽布局，2×2 用紧凑布局（由 FormAbility 按 dimension 注入） */
  wide: boolean;
}

/**
 * 服务卡片快照（读写 preferences，key = AppConstants.CARD_SNAPSHOT_KEY）。
 *
 * 卡片进程独立于主进程：**绝不查 RDB、绝不发网络请求**，只吃这份 JSON。
 * 因此本文件不允许 import AppStore（避免循环依赖），AppStore 只调用这里的静态 builder。
 */
export class CardSnapshot {
  static empty(): CardData {
    return {
      memberName: '',
      memberRelation: '',
      nextTime: '',
      nextDrug: '暂无计划',
      nextDose: '',
      nextDoseId: '',
      taken: 0,
      total: 0,
      alert: false,
      updatedAt: Date.now(),
      empty: true,
      vitalLabel: '',
      vitalText: ''
    };
  }

  /**
   * 由当日待服清单构造快照（AppStore 每次数据变化后调用）。
   * @param items 当前成员今日 DoseItem，已按 plannedTime 升序
   */
  static build(memberName: string, memberRelation: string, items: DoseItem[],
    vitalLabel: string, vitalText: string, now: number): CardData {
    const total: number = items.length;
    if (total === 0) {
      const blank: CardData = CardSnapshot.empty();
      blank.memberName = memberName;
      blank.memberRelation = memberRelation;
      blank.updatedAt = now;
      blank.vitalLabel = vitalLabel;
      blank.vitalText = vitalText;
      return blank;
    }
    let taken: number = 0;
    let alert: boolean = false;
    let nextIndex: number = -1;
    for (let i = 0; i < items.length; i++) {
      const status: DoseStatus = items[i].dose.status;
      if (status === 'TAKEN') taken++;
      if (status === 'MISSED') alert = true;
      if (nextIndex < 0 && status !== 'TAKEN' && status !== 'SKIPPED') {
        nextIndex = i;
      }
    }
    const data: CardData = {
      memberName: memberName,
      memberRelation: memberRelation,
      nextTime: nextIndex >= 0 ? CardSnapshot.hhmm(items[nextIndex].dose.plannedTime) : '完成',
      nextDrug: nextIndex >= 0 ? items[nextIndex].plan.drugName : '今日已服完',
      nextDose: nextIndex >= 0 ? items[nextIndex].plan.dosageText : `${taken}/${total} 次`,
      nextDoseId: nextIndex >= 0 ? items[nextIndex].dose.id : '',
      taken: taken,
      total: total,
      alert: alert,
      updatedAt: now,
      empty: false,
      vitalLabel: vitalLabel,
      vitalText: vitalText
    };
    return data;
  }

  static toJson(data: CardData): string {
    return JSON.stringify(data);
  }

  static fromJson(raw: string): CardData {
    if (!raw || raw.length === 0) return CardSnapshot.empty();
    try {
      const parsed: CardData = JSON.parse(raw) as CardData;
      if (!parsed) return CardSnapshot.empty();
      const fallback: CardData = CardSnapshot.empty();
      return {
        memberName: typeof parsed.memberName === 'string' ? parsed.memberName : '',
        memberRelation: typeof parsed.memberRelation === 'string' ? parsed.memberRelation : '',
        nextTime: typeof parsed.nextTime === 'string' ? parsed.nextTime : '',
        nextDrug: typeof parsed.nextDrug === 'string' ? parsed.nextDrug : fallback.nextDrug,
        nextDose: typeof parsed.nextDose === 'string' ? parsed.nextDose : '',
        nextDoseId: typeof parsed.nextDoseId === 'string' ? parsed.nextDoseId : '',
        taken: typeof parsed.taken === 'number' ? parsed.taken : 0,
        total: typeof parsed.total === 'number' ? parsed.total : 0,
        alert: parsed.alert === true,
        updatedAt: typeof parsed.updatedAt === 'number' ? parsed.updatedAt : fallback.updatedAt,
        empty: parsed.empty === true,
        vitalLabel: typeof parsed.vitalLabel === 'string' ? parsed.vitalLabel : '',
        vitalText: typeof parsed.vitalText === 'string' ? parsed.vitalText : ''
      };
    } catch (_e) {
      return CardSnapshot.empty();
    }
  }

  // ------------------------------------------------------------------ 快照读写

  /** 同步读（FormAbility / onAddForm 场景，必须立刻返回）。 */
  static readSync(ctx: common.Context): CardData {
    try {
      const prefs: preferences.Preferences =
        preferences.getPreferencesSync(ctx, { name: AppConstants.PREFS_NAME });
      const raw: string = prefs.getSync(AppConstants.CARD_SNAPSHOT_KEY, '') as string;
      return CardSnapshot.fromJson(raw);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'readSync failed: %{public}s', CardSnapshot.errText(e));
      return CardSnapshot.empty();
    }
  }

  static async read(ctx: common.Context): Promise<CardData> {
    try {
      const prefs: preferences.Preferences = await preferences.getPreferences(ctx, AppConstants.PREFS_NAME);
      const raw: string = await prefs.get(AppConstants.CARD_SNAPSHOT_KEY, '') as string;
      return CardSnapshot.fromJson(raw);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'read failed: %{public}s', CardSnapshot.errText(e));
      return CardSnapshot.empty();
    }
  }

  static async save(ctx: common.Context, data: CardData): Promise<void> {
    try {
      const prefs: preferences.Preferences = await preferences.getPreferences(ctx, AppConstants.PREFS_NAME);
      await prefs.put(AppConstants.CARD_SNAPSHOT_KEY, CardSnapshot.toJson(data));
      await prefs.flush();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'save failed: %{public}s', CardSnapshot.errText(e));
    }
  }

  // ------------------------------------------------------------------ 卡片「已服」待确认队列

  /** 卡片按钮 → 写队列（FormAbility 里同步执行，失败只记日志）。 */
  static appendPendingConfirmSync(ctx: common.Context, doseId: string): void {
    if (!doseId) return;
    try {
      const prefs: preferences.Preferences =
        preferences.getPreferencesSync(ctx, { name: AppConstants.PREFS_NAME });
      const queue: string[] = CardSnapshot.readQueueRaw(prefs.getSync(PENDING_CONFIRM_KEY, '[]') as string);
      if (queue.indexOf(doseId) < 0) {
        queue.push(doseId);
      }
      prefs.putSync(PENDING_CONFIRM_KEY, JSON.stringify(queue));
      prefs.flushSync();
      hilog.info(DOMAIN, TAG, 'queued confirm dose=%{public}s size=%{public}d', doseId, queue.length);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'appendPendingConfirm failed: %{public}s', CardSnapshot.errText(e));
    }
  }

  /** 主进程取一条待确认（先进先出）并从队列移除；无数据返回 ''。 */
  static async takePendingConfirm(ctx: common.Context): Promise<string> {
    try {
      const prefs: preferences.Preferences = await preferences.getPreferences(ctx, AppConstants.PREFS_NAME);
      const queue: string[] = CardSnapshot.readQueueRaw(await prefs.get(PENDING_CONFIRM_KEY, '[]') as string);
      if (queue.length === 0) return '';
      const first: string = queue[0];
      const rest: string[] = queue.slice(1);
      await prefs.put(PENDING_CONFIRM_KEY, JSON.stringify(rest));
      await prefs.flush();
      return first;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'takePendingConfirm failed: %{public}s', CardSnapshot.errText(e));
      return '';
    }
  }

  static async readPendingConfirms(ctx: common.Context): Promise<string[]> {
    try {
      const prefs: preferences.Preferences = await preferences.getPreferences(ctx, AppConstants.PREFS_NAME);
      return CardSnapshot.readQueueRaw(await prefs.get(PENDING_CONFIRM_KEY, '[]') as string);
    } catch (_e) {
      return [];
    }
  }

  static async clearPendingConfirms(ctx: common.Context): Promise<void> {
    try {
      const prefs: preferences.Preferences = await preferences.getPreferences(ctx, AppConstants.PREFS_NAME);
      await prefs.put(PENDING_CONFIRM_KEY, '[]');
      await prefs.flush();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'clearPendingConfirms failed: %{public}s', CardSnapshot.errText(e));
    }
  }

  /** FormAbility 同步判断「卡片已点过已服、等主进程确认」。 */
  static hasPendingConfirmSync(ctx: common.Context): boolean {
    try {
      const prefs: preferences.Preferences =
        preferences.getPreferencesSync(ctx, { name: AppConstants.PREFS_NAME });
      const queue: string[] = CardSnapshot.readQueueRaw(prefs.getSync(PENDING_CONFIRM_KEY, '[]') as string);
      return queue.length > 0;
    } catch (_e) {
      return false;
    }
  }

  private static readQueueRaw(raw: string): string[] {
    if (!raw || raw.length === 0) return [];
    try {
      const parsed: string[] = JSON.parse(raw) as string[];
      if (!Array.isArray(parsed)) return [];
      const out: string[] = [];
      for (let i = 0; i < parsed.length; i++) {
        if (typeof parsed[i] === 'string' && parsed[i].length > 0) out.push(parsed[i]);
      }
      return out;
    } catch (_e) {
      return [];
    }
  }

  // ------------------------------------------------------------------ 表单载荷与推送

  static buildPayload(data: CardData, pending: boolean, wide: boolean): formBindingData.FormBindingData {
    const payload: CardFormPayload = {
      empty: data.empty,
      memberName: data.memberName.length > 0 ? data.memberName : '家康档',
      memberRelation: data.memberRelation,
      nextTime: data.nextTime,
      nextDrug: data.nextDrug.length > 0 ? data.nextDrug : '暂无计划',
      nextDose: data.nextDose,
      nextDoseId: data.nextDoseId,
      taken: data.taken,
      total: data.total,
      alert: data.alert,
      updatedAt: data.updatedAt,
      vitalLabel: data.vitalLabel,
      vitalText: data.vitalText,
      pending: pending,
      wide: wide
    };
    return formBindingData.createFormBindingData(payload);
  }

  /**
   * 把最新快照推送给桌面上已添加的卡片。
   * 找不到卡片 / 系统拒绝时静默返回，绝不影响主流程（卡片只是展示层）。
   */
  static async push(ctx: common.Context, data: CardData): Promise<number> {
    let forms: formInfo.RunningFormInfo[] = [];
    try {
      forms = await formProvider.getPublishedRunningFormInfos();
    } catch (e) {
      hilog.debug(DOMAIN, TAG, 'no running forms: %{public}s', CardSnapshot.errText(e));
      return 0;
    }
    if (forms.length === 0) return 0;
    const pending: string[] = await CardSnapshot.readPendingConfirms(ctx);
    let updated: number = 0;
    for (let i = 0; i < forms.length; i++) {
      try {
        const wide: boolean = forms[i].dimension === formInfo.FormDimension.Dimension_2_4;
        const binding: formBindingData.FormBindingData = CardSnapshot.buildPayload(data, pending.length > 0, wide);
        await formProvider.updateForm(forms[i].formId, binding);
        updated++;
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'update form %{public}s failed: %{public}s',
          forms[i].formId, CardSnapshot.errText(e));
      }
    }
    return updated;
  }

  private static hhmm(ts: number): string {
    const d: Date = new Date(ts);
    const h: number = d.getHours();
    const m: number = d.getMinutes();
    return `${h < 10 ? `0${h}` : `${h}`}:${m < 10 ? `0${m}` : `${m}`}`;
  }

  private static errText(e: Object): string {
    if (e instanceof Error) return e.message;
    return JSON.stringify(e);
  }
}
