import { common } from '@kit.AbilityKit';
import { uniformTypeDescriptor as utd } from '@kit.ArkData';
import { pasteboard } from '@kit.BasicServicesKit';
import { systemShare } from '@kit.ShareKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { Ds } from '../common/Design';
import { Formatters } from '../common/Formatters';
import { IndicatorFlag, SummaryParams } from '../common/Types';
import {
  EmptyState,
  GroupCard,
  InfoBanner,
  PillButton,
  RowDivider,
  SectionTitle,
  SubPageBar
} from '../components/DesignKit';
import { AppStore, SummaryData, SummaryFollowUpRow, SummaryIndicatorRow } from '../services/AppStore';

const TAG: string = 'FhSummaryPage';

/** 就诊摘要：buildSummary 渲染一页摘要，分享纯文本，底部常驻免责声明。 */
@Entry
@ComponentV2
struct SummaryPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local memberId: string = '';
  @Local sharing: boolean = false;

  aboutToAppear(): void {
    this.store.refreshElderScale();
    const params = this.getUIContext().getRouter().getParams() as SummaryParams | undefined;
    if (params !== undefined) {
      this.memberId = params.memberId;
    }
    if (this.memberId.length === 0) {
      this.memberId = this.store.currentMemberId;
    }
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private summary(): SummaryData {
    return this.store.buildSummary(this.memberId);
  }

  private abnormalCount(): number {
    let n: number = 0;
    const data: SummaryData = this.summary();
    for (let i = 0; i < data.latestIndicators.length; i++) {
      const flag: IndicatorFlag = data.latestIndicators[i].flag;
      if (flag !== 'NORMAL') n = n + 1;
    }
    return n;
  }

  private async share(): Promise<void> {
    if (this.sharing) return;
    this.sharing = true;
    try {
      const text: string = await this.store.exportSummaryText(this.memberId);
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      try {
        // API 待真机验证：Share Kit 的系统分享面板在模拟器上可能不可用，失败降级为复制文本
        const data = new systemShare.SharedData({
          utd: utd.UniformDataType.PLAIN_TEXT,
          content: text
        });
        const controller = new systemShare.ShareController(data);
        await controller.show(ctx, {
          selectionMode: systemShare.SelectionMode.SINGLE,
          previewMode: systemShare.SharePreviewMode.DETAIL
        });
      } catch (shareErr) {
        hilog.warn(0x0001, TAG, 'systemShare unavailable, fallback to pasteboard');
        const pbData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
        await pasteboard.getSystemPasteboard().setData(pbData);
        this.notify('分享面板不可用，摘要已复制到剪贴板');
      }
    } catch (e) {
      hilog.error(0x0001, TAG, 'exportSummaryText failed: %{public}s', e instanceof Error ? e.message : '');
      this.notify('生成摘要失败，请重试');
    } finally {
      this.sharing = false;
    }
  }

  private notify(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 2000 });
    } catch (e) {
      hilog.warn(0x0001, TAG, 'toast failed');
    }
  }

  @Builder
  tagRow(tags: string[], emptyText: string) {
    if (tags.length === 0) {
      Text(emptyText)
        .fontSize(Ds.fs(13))
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
    } else {
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(tags, (tag: string) => {
          Text(tag)
            .fontSize(Ds.caption())
            .fontColor($r('app.color.text_primary'))
            .height(28)
            .padding({ left: 10, right: 10 })
            .margin({ right: 8, bottom: 6 })
            .borderRadius(Ds.radiusPill)
            .backgroundColor($r('app.color.bg_fill'))
        }, (tag: string) => tag)
      }
      .width('100%')
    }
  }

  @Builder
  basicCard() {
    Column({ space: 8 }) {
      Row() {
        Text(this.summary().memberName)
          .fontSize(Ds.fs(22))
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        Text(this.summary().relation)
          .fontSize(Ds.caption())
          .fontColor($r('app.color.brand_primary'))
          .padding({ left: 8, right: 8, top: 2, bottom: 2 })
          .margin({ left: 8 })
          .borderRadius(Ds.radiusPill)
          .backgroundColor($r('app.color.brand_soft'))
      }
      .width('100%')

      Row({ space: 16 }) {
        Text(`${this.summary().genderText} · ${this.summary().ageText}`)
          .fontSize(Ds.fs(13))
          .fontColor($r('app.color.text_secondary'))
        Text(`血型 ${this.summary().bloodType.length > 0 ? this.summary().bloodType : '未填写'}`)
          .fontSize(Ds.fs(13))
          .fontColor($r('app.color.text_secondary'))
      }
      .width('100%')

      Text(`生成时间 ${Formatters.ymd(this.summary().generatedAt)} ${Formatters.hhmm(this.summary().generatedAt)}`)
        .fontSize(Ds.tiny())
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
    }
    .width('100%')
    .padding(16)
    .borderRadius(Ds.radiusCard)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 0.8, color: $r('app.color.card_border') })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  medsCard() {
    Column({ space: 6 }) {
      if (this.summary().meds.length === 0) {
        Text('暂无在用药计划')
          .fontSize(Ds.fs(13))
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
      } else {
        ForEach(this.summary().meds, (med: string, index: number) => {
          Row({ space: 8 }) {
            Column()
              .width(5)
              .height(5)
              .borderRadius(3)
              .backgroundColor($r('app.color.brand_primary'))
            Text(med)
              .fontSize(Ds.fs(13))
              .fontColor($r('app.color.text_primary'))
              .layoutWeight(1)
          }
          .width('100%')
          .padding({ top: 3, bottom: 3 })
        }, (med: string) => med)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  indicatorCard() {
    Column({ space: 0 }) {
      if (this.summary().latestIndicators.length === 0) {
        EmptyState({
          icon: $r('app.media.ic_report'),
          title: '暂无关键指标',
          desc: '归档化验单或体检报告后自动汇总'
        })
      } else {
        ForEach(this.summary().latestIndicators, (ind: SummaryIndicatorRow, index: number) => {
          if (index > 0) {
            RowDivider({ indent: 14 })
          }
          Row({ space: 10 }) {
            Column({ space: 2 }) {
              Text(ind.name)
                .fontSize(Ds.fs(13))
                .fontColor($r('app.color.text_primary'))
              Text(`${ind.date} · 参考 ${ind.refText}`)
                .fontSize(Ds.tiny())
                .fontColor($r('app.color.text_tertiary'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            Text(ind.valueText)
              .fontSize(Ds.fs(15))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
            Text(ind.unit)
              .fontSize(Ds.tiny())
              .fontColor($r('app.color.text_tertiary'))
            Text(this.flagArrowOf(`${ind.flag}`))
              .fontSize(Ds.fs(13))
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.warn'))
              .width(14)
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .alignItems(VerticalAlign.Center)
        }, (ind: SummaryIndicatorRow, index: number) => `${index}_${ind.name}`)
      }
    }
    .width('100%')
  }

  private flagArrowOf(flag: string): string {
    if (flag === 'HIGH' || flag === 'CRITICAL') return '↑';
    if (flag === 'LOW') return '↓';
    return '';
  }

  @Builder
  followUpCard() {
    Column({ space: 6 }) {
      if (this.summary().followUps.length === 0) {
        Text('暂无复查提醒')
          .fontSize(Ds.fs(13))
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
      } else {
        ForEach(this.summary().followUps, (item: SummaryFollowUpRow, index: number) => {
          Row({ space: 8 }) {
            Image($r('app.media.ic_bell'))
              .width(15)
              .height(15)
              .fillColor($r('app.color.warn'))
            Text(item.title)
              .fontSize(Ds.fs(13))
              .fontColor($r('app.color.text_primary'))
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(item.dueDate)
              .fontSize(Ds.caption())
              .fontColor($r('app.color.text_secondary'))
          }
          .width('100%')
          .padding({ top: 3, bottom: 3 })
          .alignItems(VerticalAlign.Center)
        }, (item: SummaryFollowUpRow, index: number) => `${index}_${item.title}`)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      SubPageBar({
        title: '就诊摘要',
        onBack: () => {
          this.getUIContext().getRouter().back();
        }
      })

      Scroll() {
        Column({ space: 12 }) {
          this.basicCard()

          SectionTitle({ title: '过敏史' })
          GroupCard({ pad: 14 }) {
            this.tagRow(this.summary().allergies, '未记录过敏史')
          }

          SectionTitle({ title: '慢病标签' })
          GroupCard({ pad: 14 }) {
            this.tagRow(this.summary().chronicTags, '未记录慢病标签')
          }

          SectionTitle({ title: '在用药' })
          GroupCard({ pad: 14 }) {
            this.medsCard()
          }

          SectionTitle({
            title: this.abnormalCount() > 0 ? `关键指标（${this.abnormalCount()} 项异常）` : '关键指标'
          })
          GroupCard({ pad: 0 }) {
            this.indicatorCard()
          }

          SectionTitle({ title: '复查提醒' })
          GroupCard({ pad: 14 }) {
            this.followUpCard()
          }

          InfoBanner({ text: AppConstants.DISCLAIMER })
          Blank().height(8)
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

      Row({ space: 10 }) {
        Column() {
          PillButton({
            label: this.sharing ? '生成中…' : '分享摘要',
            active: !this.sharing,
            onTap: () => {
              this.share();
            }
          })
        }
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: Ds.gutter, right: Ds.gutter, top: 8, bottom: 16 })
      .backgroundColor($r('app.color.bg_page'))
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_page'))
  }
}
