/**
 * 设计令牌（Design Tokens）。
 *
 * 色彩走资源限定词（base/dark 的 color.json），随系统深浅自动切换；
 * 字号、圆角、间距在这里做「长辈大字模式 1.2×」的统一缩放，
 * 任何界面都不要直接写字面量字号，统一 Ds.fs(n)。
 */
export class Ds {
  /** 长辈模式字号放大倍率（与文档 5.2.2 一致：1.2×） */
  static readonly ELDER_SCALE: number = 1.2;

  static readonly radiusCard: number = 16;
  static readonly radiusSheet: number = 28;
  static readonly radiusPill: number = 999;
  static readonly radiusInput: number = 10;
  static readonly gutter: number = 16;
  static readonly rowHeight: number = 52;
  static readonly rowHeightElder: number = 62;

  static scale(): number {
    const raw: number | undefined = AppStorage.get<number>('fh_elderScale');
    return typeof raw === 'number' && raw > 0 ? raw : 1;
  }

  /** 字号缩放：base 为标准模式 fp，返回长辈模式下的实际 fp */
  static fs(base: number): number {
    return Math.round(base * Ds.scale() * 10) / 10;
  }

  /** 行高/热区缩放 */
  static vp(base: number): number {
    return Math.round(base * Ds.scale());
  }

  static rowHeightNow(): number {
    return Ds.scale() > 1 ? Ds.rowHeightElder : Ds.rowHeight;
  }

  /** 标准字号层级（5.2.2） */
  static navTitle(): number {
    return Ds.fs(26);
  }

  static sheetTitle(): number {
    return Ds.fs(18);
  }

  static listLabel(): number {
    return Ds.fs(15);
  }

  static control(): number {
    return Ds.fs(13);
  }

  static caption(): number {
    return Ds.fs(12);
  }

  static tiny(): number {
    return Ds.fs(11);
  }

  /** 语义色名（供页面统一引用，避免散落十六进制） */
  static readonly colorWarn: string = '#FF9500';
  static readonly colorDanger: string = '#FF3B30';
  static readonly colorSuccess: string = '#248A3D';
}

/** 统一的阴影（浅色卡片用；深色下几乎不可见，不影响对比度） */
export const CARD_SHADOW: ShadowOptions = {
  radius: 12,
  color: '#0F000000',
  offsetX: 0,
  offsetY: 4
};
