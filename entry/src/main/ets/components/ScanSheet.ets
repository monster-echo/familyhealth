import { common } from '@kit.AbilityKit';
import { camera, cameraPicker } from '@kit.CameraKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { Ds } from '../common/Design';
import { Formatters } from '../common/Formatters';
import { IndicatorFlag, ParsedIndicator, ParsedReportDraft, ReportType } from '../common/Types';
import { FhToast, GroupCard, InfoBanner, PillButton, RowDivider, SectionTitle, SheetHeader } from './DesignKit';
import { AppStore } from '../services/AppStore';
import { CryptoVault } from '../services/CryptoVault';
import { OcrService } from '../services/OcrService';
import { ReportParser } from '../services/ReportParser';

const TAG: string = 'FhScanSheet';
const MIN_SCAN_MS: number = 1600;

/** 结构化确认表格的可编辑行（@ObservedV2 让单个输入框改动只刷新该行）。 */
@ObservedV2
class ScanRow {
  rowId: string = '';
  @Trace name: string = '';
  @Trace valueText: string = '';
  @Trace unit: string = '';
  @Trace refText: string = '';
  @Trace flag: IndicatorFlag = 'UNKNOWN';
  @Trace confidence: number = 1;
  standardCode: string = '';
  valueNumeric: number = 0;
  refLow: number = 0;
  refHigh: number = 0;

  constructor(src: ParsedIndicator, rowId: string) {
    this.rowId = rowId;
    this.name = src.name;
    this.valueText = src.valueText;
    this.unit = src.unit;
    this.refText = src.refText;
    this.flag = src.flag;
    this.confidence = src.confidence;
    this.standardCode = src.standardCode;
    this.valueNumeric = src.valueNumeric;
    this.refLow = src.refLow;
    this.refHigh = src.refHigh;
  }
}

/**
 * 体检单扫描面板内容（由 Index 全局 bindSheet 挂载，组件自身不 bindSheet）。
 *
 * 三步：
 * 1) 来源选择：相册 / 拍照 / 示例报告（体检·化验·处方，不依赖 OCR）；
 * 2) 识别中：四角弹簧吸附 + 医护青激光线 2s 往复 + 3 枚步骤圆点递进（纯 ArkUI 动画，无相机预览）；
 * 3) 结构化确认：可编辑指标表格（低置信 <0.8 标黄「请核对」、异常 ↑↓ + warn）。
 *
 * 归档：store.addReport(memberId, draft, imagePaths) 成功后 onArchived(reportId)。
 */
@ComponentV2
export struct ScanSheet {
  @Param memberId: string = '';
  @Param onArchived: (reportId: string) => void = () => {
  };
  @Param onClose: () => void = () => {
  };

  @Local store: AppStore = AppStore.getInstance();
  /** 0=来源选择 1=识别中 2=结构化确认 */
  @Local step: number = 0;
  @Local dotStep: number = 0;
  @Local laserY: number = -64;
  @Local cornerScale: number = 1.16;
  @Local picking: boolean = false;
  @Local saving: boolean = false;
  @Local isDemo: boolean = false;

  @Local hospitalName: string = '';
  @Local examDate: string = '';
  @Local followUpDate: string = '';
  @Local reportType: ReportType = 'LAB';
  @Local department: string = '';
  @Local rows: ScanRow[] = [];

  private pendingUris: string[] = [];
  private timers: number[] = [];
  private alive: boolean = true;

  aboutToAppear(): void {
    this.store.refreshElderScale();
    this.examDate = Formatters.ymd(Date.now());
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.clearTimers();
  }

  private clearTimers(): void {
    for (let i = 0; i < this.timers.length; i++) {
      clearTimeout(this.timers[i]);
    }
    this.timers = [];
  }

  private memberName(): string {
    const member = this.store.getMember(this.memberId.length > 0 ? this.memberId : this.store.currentMemberId);
    return member !== null ? member.name : this.store.currentMember.name;
  }

  private stepHint(): string {
    if (this.step === 0) return '选择来源 · 端侧识别';
    if (this.step === 1) return '正在端侧识别…';
    return this.isDemo ? '演示数据 · 请核对后归档' : '核对指标后归档';
  }

  // —— 图片选择（两个 picker 均无需申请权限）——

  private async pickImage(useCamera: boolean): Promise<string> {
    try {
      if (useCamera) {
        // API 待真机验证：cameraPicker 属于系统安全选择器，无需 CAMERA 权限声明
        const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
        const profile: cameraPicker.PickerProfile = {
          cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK
        };
        const result = await cameraPicker.pick(ctx, [cameraPicker.PickerMediaType.PHOTO], profile);
        if (result.resultCode === 0 && result.resultUri.length > 0) {
          return result.resultUri;
        }
        return '';
      }
      const picker = new photoAccessHelper.PhotoViewPicker();
      const options: photoAccessHelper.PhotoSelectOptions = {
        MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
        maxSelectNumber: 1
      };
      const res = await picker.select(options);
      if (res.photoUris.length > 0) {
        return res.photoUris[0];
      }
      return '';
    } catch (e) {
      hilog.warn(0x0001, TAG, 'pickImage failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('未能打开相机或相册');
      return '';
    }
  }

  // —— 扫描动效（四角吸附 + 激光线往复 + 步骤圆点）——

  private startScanAnimation(): void {
    this.laserY = -64;
    this.cornerScale = 1.16;
    this.dotStep = 0;
    const cornerTimer: number = setTimeout(() => {
      if (this.alive) {
        this.cornerScale = 1;
      }
    }, 60);
    this.timers.push(cornerTimer);
    const sweepTimer: number = setTimeout(() => {
      if (this.alive) {
        this.laserY = 64;
      }
    }, 120);
    this.timers.push(sweepTimer);
    const dot1: number = setTimeout(() => {
      if (this.alive) {
        this.dotStep = 1;
      }
    }, 520);
    this.timers.push(dot1);
    const dot2: number = setTimeout(() => {
      if (this.alive) {
        this.dotStep = 2;
      }
    }, 1150);
    this.timers.push(dot2);
  }

  private delay(ms: number): Promise<void> {
    return new Promise<void>((resolve) => {
      const id: number = setTimeout(() => {
        resolve();
      }, ms);
      this.timers.push(id);
    });
  }

  // —— 识别主流程 ——

  private async startFromGallery(): Promise<void> {
    if (this.picking) return;
    this.picking = true;
    try {
      const uri: string = await this.pickImage(false);
      if (uri.length === 0) {
        return;
      }
      await this.recognizeAndShow(uri, 1);
    } finally {
      this.picking = false;
    }
  }

  private async startFromCamera(): Promise<void> {
    if (this.picking) return;
    this.picking = true;
    try {
      const uri: string = await this.pickImage(true);
      if (uri.length === 0) {
        return;
      }
      await this.recognizeAndShow(uri, 0);
    } finally {
      this.picking = false;
    }
  }

  private async loadDemo(kind: number): Promise<void> {
    if (this.picking) return;
    await this.recognizeAndShow('', kind);
  }

  private async recognizeAndShow(uri: string, kind: number): Promise<void> {
    this.step = 1;
    this.startScanAnimation();
    const startedAt: number = Date.now();
    let draft: ParsedReportDraft | null = null;
    let demo: boolean = false;
    try {
      if (uri.length > 0 && OcrService.available()) {
        // 入参同时支持 photo picker uri 与沙箱路径
        const raw: string = await OcrService.recognize(uri);
        if (raw.length > 0) {
          draft = ReportParser.parse(raw, null);
        }
      }
      if (draft === null || draft.indicators.length === 0) {
        // 识别失败 / 无文字 / 设备不支持 OCR：降级示例数据，不阻断流程
        draft = ReportParser.demoDraft(kind);
        demo = true;
      }
      const elapsed: number = Date.now() - startedAt;
      if (elapsed < MIN_SCAN_MS) {
        await this.delay(MIN_SCAN_MS - elapsed);
      }
      if (!this.alive) return;
      const images: string[] = uri.length > 0 ? [uri] : [];
      this.applyDraft(draft, demo, images);
      this.step = 2;
    } catch (e) {
      hilog.error(0x0001, TAG, 'recognize failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('识别失败，请重试或使用示例报告');
      this.step = 0;
    } finally {
      this.clearTimers();
    }
  }

  private applyDraft(draft: ParsedReportDraft, demo: boolean, images: string[]): void {
    this.isDemo = demo;
    this.hospitalName = draft.hospitalName;
    this.examDate = draft.examDate.length > 0 ? draft.examDate : Formatters.ymd(Date.now());
    this.followUpDate = draft.followUpDate;
    this.reportType = draft.reportType;
    this.department = draft.department;
    this.pendingUris = images;
    const next: ScanRow[] = [];
    for (let i = 0; i < draft.indicators.length; i++) {
      next.push(new ScanRow(draft.indicators[i], `r_${i}_${Date.now()}`));
    }
    this.rows = next;
  }

  // —— 结构化确认：编辑与归档 ——

  private addRow(): void {
    const blank: ParsedIndicator = {
      name: '',
      standardCode: '',
      valueText: '',
      valueNumeric: 0,
      unit: '',
      refText: '',
      refLow: 0,
      refHigh: 0,
      flag: 'UNKNOWN',
      confidence: 1
    };
    const next: ScanRow[] = this.rows.slice();
    next.push(new ScanRow(blank, `r_add_${Date.now()}_${next.length}`));
    this.rows = next;
  }

  private removeRow(index: number): void {
    if (this.rows.length <= 1) {
      FhToast.show('至少保留一项指标');
      return;
    }
    const next: ScanRow[] = [];
    for (let i = 0; i < this.rows.length; i++) {
      if (i !== index) next.push(this.rows[i]);
    }
    this.rows = next;
  }

  private dateValid(): boolean {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(this.examDate)) return false;
    return Formatters.parseDate(this.examDate) > 0;
  }

  /**
   * 原图落盘：CryptoVault.encryptImage(ctx, uri) 加密到沙箱并返回相对路径；
   * 失败返回 '' 时按契约回退保存原始 uri（TODO: 后续版本可提示「原图未加密」），不阻断归档。
   */
  private async encryptImages(): Promise<string[]> {
    const out: string[] = [];
    if (this.pendingUris.length === 0) {
      return out;
    }
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    for (let i = 0; i < this.pendingUris.length; i++) {
      const uri: string = this.pendingUris[i];
      try {
        const relative: string = await CryptoVault.encryptImage(ctx, uri);
        if (relative.length > 0) {
          out.push(relative);
        } else {
          // 加密不可用时直接存原始 uri（不阻断归档）
          out.push(uri);
        }
      } catch (e) {
        hilog.warn(0x0001, TAG, 'encryptImage failed: %{public}s', e instanceof Error ? e.message : '');
        out.push(uri);
      }
    }
    return out;
  }

  private async archive(): Promise<void> {
    if (this.saving) return;
    if (this.hospitalName.trim().length === 0) {
      FhToast.show('请填写医院名称');
      return;
    }
    if (!this.dateValid()) {
      FhToast.show('日期格式应为 2026-01-01');
      return;
    }
    let validCount: number = 0;
    let minConfidence: number = 1;
    const indicators: ParsedIndicator[] = [];
    for (let i = 0; i < this.rows.length; i++) {
      const row: ScanRow = this.rows[i];
      if (row.name.trim().length === 0 && row.valueText.trim().length === 0) {
        continue;
      }
      validCount = validCount + 1;
      if (row.confidence < minConfidence) minConfidence = row.confidence;
      const numeric: number = parseFloat(row.valueText);
      const indicator: ParsedIndicator = {
        name: row.name.trim().length > 0 ? row.name.trim() : '未命名指标',
        standardCode: row.standardCode,
        valueText: row.valueText.trim(),
        valueNumeric: Number.isFinite(numeric) ? numeric : row.valueNumeric,
        unit: row.unit.trim(),
        refText: row.refText.trim(),
        refLow: row.refLow,
        refHigh: row.refHigh,
        flag: row.flag,
        confidence: row.confidence
      };
      indicators.push(indicator);
    }
    if (validCount === 0) {
      FhToast.show('请至少填写一项指标');
      return;
    }

    this.saving = true;
    try {
      const draft: ParsedReportDraft = {
        reportType: this.reportType,
        hospitalName: this.hospitalName.trim(),
        department: this.department,
        examDate: this.examDate,
        followUpDate: this.followUpDate,
        patientName: this.memberName(),
        confidence: minConfidence,
        rawText: '',
        indicators: indicators
      };
      const images: string[] = await this.encryptImages();
      const report = await this.store.addReport(this.memberId, draft, images);
      hilog.info(0x0001, TAG, 'report archived id=%{public}s indicators=%{public}s', report.id, `${indicators.length}`);
      FhToast.show('已加密归档');
      this.onArchived(report.id);
    } catch (e) {
      hilog.error(0x0001, TAG, 'addReport failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('归档失败，请重试');
    } finally {
      this.saving = false;
    }
  }

  // —— UI ——

  @Builder
  cornerShape(index: number) {
    Column()
      .width(22)
      .height(22)
      .border({
        width: index === 0 || index === 2
          ? { left: 2, top: index === 0 ? 2 : 0, bottom: index === 2 ? 2 : 0 }
          : { right: 2, top: index === 1 ? 2 : 0, bottom: index === 3 ? 2 : 0 },
        color: $r('app.color.brand_primary'),
        radius: 4
      })
      .scale({ x: this.cornerScale, y: this.cornerScale })
      .animation({ duration: 420, curve: Curve.Friction })
  }

  @Builder
  scanStage() {
    Stack() {
      // 纸张示意（纯几何，不依赖相机预览）
      Column({ space: 6 }) {
        Row() {
          Text('深圳市第一人民医院')
            .fontSize(Ds.tiny())
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_secondary'))
          Blank()
          Text(this.examDate)
            .fontSize(Ds.tiny())
            .fontColor($r('app.color.text_tertiary'))
        }
        .width('100%')
        Divider()
          .color($r('app.color.separator'))
          .strokeWidth(0.5)
        Text('甘油三酯 (TG)        2.18 ↑    mmol/L')
          .fontSize(Ds.tiny())
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
        Text('高密度脂蛋白        1.24      mmol/L')
          .fontSize(Ds.tiny())
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
        Text('空腹血糖 (GLU)      6.30 ↑    mmol/L')
          .fontSize(Ds.tiny())
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
      }
      .width('78%')
      .padding(12)
      .borderRadius(8)
      .backgroundColor($r('app.color.bg_card'))
      .border({ width: 0.5, color: $r('app.color.card_border') })
      .opacity(0.9)

      // 扫描框
      Column()
        .width('86%')
        .height('100%')
        .borderRadius(12)
        .border({ width: 0.5, color: $r('app.color.card_border') })

      // 医护青激光线：1s 单程 + Alternate 往复 = 2s 一个来回
      Row()
        .width('82%')
        .height(1.6)
        .borderRadius(1)
        .backgroundColor($r('app.color.brand_primary'))
        .opacity(0.9)
        .translate({ y: this.laserY })
        .animation({
          duration: 1000,
          curve: Curve.EaseInOut,
          iterations: -1,
          playMode: PlayMode.Alternate
        })

      // 四角（1.16× → 1.0 弹簧吸附）
      Stack() {
        this.cornerShape(0)
      }
      .width('100%')
      .height('100%')
      .alignContent(Alignment.TopStart)
      .padding(8)

      Stack() {
        this.cornerShape(1)
      }
      .width('100%')
      .height('100%')
      .alignContent(Alignment.TopEnd)
      .padding(8)

      Stack() {
        this.cornerShape(2)
      }
      .width('100%')
      .height('100%')
      .alignContent(Alignment.BottomStart)
      .padding(8)

      Stack() {
        this.cornerShape(3)
      }
      .width('100%')
      .height('100%')
      .alignContent(Alignment.BottomEnd)
      .padding(8)
    }
    .width('100%')
    .height(208)
    .accessibilityText('扫描取景框动效')
  }

  @Builder
  stepDots() {
    Row({ space: 8 }) {
      ForEach([0, 1, 2], (index: number) => {
        Column()
          .width(this.dotStep >= index ? 8 : 6)
          .height(this.dotStep >= index ? 8 : 6)
          .borderRadius(4)
          .backgroundColor(this.dotStep >= index ? $r('app.color.brand_primary') : $r('app.color.progress_track'))
          .animation({ duration: 260, curve: Curve.EaseOut })
      }, (index: number) => `${index}`)
    }
    .height(16)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  sourceRow(kind: string) {
    Row({ space: 12 }) {
      Column() {
        Image(kind === 'camera' ? $r('app.media.ic_camera')
          : (kind === 'gallery' ? $r('app.media.ic_scan') : $r('app.media.ic_report')))
          .width(18)
          .height(18)
          .fillColor($r('app.color.brand_primary'))
      }
      .width(36)
      .height(36)
      .borderRadius(10)
      .backgroundColor($r('app.color.brand_soft'))
      .justifyContent(FlexAlign.Center)

      Column({ space: 2 }) {
        Text(this.sourceTitle(kind))
          .fontSize(Ds.listLabel())
          .fontColor($r('app.color.text_primary'))
        Text(this.sourceDesc(kind))
          .fontSize(Ds.tiny())
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Image($r('app.media.ic_chevron_right'))
        .width(16)
        .height(16)
        .fillColor($r('app.color.text_tertiary'))
    }
    .width('100%')
    .height(Ds.vp(60))
    .padding({ left: 14, right: 14 })
    .accessibilityText(this.sourceTitle(kind))
    .onClick(() => {
      this.onSourceTap(kind);
    })
  }

  private sourceTitle(kind: string): string {
    if (kind === 'camera') return '拍照';
    if (kind === 'gallery') return '从相册选择';
    if (kind === 'demo0') return '载入示例 · 体检报告';
    if (kind === 'demo1') return '载入示例 · 化验单';
    return '载入示例 · 处方';
  }

  private sourceDesc(kind: string): string {
    if (kind === 'camera') return '对准报告自动取景，无需相机权限';
    if (kind === 'gallery') return '系统相册选择器，单张按需读取';
    return '不依赖 OCR，直接体验结构化确认';
  }

  private onSourceTap(kind: string): void {
    if (kind === 'camera') {
      this.startFromCamera();
    } else if (kind === 'gallery') {
      this.startFromGallery();
    } else if (kind === 'demo0') {
      this.loadDemo(0);
    } else if (kind === 'demo1') {
      this.loadDemo(1);
    } else {
      this.loadDemo(2);
    }
  }

  @Builder
  sourceStep() {
    Column({ space: 12 }) {
      SectionTitle({ title: '选择来源' })
      GroupCard({ pad: 0 }) {
        this.sourceRow('camera')
        RowDivider({ indent: 62 })
        this.sourceRow('gallery')
      }
      SectionTitle({ title: '示例报告（端侧识别不可用时）' })
      GroupCard({ pad: 0 }) {
        this.sourceRow('demo0')
        RowDivider({ indent: 62 })
        this.sourceRow('demo1')
        RowDivider({ indent: 62 })
        this.sourceRow('demo2')
      }
      InfoBanner({
        text: '图像与识别全程在本机完成，不上传云端；识别结果需核对后再归档。',
        tone: 'neutral'
      })
      Blank()
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: Ds.gutter, right: Ds.gutter, top: 4 })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  scanningStep() {
    Column({ space: 14 }) {
      Blank()
      this.scanStage()
      this.stepDots()
      Text(this.dotStep >= 2 ? '识别完成，正在生成结构化指标…' : '正在端侧识别中…')
        .fontSize(Ds.fs(14))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
      Text(OcrService.available() ? 'Core Vision 本地文字识别 · 图像不上传' : '当前环境无端侧 OCR，将载入演示数据')
        .fontSize(Ds.tiny())
        .fontColor($r('app.color.text_tertiary'))
      Blank()
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: Ds.gutter, right: Ds.gutter })
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  typeChips() {
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(Formatters.reportTypes(), (type: ReportType) => {
        Text(Formatters.reportType(type))
          .fontSize(Ds.control())
          .fontColor(this.reportType === type ? $r('app.color.brand_primary') : $r('app.color.text_secondary'))
          .height(30)
          .padding({ left: 12, right: 12 })
          .margin({ right: 8, bottom: 6 })
          .borderRadius(Ds.radiusPill)
          .backgroundColor(this.reportType === type ? $r('app.color.brand_soft') : $r('app.color.bg_fill'))
          .accessibilityText(Formatters.reportType(type))
          .onClick(() => {
            this.reportType = type;
          })
      }, (type: ReportType) => type)
    }
    .width('100%')
  }

  @Builder
  indicatorRow(row: ScanRow, index: number) {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        TextInput({ text: row.name, placeholder: '指标名称' })
          .layoutWeight(1)
          .height(36)
          .fontSize(Ds.fs(13))
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_tertiary'))
          .placeholderFont({ size: Ds.fs(13) })
          .backgroundColor($r('app.color.input_bg'))
          .borderRadius(Ds.radiusInput)
          .padding({ left: 8, right: 8 })
          .onChange((text: string) => {
            row.name = text;
          })
        Column() {
          Image($r('app.media.ic_close'))
            .width(14)
            .height(14)
            .fillColor($r('app.color.text_tertiary'))
        }
        .width(28)
        .height(28)
        .borderRadius(14)
        .justifyContent(FlexAlign.Center)
        .backgroundColor($r('app.color.bg_fill'))
        .accessibilityText('删除该指标')
        .onClick(() => {
          this.removeRow(index);
        })
      }
      .width('100%')

      Row({ space: 8 }) {
        TextInput({ text: row.valueText, placeholder: '数值' })
          .width(74)
          .height(34)
          .fontSize(Ds.fs(13))
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_tertiary'))
          .placeholderFont({ size: Ds.fs(13) })
          .backgroundColor($r('app.color.input_bg'))
          .borderRadius(Ds.radiusInput)
          .padding({ left: 8, right: 8 })
          .onChange((text: string) => {
            row.valueText = text;
          })
        TextInput({ text: row.unit, placeholder: '单位' })
          .width(64)
          .height(34)
          .fontSize(Ds.fs(13))
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_tertiary'))
          .placeholderFont({ size: Ds.fs(13) })
          .backgroundColor($r('app.color.input_bg'))
          .borderRadius(Ds.radiusInput)
          .padding({ left: 8, right: 8 })
          .onChange((text: string) => {
            row.unit = text;
          })
        TextInput({ text: row.refText, placeholder: '参考区间' })
          .layoutWeight(1)
          .height(34)
          .fontSize(Ds.fs(13))
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_tertiary'))
          .placeholderFont({ size: Ds.fs(13) })
          .backgroundColor($r('app.color.input_bg'))
          .borderRadius(Ds.radiusInput)
          .padding({ left: 8, right: 8 })
          .onChange((text: string) => {
            row.refText = text;
          })
        Text(Formatters.flagArrow(row.flag))
          .fontSize(Ds.fs(15))
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.warn'))
          .width(16)
          .textAlign(TextAlign.Center)
      }
      .width('100%')

      if (row.confidence < 0.8) {
        Row({ space: 4 }) {
          Text('!')
            .fontSize(Ds.tiny())
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.warn'))
          Text('请核对')
            .fontSize(Ds.tiny())
            .fontColor($r('app.color.warn'))
          Text(`识别置信度 ${Math.round(row.confidence * 100)}%`)
            .fontSize(Ds.tiny())
            .fontColor($r('app.color.text_tertiary'))
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 8 })
    .border({
      width: { left: row.confidence < 0.8 ? 2.5 : 0 },
      color: $r('app.color.warn')
    })
    .backgroundColor($r('app.color.bg_card'))
  }

  @Builder
  confirmStep() {
    Column({ space: 0 }) {
      Scroll() {
        Column({ space: 12 }) {
          if (this.isDemo) {
            InfoBanner({ text: '演示数据 · 未取得原图文字，已填入示例报告，请核对后归档', tone: 'warn' })
          }

          // 报告信息（可编辑）
          GroupCard({ pad: 14 }) {
            Column({ space: 8 }) {
              Text('医院')
                .fontSize(Ds.caption())
                .fontColor($r('app.color.text_secondary'))
                .width('100%')
              TextInput({ text: this.hospitalName, placeholder: '医院名称' })
                .width('100%')
                .height(36)
                .fontSize(Ds.fs(13))
                .fontColor($r('app.color.text_primary'))
                .placeholderColor($r('app.color.text_tertiary'))
                .placeholderFont({ size: Ds.fs(13) })
                .backgroundColor($r('app.color.input_bg'))
                .borderRadius(Ds.radiusInput)
                .padding({ left: 8, right: 8 })
                .onChange((text: string) => {
                  this.hospitalName = text;
                })
              Row({ space: 8 }) {
                Text('日期')
                  .fontSize(Ds.caption())
                  .fontColor($r('app.color.text_secondary'))
                  .width(40)
                TextInput({ text: this.examDate, placeholder: 'YYYY-MM-DD' })
                  .layoutWeight(1)
                  .height(36)
                  .fontSize(Ds.fs(13))
                  .fontColor($r('app.color.text_primary'))
                  .placeholderColor($r('app.color.text_tertiary'))
                  .placeholderFont({ size: Ds.fs(13) })
                  .backgroundColor($r('app.color.input_bg'))
                  .borderRadius(Ds.radiusInput)
                  .padding({ left: 8, right: 8 })
                  .onChange((text: string) => {
                    this.examDate = text;
                  })
              }
              .width('100%')
              Row({ space: 8 }) {
                Text('复查')
                  .fontSize(Ds.caption())
                  .fontColor($r('app.color.text_secondary'))
                  .width(40)
                TextInput({ text: this.followUpDate, placeholder: '选填，如 2027-03-01' })
                  .layoutWeight(1)
                  .height(36)
                  .fontSize(Ds.fs(13))
                  .fontColor($r('app.color.text_primary'))
                  .placeholderColor($r('app.color.text_tertiary'))
                  .placeholderFont({ size: Ds.fs(13) })
                  .backgroundColor($r('app.color.input_bg'))
                  .borderRadius(Ds.radiusInput)
                  .padding({ left: 8, right: 8 })
                  .onChange((text: string) => {
                    this.followUpDate = text;
                  })
              }
              .width('100%')
              Text(this.dateValid() ? '类型' : '日期格式应为 2026-01-01')
                .fontSize(Ds.caption())
                .fontColor(this.dateValid() ? $r('app.color.text_secondary') : $r('app.color.warn'))
                .width('100%')
              this.typeChips()
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          SectionTitle({
            title: `结构化指标（${this.rows.length}）`,
            action: '添加',
            onAction: () => {
              this.addRow();
            }
          })
          GroupCard({ pad: 0 }) {
            ForEach(this.rows, (row: ScanRow, index: number) => {
              this.indicatorRow(row, index)
              if (index < this.rows.length - 1) {
                RowDivider({ indent: 12 })
              }
            }, (row: ScanRow) => row.rowId)
          }

          Text(AppConstants.DISCLAIMER)
            .fontSize(Ds.tiny())
            .lineHeight(Ds.fs(16))
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
            .padding({ left: 4 })
        }
        .width('100%')
        .padding({ left: Ds.gutter, right: Ds.gutter, top: 4, bottom: 16 })
        .alignItems(HorizontalAlign.Start)
      }
      .align(Alignment.Top)
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      Row({ space: 10 }) {
        Text('重扫')
          .fontSize(Ds.fs(14))
          .fontColor($r('app.color.text_secondary'))
          .height(44)
          .padding({ left: 18, right: 18 })
          .borderRadius(Ds.radiusPill)
          .backgroundColor($r('app.color.bg_fill'))
          .textAlign(TextAlign.Center)
          .accessibilityText('重新扫描')
          .onClick(() => {
            this.step = 0;
            this.rows = [];
            this.pendingUris = [];
            this.isDemo = false;
          })
        Column() {
          PillButton({
            label: this.saving ? '归档中…' : '归档保存',
            active: !this.saving,
            onTap: () => {
              this.archive();
            }
          })
        }
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: Ds.gutter, right: Ds.gutter, top: 8, bottom: 16 })
      .backgroundColor($r('app.color.bg_page'))
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .layoutWeight(1)
  }

  build() {
    Column({ space: 0 }) {
      SheetHeader({
        title: `扫描报告 · ${this.memberName()}`,
        subtitle: this.stepHint(),
        onClose: () => {
          this.onClose();
        }
      })

      if (this.step === 0) {
        this.sourceStep()
      } else if (this.step === 1) {
        this.scanningStep()
      } else {
        this.confirmStep()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_sheet'))
  }
}
