import { hilog } from '@kit.PerformanceAnalysisKit';
import { Ds } from '../common/Design';
import { Formatters } from '../common/Formatters';
import { FamilyMember, IndicatorSummary, MedicalReport, MemberStats } from '../common/Types';
import { AppStore } from '../services/AppStore';
import {
  AvatarBadge,
  EmptyState,
  FhToast,
  FlagMark,
  GroupCard,
  InfoBanner,
  NavBar,
  RowDivider,
  RowItem,
  SearchBox,
  SectionTitle,
  SegmentTabs,
  SheetHeader
} from './DesignKit';

const TAG: string = 'FhArchiveView';

/**
 * Tab 2「医档」。
 *
 * NavBar（成员名 + 相机）→ SearchBox（指标名 / 医院）→ SegmentTabs（化验指标 | 历史报告）→
 * 指标/报告分组列表 → 就诊摘要入口 → 合规脚注。
 * 成员切换走内部 bindSheet（成员列表 + 编辑/新建入口）；扫描由 Index 全局挂载，这里只调 onScan。
 */
@ComponentV2
export struct ArchiveView {
  @Param onScan: () => void = () => {
  };
  @Param onOpenReport: (reportId: string) => void = (reportId: string) => {
  };
  @Param onOpenTrend: (standardCode: string) => void = (standardCode: string) => {
  };
  @Param onOpenMemberEdit: (memberId: string) => void = (memberId: string) => {
  };
  @Param onNewMember: () => void = () => {
  };
  @Param onOpenSummary: () => void = () => {
  };

  @Local store: AppStore = AppStore.getInstance();
  @Local query: string = '';
  @Local segment: number = 0;
  @Local showMembers: boolean = false;

  aboutToAppear(): void {
    this.store.refreshElderScale();
  }

  private memberName(): string {
    return this.store.currentMember.name;
  }

  private hit(text: string, keyword: string): boolean {
    if (keyword.length === 0) return true;
    return text.toLowerCase().indexOf(keyword) >= 0;
  }

  private metricList(): IndicatorSummary[] {
    const all: IndicatorSummary[] = this.store.indicatorSummaries();
    const keyword: string = this.query.trim().toLowerCase();
    if (keyword.length === 0) return all;
    const result: IndicatorSummary[] = [];
    for (let i = 0; i < all.length; i++) {
      const item: IndicatorSummary = all[i];
      // 指标名 / 单位命中；再按来源报告的医院名命中（搜索框支持「按医院找指标」）
      let matched: boolean = this.hit(item.displayName, keyword) || this.hit(item.unit, keyword);
      if (!matched) {
        const report: MedicalReport | null = this.store.getReport(item.latest.reportId);
        if (report !== null) matched = this.hit(report.hospitalName, keyword);
      }
      if (matched) result.push(item);
    }
    return result;
  }

  private reportList(): MedicalReport[] {
    const all: MedicalReport[] = this.store.reports;
    const keyword: string = this.query.trim().toLowerCase();
    if (keyword.length === 0) return all;
    const result: MedicalReport[] = [];
    for (let i = 0; i < all.length; i++) {
      const item: MedicalReport = all[i];
      if (this.hit(item.hospitalName, keyword) || this.hit(Formatters.reportType(item.reportType), keyword)) {
        result.push(item);
      }
    }
    return result;
  }

  private hasAnyMetric(): boolean {
    return this.store.indicatorSummaries().length > 0;
  }

  private hasAnyReport(): boolean {
    return this.store.reports.length > 0;
  }

  private refText(item: IndicatorSummary): string {
    return Formatters.refRange(item.latest.refLow, item.latest.refHigh, item.latest.refText);
  }

  private isAbnormal(item: IndicatorSummary): boolean {
    return item.latest.flag !== 'NORMAL';
  }

  private switchMember(member: FamilyMember): void {
    this.showMembers = false;
    if (member.id === this.store.currentMemberId) return;
    this.store.selectMember(member.id).then(() => {
      FhToast.show(`已切换至 ${member.name}`);
    }).catch((e: Error) => {
      hilog.error(0x0001, TAG, 'selectMember failed: %{public}s', e.message);
      FhToast.show('切换成员失败，请重试');
    });
  }

  private memberStatsText(memberId: string): string {
    const stats: MemberStats = this.store.memberStats(memberId);
    return `${stats.reportCount} 份报告 · ${stats.vitalCount} 条体征`;
  }

  @Builder
  metricRow(item: IndicatorSummary) {
    Row({ space: 10 }) {
      Column({ space: 3 }) {
        Text(item.displayName)
          .fontSize(Ds.listLabel())
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(`参考 ${this.refText(item)} ${item.unit}`)
          .fontSize(Ds.caption())
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Column({ space: 3 }) {
        Row({ space: 1 }) {
          Text(Formatters.indicatorValue(item.latest.valueNumeric, item.latest.valueText))
            .fontSize(Ds.fs(16))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.isAbnormal(item)
              ? $r('app.color.warn') : $r('app.color.text_primary'))
            .maxLines(1)
          FlagMark({ flag: item.latest.flag, isDark: this.store.isDark })
        }
        .alignItems(VerticalAlign.Center)
        Text(`${item.unit} · ${item.latest.examDate}`)
          .fontSize(Ds.tiny())
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.End)

      Image($r('app.media.ic_chevron_right'))
        .width(16)
        .height(16)
        .fillColor($r('app.color.text_tertiary'))
    }
    .width('100%')
    .height(Ds.rowHeightNow())
    .padding({ left: 14, right: 12 })
    .accessibilityText(
      `${item.displayName} ${item.latest.valueText} ${item.unit}，${Formatters.flagLabel(item.latest.flag)}，查看趋势`)
    .onClick(() => this.onOpenTrend(item.standardCode))
  }

  @Builder
  reportRow(item: MedicalReport) {
    Row({ space: 10 }) {
      Text(Formatters.reportType(item.reportType))
        .fontSize(Ds.tiny())
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.brand_primary'))
        .padding({ left: 8, right: 8, top: 4, bottom: 4 })
        .borderRadius(Ds.radiusPill)
        .backgroundColor($r('app.color.brand_soft'))
        .maxLines(1)

      Column({ space: 3 }) {
        Text(item.hospitalName.length > 0 ? item.hospitalName : Formatters.reportType(item.reportType))
          .fontSize(Ds.listLabel())
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(`${item.examDate} · ${item.indicatorCount} 项指标`)
          .fontSize(Ds.caption())
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(1)
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (item.abnormalCount > 0) {
        Row({ space: 4 }) {
          Column()
            .width(5)
            .height(5)
            .borderRadius(2.5)
            .backgroundColor($r('app.color.warn'))
          Text(`${item.abnormalCount} 项异常`)
            .fontSize(Ds.caption())
            .fontColor($r('app.color.warn'))
            .maxLines(1)
        }
        .alignItems(VerticalAlign.Center)
      } else {
        Text('指标正常')
          .fontSize(Ds.caption())
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(1)
      }

      Image($r('app.media.ic_chevron_right'))
        .width(16)
        .height(16)
        .fillColor($r('app.color.text_tertiary'))
    }
    .width('100%')
    .height(Ds.rowHeightNow())
    .padding({ left: 14, right: 12 })
    .accessibilityText(
      `${Formatters.reportType(item.reportType)} ${item.hospitalName} ${item.examDate}，查看报告`)
    .onClick(() => this.onOpenReport(item.id))
  }

  @Builder
  memberRow(member: FamilyMember) {
    Row({ space: 10 }) {
      AvatarBadge({
        name: member.name,
        preset: member.avatarPreset,
        selected: member.id === this.store.currentMemberId,
        avatarSize: 32
      })

      Column({ space: 2 }) {
        Row({ space: 6 }) {
          Text(member.name)
            .fontSize(Ds.listLabel())
            .fontWeight(member.id === this.store.currentMemberId ? FontWeight.Medium : FontWeight.Regular)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
          Text(Formatters.relation(member.relation))
            .fontSize(Ds.tiny())
            .fontColor($r('app.color.text_tertiary'))
            .maxLines(1)
        }
        .alignItems(VerticalAlign.Center)
        Text(this.memberStatsText(member.id))
          .fontSize(Ds.caption())
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(1)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (member.id === this.store.currentMemberId) {
        Image($r('app.media.ic_check'))
          .width(16)
          .height(16)
          .fillColor($r('app.color.brand_primary'))
      } else {
        Image($r('app.media.ic_chevron_right'))
          .width(16)
          .height(16)
          .fillColor($r('app.color.text_tertiary'))
      }
    }
    .width('100%')
    .padding({ left: 14, right: 12, top: 10, bottom: 10 })
    .accessibilityText(`切换到${member.name}的医档`)
    .onClick(() => this.switchMember(member))
  }

  @Builder
  memberSheet() {
    Column() {
      SheetHeader({
        title: '切换成员',
        subtitle: `${this.store.members.length} 位家庭成员`,
        onClose: () => {
          this.showMembers = false;
        }
      })

      Scroll() {
        Column({ space: 12 }) {
          GroupCard({ pad: 0 }) {
            ForEach(this.store.members, (member: FamilyMember, index: number) => {
              this.memberRow(member)
              if (index < this.store.members.length - 1) {
                RowDivider({ indent: 56 })
              }
            }, (member: FamilyMember) => member.id)
          }

          GroupCard({ pad: 0 }) {
            RowItem({
              icon: $r('app.media.ic_edit'),
              title: '编辑当前成员',
              subtitle: this.memberName(),
              rowHeight: Ds.rowHeightNow(),
              onTap: () => {
                this.showMembers = false;
                this.onOpenMemberEdit(this.store.currentMemberId);
              }
            })
            RowDivider({ indent: 50 })
            RowItem({
              icon: $r('app.media.ic_plus'),
              title: '新建成员',
              subtitle: '添加家人档案',
              rowHeight: Ds.rowHeightNow(),
              onTap: () => {
                this.showMembers = false;
                this.onNewMember();
              }
            })
          }
        }
        .width('100%')
        .padding({ left: Ds.gutter, right: Ds.gutter, top: 4, bottom: 24 })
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
    .backgroundColor($r('app.color.bg_sheet'))
  }

  @Builder
  metricSection() {
    Column({ space: 8 }) {
      SectionTitle({
        title: `共 ${this.metricList().length} 项指标`,
        action: '切换成员',
        onAction: () => {
          this.showMembers = true;
        }
      })

      if (this.metricList().length === 0) {
        GroupCard({ pad: 0 }) {
          EmptyState({
            icon: $r('app.media.ic_trend'),
            title: this.hasAnyMetric() ? '无匹配指标' : '暂无化验指标',
            desc: this.hasAnyMetric() ? '换个关键词试试' : '扫描体检单，自动提取指标与参考区间',
            action: this.hasAnyMetric() ? '' : '扫描报告',
            onAction: () => this.onScan()
          })
        }
      } else {
        GroupCard({ pad: 0 }) {
          ForEach(this.metricList(), (item: IndicatorSummary, index: number) => {
            this.metricRow(item)
            if (index < this.metricList().length - 1) {
              RowDivider({ indent: 14 })
            }
          }, (item: IndicatorSummary) => item.standardCode)
        }
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  reportSection() {
    Column({ space: 8 }) {
      SectionTitle({
        title: `共 ${this.reportList().length} 份报告`,
        action: '切换成员',
        onAction: () => {
          this.showMembers = true;
        }
      })

      if (this.reportList().length === 0) {
        GroupCard({ pad: 0 }) {
          EmptyState({
            icon: $r('app.media.ic_report'),
            title: this.hasAnyReport() ? '无匹配报告' : '暂无历史报告',
            desc: this.hasAnyReport() ? '换个医院名试试' : '拍下体检单，端侧识别后加密归档',
            action: this.hasAnyReport() ? '' : '扫描报告',
            onAction: () => this.onScan()
          })
        }
      } else {
        GroupCard({ pad: 0 }) {
          ForEach(this.reportList(), (item: MedicalReport, index: number) => {
            this.reportRow(item)
            if (index < this.reportList().length - 1) {
              RowDivider({ indent: 14 })
            }
          }, (item: MedicalReport) => item.id)
        }
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  summaryEntry() {
    GroupCard({ pad: 0 }) {
      RowItem({
        icon: $r('app.media.ic_export'),
        title: '就诊摘要',
        subtitle: '汇总最新指标、用药与过敏史',
        value: '导出',
        rowHeight: Ds.rowHeightNow(),
        onTap: () => this.onOpenSummary()
      })
    }
  }

  build() {
    Column() {
      NavBar({
        title: '医档',
        subtitle: `· ${this.memberName()}`,
        showLock: false,
        trailingIcon: $r('app.media.ic_camera'),
        onTrailing: () => this.onScan()
      })

      Column({ space: 10 }) {
        SearchBox({
          placeholder: '搜索指标或医院',
          value: this.query,
          onSearch: (text: string) => {
            this.query = text;
          }
        })
        SegmentTabs({
          options: ['化验指标', '历史报告'],
          selected: this.segment,
          onChange: (index: number) => {
            this.segment = index;
          }
        })
      }
      .width('100%')
      .padding({ left: Ds.gutter, right: Ds.gutter, bottom: 8 })

      Scroll() {
        Column({ space: 10 }) {
          if (this.segment === 0) {
            this.metricSection()
          } else {
            this.reportSection()
          }

          this.summaryEntry()

          InfoBanner({ text: '数据仅供健康归档参考' })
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
    .bindSheet(this.showMembers, this.memberSheet(), {
      height: '62%',
      dragBar: true,
      showClose: false,
      backgroundColor: $r('app.color.bg_sheet'),
      onDisappear: () => {
        this.showMembers = false;
      }
    })
  }
}
