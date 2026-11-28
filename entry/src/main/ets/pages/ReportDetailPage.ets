import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { Ds } from '../common/Design';
import { Formatters } from '../common/Formatters';
import {
  IndicatorFlag,
  LabIndicator,
  MedicalReport,
  ReportDetailParams,
  ReportType
} from '../common/Types';
import {
  EmptyState,
  FhToast,
  GroupCard,
  InfoBanner,
  KeyValueRow,
  PillButton,
  RowDivider,
  SectionTitle,
  SegmentTabs,
  SheetHeader,
  SubPageBar
} from '../components/DesignKit';
import { AppStore } from '../services/AppStore';
import { CryptoVault } from '../services/CryptoVault';

const TAG: string = 'FhReportDetailPage';

interface FlagChoice {
  value: string;
  label: string;
}

/** 报告详情：原图 / 结构化切换、逐项可编辑、低置信标黄、编辑报告信息、删除报告。 */
@Entry
@ComponentV2
struct ReportDetailPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local reportId: string = '';
  @Local segment: number = 1;
  @Local previewPaths: string[] = [];
  @Local hasImage: boolean = false;
  @Local hasPreview: boolean = false;

  // 底部编辑面板：mode = 'indicator' | 'meta'
  @Local showSheet: boolean = false;
  @Local sheetMode: string = 'indicator';
  @Local editingId: string = '';
  @Local editName: string = '';
  @Local editValueText: string = '';
  @Local editUnit: string = '';
  @Local editRefText: string = '';
  @Local editFlag: IndicatorFlag = 'NORMAL';

  @Local metaHospital: string = '';
  @Local metaDate: string = '';
  @Local metaType: ReportType = 'LAB';

  aboutToAppear(): void {
    this.store.refreshElderScale();
    const params = this.getUIContext().getRouter().getParams() as ReportDetailParams | undefined;
    if (params !== undefined) {
      this.reportId = params.reportId;
    }
    this.loadPreview();
  }

  onBackPress(): boolean {
    if (this.showSheet) {
      this.showSheet = false;
      return true;
    }
    this.getUIContext().getRouter().back();
    return true;
  }

  private report(): MedicalReport | null {
    return this.store.getReport(this.reportId);
  }

  /** 原图预览：加密相对路径先解密到 cacheDir 临时文件；未加密的原始 uri 直接展示。 */
  private async loadPreview(): Promise<void> {
    const rep = this.store.getReport(this.reportId);
    if (rep === null) return;
    this.hasImage = rep.imagePaths.length > 0;
    const preview: string[] = [];
    if (this.hasImage) {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      for (let i = 0; i < rep.imagePaths.length; i++) {
        const path: string = rep.imagePaths[i];
        if (path.startsWith('file://') || path.startsWith('datashare://')) {
          preview.push(path);
          continue;
        }
        try {
          const tempPath: string = await CryptoVault.decryptToTemp(ctx, path);
          if (tempPath.length > 0) {
            preview.push(tempPath.startsWith('file://') ? tempPath : `file://${tempPath}`);
          }
        } catch (e) {
          hilog.warn(0x0001, TAG, 'decrypt original failed');
        }
      }
    }
    this.previewPaths = preview;
    this.hasPreview = preview.length > 0;
    if (!this.hasImage) {
      this.segment = 1;
    }
  }

  private indicators(): LabIndicator[] {
    return this.store.reportIndicators(this.reportId);
  }

  private flagOptions(): FlagChoice[] {
    const normal: FlagChoice = { value: 'NORMAL', label: '正常' };
    const high: FlagChoice = { value: 'HIGH', label: '偏高' };
    const low: FlagChoice = { value: 'LOW', label: '偏低' };
    const critical: FlagChoice = { value: 'CRITICAL', label: '显著异常' };
    const unknown: FlagChoice = { value: 'UNKNOWN', label: '待核对' };
    return [normal, high, low, critical, unknown];
  }

  private openIndicator(ind: LabIndicator): void {
    this.editingId = ind.id;
    this.editName = ind.displayName;
    this.editValueText = ind.valueText.length > 0 ? ind.valueText : `${ind.valueNumeric}`;
    this.editUnit = ind.unit;
    this.editRefText = ind.refText;
    this.editFlag = ind.flag;
    this.sheetMode = 'indicator';
    this.showSheet = true;
  }

  private async saveIndicator(): Promise<void> {
    const list: LabIndicator[] = this.indicators();
    let target: LabIndicator | null = null;
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === this.editingId) {
        target = list[i];
        break;
      }
    }
    if (target === null) {
      this.showSheet = false;
      return;
    }
    if (this.editName.trim().length === 0) {
      FhToast.show('请填写指标名称');
      return;
    }
    const valueText: string = this.editValueText.trim();
    const numeric: number = parseFloat(valueText);
    const updated: LabIndicator = {
      id: target.id,
      reportId: target.reportId,
      memberId: target.memberId,
      standardCode: target.standardCode,
      displayName: this.editName.trim(),
      valueNumeric: Number.isFinite(numeric) ? numeric : target.valueNumeric,
      valueText: valueText,
      unit: this.editUnit.trim(),
      refLow: target.refLow,
      refHigh: target.refHigh,
      refText: this.editRefText.trim(),
      flag: this.editFlag,
      ocrConfidence: 1,
      examDate: target.examDate
    };
    try {
      await this.store.updateIndicator(updated);
      this.showSheet = false;
      FhToast.show('已保存指标');
    } catch (e) {
      hilog.error(0x0001, TAG, 'updateIndicator failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('保存失败，请重试');
    }
  }

  private openMeta(): void {
    const rep = this.report();
    if (rep === null) return;
    this.metaHospital = rep.hospitalName;
    this.metaDate = rep.examDate;
    this.metaType = rep.reportType;
    this.sheetMode = 'meta';
    this.showSheet = true;
  }

  private async saveMeta(): Promise<void> {
    if (this.metaHospital.trim().length === 0) {
      FhToast.show('请填写医院名称');
      return;
    }
    if (!/^\d{4}-\d{2}-\d{2}$/.test(this.metaDate) || Formatters.parseDate(this.metaDate) <= 0) {
      FhToast.show('日期格式应为 2026-01-01');
      return;
    }
    try {
      await this.store.updateReportMeta(this.reportId, this.metaHospital.trim(), this.metaDate, this.metaType);
      this.showSheet = false;
      FhToast.show('已更新报告信息');
    } catch (e) {
      hilog.error(0x0001, TAG, 'updateReportMeta failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('保存失败，请重试');
    }
  }

  private confirmDelete(): void {
    const rep = this.report();
    if (rep === null) return;
    this.getUIContext().showAlertDialog({
      title: '删除这份报告？',
      message: `${Formatters.reportType(rep.reportType)} · ${rep.hospitalName}\n报告下的 ${rep.indicatorCount} 项指标与趋势点会一并删除，无法恢复。`,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除报告',
        fontColor: $r('app.color.danger'),
        action: () => {
          this.deleteReport();
        }
      }
    });
  }

  private async deleteReport(): Promise<void> {
    try {
      await this.store.deleteReport(this.reportId);
      FhToast.show('已删除报告');
      this.getUIContext().getRouter().back();
    } catch (e) {
      hilog.error(0x0001, TAG, 'deleteReport failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('删除失败，请重试');
    }
  }

  @Builder
  headerCard(rep: MedicalReport) {
    Column({ space: 0 }) {
      Row() {
        Text(Formatters.reportType(rep.reportType))
          .fontSize(Ds.fs(13))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.brand_primary'))
          .padding({ left: 10, right: 10, top: 3, bottom: 3 })
          .borderRadius(Ds.radiusPill)
          .backgroundColor($r('app.color.brand_soft'))
        Blank()
        if (rep.abnormalCount > 0) {
          Text(`${rep.abnormalCount} 项异常`)
            .fontSize(Ds.caption())
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.warn'))
        } else {
          Text('未见异常')
            .fontSize(Ds.caption())
            .fontColor($r('app.color.success'))
        }
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12 })

      KeyValueRow({ label: '医疗机构', value: rep.hospitalName })
      KeyValueRow({ label: '采样日期', value: rep.examDate })
      if (rep.department.length > 0) {
        KeyValueRow({ label: '科室', value: rep.department })
      }
      KeyValueRow({ label: '指标数量', value: `${rep.indicatorCount} 项` })
      if (rep.followUpDate.length > 0) {
        KeyValueRow({ label: '复查日期', value: `${rep.followUpDate}（${Formatters.followUpText(rep.followUpDate)}）` })
      }
    }
    .width('100%')
  }

  @Builder
  indicatorRow(ind: LabIndicator) {
    Row({ space: 10 }) {
      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(ind.displayName)
            .fontSize(Ds.fs(14))
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (ind.ocrConfidence < 0.8) {
            Text('请核对')
              .fontSize(Ds.tiny())
              .fontColor($r('app.color.warn'))
              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
              .borderRadius(4)
              .backgroundColor($r('app.color.bg_fill'))
          }
        }
        Text(`参考 ${Formatters.refRange(ind.refLow, ind.refHigh, ind.refText)}${ind.unit.length > 0 ? ' ' + ind.unit : ''}`)
          .fontSize(Ds.tiny())
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Text(ind.valueText.length > 0 ? ind.valueText : `${ind.valueNumeric}`)
        .fontSize(Ds.fs(16))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
      Text(Formatters.flagArrow(ind.flag))
        .fontSize(Ds.fs(14))
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.warn'))
        .width(14)
      Image($r('app.media.ic_edit'))
        .width(15)
        .height(15)
        .fillColor($r('app.color.text_tertiary'))
    }
    .width('100%')
    .height(Ds.vp(58))
    .padding({ left: 14, right: 14 })
    .alignItems(VerticalAlign.Center)
    .border({
      width: { left: ind.ocrConfidence < 0.8 ? 2 : 0 },
      color: $r('app.color.warn')
    })
    .accessibilityText(`编辑指标 ${ind.displayName}`)
    .onClick(() => {
      this.openIndicator(ind);
    })
  }

  @Builder
  originalView() {
    Column({ space: 10 }) {
      if (this.hasPreview) {
        ForEach(this.previewPaths, (path: string, index: number) => {
          Image(path)
            .width('100%')
            .borderRadius(Ds.radiusCard)
            .objectFit(ImageFit.Contain)
            .backgroundColor($r('app.color.bg_card'))
            .accessibilityText(`报告原图第 ${index + 1} 页`)
        }, (path: string) => path)
      } else {
        GroupCard({ pad: 0 }) {
          EmptyState({
            icon: $r('app.media.ic_lock'),
            title: '原图已端侧加密保存',
            desc: '报告原图使用系统密钥加密存放在本机沙箱，当前版本暂不支持在应用内预览'
          })
        }
      }
    }
    .width('100%')
  }

  @Builder
  indicatorEditSheet() {
    Column({ space: 12 }) {
      SheetHeader({
        title: '编辑指标',
        subtitle: '修改后立即更新趋势与异常统计',
        onClose: () => {
          this.showSheet = false;
        }
      })
      Column({ space: 8 }) {
        this.formLabel('指标名称')
        TextInput({ text: this.editName, placeholder: '如：空腹血糖' })
          .width('100%')
          .height(40)
          .fontSize(Ds.fs(14))
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.input_bg'))
          .borderRadius(Ds.radiusInput)
          .padding({ left: 10, right: 10 })
          .onChange((text: string) => {
            this.editName = text;
          })
        this.formLabel('数值')
        TextInput({ text: this.editValueText, placeholder: '如：6.8' })
          .width('100%')
          .height(40)
          .fontSize(Ds.fs(14))
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.input_bg'))
          .borderRadius(Ds.radiusInput)
          .padding({ left: 10, right: 10 })
          .onChange((text: string) => {
            this.editValueText = text;
          })
        this.formLabel('单位')
        TextInput({ text: this.editUnit, placeholder: '如：mmol/L' })
          .width('100%')
          .height(40)
          .fontSize(Ds.fs(14))
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.input_bg'))
          .borderRadius(Ds.radiusInput)
          .padding({ left: 10, right: 10 })
          .onChange((text: string) => {
            this.editUnit = text;
          })
        this.formLabel('参考区间')
        TextInput({ text: this.editRefText, placeholder: '如：3.9–6.1' })
          .width('100%')
          .height(40)
          .fontSize(Ds.fs(14))
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.input_bg'))
          .borderRadius(Ds.radiusInput)
          .padding({ left: 10, right: 10 })
          .onChange((text: string) => {
            this.editRefText = text;
          })
        this.formLabel('异常标记')
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.flagOptions(), (item: FlagChoice) => {
            Text(item.label)
              .fontSize(Ds.control())
              .fontColor(this.editFlag === item.value
                ? $r('app.color.brand_primary') : $r('app.color.text_secondary'))
              .height(30)
              .padding({ left: 12, right: 12 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Ds.radiusPill)
              .backgroundColor(this.editFlag === item.value
                ? $r('app.color.brand_soft') : $r('app.color.bg_fill'))
              .accessibilityText(item.label)
              .onClick(() => {
                this.editFlag = this.flagOf(item.value);
              })
          }, (item: FlagChoice) => item.value)
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: Ds.gutter, right: Ds.gutter })
      .alignItems(HorizontalAlign.Start)

      Column() {
        PillButton({
          label: '保存指标',
          onTap: () => {
            this.saveIndicator();
          }
        })
      }
      .width('100%')
      .padding({ left: Ds.gutter, right: Ds.gutter, bottom: 16 })

      Blank().height(4)
    }
    .width('100%')
  }

  private flagOf(value: string): IndicatorFlag {
    if (value === 'HIGH') return 'HIGH';
    if (value === 'LOW') return 'LOW';
    if (value === 'CRITICAL') return 'CRITICAL';
    if (value === 'UNKNOWN') return 'UNKNOWN';
    return 'NORMAL';
  }

  @Builder
  formLabel(text: string) {
    Text(text)
      .fontSize(Ds.caption())
      .fontColor($r('app.color.text_secondary'))
      .width('100%')
  }

  @Builder
  metaEditSheet() {
    Column({ space: 12 }) {
      SheetHeader({
        title: '编辑报告信息',
        subtitle: '不影响已归档的指标数值',
        onClose: () => {
          this.showSheet = false;
        }
      })
      Column({ space: 8 }) {
        this.formLabel('医疗机构')
        TextInput({ text: this.metaHospital, placeholder: '医院名称' })
          .width('100%')
          .height(40)
          .fontSize(Ds.fs(14))
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.input_bg'))
          .borderRadius(Ds.radiusInput)
          .padding({ left: 10, right: 10 })
          .onChange((text: string) => {
            this.metaHospital = text;
          })
        this.formLabel('采样日期（YYYY-MM-DD）')
        TextInput({ text: this.metaDate, placeholder: '2026-01-01' })
          .width('100%')
          .height(40)
          .fontSize(Ds.fs(14))
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.input_bg'))
          .borderRadius(Ds.radiusInput)
          .padding({ left: 10, right: 10 })
          .onChange((text: string) => {
            this.metaDate = text;
          })
        this.formLabel('报告类型')
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(Formatters.reportTypes(), (type: ReportType) => {
            Text(Formatters.reportType(type))
              .fontSize(Ds.control())
              .fontColor(this.metaType === type
                ? $r('app.color.brand_primary') : $r('app.color.text_secondary'))
              .height(30)
              .padding({ left: 12, right: 12 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Ds.radiusPill)
              .backgroundColor(this.metaType === type
                ? $r('app.color.brand_soft') : $r('app.color.bg_fill'))
              .accessibilityText(Formatters.reportType(type))
              .onClick(() => {
                this.metaType = type;
              })
          }, (type: ReportType) => type)
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: Ds.gutter, right: Ds.gutter })
      .alignItems(HorizontalAlign.Start)

      Column() {
        PillButton({
          label: '保存',
          onTap: () => {
            this.saveMeta();
          }
        })
      }
      .width('100%')
      .padding({ left: Ds.gutter, right: Ds.gutter, bottom: 16 })
    }
    .width('100%')
  }

  @Builder
  sheetBody() {
    if (this.sheetMode === 'indicator') {
      this.indicatorEditSheet()
    } else {
      this.metaEditSheet()
    }
  }

  build() {
    Column() {
      SubPageBar({
        title: '报告详情',
        rightText: '编辑',
        onRight: () => {
          this.openMeta();
        },
        onBack: () => {
          this.getUIContext().getRouter().back();
        }
      })

      if (this.report() === null) {
        Column() {
          EmptyState({
            icon: $r('app.media.ic_report'),
            title: '报告不存在',
            desc: '可能已被删除',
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
            GroupCard({ pad: 0 }) {
              this.headerCard(this.report() as MedicalReport)
            }

            if (this.hasImage) {
              SegmentTabs({
                options: ['原图', '结构化'],
                selected: this.segment,
                onChange: (index: number) => {
                  this.segment = index;
                }
              })
            }

            if (this.segment === 0 && this.hasImage) {
              this.originalView()
            } else if (this.indicators().length === 0) {
              GroupCard({ pad: 0 }) {
                EmptyState({
                  icon: $r('app.media.ic_report'),
                  title: '未提取到指标',
                  desc: '可编辑报告信息，或重新扫描归档'
                })
              }
            } else {
              SectionTitle({ title: `指标明细（${this.indicators().length}）`, action: '编辑信息', onAction: () => {
                this.openMeta();
              } })
              GroupCard({ pad: 0 }) {
                ForEach(this.indicators(), (ind: LabIndicator, index: number) => {
                  this.indicatorRow(ind)
                  if (index < this.indicators().length - 1) {
                    RowDivider({ indent: 14 })
                  }
                }, (ind: LabIndicator) => ind.id)
              }
            }

            GroupCard({ pad: 0 }) {
              Row() {
                Image($r('app.media.ic_edit'))
                  .width(16)
                  .height(16)
                  .fillColor($r('app.color.text_primary'))
                Text('编辑报告信息')
                  .fontSize(Ds.listLabel())
                  .fontColor($r('app.color.text_primary'))
                  .margin({ left: 10 })
              }
              .width('100%')
              .height(Ds.rowHeightNow())
              .padding({ left: 14, right: 14 })
              .accessibilityText('编辑报告信息')
              .onClick(() => {
                this.openMeta();
              })
              RowDivider({ indent: 14 })
              Row() {
                Image($r('app.media.ic_trash'))
                  .width(16)
                  .height(16)
                  .fillColor($r('app.color.danger'))
                Text('删除报告')
                  .fontSize(Ds.listLabel())
                  .fontColor($r('app.color.danger'))
                  .margin({ left: 10 })
              }
              .width('100%')
              .height(Ds.rowHeightNow())
              .padding({ left: 14, right: 14 })
              .accessibilityText('删除报告')
              .onClick(() => {
                this.confirmDelete();
              })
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

        Column({ space: 6 }) {
          // 底部常驻免责声明（结果页必须出现，不只依赖滚动内容）
          Text(AppConstants.DISCLAIMER_SHORT)
            .fontSize(Ds.tiny())
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
            .textAlign(TextAlign.Center)
          PillButton({
            label: '编辑报告信息',
            onTap: () => {
              this.openMeta();
            }
          })
        }
        .width('100%')
        .padding({ left: Ds.gutter, right: Ds.gutter, top: 6, bottom: 16 })
        .backgroundColor($r('app.color.bg_page'))
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_page'))
    .bindSheet(this.showSheet, this.sheetBody(), {
      height: SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: false,
      backgroundColor: $r('app.color.bg_sheet'),
      onDisappear: () => {
        this.showSheet = false;
      }
    })
  }
}
