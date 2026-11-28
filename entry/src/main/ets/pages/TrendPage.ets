import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { Ds } from '../common/Design';
import { Formatters } from '../common/Formatters';
import {
  IndicatorPoint,
  IndicatorSummary,
  LabIndicator,
  ReportDetailParams,
  TrendParams
} from '../common/Types';
import {
  EmptyState,
  GroupCard,
  InfoBanner,
  RowDivider,
  SectionTitle,
  SubPageBar
} from '../components/DesignKit';
import { TrendChart } from '../components/TrendChart';
import { AppStore } from '../services/AppStore';

const TAG: string = 'FhTrendPage';

/** 指标趋势：Canvas 折线 + 参考区间带 + 历史明细，点击明细跳报告详情。 */
@Entry
@ComponentV2
struct TrendPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local memberId: string = '';
  @Local standardCode: string = '';
  @Local chartHeight: number = 210;

  aboutToAppear(): void {
    this.store.refreshElderScale();
    const params = this.getUIContext().getRouter().getParams() as TrendParams | undefined;
    if (params !== undefined) {
      this.memberId = params.memberId;
      this.standardCode = params.standardCode;
    }
    hilog.info(0x0001, TAG, 'open trend code=%{public}s member=%{public}s', this.standardCode, this.memberId);
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private summary(): IndicatorSummary | null {
    const list: IndicatorSummary[] = this.store.indicatorSummaries();
    for (let i = 0; i < list.length; i++) {
      if (list[i].standardCode === this.standardCode) {
        return list[i];
      }
    }
    return null;
  }

  private points(): IndicatorPoint[] {
    return this.store.seriesFor(this.standardCode);
  }

  private latestIndicator(): LabIndicator | null {
    const sum: IndicatorSummary | null = this.summary();
    return sum !== null ? sum.latest : null;
  }

  private title(): string {
    const sum: IndicatorSummary | null = this.summary();
    return sum !== null ? sum.displayName : '指标趋势';
  }

  private unit(): string {
    const sum: IndicatorSummary | null = this.summary();
    return sum !== null ? sum.unit : '';
  }

  private refLow(): number {
    const ind: LabIndicator | null = this.latestIndicator();
    return ind !== null ? ind.refLow : 0;
  }

  private refHigh(): number {
    const ind: LabIndicator | null = this.latestIndicator();
    return ind !== null ? ind.refHigh : 0;
  }

  private refText(): string {
    const ind: LabIndicator | null = this.latestIndicator();
    return ind !== null ? Formatters.refRange(ind.refLow, ind.refHigh, ind.refText) : '';
  }

  private latestValueText(): string {
    const points: IndicatorPoint[] = this.points();
    if (points.length === 0) return '—';
    return points[points.length - 1].valueText;
  }

  private abnormalCount(): number {
    const sum: IndicatorSummary | null = this.summary();
    return sum !== null ? sum.abnormalCount : 0;
  }

  private openReport(reportId: string): void {
    if (reportId.length === 0) return;
    const params: ReportDetailParams = { reportId: reportId };
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/ReportDetailPage',
      params: params
    });
  }

  @Builder
  historyRow(point: IndicatorPoint) {
    Row({ space: 10 }) {
      Column({ space: 2 }) {
        Text(Formatters.ymdCn(point.date))
          .fontSize(Ds.fs(13))
          .fontColor($r('app.color.text_primary'))
        Text(`参考 ${this.refText().length > 0 ? this.refText() : '—'}${this.unit().length > 0 ? ' ' + this.unit() : ''}`)
          .fontSize(Ds.tiny())
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Text(point.valueText)
        .fontSize(Ds.fs(16))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
      Text(Formatters.flagArrow(point.flag))
        .fontSize(Ds.fs(14))
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.warn'))
        .width(14)
      Image($r('app.media.ic_chevron_right'))
        .width(16)
        .height(16)
        .fillColor($r('app.color.text_tertiary'))
    }
    .width('100%')
    .height(Ds.vp(56))
    .padding({ left: 14, right: 14 })
    .alignItems(VerticalAlign.Center)
    .accessibilityText(`查看 ${point.date} 的报告`)
    .onClick(() => {
      this.openReport(point.reportId);
    })
  }

  build() {
    Column() {
      SubPageBar({
        title: this.title(),
        onBack: () => {
          this.getUIContext().getRouter().back();
        }
      })

      if (this.points().length === 0) {
        Column() {
          EmptyState({
            icon: $r('app.media.ic_trend'),
            title: '暂无趋势数据',
            desc: '归档包含该指标的化验单或体检报告后，会自动生成跨报告趋势',
            action: '返回',
            onAction: () => {
              this.getUIContext().getRouter().back();
            }
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        Scroll() {
          Column({ space: 12 }) {
            // 顶部概览
            GroupCard({ pad: 14 }) {
              Row({ space: 16 }) {
                Column({ space: 4 }) {
                  Text('当前值')
                    .fontSize(Ds.tiny())
                    .fontColor($r('app.color.text_tertiary'))
                  Row({ space: 4 }) {
                    Text(this.latestValueText())
                      .fontSize(Ds.fs(30))
                      .fontWeight(FontWeight.Bold)
                      .fontColor($r('app.color.text_primary'))
                    Text(this.unit())
                      .fontSize(Ds.caption())
                      .fontColor($r('app.color.text_tertiary'))
                      .margin({ top: 10 })
                  }
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Column({ space: 4 }) {
                  Text('异常次数')
                    .fontSize(Ds.tiny())
                    .fontColor($r('app.color.text_tertiary'))
                  Text(`${this.abnormalCount()} 次`)
                    .fontSize(Ds.fs(18))
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.abnormalCount() > 0 ? $r('app.color.warn') : $r('app.color.success'))
                }
                .alignItems(HorizontalAlign.End)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }

            // 折线图
            GroupCard({ pad: 14 }) {
              Column({ space: 6 }) {
                Row() {
                  Text(`参考区间 ${this.refText().length > 0 ? this.refText() : '—'}`)
                    .fontSize(Ds.tiny())
                    .fontColor($r('app.color.text_secondary'))
                  Blank()
                  Text(`${this.points().length} 次记录`)
                    .fontSize(Ds.tiny())
                    .fontColor($r('app.color.text_tertiary'))
                }
                .width('100%')
                TrendChart({
                  points: this.points(),
                  refLow: this.refLow(),
                  refHigh: this.refHigh(),
                  unit: this.unit(),
                  isDark: this.store.isDark,
                  canvasHeight: this.chartHeight
                })
              }
              .width('100%')
            }

            // 历史明细（倒序）
            SectionTitle({ title: '历史明细' })
            GroupCard({ pad: 0 }) {
              ForEach(this.reversedPoints(), (point: IndicatorPoint, index: number) => {
                this.historyRow(point)
                if (index < this.points().length - 1) {
                  RowDivider({ indent: 14 })
                }
              }, (point: IndicatorPoint) => point.indicatorId)
            }

            InfoBanner({ text: AppConstants.DISCLAIMER_SHORT })
            Blank().height(12)
          }
          .width('100%')
          .padding({ left: Ds.gutter, right: Ds.gutter, top: 4, bottom: 20 })
          .alignItems(HorizontalAlign.Start)
        }
      .align(Alignment.Top)
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_page'))
  }

  private reversedPoints(): IndicatorPoint[] {
    const src: IndicatorPoint[] = this.points();
    const out: IndicatorPoint[] = [];
    for (let i = src.length - 1; i >= 0; i--) {
      out.push(src[i]);
    }
    return out;
  }
}
