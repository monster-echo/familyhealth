import { hilog } from '@kit.PerformanceAnalysisKit';
import { Ds } from '../common/Design';
import { Formatters } from '../common/Formatters';
import { FollowUpReminder, FollowUpStatus } from '../common/Types';
import { SubPageBar, EmptyState, FhToast, GroupCard, RowDivider } from '../components/DesignKit';
import { AppStore } from '../services/AppStore';

const TAG: string = 'FhFollowUpPage';

/** 复查提醒：列表 + 完成 / 忽略。数据来自 store.followUps（当前成员）。 */
@Entry
@ComponentV2
struct FollowUpPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local busyId: string = '';

  aboutToAppear(): void {
    this.store.refreshElderScale();
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private statusText(status: FollowUpStatus, dueDate: string): string {
    if (status === 'DONE') return '已完成';
    if (status === 'DISMISSED') return '已忽略';
    return Formatters.followUpText(dueDate);
  }

  private statusColor(status: FollowUpStatus, days: number): ResourceColor {
    if (status === 'DONE') return $r('app.color.success');
    if (status === 'DISMISSED') return $r('app.color.text_tertiary');
    if (days < 0) return $r('app.color.danger');
    return $r('app.color.warn');
  }

  private async complete(item: FollowUpReminder): Promise<void> {
    if (this.busyId.length > 0) return;
    this.busyId = item.id;
    try {
      await this.store.completeFollowUp(item.id);
      FhToast.show('已标记完成');
    } catch (e) {
      hilog.error(0x0001, TAG, 'complete failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('操作失败，请重试');
    } finally {
      this.busyId = '';
    }
  }

  private async dismiss(item: FollowUpReminder): Promise<void> {
    if (this.busyId.length > 0) return;
    this.busyId = item.id;
    try {
      await this.store.dismissFollowUp(item.id);
      FhToast.show('已忽略该提醒');
    } catch (e) {
      hilog.error(0x0001, TAG, 'dismiss failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('操作失败，请重试');
    } finally {
      this.busyId = '';
    }
  }

  @Builder
  reminderRow(item: FollowUpReminder) {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Image($r('app.media.ic_bell'))
          .width(16)
          .height(16)
          .fillColor($r('app.color.brand_primary'))
        Text(item.hospitalName.length > 0 ? item.hospitalName : '医院')
          .fontSize(Ds.fs(14))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(this.statusText(item.status, item.dueDate))
          .fontSize(Ds.caption())
          .fontWeight(FontWeight.Medium)
          .fontColor(this.statusColor(item.status, Formatters.daysFromToday(item.dueDate)))
      }
      .width('100%')

      Text(item.title.length > 0 ? item.title : '复查')
        .fontSize(Ds.fs(13))
        .fontColor($r('app.color.text_secondary'))
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      Row({ space: 8 }) {
        Text(`${Formatters.ymdCn(item.dueDate)} ${Formatters.weekday(item.dueDate)}`)
          .fontSize(Ds.caption())
          .fontColor($r('app.color.text_tertiary'))
          .layoutWeight(1)
        if (item.status === 'UPCOMING') {
          Text('忽略')
            .fontSize(Ds.caption())
            .fontColor($r('app.color.text_secondary'))
            .height(30)
            .padding({ left: 12, right: 12 })
            .borderRadius(Ds.radiusPill)
            .backgroundColor($r('app.color.bg_fill'))
            .accessibilityText(`忽略${item.title}复查提醒`)
            .onClick(() => {
              this.dismiss(item);
            })
          Button('完成')
            .height(30)
            .fontSize(Ds.caption())
            .fontColor($r('app.color.on_brand'))
            .backgroundColor($r('app.color.brand_primary'))
            .borderRadius(Ds.radiusPill)
            .padding({ left: 14, right: 14 })
            .enabled(this.busyId !== item.id)
            .accessibilityText(`完成${item.title}复查`)
            .onClick(() => {
              this.complete(item);
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 10 })
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      SubPageBar({
        title: '复查提醒',
        onBack: () => {
          this.getUIContext().getRouter().back();
        }
      })

      Scroll() {
        Column({ space: 12 }) {
          Text(`${this.store.currentMember.name} · 共 ${this.store.followUps.length} 条`)
            .fontSize(Ds.caption())
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
            .padding({ left: 4 })

          if (this.store.followUps.length === 0) {
            GroupCard({ pad: 0 }) {
              EmptyState({
                icon: $r('app.media.ic_bell'),
                title: '暂无复查提醒',
                desc: '归档报告时如识别到复查日期，会自动生成复查提醒'
              })
            }
          } else {
            GroupCard({ pad: 0 }) {
              ForEach(this.store.followUps, (item: FollowUpReminder, index: number) => {
                this.reminderRow(item)
                if (index < this.store.followUps.length - 1) {
                  RowDivider({ indent: 14 })
                }
              }, (item: FollowUpReminder) => `${item.id}_${item.status}`)
            }
          }

          Text('提醒时间取自报告原文的“复查 / 复诊”建议，具体以医生意见为准。')
            .fontSize(Ds.tiny())
            .lineHeight(Ds.fs(16))
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
            .padding({ left: 4, top: 2 })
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
