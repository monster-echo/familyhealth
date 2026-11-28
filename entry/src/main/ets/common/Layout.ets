import { BreakpointType } from './Types';

/**
 * 响应式断点：
 * sm < 600vp ≤ md < 840vp ≤ lg < 1440vp ≤ xl
 * 16vp 滞回，防止折叠屏展开/收起时在边界抖动。
 */
export class Layout {
  static resolveBreakpoint(widthVp: number, current: BreakpointType): BreakpointType {
    const hysteresis: number = 16;
    if (current === 'sm' && widthVp > 600 + hysteresis) return Layout.pick(widthVp);
    if (current === 'md' && widthVp < 600 - hysteresis) return 'sm';
    if (current === 'md' && widthVp > 840 + hysteresis) return Layout.pick(widthVp);
    if (current === 'lg' && widthVp < 840 - hysteresis) return 'md';
    if (current === 'lg' && widthVp > 1440 + hysteresis) return 'xl';
    if (current === 'xl' && widthVp < 1440 - hysteresis) return 'lg';
    if (current === 'sm' || current === 'md' || current === 'lg' || current === 'xl') {
      return Layout.pick(widthVp) === current ? current : Layout.pick(widthVp);
    }
    return Layout.pick(widthVp);
  }

  private static pick(widthVp: number): BreakpointType {
    if (widthVp < 600) return 'sm';
    if (widthVp < 840) return 'md';
    if (widthVp < 1440) return 'lg';
    return 'xl';
  }

  static isWide(bp: BreakpointType): boolean {
    return bp === 'lg' || bp === 'xl';
  }

  static useRail(bp: BreakpointType): boolean {
    return bp === 'lg' || bp === 'xl';
  }

  static gutter(bp: BreakpointType): number {
    return bp === 'sm' ? 16 : 24;
  }

  /** 阅读区最大宽度：大屏不拉通，保持 15fp 正文的舒适行长 */
  static readingMax(bp: BreakpointType): number {
    if (bp === 'xl') return 900;
    if (bp === 'lg') return 820;
    if (bp === 'md') return 720;
    return 600;
  }

  static railWidth(bp: BreakpointType): number {
    return bp === 'xl' ? 220 : 196;
  }
}
