import {
  DoseStatus,
  Gender,
  IndicatorFlag,
  MealTiming,
  MedFrequency,
  Relation,
  ReportType,
  ShareScope,
  VitalRecord,
  VitalType
} from './Types';

const WEEK_CN: string[] = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];

/** 统一格式化工具：所有中文展示文案集中在这里，避免页面里散落映射表。 */
export class Formatters {
  static pad2(n: number): string {
    return n < 10 ? `0${n}` : `${n}`;
  }

  static hhmm(ts: number): string {
    const d = new Date(ts);
    return `${Formatters.pad2(d.getHours())}:${Formatters.pad2(d.getMinutes())}`;
  }

  static hmOfDate(d: Date): string {
    return `${Formatters.pad2(d.getHours())}:${Formatters.pad2(d.getMinutes())}`;
  }

  static ymd(ts: number): string {
    const d = new Date(ts);
    return `${d.getFullYear()}-${Formatters.pad2(d.getMonth() + 1)}-${Formatters.pad2(d.getDate())}`;
  }

  static ymdCn(dateStr: string): string {
    const parts = dateStr.split('-');
    if (parts.length !== 3) return dateStr;
    return `${parts[0]} 年 ${Number(parts[1])} 月 ${Number(parts[2])} 日`;
  }

  static mdCn(dateStr: string): string {
    const parts = dateStr.split('-');
    if (parts.length !== 3) return dateStr;
    return `${Number(parts[1])} 月 ${Number(parts[2])} 日`;
  }

  static parseDate(dateStr: string): number {
    if (!dateStr) return 0;
    const v = new Date(`${dateStr}T00:00:00`).getTime();
    return Number.isFinite(v) ? v : 0;
  }

  /** 时间轴分组标题：今天 / 昨天 / 11 月 28 日 / 2025 年 6 月 */
  static timelineGroup(ts: number): string {
    const now = new Date();
    const d = new Date(ts);
    const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
    const dStart = new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
    const dayMs = 86400000;
    if (dStart === todayStart) return '今天';
    if (dStart === todayStart - dayMs) return '昨天';
    if (d.getFullYear() === now.getFullYear()) return `${d.getMonth() + 1} 月 ${d.getDate()} 日`;
    return `${d.getFullYear()} 年 ${d.getMonth() + 1} 月`;
  }

  static monthKey(dateStr: string): string {
    const parts = dateStr.split('-');
    if (parts.length < 2) return dateStr;
    return `${parts[0]} 年 ${Number(parts[1])} 月`;
  }

  static weekday(dateStr: string): string {
    const ts = Formatters.parseDate(dateStr);
    return ts > 0 ? WEEK_CN[new Date(ts).getDay()] : '';
  }

  static daysFromToday(dateStr: string): number {
    const target = Formatters.parseDate(dateStr);
    if (target <= 0) return 0;
    const now = new Date();
    const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
    return Math.round((target - todayStart) / 86400000);
  }

  static followUpText(dateStr: string): string {
    const days = Formatters.daysFromToday(dateStr);
    if (days < 0) return `已过期 ${-days} 天`;
    if (days === 0) return '今天复查';
    if (days === 1) return '明天复查';
    if (days <= 30) return `${days} 天后复查`;
    return `${Formatters.mdCn(dateStr)}复查`;
  }

  static age(birthDate: string): string {
    const ts = Formatters.parseDate(birthDate);
    if (ts <= 0) return '';
    const now = new Date();
    const b = new Date(ts);
    let age = now.getFullYear() - b.getFullYear();
    const hasBirthday = now.getMonth() > b.getMonth() ||
      (now.getMonth() === b.getMonth() && now.getDate() >= b.getDate());
    if (!hasBirthday) age -= 1;
    return `${age} 岁`;
  }

  static relation(relation: Relation): string {
    switch (relation) {
      case 'SELF': return '本人';
      case 'FATHER': return '爸爸';
      case 'MOTHER': return '妈妈';
      case 'SPOUSE': return '配偶';
      case 'CHILD': return '孩子';
      default: return '家人';
    }
  }

  static genderLabel(gender: Gender): string {
    if (gender === 'M') return '男';
    if (gender === 'F') return '女';
    return '未填写';
  }

  static reportType(type: ReportType): string {
    switch (type) {
      case 'CHECKUP': return '体检报告';
      case 'LAB': return '化验单';
      case 'PRESCRIPTION': return '处方';
      case 'RECORD': return '病历';
      default: return '影像报告';
    }
  }

  static reportTypes(): ReportType[] {
    return ['CHECKUP', 'LAB', 'PRESCRIPTION', 'RECORD', 'IMAGING'];
  }

  static flagLabel(flag: IndicatorFlag): string {
    switch (flag) {
      case 'HIGH': return '偏高';
      case 'LOW': return '偏低';
      case 'CRITICAL': return '显著异常';
      case 'UNKNOWN': return '待核对';
      default: return '正常';
    }
  }

  static flagArrow(flag: IndicatorFlag): string {
    if (flag === 'HIGH' || flag === 'CRITICAL') return '↑';
    if (flag === 'LOW') return '↓';
    return '';
  }

  static flagColorHex(flag: IndicatorFlag, dark: boolean): string {
    if (flag === 'UNKNOWN') return dark ? '#636366' : '#8E8E93';
    if (flag === 'NORMAL') return dark ? '#98989D' : '#6C6C70';
    return dark ? '#FF9F0A' : '#FF9500';
  }

  static flagColorStr(flag: IndicatorFlag, isDark: boolean): ResourceColor {
    return Formatters.flagColorHex(flag, isDark);
  }

  static vitalType(type: VitalType): string {
    switch (type) {
      case 'BLOOD_PRESSURE': return '血压';
      case 'BLOOD_GLUCOSE': return '血糖';
      case 'HEART_RATE': return '心率';
      default: return '体重';
    }
  }

  static vitalUnit(type: VitalType): string {
    switch (type) {
      case 'BLOOD_PRESSURE': return 'mmHg';
      case 'BLOOD_GLUCOSE': return 'mmol/L';
      case 'HEART_RATE': return 'bpm';
      default: return 'kg';
    }
  }

  static vitalValue(v: VitalRecord): string {
    if (v.vitalType === 'BLOOD_PRESSURE') {
      return `${Math.round(v.primaryValue)}/${Math.round(v.secondaryValue)}`;
    }
    const num = v.primaryValue;
    return Number.isInteger(num) ? `${num}` : num.toFixed(1);
  }

  static contextLabel(tag: string): string {
    switch (tag) {
      case 'FASTING': return '空腹';
      case 'POST_MEAL': return '餐后';
      case 'RESTING': return '静息';
      case 'MORNING': return '晨起';
      case 'EVENING': return '睡前';
      default: return '';
    }
  }

  static contexts(): string[] {
    return ['', 'FASTING', 'POST_MEAL', 'RESTING', 'MORNING', 'EVENING'];
  }

  static mealTiming(t: MealTiming): string {
    switch (t) {
      case 'BEFORE_MEAL': return '餐前';
      case 'AFTER_MEAL': return '餐后';
      case 'BEDTIME': return '睡前';
      default: return '随时';
    }
  }

  static frequency(f: MedFrequency): string {
    switch (f) {
      case 'EVERY_OTHER_DAY': return '隔日';
      case 'WEEKLY': return '每周';
      default: return '每日';
    }
  }

  static doseStatus(s: DoseStatus): string {
    switch (s) {
      case 'TAKEN': return '已服';
      case 'SNOOZED': return '稍后提醒';
      case 'SKIPPED': return '已跳过';
      case 'MISSED': return '未确认';
      default: return '待服';
    }
  }

  static confirmChannel(channel: string): string {
    switch (channel) {
      case 'WATCH': return '手表确认';
      case 'FORM_CARD': return '桌面卡片';
      case 'LIVE_VIEW': return '实况窗';
      default: return '手机确认';
    }
  }

  static shareScope(scope: ShareScope): string {
    switch (scope) {
      case 'MEDICATION': return '用药与漏服提醒';
      case 'VITALS': return '体征与血压记录';
      default: return '化验与体检归档';
    }
  }

  static percent(value: number): string {
    return `${Math.round(value * 100)}%`;
  }

  static indicatorValue(valueNumeric: number, valueText: string): string {
    if (valueText && valueText.length > 0) return valueText;
    return Number.isInteger(valueNumeric) ? `${valueNumeric}` : `${valueNumeric}`;
  }

  static refRange(refLow: number, refHigh: number, refText: string): string {
    if (refText) return refText;
    if (refLow > 0 && refHigh > 0) return `${refLow}–${refHigh}`;
    if (refHigh > 0) return `≤ ${refHigh}`;
    if (refLow > 0) return `≥ ${refLow}`;
    return '';
  }
}
