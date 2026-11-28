import { hilog } from '@kit.PerformanceAnalysisKit';
import { Ds } from '../common/Design';
import { Formatters } from '../common/Formatters';
import { DoseRecord, DoseStatus, MedicationPlan } from '../common/Types';
import { SubPageBar, EmptyState, GroupCard, RowDivider, SectionTitle } from '../components/DesignKit';
import { AppStore } from '../services/AppStore';

const TAG: string = 'FhMedHistoryPage';
const DAY_MS: number = 86400000;

interface HistoryDayGroup {
  dayKey: string;
  records: DoseRecord[];
  missedCount: number;
  takenCount: number;
}

/** 服药历史：近 30 天依从率 + 按日分组的服药记录。 */
@Entry
@ComponentV2
struct MedicationHistoryPage {
  @Local store: AppStore = AppStore.getInstance();

  aboutToAppear(): void {
    this.store.refreshElderScale();
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  /** 只取近 30 天，按天倒序分组 */
  private groups(): HistoryDayGroup[] {
    const cutoff: number = Date.now() - DAY_MS * 30;
    const list: HistoryDayGroup[] = [];
    const records: DoseRecord[] = this.store.doseHistory;
    for (let i = 0; i < records.length; i++) {
      const rec: DoseRecord = records[i];
      if (rec.plannedTime < cutoff) continue;
      const dayKey: string = Formatters.ymd(rec.plannedTime);
      let group: HistoryDayGroup | null = null;
      for (let g = 0; g < list.length; g++) {
        if (list[g].dayKey === dayKey) {
          group = list[g];
          break;
        }
      }
      if (group === null) {
        const created: HistoryDayGroup = {
          dayKey: dayKey,
          records: [],
          missedCount: 0,
          takenCount: 0
        };
        list.push(created);
        group = created;
      }
      group.records.push(rec);
      if (rec.status === 'TAKEN') {
        group.takenCount = group.takenCount + 1;
      } else if (rec.status === 'MISSED' || rec.status === 'SKIPPED') {
        group.missedCount = group.missedCount + 1;
      }
    }
    // 天内按计划时间倒序
    for (let g = 0; g < list.length; g++) {
      list[g].records.sort((a: DoseRecord, b: DoseRecord) => b.plannedTime - a.plannedTime);
    }
    list.sort((a: HistoryDayGroup, b: HistoryDayGroup) => b.dayKey.localeCompare(a.dayKey));
    return list;
  }

  private planName(planId: string): string {
    const plan: MedicationPlan | null = this.store.getPlan(planId);
    return plan !== null ? plan.drugName : '已删除的计划';
  }

  private statusColor(status: DoseStatus): ResourceColor {
    if (status === 'TAKEN') return $r('app.color.success');
    if (status === 'MISSED') return $r('app.color.danger');
    if (status === 'SNOOZED') return $r('app.color.warn');
    return $r('app.color.text_tertiary');
  }

  private totalCount(): number {
    const cutoff: number = Date.now() - DAY_MS * 30;
    let n: number = 0;
    for (let i = 0; i < this.store.doseHistory.length; i++) {
      if (this.store.doseHistory[i].plannedTime >= cutoff) n = n + 1;
    }
    return n;
  }

  private missedCount(): number {
    const cutoff: number = Date.now() - DAY_MS * 30;
    let n: number = 0;
    for (let i = 0; i < this.store.doseHistory.length; i++) {
      const rec: DoseRecord = this.store.doseHistory[i];
      if (rec.plannedTime < cutoff) continue;
      if (rec.status === 'MISSED' || rec.status === 'SKIPPED') n = n + 1;
    }
    return n;
  }

  @Builder
  recordRow(rec: DoseRecord) {
    Row({ space: 10 }) {
      Column({ space: 2 }) {
        Text(Formatters.hhmm(rec.plannedTime))
          .fontSize(Ds.fs(14))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Text(rec.confirmedAt > 0 ? `确认 ${Formatters.hhmm(rec.confirmedAt)}` : '—')
          .fontSize(Ds.tiny())
          .fontColor($r('app.color.text_tertiary'))
      }
      .width(64)
      .alignItems(HorizontalAlign.Start)

      Column({ space: 2 }) {
        Text(this.planName(rec.planId))
          .fontSize(Ds.fs(14))
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(rec.status === 'TAKEN' ? Formatters.confirmChannel(rec.confirmChannel) : '计划时间')
          .fontSize(Ds.tiny())
          .fontColor($r('app.color.text_tertiary'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Text(Formatters.doseStatus(rec.status))
        .fontSize(Ds.caption())
        .fontWeight(FontWeight.Medium)
        .fontColor(this.statusColor(rec.status))
    }
    .width('100%')
    .height(Ds.vp(52))
    .padding({ left: 14, right: 14 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  dayCard(group: HistoryDayGroup) {
    Column({ space: 0 }) {
      Row({ space: 8 }) {
        Text(Formatters.timelineGroup(Formatters.parseDate(group.dayKey)))
          .fontSize(Ds.listLabel())
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        if (group.missedCount > 0) {
          Text(`${group.missedCount} 次未服`)
            .fontSize(Ds.tiny())
            .fontColor($r('app.color.warn'))
            .padding({ left: 6, right: 6, top: 1, bottom: 1 })
            .borderRadius(4)
            .backgroundColor($r('app.color.bg_fill'))
        }
        Blank()
        Text(`${group.takenCount}/${group.records.length}`)
          .fontSize(Ds.caption())
          .fontColor($r('app.color.text_tertiary'))
      }
      .width('100%')
      .height(Ds.vp(40))
      .padding({ left: 14, right: 14 })

      RowDivider({ indent: 14 })
      ForEach(group.records, (rec: DoseRecord, index: number) => {
        this.recordRow(rec)
        if (index < group.records.length - 1) {
          RowDivider({ indent: 14 })
        }
      }, (rec: DoseRecord) => rec.id)
    }
    .width('100%')
    .borderRadius(Ds.radiusCard)
    .backgroundColor($r('app.color.bg_card'))
    .border({
      width: group.missedCount > 0 ? 1 : 0.8,
      color: group.missedCount > 0 ? $r('app.color.warn') : $r('app.color.card_border')
    })
  }

  build() {
    Column() {
      SubPageBar({
        title: '服药历史',
        onBack: () => {
          this.getUIContext().getRouter().back();
        }
      })

      Scroll() {
        Column({ space: 12 }) {
          // 依从率主卡
          GroupCard({ pad: 16 }) {
            Row({ space: 16 }) {
              Stack() {
                Progress({
                  value: Math.round(this.store.adherence(30) * 100),
                  total: 100,
                  type: ProgressType.Ring
                })
                  .width(88)
                  .height(88)
                  .color($r('app.color.brand_primary'))
                  .style({ strokeWidth: 8 })
                  .backgroundColor($r('app.color.progress_track'))
                Text(Formatters.percent(this.store.adherence(30)))
                  .fontSize(Ds.fs(20))
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.brand_primary'))
              }
              .width(88)
              .height(88)

              Column({ space: 6 }) {
                Text('近 30 天依从率')
                  .fontSize(Ds.listLabel())
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.text_primary'))
                Text(`${this.store.currentMember.name} · 共 ${this.totalCount()} 次计划服药`)
                  .fontSize(Ds.caption())
                  .fontColor($r('app.color.text_secondary'))
                Text(this.missedCount() > 0 ? `${this.missedCount()} 次未确认，注意漏服风险` : '全部按时确认，保持得很好')
                  .fontSize(Ds.caption())
                  .fontColor(this.missedCount() > 0 ? $r('app.color.warn') : $r('app.color.success'))
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
          }

          if (this.groups().length === 0) {
            GroupCard({ pad: 0 }) {
              EmptyState({
                icon: $r('app.media.ic_pill'),
                title: '近 30 天暂无服药记录',
                desc: '保存用药计划并开始按点确认后，这里会按天汇总'
              })
            }
          } else {
            SectionTitle({ title: '按日记录（近 30 天）' })
            ForEach(this.groups(), (group: HistoryDayGroup) => {
              this.dayCard(group)
            }, (group: HistoryDayGroup) => group.dayKey)
          }

          Text('依从率 = 已服次数 /（已服 + 未确认 + 跳过），仅统计本机记录。')
            .fontSize(Ds.tiny())
            .lineHeight(Ds.fs(16))
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
            .padding({ left: 4 })
        }
        .width('100%')
        .padding({ left: Ds.gutter, right: Ds.gutter, top: 4, bottom: 28 })
        .alignItems(HorizontalAlign.Start)
      }
      .align(Alignment.Top)
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_page'))
  }
}
