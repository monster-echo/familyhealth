import { curves } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { CARD_SHADOW, Ds } from '../common/Design';
import { Formatters } from '../common/Formatters';
import {
  DoseItem,
  FamilyMember,
  FollowUpReminder,
  MedicationPlan,
  VitalRecord,
  VitalSeriesPoint,
  VitalType
} from '../common/Types';
import { AppStore } from '../services/AppStore';
import {
  EmptyState,
  FhToast,
  GroupCard,
  IconButton,
  InfoBanner,
  MemberChip,
  NavBar,
  PillButton,
  RingProgress,
  RowDivider,
  RowItem,
  SectionTitle,
  SheetHeader,
  StatusDot
} from './DesignKit';
import { QuickVitalSheet } from './QuickVitalSheet';
import { Sparkline } from './Sparkline';

const TAG: string = 'FhTodayView';

/** 今日页体征行（由 store 的最新一条体征 + 近 6 次序列派生，不落库） */
interface VitalRow {
  id: string;
  type: VitalType;
  name: string;
  value: string;
  unit: string;
  time: string;
  context: string;
  warn: boolean;
  points: number[];
}

/**
 * Tab 1「今日」。
 *
 * 结构：实况窗胶囊 → NavBar（锁 / 加用药）→ 成员胶囊行 → 唯一定制双环主卡（含时间槽）→
 *       体征分组（Sparkline 行）→ 复查待办 → 用药计划入口 → 合规声明。
 *
 * 数据只读 AppStore 派生 getter 与 @Trace 字段；记体征走内部 bindSheet（QuickVitalSheet），
 * 用药计划列表走内部 bindSheet，两者不跳独立页。
 */
@ComponentV2
export struct TodayView {
  @Param onScan: () => void = () => {
  };
  @Param onOpenReport: (reportId: string) => void = (reportId: string) => {
  };
  @Param onOpenVitals: (type: VitalType) => void = (type: VitalType) => {
  };
  @Param onOpenFollowUp: () => void = () => {
  };
  @Param onOpenMemberEdit: (memberId: string) => void = (memberId: string) => {
  };
  @Param onNewMember: () => void = () => {
  };
  @Param onOpenPlans: () => void = () => {
  };
  @Param onOpenPlanEdit: (planId: string) => void = (planId: string) => {
  };
  @Param onOpenSecurity: () => void = () => {
  };
  @Param onOpenLiveView: () => void = () => {
  };

  @Local store: AppStore = AppStore.getInstance();
  @Local selectedDoseId: string = '';
  @Local ringValue: number = 0;
  @Local showPlansSheet: boolean = false;
  @Local showVitalSheet: boolean = false;
  @Local expandedDisclaimer: boolean = false;
  @Local busy: boolean = false;
  /** 打卡动画期间屏蔽 @Monitor 的同步回写，避免环先跳变导致动画丢失 */
  @Local animatingRing: boolean = false;

  aboutToAppear(): void {
    this.store.refreshElderScale();
    this.ringValue = this.store.todayProgress;
    // 桌面卡片 / 通知点「已服」带进来的待确认剂量，默认选中该时段
    if (this.store.pendingConfirmDoseId.length > 0) {
      this.selectedDoseId = this.store.pendingConfirmDoseId;
    }
  }

  /**
   * todayDoses 在初始化 / 切成员 / 确认服药后都会整体替换：
   * - 非打卡路径（初始化、切成员、回前台）→ 直接同步双环；
   * - 打卡路径由 confirmDose 内 animateTo 推进，这里跳过，避免动画被提前跳到终值。
   */
  @Monitor('store.todayDoses')
  onTodayDosesChanged(_monitor: IMonitor): void {
    if (this.animatingRing) return;
    this.ringValue = this.store.todayProgress;
  }

  /* —— 主卡派生 —— */

  private allDone(): boolean {
    return this.store.todayTotal > 0 && this.store.todayTaken >= this.store.todayTotal;
  }

  private activeDose(): DoseItem | null {
    const list: DoseItem[] = this.store.todayDoses;
    if (list.length === 0) return null;
    if (this.selectedDoseId.length > 0) {
      for (let i = 0; i < list.length; i++) {
        if (list[i].dose.id === this.selectedDoseId) return list[i];
      }
    }
    for (let i = 0; i < list.length; i++) {
      if (list[i].dose.status !== 'TAKEN') return list[i];
    }
    return null;
  }

  private activeIsMissed(): boolean {
    const item: DoseItem | null = this.activeDose();
    if (item === null) return false;
    return item.dose.status === 'MISSED';
  }

  private activeTaken(): boolean {
    const item: DoseItem | null = this.activeDose();
    if (item === null) return false;
    return item.dose.status === 'TAKEN';
  }

  private activeTimeLabel(): string {
    const item: DoseItem | null = this.activeDose();
    if (item === null) return '今日计划已完成';
    return `${Formatters.hhmm(item.dose.plannedTime)} · ${Formatters.mealTiming(item.plan.mealTiming)}`;
  }

  private activeDrugName(): string {
    const item: DoseItem | null = this.activeDose();
    return item !== null ? item.plan.drugName : '今日服药已完成';
  }

  private activeDoseText(): string {
    const item: DoseItem | null = this.activeDose();
    return item !== null ? item.plan.dosageText : '明日按时提醒';
  }

  private ringCenterText(): string {
    if (this.store.todayTotal === 0) return '—';
    return `${this.store.todayTaken}/${this.store.todayTotal}`;
  }

  private ringCenterCaption(): string {
    return this.store.todayTotal === 0 ? '暂无计划' : '今日已服';
  }

  /** 内环：今日已有任一一条体征记为满环，否则给 0.35 的呼吸视觉 */
  private innerRatio(): number {
    const types: VitalType[] = ['BLOOD_PRESSURE', 'BLOOD_GLUCOSE', 'HEART_RATE', 'WEIGHT'];
    const memberId: string = this.store.currentMemberId;
    const now: Date = new Date();
    const todayStart: number = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
    for (let i = 0; i < types.length; i++) {
      const latest: VitalRecord | null = this.store.latestVital(memberId, types[i]);
      if (latest !== null && latest.measuredAt >= todayStart) return 1;
    }
    return 0.35;
  }

  private capsuleText(): string {
    const next: string = this.nextPendingTime();
    return `${this.store.todayTaken}/${this.store.todayTotal} · ${next}`;
  }

  private nextPendingTime(): string {
    const list: DoseItem[] = this.store.todayDoses;
    for (let i = 0; i < list.length; i++) {
      if (list[i].dose.status !== 'TAKEN') return Formatters.hhmm(list[i].dose.plannedTime);
    }
    return '已完成';
  }

  /* —— 成员 —— */

  private memberAlert(memberId: string): boolean {
    return this.store.membersWithAlert().indexOf(memberId) >= 0;
  }

  private onMemberTap(member: FamilyMember): void {
    if (member.id === this.store.currentMemberId) {
      this.onOpenMemberEdit(member.id);
      return;
    }
    this.store.selectMember(member.id).then(() => {
      this.selectedDoseId = '';
    }).catch((e: Error) => {
      hilog.error(0x0001, TAG, 'selectMember failed: %{public}s', e.message);
      FhToast.show('切换成员失败，请重试');
    });
  }

  /* —— 服药 —— */

  private isChipSelected(item: DoseItem): boolean {
    if (this.selectedDoseId.length > 0) return item.dose.id === this.selectedDoseId;
    const active: DoseItem | null = this.activeDose();
    return active !== null && active.dose.id === item.dose.id;
  }

  private shortDrug(name: string): string {
    const short: string = name
      .replace('盐酸', '')
      .replace('苯磺酸', '')
      .replace('阿司匹林肠溶片', '阿司匹林')
      .replace('软胶囊', '')
      .replace('肠溶片', '')
      .replace('滴剂', '');
    return short.length > 0 ? short : name;
  }

  private async confirmDose(doseId: string): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    this.animatingRing = true;
    try {
      await this.store.confirmDose(doseId, 'PHONE');
      this.selectedDoseId = '';
      const target: number = this.store.todayProgress;
      // 双环推进：550ms cubic-bezier(0.22, 1, 0.36, 1)
      animateTo({
        duration: 550,
        curve: curves.cubicBezierCurve(0.22, 1, 0.36, 1)
      }, () => {
        this.ringValue = target;
      });
      FhToast.show('已记录服药');
    } catch (e) {
      hilog.error(0x0001, TAG, 'confirmDose failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('打卡失败，请重试');
    } finally {
      this.busy = false;
      this.animatingRing = false;
    }
  }

  /* —— 体征 —— */

  private isToday(ts: number): boolean {
    const now: Date = new Date();
    const todayStart: number = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
    return ts >= todayStart;
  }

  private vitalTime(ts: number): string {
    if (this.isToday(ts)) return Formatters.hhmm(ts);
    return Formatters.timelineGroup(ts);
  }

  private vitalWarn(type: VitalType, record: VitalRecord): boolean {
    if (type === 'BLOOD_PRESSURE') return record.primaryValue >= 140 || record.secondaryValue >= 90;
    if (type === 'BLOOD_GLUCOSE') return record.primaryValue > 6.1;
    if (type === 'HEART_RATE') return record.primaryValue < 60 || record.primaryValue > 100;
    return false;
  }

  private pointsFor(type: VitalType): number[] {
    const values: number[] = [];
    const series: VitalSeriesPoint[] = this.store.vitalSeries(this.store.currentMemberId, type);
    const start: number = Math.max(0, series.length - 6);
    for (let i = start; i < series.length; i++) {
      values.push(series[i].value);
    }
    return values;
  }

  private vitalRows(): VitalRow[] {
    const types: VitalType[] = ['BLOOD_PRESSURE', 'BLOOD_GLUCOSE', 'HEART_RATE', 'WEIGHT'];
    const rows: VitalRow[] = [];
    const memberId: string = this.store.currentMemberId;
    for (let i = 0; i < types.length; i++) {
      const type: VitalType = types[i];
      const latest: VitalRecord | null = this.store.latestVital(memberId, type);
      if (latest === null) continue;
      const row: VitalRow = {
        id: latest.id,
        type: type,
        name: Formatters.vitalType(type),
        value: Formatters.vitalValue(latest),
        unit: latest.unit.length > 0 ? latest.unit : Formatters.vitalUnit(type),
        time: this.vitalTime(latest.measuredAt),
        context: Formatters.contextLabel(latest.contextTag),
        warn: this.vitalWarn(type, latest),
        points: this.pointsFor(type)
      };
      rows.push(row);
    }
    return rows;
  }

  private vitalCount(): number {
    const types: VitalType[] = ['BLOOD_PRESSURE', 'BLOOD_GLUCOSE', 'HEART_RATE', 'WEIGHT'];
    const memberId: string = this.store.currentMemberId;
    let count: number = 0;
    for (let i = 0; i < types.length; i++) {
      const latest: VitalRecord | null = this.store.latestVital(memberId, types[i]);
      if (latest !== null) count = count + 1;
    }
    return count;
  }

  /* —— 复查 / 用药计划 —— */

  private nextFollowUp(): FollowUpReminder | null {
    const list: FollowUpReminder[] = this.store.followUps;
    for (let i = 0; i < list.length; i++) {
      if (list[i].status === 'UPCOMING') return list[i];
    }
    return null;
  }

  /** 只渲染最近一条 UPCOMING 复查；用 0/1 元素数组避免 build 内做非空强转 */
  private followUpItems(): FollowUpReminder[] {
    const result: FollowUpReminder[] = [];
    const item: FollowUpReminder | null = this.nextFollowUp();
    if (item !== null) result.push(item);
    return result;
  }

  private followUpTitle(item: FollowUpReminder): string {
    const title: string = item.title.length > 0 ? item.title : '复查';
    if (item.hospitalName.length === 0) return title;
    return `${title} · ${item.hospitalName}`;
  }

  private timesText(plan: MedicationPlan): string {
    if (plan.scheduleTimes.length === 0) return '未设置时间';
    let text: string = '';
    for (let i = 0; i < plan.scheduleTimes.length; i++) {
      if (i > 0) text = `${text}、`;
      text = `${text}${plan.scheduleTimes[i]}`;
    }
    return text;
  }

  private memberName(): string {
    return this.store.currentMember.name;
  }

  /* —— UI —— */

  @Builder
  liveCapsule() {
    Row() {
      Row({ space: 6 }) {
        Column()
          .width(6)
          .height(6)
          .borderRadius(3)
          .backgroundColor($r('app.color.brand_primary'))
        Text(this.capsuleText())
          .fontSize(Ds.tiny())
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .maxLines(1)
      }
      .height(26)
      .padding({ left: 11, right: 11 })
      .borderRadius(Ds.radiusPill)
      .backgroundColor($r('app.color.toast_bg'))
      .accessibilityText(`实况窗：${this.capsuleText()}`)
      .onClick(() => this.onOpenLiveView())
    }
    .width('100%')
    .padding({ left: Ds.gutter, right: Ds.gutter, top: 4, bottom: 2 })
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  memberRow() {
    Scroll() {
      Row({ space: 8 }) {
        ForEach(this.store.members, (member: FamilyMember) => {
          MemberChip({
            name: member.name,
            preset: member.avatarPreset,
            selected: member.id === this.store.currentMemberId,
            alert: this.memberAlert(member.id),
            onTap: () => this.onMemberTap(member)
          })
        }, (member: FamilyMember) => member.id)
        IconButton({
          icon: $r('app.media.ic_plus'),
          label: '新建家庭成员',
          onTap: () => this.onNewMember()
        })
      }
      .height(38)
      .alignItems(VerticalAlign.Center)
    }
      .align(Alignment.Top)
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
    .height(44)
    .padding({ left: Ds.gutter, right: Ds.gutter, bottom: 4 })
  }

  @Builder
  doseChip(item: DoseItem) {
    Column({ space: 2 }) {
      Row({ space: 4 }) {
        Text(Formatters.hhmm(item.dose.plannedTime))
          .fontSize(Ds.tiny())
          .fontColor(item.dose.status === 'TAKEN'
            ? $r('app.color.text_tertiary') : $r('app.color.text_secondary'))
        if (item.dose.status === 'TAKEN') {
          Text('✓')
            .fontSize(Ds.tiny())
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.brand_primary'))
        } else if (item.dose.status === 'MISSED') {
          StatusDot({ color: $r('app.color.danger'), dotSize: 5 })
        }
      }
      .width('100%')

      Text(this.shortDrug(item.plan.drugName))
        .fontSize(Ds.caption())
        .fontWeight(FontWeight.Medium)
        .fontColor(item.dose.status === 'TAKEN'
          ? $r('app.color.text_tertiary') : $r('app.color.text_primary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
    }
    .constraintSize({ minWidth: 76, maxWidth: 96 })
    .padding({ left: 8, right: 8, top: 6, bottom: 6 })
    .borderRadius(10)
    .backgroundColor(this.isChipSelected(item)
      ? $r('app.color.brand_soft') : $r('app.color.bg_fill'))
    .border({
      width: this.isChipSelected(item) ? 1 : 0,
      color: $r('app.color.brand_primary')
    })
    .accessibilityText(
      `服药时段 ${Formatters.hhmm(item.dose.plannedTime)} ${Formatters.doseStatus(item.dose.status)}`)
    .onClick(() => {
      this.selectedDoseId = item.dose.id;
    })
  }

  @Builder
  heroCard() {
    Column() {
      Row({ space: 14 }) {
        Stack() {
          Progress({
            value: Math.max(0, Math.min(1, this.ringValue)) * 100,
            total: 100,
            type: ProgressType.Ring
          })
            .width(92)
            .height(92)
            .color($r('app.color.brand_primary'))
            .style({ strokeWidth: 7.5 })
            .backgroundColor($r('app.color.progress_track'))

          RingProgress({
            progress: this.innerRatio(),
            ringSize: 64,
            stroke: 5.5,
            color: $r('app.color.text_tertiary')
          }) {
            Column({ space: 1 }) {
              Text(this.ringCenterText())
                .fontSize(Ds.fs(18))
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.text_primary'))
                .maxLines(1)
              Text(this.ringCenterCaption())
                .fontSize(Ds.tiny())
                .fontColor($r('app.color.text_tertiary'))
                .maxLines(1)
            }
            .alignItems(HorizontalAlign.Center)
          }
        }
        .width(92)
        .height(92)
        .accessibilityText(`今日服药 ${this.store.todayTaken}/${this.store.todayTotal}，今日已服`)

        Column({ space: 2 }) {
          if (this.store.todayTotal === 0) {
            Text('今日暂无用药计划')
              .fontSize(Ds.fs(16))
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary'))
              .maxLines(2)
            Text('添加计划后按点提醒')
              .fontSize(Ds.caption())
              .fontColor($r('app.color.text_secondary'))
              .maxLines(2)
            Row() {
              PillButton({
                label: '新建用药计划',
                compact: true,
                fullWidth: false,
                onTap: () => this.onOpenPlanEdit('')
              })
            }
            .margin({ top: 8 })
          } else if (this.allDone()) {
            Row({ space: 6 }) {
              Image($r('app.media.ic_check'))
                .width(16)
                .height(16)
                .fillColor($r('app.color.brand_primary'))
              Text('今日服药已完成')
                .fontSize(Ds.fs(16))
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.text_primary'))
                .maxLines(2)
            }
            .alignItems(VerticalAlign.Center)
            Text(`共 ${this.store.todayTotal} 次 · 已全部确认`)
              .fontSize(Ds.caption())
              .fontColor($r('app.color.text_secondary'))
              .maxLines(2)
            Text('明日按时提醒')
              .fontSize(Ds.tiny())
              .fontColor($r('app.color.text_tertiary'))
          } else {
            Row({ space: 6 }) {
              if (this.activeIsMissed()) {
                StatusDot({ color: $r('app.color.danger'), dotSize: 6 })
              }
              Text(this.activeTimeLabel())
                .fontSize(Ds.caption())
                .fontColor(this.activeIsMissed()
                  ? $r('app.color.danger') : $r('app.color.text_secondary'))
                .maxLines(1)
            }
            .alignItems(VerticalAlign.Center)

            Text(this.activeDrugName())
              .fontSize(Ds.sheetTitle())
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            Text(this.activeDoseText())
              .fontSize(Ds.control())
              .fontColor($r('app.color.text_secondary'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            Row({ space: 8 }) {
              if (this.activeTaken()) {
                Text('✓ 已记录')
                  .fontSize(Ds.control())
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.brand_primary'))
              } else {
                PillButton({
                  label: '✓ 已服',
                  compact: true,
                  fullWidth: false,
                  active: !this.busy,
                  onTap: () => {
                    const item: DoseItem | null = this.activeDose();
                    if (item !== null) this.confirmDose(item.dose.id);
                  }
                })
              }
            }
            .margin({ top: 8 })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.store.todayTotal > 0) {
        Divider()
          .color($r('app.color.separator'))
          .strokeWidth(0.5)
          .margin({ top: 12, bottom: 8 })

        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.store.todayDoses, (item: DoseItem) => {
              this.doseChip(item)
            }, (item: DoseItem) => item.dose.id)
          }
        }
      .align(Alignment.Top)
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
        .height(Ds.vp(46))
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 16, bottom: 12 })
    .borderRadius(Ds.radiusCard)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 0.8, color: $r('app.color.card_border') })
    .shadow(CARD_SHADOW)
    .margin({ top: 4 })
  }

  @Builder
  vitalRow(row: VitalRow) {
    Row({ space: 10 }) {
      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(row.name)
            .fontSize(Ds.listLabel())
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
          if (row.warn) {
            StatusDot({ color: $r('app.color.warn'), dotSize: 5 })
          }
        }
        .alignItems(VerticalAlign.Center)

        Text(row.context.length > 0 ? `${row.context} · ${row.time}` : row.time)
          .fontSize(Ds.caption())
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(1)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Sparkline({
        values: row.points,
        color: row.warn ? $r('app.color.warn') : $r('app.color.chart_line'),
        canvasWidth: 54,
        canvasHeight: 22,
        isDark: this.store.isDark
      })

      Row({ space: 2 }) {
        Text(row.value)
          .fontSize(Ds.fs(17))
          .fontWeight(FontWeight.Medium)
          .fontColor(row.warn ? $r('app.color.warn') : $r('app.color.text_primary'))
          .maxLines(1)
        Text(row.unit)
          .fontSize(Ds.tiny())
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(1)
      }
      .alignItems(VerticalAlign.Bottom)

      Image($r('app.media.ic_chevron_right'))
        .width(16)
        .height(16)
        .fillColor($r('app.color.text_tertiary'))
    }
    .width('100%')
    .height(Ds.rowHeightNow())
    .padding({ left: 14, right: 12 })
    .accessibilityText(`${row.name} ${row.value} ${row.unit}，查看趋势`)
    .onClick(() => this.onOpenVitals(row.type))
  }

  @Builder
  followUpCard(item: FollowUpReminder) {
    GroupCard({ pad: 0 }) {
      Row({ space: 12 }) {
        Column() {
          Image($r('app.media.ic_bell'))
            .width(17)
            .height(17)
            .fillColor($r('app.color.brand_primary'))
        }
        .width(34)
        .height(34)
        .borderRadius(10)
        .backgroundColor($r('app.color.brand_soft'))
        .justifyContent(FlexAlign.Center)

        Column({ space: 3 }) {
          Text(this.followUpTitle(item))
            .fontSize(Ds.listLabel())
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(item.dueDate)
            .fontSize(Ds.caption())
            .fontColor($r('app.color.text_tertiary'))
            .maxLines(1)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Image($r('app.media.ic_chevron_right'))
          .width(16)
          .height(16)
          .fillColor($r('app.color.text_tertiary'))
      }
      .width('100%')
      .padding({ left: 14, right: 12, top: 12, bottom: 12 })
      .alignItems(VerticalAlign.Center)
      .accessibilityText(`复查提醒 ${this.followUpTitle(item)} ${item.dueDate}`)
      .onClick(() => this.onOpenFollowUp())

      if (item.reportId.length > 0) {
        RowDivider({ indent: 14 })
        Row() {
          Text('查看对应报告')
            .fontSize(Ds.control())
            .fontColor($r('app.color.brand_primary'))
            .layoutWeight(1)
          Image($r('app.media.ic_chevron_right'))
            .width(16)
            .height(16)
            .fillColor($r('app.color.text_tertiary'))
        }
        .width('100%')
        .height(40)
        .padding({ left: 14, right: 12 })
        .alignItems(VerticalAlign.Center)
        .accessibilityText('查看复查对应的报告')
        .onClick(() => this.onOpenReport(item.reportId))
      }
    }
  }

  @Builder
  planEntry() {
    GroupCard({ pad: 0 }) {
      RowItem({
        icon: $r('app.media.ic_pill'),
        title: '用药计划',
        subtitle: this.store.plans.length > 0
          ? `${this.store.plans.length} 个计划 · 今日 ${this.store.todayTotal} 次`
          : '暂无计划，点击新建',
        value: '管理',
        rowHeight: Ds.rowHeightNow(),
        onTap: () => {
          this.showPlansSheet = true;
        }
      })
    }
  }

  @Builder
  scanEntry() {
    GroupCard({ pad: 0 }) {
      RowItem({
        icon: $r('app.media.ic_camera'),
        title: '扫描体检单',
        subtitle: '端侧识别，自动归档指标与复查日期',
        rowHeight: Ds.rowHeightNow(),
        onTap: () => this.onScan()
      })
    }
  }

  @Builder
  disclaimer() {
    Column({ space: 2 }) {
      if (this.expandedDisclaimer) {
        Text(AppConstants.DISCLAIMER)
          .fontSize(Ds.caption())
          .lineHeight(Ds.fs(18))
          .fontColor($r('app.color.text_primary'))
          .textAlign(TextAlign.Center)
          .width('100%')
      } else {
        InfoBanner({ text: AppConstants.DISCLAIMER_SHORT })
      }
    }
    .width('100%')
    .padding({ top: 2, bottom: 4 })
    .accessibilityText('合规声明，点击展开全文')
    .onClick(() => {
      this.expandedDisclaimer = !this.expandedDisclaimer;
    })
  }

  @Builder
  planRow(plan: MedicationPlan) {
    Row({ space: 10 }) {
      Column({ space: 3 }) {
        Text(plan.drugName)
          .fontSize(Ds.listLabel())
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(`${plan.dosageText} · ${this.timesText(plan)}`)
          .fontSize(Ds.caption())
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Column({ space: 2 }) {
        Text(Formatters.frequency(plan.frequency))
          .fontSize(Ds.caption())
          .fontColor($r('app.color.text_secondary'))
        Text(plan.isActive ? '进行中' : '已停用')
          .fontSize(Ds.tiny())
          .fontColor(plan.isActive ? $r('app.color.brand_primary') : $r('app.color.text_tertiary'))
      }
      .alignItems(HorizontalAlign.End)

      Image($r('app.media.ic_chevron_right'))
        .width(16)
        .height(16)
        .fillColor($r('app.color.text_tertiary'))
    }
    .width('100%')
    .padding({ left: 14, right: 12, top: 11, bottom: 11 })
    .accessibilityText(`${plan.drugName} 用药计划，点击编辑`)
    .onClick(() => {
      this.showPlansSheet = false;
      this.onOpenPlanEdit(plan.id);
    })
  }

  @Builder
  plansSheet() {
    Column() {
      SheetHeader({
        title: '用药计划',
        subtitle: `${this.memberName()} · ${this.store.plans.length} 个计划`,
        onClose: () => {
          this.showPlansSheet = false;
        }
      })

      Scroll() {
        Column({ space: 12 }) {
          if (this.store.plans.length === 0) {
            GroupCard({ pad: 0 }) {
              EmptyState({
                icon: $r('app.media.ic_pill'),
                title: '暂无用药计划',
                desc: '新建计划后按点提醒，支持餐前餐后与每日 / 隔日频次'
              })
            }
          } else {
            GroupCard({ pad: 0 }) {
              ForEach(this.store.plans, (plan: MedicationPlan, index: number) => {
                this.planRow(plan)
                if (index < this.store.plans.length - 1) {
                  RowDivider({ indent: 14 })
                }
              }, (plan: MedicationPlan) => plan.id)
            }
          }

          PillButton({
            label: '新建用药计划',
            onTap: () => {
              this.showPlansSheet = false;
              this.onOpenPlanEdit('');
            }
          })

          Row() {
            Text('查看服药历史')
              .fontSize(Ds.control())
              .fontColor($r('app.color.text_secondary'))
              .layoutWeight(1)
              .textAlign(TextAlign.Center)
          }
          .width('100%')
          .height(36)
          .accessibilityText('查看服药历史与依从率')
          .onClick(() => {
            this.showPlansSheet = false;
            this.onOpenPlans();
          })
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
  vitalSheet() {
    QuickVitalSheet({
      memberId: this.store.currentMemberId,
      onSaved: () => {
        this.showVitalSheet = false;
        FhToast.show('体征已保存');
      },
      onClose: () => {
        this.showVitalSheet = false;
      }
    })
  }

  build() {
    Column() {
      if (this.store.settings.liveViewEnabled && this.store.todayTotal > 0) {
        this.liveCapsule()
      }

      NavBar({
        title: '今日',
        showLock: true,
        trailingIcon: $r('app.media.ic_plus'),
        onTrailing: () => {
          this.showPlansSheet = true;
        },
        onLock: () => this.onOpenSecurity()
      })

      this.memberRow()

      Scroll() {
        Column({ space: 8 }) {
          this.heroCard()

          if (this.store.reports.length === 0) {
            this.scanEntry()
          }

          SectionTitle({
            title: '体征记录',
            action: '记体征',
            onAction: () => {
              this.showVitalSheet = true;
            }
          })

          if (this.vitalCount() === 0) {
            GroupCard({ pad: 0 }) {
              EmptyState({
                icon: $r('app.media.ic_vital'),
                title: '暂无体征记录',
                desc: '记录血压、血糖、心率与体重，观察日常变化',
                action: '记体征',
                onAction: () => {
                  this.showVitalSheet = true;
                }
              })
            }
          } else {
            GroupCard({ pad: 0 }) {
              ForEach(this.vitalRows(), (row: VitalRow, index: number) => {
                this.vitalRow(row)
                if (index < this.vitalCount() - 1) {
                  RowDivider({ indent: 14 })
                }
              }, (row: VitalRow) => row.id)
            }
          }

          ForEach(this.followUpItems(), (item: FollowUpReminder) => {
            SectionTitle({ title: '复查待办' })
            this.followUpCard(item)
          }, (item: FollowUpReminder) => item.id)

          SectionTitle({ title: '今日用药' })
          this.planEntry()

          this.disclaimer()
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
      .bindSheet(this.showVitalSheet, this.vitalSheet(), {
        height: '78%',
        dragBar: true,
        showClose: false,
        backgroundColor: $r('app.color.bg_sheet'),
        onDisappear: () => {
          this.showVitalSheet = false;
        }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_page'))
    .bindSheet(this.showPlansSheet, this.plansSheet(), {
      height: '72%',
      dragBar: true,
      showClose: false,
      backgroundColor: $r('app.color.bg_sheet'),
      onDisappear: () => {
        this.showPlansSheet = false;
      }
    })
  }
}
