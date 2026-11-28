import { common } from '@kit.AbilityKit';
import { camera, cameraPicker } from '@kit.CameraKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { Ds } from '../common/Design';
import { Formatters } from '../common/Formatters';
import { MealTiming, MedFrequency, MedicationPlan, PlanEditParams } from '../common/Types';
import {
  EmptyState,
  FhToast,
  GroupCard,
  InfoBanner,
  PillButton,
  RowDivider,
  SectionTitle,
  SheetHeader,
  SubPageBar
} from '../components/DesignKit';
import { AppStore } from '../services/AppStore';
import { OcrService } from '../services/OcrService';
import { DrugDraft, ReportParser } from '../services/ReportParser';

const TAG: string = 'FhPlanEditPage';

interface ChoiceItem {
  value: string;
  label: string;
}

/** 用药计划编辑 / 新建：药品、剂量、餐前后、每日时间、频次、起止日期、漏服宽限、拍药盒识别。 */
@Entry
@ComponentV2
struct PlanEditPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local memberId: string = '';
  @Local planId: string = '';
  @Local drugName: string = '';
  @Local dosageText: string = '';
  @Local mealTiming: MealTiming = 'BEFORE_MEAL';
  @Local frequency: MedFrequency = 'DAILY';
  @Local scheduleTimes: string[] = ['08:00', '20:00'];
  @Local startDate: string = '';
  @Local endDate: string = '';
  @Local graceMinutes: number = 30;
  @Local newTime: string = '';
  @Local saving: boolean = false;
  @Local showDrugSheet: boolean = false;
  @Local recognizing: boolean = false;
  @Local demoDrug: boolean = false;
  @Local createdAt: number = 0;
  @Local isActive: boolean = true;

  aboutToAppear(): void {
    this.store.refreshElderScale();
    const params = this.getUIContext().getRouter().getParams() as PlanEditParams | undefined;
    if (params !== undefined) {
      this.memberId = params.memberId;
      this.planId = params.planId;
    }
    if (this.memberId.length === 0) {
      this.memberId = this.store.currentMember.id;
    }
    this.startDate = Formatters.ymd(Date.now());
    if (this.planId.length > 0) {
      const plan: MedicationPlan | null = this.store.getPlan(this.planId);
      if (plan !== null) {
        this.drugName = plan.drugName;
        this.dosageText = plan.dosageText;
        this.mealTiming = plan.mealTiming;
        this.frequency = plan.frequency;
        this.scheduleTimes = plan.scheduleTimes.slice();
        this.startDate = plan.startDate;
        this.endDate = plan.endDate;
        this.graceMinutes = plan.graceMinutes;
        this.createdAt = plan.createdAt;
        this.isActive = plan.isActive;
      }
    }
  }

  onBackPress(): boolean {
    if (this.showDrugSheet) {
      this.showDrugSheet = false;
      return true;
    }
    this.getUIContext().getRouter().back();
    return true;
  }

  private title(): string {
    return this.planId.length === 0 ? '新建用药计划' : '编辑用药计划';
  }

  private memberName(): string {
    const member = this.store.getMember(this.memberId);
    return member !== null ? member.name : this.store.currentMember.name;
  }

  private mealOptions(): ChoiceItem[] {
    const before: ChoiceItem = { value: 'BEFORE_MEAL', label: '餐前' };
    const after: ChoiceItem = { value: 'AFTER_MEAL', label: '餐后' };
    const bed: ChoiceItem = { value: 'BEDTIME', label: '睡前' };
    const any: ChoiceItem = { value: 'ANYTIME', label: '随时' };
    return [before, after, bed, any];
  }

  private frequencyOptions(): ChoiceItem[] {
    const daily: ChoiceItem = { value: 'DAILY', label: '每日' };
    const other: ChoiceItem = { value: 'EVERY_OTHER_DAY', label: '隔日' };
    const weekly: ChoiceItem = { value: 'WEEKLY', label: '每周' };
    return [daily, other, weekly];
  }

  private pickMeal(value: string): void {
    if (value === 'AFTER_MEAL') {
      this.mealTiming = 'AFTER_MEAL';
    } else if (value === 'BEDTIME') {
      this.mealTiming = 'BEDTIME';
    } else if (value === 'ANYTIME') {
      this.mealTiming = 'ANYTIME';
    } else {
      this.mealTiming = 'BEFORE_MEAL';
    }
  }

  private pickFrequency(value: string): void {
    if (value === 'EVERY_OTHER_DAY') {
      this.frequency = 'EVERY_OTHER_DAY';
    } else if (value === 'WEEKLY') {
      this.frequency = 'WEEKLY';
    } else {
      this.frequency = 'DAILY';
    }
  }

  private timeValid(text: string): boolean {
    return /^([01]\d|2[0-3]):[0-5]\d$/.test(text);
  }

  private addTime(): void {
    const t: string = this.newTime.trim();
    if (!this.timeValid(t)) {
      FhToast.show('时间格式应为 HH:mm');
      return;
    }
    for (let i = 0; i < this.scheduleTimes.length; i++) {
      if (this.scheduleTimes[i] === t) {
        FhToast.show('该时间已添加');
        return;
      }
    }
    const next: string[] = this.scheduleTimes.slice();
    next.push(t);
    next.sort((a: string, b: string) => a.localeCompare(b));
    this.scheduleTimes = next;
    this.newTime = '';
  }

  private quickAdd(t: string): void {
    for (let i = 0; i < this.scheduleTimes.length; i++) {
      if (this.scheduleTimes[i] === t) return;
    }
    const next: string[] = this.scheduleTimes.slice();
    next.push(t);
    next.sort((a: string, b: string) => a.localeCompare(b));
    this.scheduleTimes = next;
  }

  private removeTime(t: string): void {
    if (this.scheduleTimes.length <= 1) {
      FhToast.show('至少保留一个服药时间');
      return;
    }
    const next: string[] = [];
    for (let i = 0; i < this.scheduleTimes.length; i++) {
      if (this.scheduleTimes[i] !== t) next.push(this.scheduleTimes[i]);
    }
    this.scheduleTimes = next;
  }

  private dateValid(dateStr: string): boolean {
    if (dateStr.length === 0) return true;
    if (!/^\d{4}-\d{2}-\d{2}$/.test(dateStr)) return false;
    return Formatters.parseDate(dateStr) > 0;
  }

  private async save(): Promise<void> {
    if (this.saving) return;
    if (this.drugName.trim().length === 0) {
      FhToast.show('请填写药品名称');
      return;
    }
    if (this.scheduleTimes.length === 0) {
      FhToast.show('请至少添加一个服药时间');
      return;
    }
    if (!this.dateValid(this.startDate) || !this.dateValid(this.endDate)) {
      FhToast.show('日期格式应为 2026-01-01');
      return;
    }
    if (this.endDate.length > 0 && Formatters.parseDate(this.endDate) < Formatters.parseDate(this.startDate)) {
      FhToast.show('结束日期不能早于开始日期');
      return;
    }
    this.saving = true;
    try {
      const plan: MedicationPlan = {
        id: this.planId.length > 0 ? this.planId : `plan_${Date.now()}`,
        memberId: this.memberId,
        drugName: this.drugName.trim(),
        dosageText: this.dosageText.trim().length > 0 ? this.dosageText.trim() : '1片',
        mealTiming: this.mealTiming,
        scheduleTimes: this.scheduleTimes.slice(),
        frequency: this.frequency,
        startDate: this.startDate,
        endDate: this.endDate,
        graceMinutes: this.graceMinutes,
        isActive: this.planId.length > 0 ? this.isActive : true,
        note: '',
        createdAt: this.createdAt > 0 ? this.createdAt : Date.now()
      };
      await this.store.savePlan(plan);
      FhToast.show(this.planId.length > 0 ? '已保存计划' : '已添加用药计划');
      this.getUIContext().getRouter().back();
    } catch (e) {
      hilog.error(0x0001, TAG, 'savePlan failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('保存失败，请重试');
    } finally {
      this.saving = false;
    }
  }

  private confirmDelete(): void {
    this.getUIContext().showAlertDialog({
      title: '删除用药计划？',
      message: '删除后今日未服记录与系统代理提醒都会移除，历史打卡记录保留。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: $r('app.color.danger'),
        action: () => {
          this.deletePlan();
        }
      }
    });
  }

  private async deletePlan(): Promise<void> {
    try {
      await this.store.deletePlan(this.planId);
      FhToast.show('已删除计划');
      this.getUIContext().getRouter().back();
    } catch (e) {
      hilog.error(0x0001, TAG, 'deletePlan failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('删除失败，请重试');
    }
  }

  private async toggleActive(): Promise<void> {
    try {
      await this.store.setPlanActive(this.planId, !this.isActive);
      FhToast.show(this.isActive ? '已停用计划' : '已启用计划');
      this.getUIContext().getRouter().back();
    } catch (e) {
      hilog.error(0x0001, TAG, 'setPlanActive failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('操作失败，请重试');
    }
  }

  /** 拍照 / 相册选图：两个 picker 都不需要声明权限。 */
  private async pickImage(useCamera: boolean): Promise<string> {
    try {
      if (useCamera) {
        // cameraPicker 无需相机权限（API 待真机验证）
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
      // PhotoViewPicker 是系统安全选择器，无需 READ_IMAGEVIDEO 权限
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

  /** 药盒识别：OCR → ReportParser.drugFromText；失败时用示例药品并提示。 */
  private async recognizeDrug(useCamera: boolean): Promise<void> {
    if (this.recognizing) return;
    this.showDrugSheet = false;
    this.recognizing = true;
    this.demoDrug = false;
    try {
      const uri: string = await this.pickImage(useCamera);
      if (uri.length === 0) {
        return;
      }
      let raw: string = '';
      if (OcrService.available()) {
        raw = await OcrService.recognize(uri);
      }
      let drug: DrugDraft | null = null;
      if (raw.length > 0) {
        drug = ReportParser.drugFromText(raw);
      }
      if (drug === null || drug.drugName.length === 0) {
        // 识别失败降级：示例药品，不阻断保存流程
        drug = ReportParser.drugFromText('苯磺酸氨氯地平片 5mg 每日一次 餐后服用');
        this.demoDrug = true;
        FhToast.show('未识别到药名，已填入示例');
      }
      this.drugName = drug.drugName;
      this.dosageText = drug.dosageText;
      this.mealTiming = drug.mealTiming;
      hilog.info(0x0001, TAG, 'drug recognized name=%{public}s confidence=%{public}s',
        drug.drugName, `${drug.confidence}`);
    } catch (e) {
      hilog.error(0x0001, TAG, 'recognizeDrug failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('识别失败，请手动填写');
    } finally {
      this.recognizing = false;
    }
  }

  @Builder
  chips(kind: string, options: ChoiceItem[], selected: string) {
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(options, (item: ChoiceItem) => {
        Text(item.label)
          .fontSize(Ds.control())
          .fontColor(selected === item.value ? $r('app.color.brand_primary') : $r('app.color.text_secondary'))
          .height(32)
          .padding({ left: 14, right: 14 })
          .margin({ right: 8, bottom: 8 })
          .borderRadius(Ds.radiusPill)
          .backgroundColor(selected === item.value ? $r('app.color.brand_soft') : $r('app.color.bg_fill'))
          .accessibilityText(item.label)
          .onClick(() => {
            if (kind === 'meal') {
              this.pickMeal(item.value);
            } else {
              this.pickFrequency(item.value);
            }
          })
      }, (item: ChoiceItem) => item.value)
    }
    .width('100%')
  }

  @Builder
  drugSheet() {
    Column({ space: 10 }) {
      SheetHeader({
        title: '拍药盒识别',
        subtitle: '识别药名与剂量后自动填入',
        onClose: () => {
          this.showDrugSheet = false;
        }
      })
      Row({ space: 10 }) {
        Column() {
          PillButton({
            label: '拍照识别',
            compact: true,
            onTap: () => {
              this.recognizeDrug(true);
            }
          })
        }
        .layoutWeight(1)
        Column() {
          PillButton({
            label: '从相册选择',
            variant: 'ghost',
            compact: true,
            onTap: () => {
              this.recognizeDrug(false);
            }
          })
        }
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: Ds.gutter, right: Ds.gutter })

      Text('识别在本机端侧完成，药盒照片不上传云端；识别不出时可手动填写。')
        .fontSize(Ds.tiny())
        .lineHeight(Ds.fs(16))
        .fontColor($r('app.color.text_tertiary'))
        .padding({ left: Ds.gutter, right: Ds.gutter, bottom: 16 })
        .width('100%')
    }
    .width('100%')
  }

  build() {
    Column() {
      SubPageBar({
        title: this.title(),
        onBack: () => {
          this.getUIContext().getRouter().back();
        }
      })

      Scroll() {
        Column({ space: 12 }) {
          Text(`${this.memberName()} 的用药计划`)
            .fontSize(Ds.caption())
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
            .padding({ left: 4 })

          // 药品信息
          GroupCard({ pad: 0 }) {
            Column({ space: 4 }) {
              Row() {
                Text('药品名称')
                  .fontSize(Ds.caption())
                  .fontColor($r('app.color.text_secondary'))
                  .layoutWeight(1)
                Text(this.recognizing ? '识别中…' : '拍药盒')
                  .fontSize(Ds.control())
                  .fontColor($r('app.color.brand_primary'))
                  .accessibilityText('拍药盒识别')
                  .onClick(() => {
                    if (!this.recognizing) {
                      this.showDrugSheet = true;
                    }
                  })
              }
              .width('100%')

              TextInput({ text: this.drugName, placeholder: '如：盐酸二甲双胍片' })
                .width('100%')
                .height(40)
                .fontSize(Ds.fs(14))
                .fontColor($r('app.color.text_primary'))
                .placeholderColor($r('app.color.text_tertiary'))
                .placeholderFont({ size: Ds.fs(14) })
                .backgroundColor($r('app.color.input_bg'))
                .borderRadius(Ds.radiusInput)
                .padding({ left: 10, right: 10 })
                .onChange((text: string) => {
                  this.drugName = text;
                })

              if (this.demoDrug) {
                InfoBanner({ text: '当前为演示药品，请核对后修改', tone: 'warn' })
              }
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 10, bottom: 8 })
            .alignItems(HorizontalAlign.Start)

            RowDivider({ indent: 14 })
            Column({ space: 4 }) {
              Text('剂量（如 0.5g · 1片）')
                .fontSize(Ds.caption())
                .fontColor($r('app.color.text_secondary'))
                .width('100%')
              TextInput({ text: this.dosageText, placeholder: '0.5g · 1片' })
                .width('100%')
                .height(40)
                .fontSize(Ds.fs(14))
                .fontColor($r('app.color.text_primary'))
                .placeholderColor($r('app.color.text_tertiary'))
                .placeholderFont({ size: Ds.fs(14) })
                .backgroundColor($r('app.color.input_bg'))
                .borderRadius(Ds.radiusInput)
                .padding({ left: 10, right: 10 })
                .onChange((text: string) => {
                  this.dosageText = text;
                })
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 10, bottom: 10 })
            .alignItems(HorizontalAlign.Start)

            RowDivider({ indent: 14 })
            Column({ space: 4 }) {
              Text('服药时机')
                .fontSize(Ds.caption())
                .fontColor($r('app.color.text_secondary'))
                .width('100%')
                .margin({ bottom: 6 })
              this.chips('meal', this.mealOptions(), this.mealTiming)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 10, bottom: 2 })
            .alignItems(HorizontalAlign.Start)
          }

          // 每日时间
          SectionTitle({ title: `每日时间（${this.scheduleTimes.length} 次）` })
          GroupCard({ pad: 14 }) {
            Column({ space: 10 }) {
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.scheduleTimes, (t: string) => {
                  Row({ space: 6 }) {
                    Text(t)
                      .fontSize(Ds.control())
                      .fontColor($r('app.color.brand_primary'))
                    Text('✕')
                      .fontSize(Ds.tiny())
                      .fontColor($r('app.color.brand_primary'))
                  }
                  .height(32)
                  .padding({ left: 12, right: 12 })
                  .margin({ right: 8, bottom: 8 })
                  .borderRadius(Ds.radiusPill)
                  .backgroundColor($r('app.color.brand_soft'))
                  .accessibilityText(`删除时间 ${t}`)
                  .onClick(() => {
                    this.removeTime(t);
                  })
                }, (t: string) => t)
              }
              .width('100%')

              Row({ space: 8 }) {
                TextInput({ text: this.newTime, placeholder: 'HH:mm，如 12:30' })
                  .layoutWeight(1)
                  .height(36)
                  .fontSize(Ds.fs(13))
                  .fontColor($r('app.color.text_primary'))
                  .placeholderColor($r('app.color.text_tertiary'))
                  .placeholderFont({ size: Ds.fs(13) })
                  .backgroundColor($r('app.color.input_bg'))
                  .borderRadius(Ds.radiusInput)
                  .padding({ left: 10, right: 10 })
                  .onChange((text: string) => {
                    this.newTime = text;
                  })
                Text('添加')
                  .fontSize(Ds.control())
                  .fontColor($r('app.color.brand_primary'))
                  .height(36)
                  .padding({ left: 12, right: 12 })
                  .borderRadius(Ds.radiusPill)
                  .backgroundColor($r('app.color.brand_soft'))
                  .accessibilityText('添加服药时间')
                  .onClick(() => {
                    this.addTime();
                  })
              }
              .width('100%')

              Row({ space: 8 }) {
                Text('常用')
                  .fontSize(Ds.tiny())
                  .fontColor($r('app.color.text_tertiary'))
                ForEach(['08:00', '12:00', '20:00'], (t: string) => {
                  Text(t)
                    .fontSize(Ds.tiny())
                    .fontColor($r('app.color.text_secondary'))
                    .height(26)
                    .padding({ left: 10, right: 10 })
                    .borderRadius(Ds.radiusPill)
                    .backgroundColor($r('app.color.bg_fill'))
                    .accessibilityText(`快捷添加 ${t}`)
                    .onClick(() => {
                      this.quickAdd(t);
                    })
                }, (t: string) => t)
              }
              .width('100%')
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          // 频次
          SectionTitle({ title: '频次' })
          GroupCard({ pad: 14 }) {
            this.chips('freq', this.frequencyOptions(), this.frequency)
          }

          // 起止日期
          SectionTitle({ title: '起止日期' })
          GroupCard({ pad: 14 }) {
            Column({ space: 10 }) {
              Row({ space: 8 }) {
                Text('开始')
                  .fontSize(Ds.caption())
                  .fontColor($r('app.color.text_secondary'))
                  .width(48)
                TextInput({ text: this.startDate, placeholder: '2026-01-01' })
                  .layoutWeight(1)
                  .height(38)
                  .fontSize(Ds.fs(13))
                  .fontColor($r('app.color.text_primary'))
                  .placeholderColor($r('app.color.text_tertiary'))
                  .placeholderFont({ size: Ds.fs(13) })
                  .backgroundColor($r('app.color.input_bg'))
                  .borderRadius(Ds.radiusInput)
                  .padding({ left: 10, right: 10 })
                  .onChange((text: string) => {
                    this.startDate = text;
                  })
              }
              .width('100%')

              Row({ space: 8 }) {
                Text('结束')
                  .fontSize(Ds.caption())
                  .fontColor($r('app.color.text_secondary'))
                  .width(48)
                TextInput({ text: this.endDate, placeholder: '留空表示长期服用' })
                  .layoutWeight(1)
                  .height(38)
                  .fontSize(Ds.fs(13))
                  .fontColor($r('app.color.text_primary'))
                  .placeholderColor($r('app.color.text_tertiary'))
                  .placeholderFont({ size: Ds.fs(13) })
                  .backgroundColor($r('app.color.input_bg'))
                  .borderRadius(Ds.radiusInput)
                  .padding({ left: 10, right: 10 })
                  .onChange((text: string) => {
                    this.endDate = text;
                  })
              }
              .width('100%')

              if (this.endDate.length > 0) {
                Text('清除结束日期（恢复长期）')
                  .fontSize(Ds.tiny())
                  .fontColor($r('app.color.brand_primary'))
                  .accessibilityText('清除结束日期')
                  .onClick(() => {
                    this.endDate = '';
                  })
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          // 漏服宽限
          SectionTitle({ title: '漏服宽限' })
          GroupCard({ pad: 14 }) {
            Column({ space: 4 }) {
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(AppConstants.GRACE_OPTIONS, (minutes: number) => {
                  Text(`${minutes} 分钟`)
                    .fontSize(Ds.control())
                    .fontColor(this.graceMinutes === minutes
                      ? $r('app.color.brand_primary') : $r('app.color.text_secondary'))
                    .height(32)
                    .padding({ left: 14, right: 14 })
                    .margin({ right: 8, bottom: 8 })
                    .borderRadius(Ds.radiusPill)
                    .backgroundColor(this.graceMinutes === minutes
                      ? $r('app.color.brand_soft') : $r('app.color.bg_fill'))
                    .accessibilityText(`漏服宽限 ${minutes} 分钟`)
                    .onClick(() => {
                      this.graceMinutes = minutes;
                    })
                }, (minutes: number) => `${minutes}`)
              }
              .width('100%')
              Text('超过宽限时间未确认，才计为漏服并通知守护人。')
                .fontSize(Ds.tiny())
                .fontColor($r('app.color.text_tertiary'))
                .width('100%')
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          // 编辑态操作
          if (this.planId.length > 0) {
            GroupCard({ pad: 0 }) {
              Row() {
                if (this.isActive) {
                  Image($r('app.media.ic_clock'))
                    .width(16)
                    .height(16)
                    .fillColor($r('app.color.text_secondary'))
                } else {
                  Image($r('app.media.ic_check'))
                    .width(16)
                    .height(16)
                    .fillColor($r('app.color.text_secondary'))
                }
                Text(this.isActive ? '停用该计划' : '重新启用计划')
                  .fontSize(Ds.listLabel())
                  .fontColor($r('app.color.text_primary'))
                  .margin({ left: 10 })
              }
              .width('100%')
              .height(Ds.rowHeightNow())
              .padding({ left: 14, right: 14 })
              .accessibilityText(this.isActive ? '停用该计划' : '重新启用计划')
              .onClick(() => {
                this.toggleActive();
              })
              RowDivider({ indent: 14 })
              Row() {
                Image($r('app.media.ic_trash'))
                  .width(16)
                  .height(16)
                  .fillColor($r('app.color.danger'))
                Text('删除计划')
                  .fontSize(Ds.listLabel())
                  .fontColor($r('app.color.danger'))
                  .margin({ left: 10 })
              }
              .width('100%')
              .height(Ds.rowHeightNow())
              .padding({ left: 14, right: 14 })
              .accessibilityText('删除计划')
              .onClick(() => {
                this.confirmDelete();
              })
            }
          } else {
            GroupCard({ pad: 0 }) {
              EmptyState({
                icon: $r('app.media.ic_pill'),
                title: '保存后自动生成今日提醒',
                desc: '按服药时间触发系统代理提醒，手表与桌面卡片同步显示'
              })
            }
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

      Row() {
        PillButton({
          label: this.saving ? '保存中…' : '保存计划',
          active: !this.saving && !this.recognizing,
          onTap: () => {
            this.save();
          }
        })
      }
      .width('100%')
      .padding({ left: Ds.gutter, right: Ds.gutter, top: 8, bottom: 16 })
      .backgroundColor($r('app.color.bg_page'))
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_page'))
    .bindSheet(this.showDrugSheet, this.drugSheet(), {
      height: SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: false,
      backgroundColor: $r('app.color.bg_sheet'),
      onDisappear: () => {
        this.showDrugSheet = false;
      }
    })
  }
}
