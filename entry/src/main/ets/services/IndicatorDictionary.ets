import { IndicatorFlag } from '../common/Types';

/**
 * 标准检验指标词典（端侧规则，不做医学判断）。
 *
 * - 每项包含标准编码 / 展示名 / 默认单位 / 同义别名 / 常见参考区间；
 * - 报告原文的指标名通过 aliases 做「包含式」匹配后归并到 standardCode，趋势图与医档列表
 *   只认 standardCode，同义词（空腹血糖 / GLU / 血糖(空腹)）因此能落到同一条曲线；
 * - 参考区间只是「报告未印刷区间」时的兜底：真实区间优先用报告原文（ParseIndicator.refLow/refHigh）；
 * - 规则可热更新：后续把 ITEMS 换成 rawfile JSON 即可，接口保持不变。
 */
export interface IndicatorDef {
  code: string;
  displayName: string;
  unit: string;
  /** 同义别名（小写比较），第一个是主名 */
  aliases: string[];
  /** 报告中未印刷参考区间时的兜底值；0 表示未知 */
  refLow: number;
  refHigh: number;
  /** 展示小数位 */
  precision: number;
}

export class IndicatorDictionary {
  static readonly ITEMS: IndicatorDef[] = [
    {
      code: 'GLU_FASTING', displayName: '空腹血糖', unit: 'mmol/L', precision: 2,
      aliases: ['空腹血糖', '空腹葡萄糖', '血糖(空腹)', '血糖（空腹）', 'glu', 'glu-fast', 'fpg', '葡萄糖(空腹)'],
      refLow: 3.9, refHigh: 6.1
    },
    {
      code: 'GLU_POST', displayName: '餐后2小时血糖', unit: 'mmol/L', precision: 2,
      aliases: ['餐后2小时血糖', '餐后两小时血糖', '餐后血糖', '2hpg', '葡萄糖(餐后)'],
      refLow: 3.9, refHigh: 7.8
    },
    {
      code: 'HBA1C', displayName: '糖化血红蛋白', unit: '%', precision: 1,
      aliases: ['糖化血红蛋白', '糖化血红蛋白a1c', 'hba1c', 'ghb', '糖化'],
      refLow: 4.0, refHigh: 6.0
    },
    {
      code: 'TC', displayName: '总胆固醇', unit: 'mmol/L', precision: 2,
      aliases: ['总胆固醇', '胆固醇', 'tc', 't-chol', 'chol'],
      refLow: 2.8, refHigh: 5.2
    },
    {
      code: 'TG', displayName: '甘油三酯', unit: 'mmol/L', precision: 2,
      aliases: ['甘油三酯', '三酰甘油', 'tg'],
      refLow: 0.4, refHigh: 1.7
    },
    {
      code: 'LDL_C', displayName: '低密度脂蛋白胆固醇', unit: 'mmol/L', precision: 2,
      aliases: ['低密度脂蛋白胆固醇', '低密度脂蛋白', 'ldl-c', 'ldl', 'ldlc'],
      refLow: 1.5, refHigh: 3.37
    },
    {
      code: 'HDL_C', displayName: '高密度脂蛋白胆固醇', unit: 'mmol/L', precision: 2,
      aliases: ['高密度脂蛋白胆固醇', '高密度脂蛋白', 'hdl-c', 'hdl', 'hdlc'],
      refLow: 1.04, refHigh: 1.55
    },
    {
      code: 'ALT', displayName: '丙氨酸氨基转移酶', unit: 'U/L', precision: 0,
      aliases: ['丙氨酸氨基转移酶', '谷丙转氨酶', 'alt', 'gpt'],
      refLow: 9, refHigh: 50
    },
    {
      code: 'AST', displayName: '天门冬氨酸氨基转移酶', unit: 'U/L', precision: 0,
      aliases: ['天门冬氨酸氨基转移酶', '谷草转氨酶', 'ast', 'got'],
      refLow: 15, refHigh: 40
    },
    {
      code: 'UA', displayName: '血尿酸', unit: 'μmol/L', precision: 0,
      aliases: ['血尿酸', '尿酸', 'ua'],
      refLow: 208, refHigh: 428
    },
    {
      code: 'CREA', displayName: '血肌酐', unit: 'μmol/L', precision: 0,
      aliases: ['血肌酐', '肌酐', 'crea', 'cr', 'scr'],
      refLow: 57, refHigh: 111
    },
    {
      code: 'HGB', displayName: '血红蛋白', unit: 'g/L', precision: 0,
      aliases: ['血红蛋白', '血色素', 'hgb', 'hb'],
      refLow: 130, refHigh: 175
    },
    {
      code: 'WBC', displayName: '白细胞计数', unit: '×10^9/L', precision: 2,
      aliases: ['白细胞计数', '白细胞', 'wbc'],
      refLow: 3.5, refHigh: 9.5
    },
    {
      code: 'PLT', displayName: '血小板计数', unit: '×10^9/L', precision: 0,
      aliases: ['血小板计数', '血小板', 'plt'],
      refLow: 125, refHigh: 350
    },
    {
      code: 'TSH', displayName: '促甲状腺激素', unit: 'mIU/L', precision: 2,
      aliases: ['促甲状腺激素', '促甲状腺素', 'tsh'],
      refLow: 0.27, refHigh: 4.2
    },
    {
      code: 'FT4', displayName: '游离甲状腺素', unit: 'pmol/L', precision: 1,
      aliases: ['游离甲状腺素', '游离t4', 'ft4'],
      refLow: 12.0, refHigh: 22.0
    },
    {
      code: 'TBIL', displayName: '总胆红素', unit: 'μmol/L', precision: 1,
      aliases: ['总胆红素', 'tbil', 't-bil'],
      refLow: 5.0, refHigh: 21.0
    },
    {
      code: 'HCY', displayName: '同型半胱氨酸', unit: 'μmol/L', precision: 1,
      aliases: ['同型半胱氨酸', 'hcy'],
      refLow: 0.0, refHigh: 15.0
    },
    {
      code: 'BUN', displayName: '尿素氮', unit: 'mmol/L', precision: 2,
      aliases: ['尿素氮', '尿素', 'bun'],
      refLow: 2.9, refHigh: 8.2
    },
    {
      code: 'ALB', displayName: '白蛋白', unit: 'g/L', precision: 1,
      aliases: ['白蛋白', 'alb'],
      refLow: 40.0, refHigh: 55.0
    }
  ];

  static all(): IndicatorDef[] {
    return IndicatorDictionary.ITEMS;
  }

  static byCode(code: string): IndicatorDef | null {
    for (let i = 0; i < IndicatorDictionary.ITEMS.length; i++) {
      if (IndicatorDictionary.ITEMS[i].code === code) return IndicatorDictionary.ITEMS[i];
    }
    return null;
  }

  /** 展示名兜底：词典里没有的指标直接显示原文名。 */
  static displayNameOf(code: string, fallbackName: string): string {
    const def = IndicatorDictionary.byCode(code);
    if (def) return def.displayName;
    return fallbackName.length > 0 ? fallbackName : code;
  }

  static unitOf(code: string): string {
    const def = IndicatorDictionary.byCode(code);
    return def ? def.unit : '';
  }

  /**
   * 按别名做包含式匹配，取「最长命中别名」的那一项，避免「糖化血红蛋白」被更短的「血糖」抢走。
   * @returns 命中的词典项；未命中返回 null
   */
  static lookup(rawName: string): IndicatorDef | null {
    const name = rawName.toLowerCase().replace(/\s+/g, '');
    if (name.length === 0) return null;
    let best: IndicatorDef | null = null;
    let bestLen = 0;
    for (let i = 0; i < IndicatorDictionary.ITEMS.length; i++) {
      const def = IndicatorDictionary.ITEMS[i];
      for (let j = 0; j < def.aliases.length; j++) {
        const alias = def.aliases[j];
        if (alias.length <= bestLen) continue;
        if (name.indexOf(alias) >= 0) {
          best = def;
          bestLen = alias.length;
        }
      }
    }
    return best;
  }

  /** 原文没有可识别名称时的编码兜底：名字整体当编码，不参与趋势归并。 */
  static fallbackCode(rawName: string): string {
    const trimmed = rawName.trim();
    if (trimmed.length === 0) return 'UNKNOWN';
    return `RAW_${trimmed}`;
  }

  /**
   * 用报告原文区间优先、词典兜底的方式判定异常。
   * 数值缺失（阴性/未见异常）一律 UNKNOWN，交给页面显示「待核对」。
   */
  static flagOf(valueNumeric: number, refLow: number, refHigh: number, hasValue: boolean): IndicatorFlag {
    if (!hasValue) return 'UNKNOWN';
    if (refHigh > 0 && valueNumeric > refHigh) {
      // 超出上限 1.5 倍且区间有效时视为显著异常（仅用于红色提示，不是诊断）
      if (valueNumeric > refHigh * 1.5) return 'CRITICAL';
      return 'HIGH';
    }
    if (refLow > 0 && valueNumeric < refLow) {
      if (valueNumeric < refLow * 0.5) return 'CRITICAL';
      return 'LOW';
    }
    if (refLow <= 0 && refHigh <= 0) return 'UNKNOWN';
    return 'NORMAL';
  }

  /** 解析报告里的箭头标记：↑ / ↓ / H / L。 */
  static flagFromArrow(text: string): IndicatorFlag {
    if (text.indexOf('↑') >= 0 || text.indexOf('↑↑') >= 0) return 'HIGH';
    if (text.indexOf('↓') >= 0) return 'LOW';
    const upper = text.toUpperCase();
    if (upper.indexOf('HH') >= 0) return 'CRITICAL';
    if (upper.indexOf(' H') >= 0 || upper.indexOf('\tH') >= 0) return 'HIGH';
    if (upper.indexOf(' L') >= 0 || upper.indexOf('\tL') >= 0) return 'LOW';
    return 'UNKNOWN';
  }
}
