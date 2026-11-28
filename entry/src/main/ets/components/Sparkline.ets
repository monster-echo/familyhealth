import { hilog } from '@kit.PerformanceAnalysisKit';
import { Formatters } from '../common/Formatters';

const TAG: string = 'FhSparkline';

/**
 * 体征趋势微折线（今日页 / 列表行内）。
 *
 * 说明：
 * - Canvas 绘制，不用图片/SVG，随数据实时变化；
 * - 颜色参数是 ResourceColor，Canvas 的 strokeStyle 只吃字符串，
 *   所以绘制前用 resourceManager.getColorSync 解析成 rgba();
 * - 解析失败时降级为 Formatters 提供的语义灰，不写死十六进制。
 */
@ComponentV2
export struct Sparkline {
  @Param values: number[] = [];
  @Param color: ResourceColor = $r('app.color.chart_line');
  @Param canvasWidth: number = 56;
  @Param canvasHeight: number = 22;
  @Param isDark: boolean = false;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);

  private argbCss(argb: number): string {
    const u: number = argb >>> 0;
    const a: number = (u >>> 24) & 0xFF;
    const r: number = (u >>> 16) & 0xFF;
    const g: number = (u >>> 8) & 0xFF;
    const b: number = u & 0xFF;
    const alpha: number = Math.round((a / 255) * 100) / 100;
    return `rgba(${r},${g},${b},${alpha})`;
  }

  private cssColor(c: ResourceColor): string {
    if (typeof c === 'string') {
      return c;
    }
    if (typeof c === 'number') {
      return this.argbCss(c);
    }
    // 剩下只可能是 Resource（$r('app.color.*')）
    try {
      const host = this.getUIContext().getHostContext();
      if (host) {
        return this.argbCss(host.resourceManager.getColorSync(c.id));
      }
    } catch (e) {
      hilog.warn(0x0001, TAG, 'resolve color failed: %{public}s', e instanceof Error ? e.message : '');
    }
    return Formatters.flagColorHex('NORMAL', this.isDark);
  }

  private draw(): void {
    try {
      const w: number = this.canvasWidth;
      const h: number = this.canvasHeight;
      this.ctx.clearRect(0, 0, w, h);
      const vals: number[] = this.values;
      if (vals.length === 0) {
        return;
      }
      const stroke: string = this.cssColor(this.color);
      if (vals.length === 1) {
        this.ctx.fillStyle = stroke;
        this.ctx.beginPath();
        this.ctx.arc(w / 2, h / 2, 1.8, 0, Math.PI * 2);
        this.ctx.fill();
        return;
      }
      let min: number = vals[0];
      let max: number = vals[0];
      for (let i = 1; i < vals.length; i++) {
        if (vals[i] < min) min = vals[i];
        if (vals[i] > max) max = vals[i];
      }
      const span: number = max - min;
      const padY: number = 3;
      const usableH: number = Math.max(1, h - padY * 2);
      const stepX: number = w / (vals.length - 1);
      this.ctx.strokeStyle = stroke;
      this.ctx.lineWidth = 1.4;
      this.ctx.lineJoin = 'round';
      this.ctx.lineCap = 'round';
      this.ctx.beginPath();
      for (let i = 0; i < vals.length; i++) {
        // 数值全相同时画在中线，避免除零
        const ratio: number = span <= 0 ? 0.5 : (vals[i] - min) / span;
        const x: number = i * stepX;
        const y: number = padY + (1 - ratio) * usableH;
        if (i === 0) {
          this.ctx.moveTo(x, y);
        } else {
          this.ctx.lineTo(x, y);
        }
      }
      this.ctx.stroke();
    } catch (e) {
      hilog.warn(0x0001, TAG, 'draw failed: %{public}s', e instanceof Error ? e.message : '');
    }
  }

  build() {
    Canvas(this.ctx)
      .width(this.canvasWidth)
      .height(this.canvasHeight)
      .onReady(() => {
        this.draw();
      })
      .accessibilityText('趋势微折线')
  }
}
