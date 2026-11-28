import { hilog } from '@kit.PerformanceAnalysisKit';
import { Ds } from '../common/Design';
import { Formatters } from '../common/Formatters';
import { IndicatorFlag, IndicatorPoint } from '../common/Types';

const TAG: string = 'FhTrendChart';

/**
 * 化验指标折线图（静息画布，非实时动画）：
 * - 医护青浅色参考区间带 + 上下限虚线；
 * - 折线 + 数据点，异常点用 warn 色并带 ↑↓ 文字（不只依赖颜色）；
 * - 横轴日期只画首/中/末，避免长辈模式下文字重叠。
 *
 * Canvas 的 fillStyle/strokeStyle 只接受字符串，故所有 $r('app.color.*')
 * 先经 resourceManager.getColorSync 解析为 rgba()，失败降级到 Formatters 语义灰。
 */
@ComponentV2
export struct TrendChart {
  @Param points: IndicatorPoint[] = [];
  @Param refLow: number = 0;
  @Param refHigh: number = 0;
  @Param unit: string = '';
  @Param isDark: boolean = false;
  @Param canvasHeight: number = 190;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);

  private argbCss(argb: number): string {
    const u: number = argb >>> 0;
    const a: number = (u >>> 24) & 0xFF;
    const r: number = (u >>> 16) & 0xFF;
    const g: number = (u >>> 8) & 0xFF;
    const b: number = u & 0xFF;
    return `rgba(${r},${g},${b},${Math.round((a / 255) * 100) / 100})`;
  }

  private cssColor(res: Resource): string {
    try {
      const host = this.getUIContext().getHostContext();
      if (host) {
        return this.argbCss(host.resourceManager.getColorSync(res.id));
      }
    } catch (e) {
      hilog.warn(0x0001, TAG, 'resolve color failed: %{public}s', e instanceof Error ? e.message : '');
    }
    return Formatters.flagColorHex('NORMAL', this.isDark);
  }

  /** 数值 → y 像素 */
  private mapY(v: number, min: number, max: number, top: number, usableH: number): number {
    const span: number = max - min;
    const ratio: number = span <= 0 ? 0.5 : (v - min) / span;
    return top + (1 - ratio) * usableH;
  }

  private draw(): void {
    try {
      // 画布实际宽度取自上下文（vp），避免把宽度写死成构造参数
      const w: number = this.ctx.width > 0 ? this.ctx.width : 320;
      const h: number = this.canvasHeight;
      this.ctx.clearRect(0, 0, w, h);
      const pts: IndicatorPoint[] = this.points;
      if (pts.length === 0) {
        return;
      }

      const padLeft: number = 36;
      const padRight: number = 14;
      const padTop: number = 18;
      const padBottom: number = 24;
      const plotW: number = Math.max(20, w - padLeft - padRight);
      const plotH: number = Math.max(20, h - padTop - padBottom);

      // 1) 值域：数据点 + 参考区间一起参与，留 12% 余量
      let min: number = 0;
      let max: number = 0;
      let hasValue: boolean = false;
      for (let i = 0; i < pts.length; i++) {
        if (!hasValue) {
          min = pts[i].value;
          max = pts[i].value;
          hasValue = true;
        } else {
          if (pts[i].value < min) min = pts[i].value;
          if (pts[i].value > max) max = pts[i].value;
        }
      }
      const hasBand: boolean = this.refLow > 0 && this.refHigh > 0 && this.refHigh > this.refLow;
      if (this.refLow > 0 && this.refLow < min) min = this.refLow;
      if (this.refHigh > 0 && this.refHigh > max) max = this.refHigh;
      const span: number = max - min;
      const padding: number = span > 0 ? span * 0.12 : Math.max(1, Math.abs(max) * 0.12);
      min = min - padding;
      max = max + padding;

      const colorLine: string = this.cssColor($r('app.color.chart_line'));
      const colorGrid: string = this.cssColor($r('app.color.chart_grid'));
      const colorBand: string = this.cssColor($r('app.color.chart_band'));
      const colorWarn: string = this.cssColor($r('app.color.warn'));
      const colorTextThird: string = this.cssColor($r('app.color.text_tertiary'));
      const colorTextSec: string = this.cssColor($r('app.color.text_secondary'));

      // 2) 横向网格 + 纵轴刻度（3 条）
      this.ctx.font = `${Ds.fs(10)}px sans-serif`;
      this.ctx.textAlign = 'right';
      this.ctx.textBaseline = 'middle';
      for (let g = 0; g <= 2; g++) {
        const ratio: number = g / 2;
        const y: number = padTop + ratio * plotH;
        this.ctx.strokeStyle = colorGrid;
        this.ctx.lineWidth = 0.5;
        this.ctx.setLineDash([3, 3]);
        this.ctx.beginPath();
        this.ctx.moveTo(padLeft, y);
        this.ctx.lineTo(padLeft + plotW, y);
        this.ctx.stroke();
        this.ctx.setLineDash([]);
        const tick: number = max - ratio * (max - min);
        this.ctx.fillStyle = colorTextThird;
        this.ctx.fillText(this.fmtTick(tick), padLeft - 6, y);
      }

      // 3) 参考区间淡色带 + 上下限虚线
      if (hasBand) {
        const yHigh: number = this.mapY(this.refHigh, min, max, padTop, plotH);
        const yLow: number = this.mapY(this.refLow, min, max, padTop, plotH);
        this.ctx.fillStyle = colorBand;
        this.ctx.fillRect(padLeft, yHigh, plotW, Math.max(2, yLow - yHigh));
        this.ctx.strokeStyle = colorLine;
        this.ctx.globalAlpha = 0.45;
        this.ctx.lineWidth = 0.8;
        this.ctx.setLineDash([4, 3]);
        this.ctx.beginPath();
        this.ctx.moveTo(padLeft, yHigh);
        this.ctx.lineTo(padLeft + plotW, yHigh);
        this.ctx.moveTo(padLeft, yLow);
        this.ctx.lineTo(padLeft + plotW, yLow);
        this.ctx.stroke();
        this.ctx.setLineDash([]);
        this.ctx.globalAlpha = 1;
      }

      // 4) 折线
      const stepX: number = pts.length === 1 ? 0 : plotW / (pts.length - 1);
      const xs: number[] = [];
      const ys: number[] = [];
      for (let i = 0; i < pts.length; i++) {
        const x: number = pts.length === 1 ? padLeft + plotW / 2 : padLeft + i * stepX;
        xs.push(x);
        ys.push(this.mapY(pts[i].value, min, max, padTop, plotH));
      }
      if (pts.length > 1) {
        this.ctx.strokeStyle = colorLine;
        this.ctx.lineWidth = 2;
        this.ctx.lineJoin = 'round';
        this.ctx.lineCap = 'round';
        this.ctx.beginPath();
        this.ctx.moveTo(xs[0], ys[0]);
        for (let i = 1; i < xs.length; i++) {
          this.ctx.lineTo(xs[i], ys[i]);
        }
        this.ctx.stroke();
      }

      // 5) 数据点 + 数值 + 日期
      this.ctx.textAlign = 'center';
      this.ctx.textBaseline = 'bottom';
      for (let i = 0; i < pts.length; i++) {
        const abnormal: boolean = pts[i].flag === 'HIGH' || pts[i].flag === 'LOW' || pts[i].flag === 'CRITICAL';
        this.ctx.fillStyle = abnormal ? colorWarn : colorLine;
        this.ctx.beginPath();
        this.ctx.arc(xs[i], ys[i], abnormal ? 4 : 3.2, 0, Math.PI * 2);
        this.ctx.fill();
        if (pts.length <= 5) {
          this.ctx.fillStyle = abnormal ? colorWarn : colorTextSec;
          this.ctx.font = `${Ds.fs(10)}px sans-serif`;
          const arrow: string = this.arrowOf(pts[i].flag);
          this.ctx.fillText(`${pts[i].valueText}${arrow}`, xs[i], ys[i] - 6);
        }
      }

      // 6) 横轴日期：只标首/中/末，避免拥挤
      this.ctx.textBaseline = 'top';
      this.ctx.fillStyle = colorTextThird;
      this.ctx.font = `${Ds.fs(10)}px sans-serif`;
      const labelIndexes: number[] = [];
      if (pts.length === 1) {
        labelIndexes.push(0);
      } else if (pts.length === 2) {
        labelIndexes.push(0);
        labelIndexes.push(1);
      } else if (pts.length <= 4) {
        for (let i = 0; i < pts.length; i++) labelIndexes.push(i);
      } else {
        labelIndexes.push(0);
        labelIndexes.push(Math.floor((pts.length - 1) / 2));
        labelIndexes.push(pts.length - 1);
      }
      for (let k = 0; k < labelIndexes.length; k++) {
        const idx: number = labelIndexes[k];
        const date: string = pts[idx].date;
        const label: string = date.length >= 10 ? date.substring(5) : date;
        this.ctx.fillText(label, xs[idx], padTop + plotH + 6);
      }
    } catch (e) {
      hilog.warn(0x0001, TAG, 'draw failed: %{public}s', e instanceof Error ? e.message : '');
    }
  }

  private arrowOf(flag: IndicatorFlag): string {
    if (flag === 'HIGH' || flag === 'CRITICAL') return '↑';
    if (flag === 'LOW') return '↓';
    return '';
  }

  /** 刻度文案：整数直接显示，小数最多 1 位 */
  private fmtTick(v: number): string {
    const abs: number = Math.abs(v);
    if (abs >= 100) return `${Math.round(v)}`;
    if (abs >= 10) return `${Math.round(v * 10) / 10}`;
    return `${Math.round(v * 100) / 100}`;
  }

  build() {
    Canvas(this.ctx)
      .width('100%')
      .height(this.canvasHeight)
      .onReady(() => {
        this.draw();
      })
      .accessibilityText(`趋势折线图，共 ${this.points.length} 个数据点`)
  }
}
