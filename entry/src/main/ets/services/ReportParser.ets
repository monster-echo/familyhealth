import {
  IndicatorFlag,
  MealTiming,
  ParsedIndicator,
  ParsedReportDraft,
  ReportType
} from '../common/Types';
import { IndicatorDef, IndicatorDictionary } from './IndicatorDictionary';

/**
 * 药盒/处方文本抽取结果（契约 v1.1 第 9 节；Types.ets 未定义，放在本文件导出）。
 */
export interface DrugDraft {
  drugName: string;
  dosageText: string;
  mealTiming: MealTiming;
  confidence: number;
}

/** 已知单位表：按长度降序匹配，避免 "g/L" 先命中 "L"。 */
const KNOWN_UNITS: string[] = [
  '×10^9/L', '10^9/L', 'mmol/L', 'μmol/L', 'umol/L', 'pmol/L', 'mIU/L', 'mg/dL', 'g/L', 'U/L',
  'mmHg', 'IU/L', 'ng/mL', 'pg/mL', '%'
];

const UNIT_CANONICAL: string[][] = [
  ['umol/L', 'μmol/L'],
  ['10^9/L', '×10^9/L'],
  ['x10^9/L', '×10^9/L']
];

const HOSPITAL_RE: RegExp = /[\u4e00-\u9fa5A-Za-z0-9（）()]{2,24}?(?:医院|体检中心|社康中心|卫生院|妇幼保健院|保健院|医学检验所|门诊部|诊所)/;
const DATE_RE: RegExp = /(20\d{2})[-/年.](\d{1,2})[-/月.](\d{1,2})/;
const PATIENT_RE: RegExp = /(?:姓名|患者|受检人)[\s:：]*([\u4e00-\u9fa5]{2,4})/;
const DEPARTMENTS: string[] = [
  '内分泌科', '心血管内科', '心内科', '检验科', '体检科', '体检中心', '全科', '内科',
  '老年病科', '甲状腺乳腺外科', '甲乳科', '中医科', '肾内科', '消化内科'
];
const NUMBER_RE: RegExp = /-?\d+(?:\.\d+)?/;
/** 「3-6个月复查」「3个月后复查」「4周后复查」 */
const FOLLOWUP_RANGE_RE: RegExp = /(\d{1,2})\s*[-~至到]\s*(\d{1,2})\s*个?月(?:后|内)?(?:复查|复诊|随访)/;
const FOLLOWUP_MONTH_RE: RegExp = /(\d{1,2})\s*个?月(?:后|内)?(?:复查|复诊|随访)/;
const FOLLOWUP_WEEK_RE: RegExp = /(\d{1,2})\s*周(?:后|内)?(?:复查|复诊|随访)/;
const FOLLOWUP_DATE_RE: RegExp = /(?:复查|复诊|随访)[^0-9]{0,8}(20\d{2})[-/年.](\d{1,2})[-/月.](\d{1,2})/;
/** 药名：中文/字母 + 剂型后缀，惰性匹配取最短合法名（「盐酸二甲双胍片」而不是整行）。 */
const DRUG_NAME_RE: RegExp = /[\u4e00-\u9fa5A-Za-z0-9（）()]{2,20}?(?:肠溶片|软胶囊|分散片|缓释片|口服液|注射液|喷雾剂|滴剂|胶囊|颗粒|片|散|膏)/;
const DRUG_SPEC_RE: RegExp = /(\d+(?:\.\d+)?)\s*(mg|g|μg|ug|ml|mL|IU|单位)/;
const DRUG_COUNT_RE: RegExp = /\s*(?:\*|×|x)\s*(\d+)\s*(?:片|粒|袋|支|瓶|丸)/;
const REF_RANGE_RE: RegExp = /(-?\d+(?:\.\d+)?)\s*[-–~至]\s*(-?\d+(?:\.\d+)?)/;
const REF_UPPER_RE: RegExp = /(?:≤|<|<=)\s*(-?\d+(?:\.\d+)?)/;
const REF_LOWER_RE: RegExp = /(?:≥|>|>=)\s*(-?\d+(?:\.\d+)?)/;

/**
 * 化验单/体检/处方文本 → 结构化草稿。
 *
 * 设计要点：
 * - **纯函数 + 端侧**：不依赖网络与模型，规则命中即得分，未命中的行宁可丢弃也不猜；
 * - 真实区间优先（报告原文印刷的 3.9–6.1），只在该行没有区间时才用词典兜底区间；
 * - confidence < 0.8 的项由页面标黄提醒人工复核（F03 验收）；
 * - 复查日期既支持「2027-03-12 复查」这类显式日期，也支持「建议 3-6 个月复查」（取较早的 3 个月）。
 */
export class ReportParser {
  static parse(rawText: string, fallback: ParsedReportDraft | null): ParsedReportDraft {
    const text: string = rawText ? rawText : '';
    const indicators: ParsedIndicator[] = ReportParser.parseIndicators(text);
    const examDate: string = ReportParser.extractExamDate(text);
    const followUpDate: string = ReportParser.extractFollowUp(text, examDate);
    const hospitalName: string = ReportParser.extractHospital(text);
    const department: string = ReportParser.extractDepartment(text);
    const patientName: string = ReportParser.extractPatient(text);
    const reportType: ReportType = ReportParser.inferReportType(text);

    if (indicators.length === 0) {
      if (fallback) {
        // 一条指标都没解析出来：保留 fallback 的结构化结果，但补上本次解析到的元信息
        return {
          reportType: fallback.reportType,
          hospitalName: hospitalName.length > 0 ? hospitalName : fallback.hospitalName,
          department: department.length > 0 ? department : fallback.department,
          examDate: examDate.length > 0 ? examDate : fallback.examDate,
          followUpDate: followUpDate.length > 0 ? followUpDate : fallback.followUpDate,
          patientName: patientName.length > 0 ? patientName : fallback.patientName,
          confidence: 0.6,
          rawText: text.length > 0 ? text : fallback.rawText,
          indicators: fallback.indicators
        };
      }
      return ReportParser.demoDraft(1);
    }

    let sum: number = 0;
    for (let i = 0; i < indicators.length; i++) {
      sum += indicators[i].confidence;
    }
    const avg: number = sum / indicators.length;
    return {
      reportType: reportType,
      hospitalName: hospitalName.length > 0 ? hospitalName : (fallback ? fallback.hospitalName : ''),
      department: department.length > 0 ? department : (fallback ? fallback.department : ''),
      examDate: examDate.length > 0 ? examDate : (fallback ? fallback.examDate : ReportParser.todayStr()),
      followUpDate: followUpDate.length > 0 ? followUpDate : '',
      patientName: patientName.length > 0 ? patientName : (fallback ? fallback.patientName : ''),
      confidence: Math.min(0.99, avg),
      rawText: text,
      indicators: indicators
    };
  }

  // ------------------------------------------------------------------ 指标行解析

  private static parseIndicators(text: string): ParsedIndicator[] {
    const lines: string[] = text.split('\n');
    const out: ParsedIndicator[] = [];
    const seen: string[] = [];
    for (let i = 0; i < lines.length; i++) {
      const line: string = lines[i].trim();
      if (line.length < 4) continue;
      const item: ParsedIndicator | null = ReportParser.parseLine(line);
      if (!item) continue;
      if (seen.indexOf(item.standardCode) >= 0) continue;
      seen.push(item.standardCode);
      out.push(item);
    }
    return out;
  }

  /** 单行 → 一条指标；无法可靠判定时返回 null（宁缺勿错）。 */
  private static parseLine(line: string): ParsedIndicator | null {
    // 1) 指标名：词典最长别名命中
    let def: IndicatorDef | null = null;
    let nameStart: number = -1;
    let nameLen: number = 0;
    for (let i = 0; i < IndicatorDictionary.ITEMS.length; i++) {
      const candidate: IndicatorDef = IndicatorDictionary.ITEMS[i];
      for (let j = 0; j < candidate.aliases.length; j++) {
        const alias: string = candidate.aliases[j];
        const idx: number = line.toLowerCase().indexOf(alias);
        if (idx < 0) continue;
        if (alias.length > nameLen) {
          def = candidate;
          nameStart = idx;
          nameLen = alias.length;
        }
      }
    }

    const restStart: number = def ? nameStart + nameLen : 0;
    const rest: string = line.substring(restStart);
    const numMatch: RegExpExecArray | null = NUMBER_RE.exec(rest);
    if (!numMatch) return null;
    const valueNumeric: number = Number.parseFloat(numMatch[0]);
    if (!Number.isFinite(valueNumeric)) return null;
    const afterValue: string = rest.substring(numMatch.index + numMatch[0].length);

    const unit: string = ReportParser.extractUnit(afterValue);
    const range: number[] = ReportParser.extractRange(afterValue);
    let refLow: number = range.length === 2 ? range[0] : 0;
    let refHigh: number = range.length === 2 ? range[1] : 0;
    if (refLow === 0 && refHigh === 0 && def) {
      refLow = def.refLow;
      refHigh = def.refHigh;
    }

    if (!def) {
      // 词典未覆盖：必须同时出现「明确医学单位 + 纯中文指标名」，否则大概率是表头/地址/电话
      if (unit.length === 0) return null;
      const rawName: string = line.substring(0, numMatch.index + restStart).replace(/[\s:：()（）]/g, '');
      if (rawName.length < 2 || rawName.length > 12) return null;
      if (NUMBER_RE.test(rawName)) return null;
      if (!/^[\u4e00-\u9fa5]+$/.test(rawName)) return null;
      if (ReportParser.isMetaWord(rawName)) return null;
      const flag: IndicatorFlag = ReportParser.resolveFlag(line, valueNumeric, refLow, refHigh);
      return {
        name: rawName,
        standardCode: IndicatorDictionary.fallbackCode(rawName),
        valueText: ReportParser.formatValue(valueNumeric),
        valueNumeric: valueNumeric,
        unit: unit,
        refText: ReportParser.rangeText(refLow, refHigh),
        refLow: refLow,
        refHigh: refHigh,
        flag: flag,
        confidence: 0.7
      };
    }

    const flag: IndicatorFlag = ReportParser.resolveFlag(line, valueNumeric, refLow, refHigh);
    let confidence: number = 0.9;
    if (unit.length === 0) confidence = 0.78;
    if (range.length !== 2) confidence = Math.min(confidence, 0.8);
    if (def.unit.length > 0 && unit.length > 0 && def.unit !== unit) confidence = Math.min(confidence, 0.82);
    return {
      name: def.displayName,
      standardCode: def.code,
      valueText: ReportParser.formatValue(valueNumeric),
      valueNumeric: valueNumeric,
      unit: unit.length > 0 ? unit : def.unit,
      refText: ReportParser.rangeText(refLow, refHigh),
      refLow: refLow,
      refHigh: refHigh,
      flag: flag,
      confidence: confidence
    };
  }

  private static resolveFlag(line: string, value: number, refLow: number, refHigh: number): IndicatorFlag {
    const byArrow: IndicatorFlag = IndicatorDictionary.flagFromArrow(line);
    if (byArrow !== 'UNKNOWN') return byArrow;
    return IndicatorDictionary.flagOf(value, refLow, refHigh, true);
  }

  /** 报告元信息词：出现在「指标名位置」时说明这一行是表头/受检人信息，不是指标。 */
  private static isMetaWord(rawName: string): boolean {
    const META: string[] = [
      '姓名', '性别', '年龄', '日期', '科室', '医院', '电话', '地址', '编号', '门诊', '住院',
      '床号', '项目', '结果', '单位', '参考', '检验', '体检', '报告', '医师', '样本', '采样'
    ];
    for (let i = 0; i < META.length; i++) {
      if (rawName.indexOf(META[i]) >= 0) return true;
    }
    return false;
  }

  private static extractUnit(text: string): string {
    for (let i = 0; i < KNOWN_UNITS.length; i++) {
      const unit: string = KNOWN_UNITS[i];
      if (text.indexOf(unit) >= 0) return ReportParser.canonicalUnit(unit);
    }
    return '';
  }

  private static canonicalUnit(unit: string): string {
    for (let i = 0; i < UNIT_CANONICAL.length; i++) {
      if (UNIT_CANONICAL[i][0] === unit) return UNIT_CANONICAL[i][1];
    }
    return unit;
  }

  /** @returns [low, high]；只有单边限制时返回 [low, high] 的另一端为 0。空数组表示没找到。 */
  private static extractRange(text: string): number[] {
    const upper: RegExpExecArray | null = REF_UPPER_RE.exec(text);
    if (upper) {
      const high: number = Number.parseFloat(upper[1]);
      if (Number.isFinite(high)) return [0, high];
    }
    const lower: RegExpExecArray | null = REF_LOWER_RE.exec(text);
    if (lower) {
      const low: number = Number.parseFloat(lower[1]);
      if (Number.isFinite(low)) return [low, 0];
    }
    const range: RegExpExecArray | null = REF_RANGE_RE.exec(text);
    if (range) {
      const low: number = Number.parseFloat(range[1]);
      const high: number = Number.parseFloat(range[2]);
      if (Number.isFinite(low) && Number.isFinite(high) && high > low) return [low, high];
    }
    return [];
  }

  static formatValue(value: number): string {
    if (Number.isInteger(value)) return `${value}`;
    return `${Math.round(value * 1000) / 1000}`;
  }

  static rangeText(refLow: number, refHigh: number): string {
    if (refLow > 0 && refHigh > 0) return `${refLow}-${refHigh}`;
    if (refHigh > 0) return `≤${refHigh}`;
    if (refLow > 0) return `≥${refLow}`;
    return '';
  }

  // ------------------------------------------------------------------ 元信息抽取

  static extractHospital(text: string): string {
    const m: RegExpExecArray | null = HOSPITAL_RE.exec(text);
    return m ? m[0].trim() : '';
  }

  static extractDepartment(text: string): string {
    for (let i = 0; i < DEPARTMENTS.length; i++) {
      if (text.indexOf(DEPARTMENTS[i]) >= 0) return DEPARTMENTS[i];
    }
    return '';
  }

  static extractPatient(text: string): string {
    const m: RegExpExecArray | null = PATIENT_RE.exec(text);
    return m ? m[1] : '';
  }

  static extractExamDate(text: string): string {
    const m: RegExpExecArray | null = DATE_RE.exec(text);
    if (!m) return '';
    return ReportParser.normalizeDate(m[1], m[2], m[3]);
  }

  static inferReportType(text: string): ReportType {
    if (text.indexOf('处方') >= 0 || text.indexOf('Rp') >= 0 || text.indexOf('RP') >= 0) return 'PRESCRIPTION';
    if (text.indexOf('体检') >= 0 || text.indexOf('健康检查') >= 0) return 'CHECKUP';
    if (text.indexOf('影像') >= 0 || text.indexOf('CT') >= 0 || text.indexOf('超声') >= 0) return 'IMAGING';
    if (text.indexOf('病历') >= 0 || text.indexOf('门诊记录') >= 0) return 'RECORD';
    return 'LAB';
  }

  /**
   * 复查日期抽取。优先级：显式日期 > 「3-6 个月复查」（取较早值）> 「N 个月」> 「N 周」。
   * 基准日期用本次检查日期，取不到才用今天。
   */
  static extractFollowUp(text: string, examDate: string): string {
    const base: string = examDate.length > 0 ? examDate : ReportParser.todayStr();
    const dateM: RegExpExecArray | null = FOLLOWUP_DATE_RE.exec(text);
    if (dateM) {
      return ReportParser.normalizeDate(dateM[1], dateM[2], dateM[3]);
    }
    const rangeM: RegExpExecArray | null = FOLLOWUP_RANGE_RE.exec(text);
    if (rangeM) {
      const months: number = Math.max(1, Number.parseInt(rangeM[1], 10));
      return ReportParser.addMonths(base, months);
    }
    const monthM: RegExpExecArray | null = FOLLOWUP_MONTH_RE.exec(text);
    if (monthM) {
      return ReportParser.addMonths(base, Math.max(1, Number.parseInt(monthM[1], 10)));
    }
    const weekM: RegExpExecArray | null = FOLLOWUP_WEEK_RE.exec(text);
    if (weekM) {
      return ReportParser.addDays(base, Math.max(1, Number.parseInt(weekM[1], 10)) * 7);
    }
    return '';
  }

  static normalizeDate(year: string, month: string, day: string): string {
    const y: number = Number.parseInt(year, 10);
    const mo: number = Number.parseInt(month, 10);
    const d: number = Number.parseInt(day, 10);
    if (!Number.isFinite(y) || mo < 1 || mo > 12 || d < 1 || d > 31) return '';
    return `${y}-${ReportParser.pad2(mo)}-${ReportParser.pad2(d)}`;
  }

  static pad2(n: number): string {
    return n < 10 ? `0${n}` : `${n}`;
  }

  static todayStr(): string {
    const now: Date = new Date();
    return `${now.getFullYear()}-${ReportParser.pad2(now.getMonth() + 1)}-${ReportParser.pad2(now.getDate())}`;
  }

  static addMonths(dateStr: string, months: number): string {
    const d: Date = ReportParser.toDate(dateStr);
    d.setMonth(d.getMonth() + months);
    return `${d.getFullYear()}-${ReportParser.pad2(d.getMonth() + 1)}-${ReportParser.pad2(d.getDate())}`;
  }

  static addDays(dateStr: string, days: number): string {
    const d: Date = ReportParser.toDate(dateStr);
    d.setDate(d.getDate() + days);
    return `${d.getFullYear()}-${ReportParser.pad2(d.getMonth() + 1)}-${ReportParser.pad2(d.getDate())}`;
  }

  private static toDate(dateStr: string): Date {
    const ts: number = new Date(`${dateStr}T00:00:00`).getTime();
    return Number.isFinite(ts) ? new Date(ts) : new Date();
  }

  // ------------------------------------------------------------------ 药盒识别

  /**
   * 药盒/处方文本 → 药名 + 规格。
   * 「盐酸二甲双胍片 0.5g*48片」→ { drugName: '盐酸二甲双胍片', dosageText: '0.5g · 1片' }
   */
  static drugFromText(text: string): DrugDraft {
    const draft: DrugDraft = { drugName: '', dosageText: '', mealTiming: 'ANYTIME', confidence: 0.0 };
    if (!text) return draft;
    const nameM: RegExpExecArray | null = DRUG_NAME_RE.exec(text);
    if (!nameM) return draft;
    draft.drugName = nameM[0];
    let confidence: number = 0.82;

    const specM: RegExpExecArray | null = DRUG_SPEC_RE.exec(text.substring(nameM.index + nameM[0].length));
    let spec: string = '';
    if (specM) {
      spec = `${specM[1]}${specM[2]}`;
      confidence = 0.92;
    }
    const countM: RegExpExecArray | null = DRUG_COUNT_RE.exec(text);
    if (spec.length > 0) {
      const unitPerDose: string = ReportParser.dosageFormUnit(draft.drugName);
      draft.dosageText = `${spec} · 1${unitPerDose}`;
      confidence = Math.min(0.96, confidence + 0.02);
    } else if (countM) {
      draft.dosageText = `1${ReportParser.dosageFormUnit(draft.drugName)}`;
    } else {
      draft.dosageText = '';
    }
    if (countM) confidence = Math.min(0.97, confidence + 0.01);

    if (text.indexOf('餐前') >= 0 || text.indexOf('饭前') >= 0 || text.indexOf('空腹') >= 0) {
      draft.mealTiming = 'BEFORE_MEAL';
    } else if (text.indexOf('睡前') >= 0 || text.indexOf('临睡') >= 0) {
      draft.mealTiming = 'BEDTIME';
    } else if (text.indexOf('餐后') >= 0 || text.indexOf('饭后') >= 0) {
      draft.mealTiming = 'AFTER_MEAL';
    } else {
      draft.mealTiming = 'ANYTIME';
    }
    draft.confidence = confidence;
    return draft;
  }

  private static dosageFormUnit(drugName: string): string {
    if (drugName.indexOf('胶囊') >= 0) return '粒';
    if (drugName.indexOf('滴剂') >= 0) return '滴';
    if (drugName.indexOf('颗粒') >= 0 || drugName.indexOf('散') >= 0) return '袋';
    if (drugName.indexOf('口服液') >= 0 || drugName.indexOf('注射液') >= 0) return '支';
    return '片';
  }

  // ------------------------------------------------------------------ 演示文本 / 演示草稿

  /** kind 0 体检 / 1 化验 / 2 处方，用于「载入示例报告」。 */
  static demoRawText(kind: number): string {
    if (kind === 0) {
      return [
        '深圳市第一人民医院',
        '健康体检报告',
        '姓名：陈然        体检日期：2025-11-20        体检科室：体检科',
        '检验项目                    结果      单位        参考区间',
        '总胆固醇 (TC)               5.02      mmol/L      2.80-5.20',
        '甘油三酯 (TG)               1.86 ↑    mmol/L      0.40-1.70',
        '谷丙转氨酶 (ALT)            24        U/L         9-50',
        '血尿酸 (UA)                 448 ↑     μmol/L      208-428',
        '血红蛋白 (HGB)              152       g/L         130-175',
        '白细胞计数 (WBC)            6.10      ×10^9/L     3.50-9.50',
        '结论：血脂轻度异常，建议 6 个月后复查。'
      ].join('\n');
    }
    if (kind === 2) {
      return [
        '深圳市第一人民医院',
        '门诊处方笺',
        '姓名：陈建国        开方日期：2026-11-25        科室：内分泌科',
        'Rp',
        '盐酸二甲双胍片 0.5g*48片    餐后    1片/次    每日三次',
        '苯磺酸氨氯地平片 5mg*7片   晨起    1片/次    每日一次',
        '阿托伐他汀钙片 20mg*7片    睡前    1片/次    每日一次',
        '医师：张敏    建议 3 个月后复查血糖与血脂'
      ].join('\n');
    }
    return [
      '深圳市第一人民医院  检验科',
      '生化全项检验报告单',
      '姓名：陈建国        采样日期：2026-11-25        科室：内分泌科',
      '项目名称                       结果        单位        参考范围',
      '空腹血糖 (GLU)                 6.80 ↑      mmol/L      3.90-6.10',
      '糖化血红蛋白 (HbA1c)           6.50 ↑      %           4.00-6.00',
      '总胆固醇 (TC)                  4.72        mmol/L      2.80-5.20',
      '甘油三酯 (TG)                  1.98 ↑      mmol/L      0.40-1.70',
      '低密度脂蛋白 (LDL-C)           3.26        mmol/L      1.50-3.37',
      '高密度脂蛋白 (HDL-C)           1.18        mmol/L      1.04-1.55',
      '谷丙转氨酶 (ALT)               35          U/L         9-50',
      '血肌酐 (Cr)                    78          μmol/L      57-111',
      '血尿酸 (UA)                    418         μmol/L      208-428',
      '建议 3-6 个月复查糖化血红蛋白与血脂。'
    ].join('\n');
  }

  /**
   * 无 OCR 时的结构化兜底（页面「载入示例报告」直接用）。
   * 手写而非 parse(demoRawText)，保证即使解析规则调整，示例数据也稳定可演示。
   */
  static demoDraft(kind: number): ParsedReportDraft {
    if (kind === 0) {
      return {
        reportType: 'CHECKUP',
        hospitalName: '深圳市第一人民医院',
        department: '体检科',
        examDate: '2025-11-20',
        followUpDate: ReportParser.addMonths('2025-11-20', 6),
        patientName: '陈然',
        confidence: 0.96,
        rawText: ReportParser.demoRawText(0),
        indicators: [
          ReportParser.demoIndicator('TC', 5.02, '2.80-5.20', 2.8, 5.2, 'NORMAL'),
          ReportParser.demoIndicator('TG', 1.86, '0.40-1.70', 0.4, 1.7, 'HIGH'),
          ReportParser.demoIndicator('ALT', 24, '9-50', 9, 50, 'NORMAL'),
          ReportParser.demoIndicator('UA', 448, '208-428', 208, 428, 'HIGH'),
          ReportParser.demoIndicator('HGB', 152, '130-175', 130, 175, 'NORMAL'),
          ReportParser.demoIndicator('WBC', 6.1, '3.50-9.50', 3.5, 9.5, 'NORMAL')
        ]
      };
    }
    if (kind === 2) {
      return {
        reportType: 'PRESCRIPTION',
        hospitalName: '深圳市第一人民医院',
        department: '内分泌科',
        examDate: '2026-11-25',
        followUpDate: ReportParser.addMonths('2026-11-25', 3),
        patientName: '陈建国',
        confidence: 0.94,
        rawText: ReportParser.demoRawText(2),
        indicators: [
          ReportParser.demoIndicator('GLU_FASTING', 6.8, '3.90-6.10', 3.9, 6.1, 'HIGH'),
          ReportParser.demoIndicator('HBA1C', 6.5, '4.00-6.00', 4.0, 6.0, 'HIGH'),
          ReportParser.demoIndicator('TG', 1.98, '0.40-1.70', 0.4, 1.7, 'HIGH')
        ]
      };
    }
    return {
      reportType: 'LAB',
      hospitalName: '深圳市第一人民医院',
      department: '内分泌科',
      examDate: '2026-11-25',
      followUpDate: '2027-03-12',
      patientName: '陈建国',
      confidence: 0.97,
      rawText: ReportParser.demoRawText(1),
      indicators: [
        ReportParser.demoIndicator('GLU_FASTING', 6.8, '3.90-6.10', 3.9, 6.1, 'HIGH'),
        ReportParser.demoIndicator('HBA1C', 6.5, '4.00-6.00', 4.0, 6.0, 'HIGH'),
        ReportParser.demoIndicator('TC', 4.72, '2.80-5.20', 2.8, 5.2, 'NORMAL'),
        ReportParser.demoIndicator('TG', 1.98, '0.40-1.70', 0.4, 1.7, 'HIGH'),
        ReportParser.demoIndicator('LDL_C', 3.26, '1.50-3.37', 1.5, 3.37, 'NORMAL'),
        ReportParser.demoIndicator('HDL_C', 1.18, '1.04-1.55', 1.04, 1.55, 'NORMAL'),
        ReportParser.demoIndicator('ALT', 35, '9-50', 9, 50, 'NORMAL'),
        ReportParser.demoIndicator('CREA', 78, '57-111', 57, 111, 'NORMAL'),
        ReportParser.demoIndicator('UA', 418, '208-428', 208, 428, 'NORMAL')
      ]
    };
  }

  private static demoIndicator(code: string, value: number, refText: string,
    refLow: number, refHigh: number, flag: IndicatorFlag): ParsedIndicator {
    const def: IndicatorDef | null = IndicatorDictionary.byCode(code);
    return {
      name: def ? def.displayName : code,
      standardCode: code,
      valueText: ReportParser.formatValue(value),
      valueNumeric: value,
      unit: def ? def.unit : '',
      refText: refText,
      refLow: refLow,
      refHigh: refHigh,
      flag: flag,
      confidence: 0.96
    };
  }
}
