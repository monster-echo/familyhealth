import { hilog } from '@kit.PerformanceAnalysisKit';
import { Ds } from '../common/Design';
import { Formatters } from '../common/Formatters';
import { VitalRecord, VitalRecordParams, VitalType } from '../common/Types';
import {
  EmptyState,
  FhToast,
  GroupCard,
  PillButton,
  RowDivider,
  SectionTitle,
  SubPageBar
} from '../components/DesignKit';
import { AppStore } from '../services/AppStore';

const TAG: string = 'FhVitalRecordPage';

interface ContextChoice {
  value: string;
  label: string;
}

/** 体征记录：血压双值 / 血糖 / 心率 / 体重，场景标签 + 该类型历史列表。 */
@Entry
@ComponentV2
struct VitalRecordPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local memberId: string = '';
  @Local vitalType: VitalType = 'BLOOD_PRESSURE';
  @Local primaryText: string = '';
  @Local secondaryText: string = '';
  @Local contextTag: string = '';
  @Local saving: boolean = false;

  aboutToAppear(): void {
    this.store.refreshElderScale();
    const params = this.getUIContext().getRouter().getParams() as VitalRecordParams | undefined;
    if (params !== undefined) {
      this.memberId = params.memberId;
      this.vitalType = params.vitalType;
    }
    if (this.memberId.length === 0) {
      this.memberId = this.store.currentMember.id;
    }
    this.contextTag = this.defaultContext();
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private defaultContext(): string {
    if (this.vitalType === 'BLOOD_GLUCOSE') return 'FASTING';
    if (this.vitalType === 'BLOOD_PRESSURE' || this.vitalType === 'HEART_RATE') return 'RESTING';
    return 'MORNING';
  }

  private isBp(): boolean {
    return this.vitalType === 'BLOOD_PRESSURE';
  }

  private title(): string {
    return `记${Formatters.vitalType(this.vitalType)}`;
  }

  private unit(): string {
    return Formatters.vitalUnit(this.vitalType);
  }

  private memberName(): string {
    const member = this.store.getMember(this.memberId);
    return member !== null ? member.name : this.store.currentMember.name;
  }

  private contextOptions(): ContextChoice[] {
    const list: ContextChoice[] = [];
    const none: ContextChoice = { value: '', label: '不标注' };
    const fasting: ContextChoice = { value: 'FASTING', label: '空腹' };
    const postMeal: ContextChoice = { value: 'POST_MEAL', label: '餐后' };
    const resting: ContextChoice = { value: 'RESTING', label: '静息' };
    const morning: ContextChoice = { value: 'MORNING', label: '晨起' };
    const evening: ContextChoice = { value: 'EVENING', label: '睡前' };
    list.push(none);
    if (this.vitalType === 'BLOOD_GLUCOSE') {
      list.push(fasting);
      list.push(postMeal);
    }
    list.push(resting);
    list.push(morning);
    list.push(evening);
    return list;
  }

  private sourceLabel(record: VitalRecord): string {
    if (record.source === 'HEALTH_KIT') return '运动健康';
    if (record.source === 'WATCH_QUICK') return '手表速记';
    return '手动录入';
  }

  private placeholder(): string {
    if (this.vitalType === 'BLOOD_PRESSURE') return '如 128';
    if (this.vitalType === 'BLOOD_GLUCOSE') return '如 6.4';
    if (this.vitalType === 'HEART_RATE') return '如 72';
    return '如 65.5';
  }

  private parseNum(text: string): number {
    const v: number = parseFloat(text);
    return Number.isFinite(v) ? v : -1;
  }

  private async save(): Promise<void> {
    if (this.saving) return;
    const p: number = this.parseNum(this.primaryText);
    if (p < 0) {
      FhToast.show(this.isBp() ? '请输入收缩压' : '请输入数值');
      return;
    }
    let s: number = 0;
    if (this.isBp()) {
      s = this.parseNum(this.secondaryText);
      if (s < 0) {
        FhToast.show('请输入舒张压');
        return;
      }
      if (p < 60 || p > 260 || s < 30 || s > 180) {
        FhToast.show('血压数值超出合理范围');
        return;
      }
      if (p <= s) {
        FhToast.show('收缩压应大于舒张压');
        return;
      }
    } else if (this.vitalType === 'BLOOD_GLUCOSE') {
      if (p < 1 || p > 40) {
        FhToast.show('血糖数值超出合理范围');
        return;
      }
    } else if (this.vitalType === 'HEART_RATE') {
      if (p < 30 || p > 220) {
        FhToast.show('心率数值超出合理范围');
        return;
      }
    } else if (p < 20 || p > 300) {
      FhToast.show('体重数值超出合理范围');
      return;
    }

    this.saving = true;
    try {
      await this.store.addVital(this.memberId, this.vitalType, p, s, this.contextTag, 'MANUAL');
      FhToast.show('已记录体征');
      this.getUIContext().getRouter().back();
    } catch (e) {
      hilog.error(0x0001, TAG, 'addVital failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('保存失败，请重试');
    } finally {
      this.saving = false;
    }
  }

  private confirmDelete(record: VitalRecord): void {
    this.getUIContext().showAlertDialog({
      title: '删除这条记录？',
      message: `${Formatters.ymd(record.measuredAt)} ${Formatters.hhmm(record.measuredAt)} · ${Formatters.vitalValue(record)} ${Formatters.vitalUnit(record.vitalType)}`,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: $r('app.color.danger'),
        action: () => {
          this.removeRecord(record.id);
        }
      }
    });
  }

  private async removeRecord(id: string): Promise<void> {
    try {
      await this.store.deleteVital(id);
      FhToast.show('已删除记录');
    } catch (e) {
      hilog.error(0x0001, TAG, 'deleteVital failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('删除失败，请重试');
    }
  }

  @Builder
  valueInput(big: boolean) {
    Row({ space: 8 }) {
      TextInput({ text: big ? this.primaryText : this.secondaryText, placeholder: big ? this.placeholder() : '如 82' })
        .layoutWeight(1)
        .height(big ? 64 : 44)
        .type(InputType.NUMBER_DECIMAL)
        .fontSize(big ? Ds.fs(28) : Ds.fs(18))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_tertiary'))
        .placeholderFont({ size: big ? Ds.fs(28) : Ds.fs(18) })
        .backgroundColor($r('app.color.input_bg'))
        .borderRadius(Ds.radiusInput)
        .padding({ left: 12, right: 12 })
        .textAlign(TextAlign.Center)
        .accessibilityText(big ? '收缩压' : '舒张压')
        .onChange((text: string) => {
          if (big) {
            this.primaryText = text;
          } else {
            this.secondaryText = text;
          }
        })
      if (big) {
        Text(this.unit())
          .fontSize(Ds.caption())
          .fontColor($r('app.color.text_tertiary'))
          .width(52)
      }
    }
    .width('100%')
  }

  @Builder
  historyRow(record: VitalRecord) {
    Row({ space: 10 }) {
      Column({ space: 2 }) {
        Text(`${Formatters.ymd(record.measuredAt)} ${Formatters.hhmm(record.measuredAt)}`)
          .fontSize(Ds.fs(13))
          .fontColor($r('app.color.text_primary'))
        Text(`${this.sourceLabel(record)}${record.contextTag.length > 0 ? ' · ' + Formatters.contextLabel(record.contextTag) : ''}`)
          .fontSize(Ds.tiny())
          .fontColor($r('app.color.text_tertiary'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Text(Formatters.vitalValue(record))
        .fontSize(Ds.fs(16))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
      Text(Formatters.vitalUnit(record.vitalType))
        .fontSize(Ds.tiny())
        .fontColor($r('app.color.text_tertiary'))
      Column() {
        Image($r('app.media.ic_trash'))
          .width(16)
          .height(16)
          .fillColor($r('app.color.text_tertiary'))
      }
      .width(32)
      .height(32)
      .borderRadius(16)
      .justifyContent(FlexAlign.Center)
      .backgroundColor($r('app.color.bg_fill'))
      .accessibilityText('删除该体征记录')
      .onClick(() => {
        this.confirmDelete(record);
      })
    }
    .width('100%')
    .height(Ds.vp(56))
    .padding({ left: 14, right: 14 })
    .alignItems(VerticalAlign.Center)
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
          // 录入区
          GroupCard({ pad: 16 }) {
            Column({ space: 12 }) {
              Row() {
                Text(this.memberName())
                  .fontSize(Ds.caption())
                  .fontColor($r('app.color.text_secondary'))
                Blank()
                Text(Formatters.vitalType(this.vitalType))
                  .fontSize(Ds.caption())
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.brand_primary'))
              }
              .width('100%')

              if (this.isBp()) {
                Row({ space: 8 }) {
                  Column({ space: 4 }) {
                    this.valueInput(true)
                  }
                  .layoutWeight(1)
                  Column({ space: 4 }) {
                    this.valueInput(false)
                  }
                  .layoutWeight(1)
                }
                .width('100%')
                Text('收缩压 / 舒张压 · mmHg')
                  .fontSize(Ds.tiny())
                  .fontColor($r('app.color.text_tertiary'))
                  .width('100%')
                  .textAlign(TextAlign.Center)
              } else {
                Row({ space: 8 }) {
                  TextInput({ text: this.primaryText, placeholder: this.placeholder() })
                    .layoutWeight(1)
                    .height(64)
                    .type(InputType.NUMBER_DECIMAL)
                    .fontSize(Ds.fs(28))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.text_primary'))
                    .placeholderColor($r('app.color.text_tertiary'))
                    .placeholderFont({ size: Ds.fs(28) })
                    .backgroundColor($r('app.color.input_bg'))
                    .borderRadius(Ds.radiusInput)
                    .padding({ left: 12, right: 12 })
                    .textAlign(TextAlign.Center)
                    .accessibilityText(this.title())
                    .onChange((text: string) => {
                      this.primaryText = text;
                    })
                  Text(this.unit())
                    .fontSize(Ds.caption())
                    .fontColor($r('app.color.text_tertiary'))
                    .width(52)
                }
                .width('100%')
              }

              Text('场景')
                .fontSize(Ds.caption())
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_secondary'))
                .width('100%')
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.contextOptions(), (item: ContextChoice) => {
                  Text(item.label)
                    .fontSize(Ds.control())
                    .fontColor(this.contextTag === item.value
                      ? $r('app.color.brand_primary') : $r('app.color.text_secondary'))
                    .height(32)
                    .padding({ left: 14, right: 14 })
                    .margin({ right: 8, bottom: 8 })
                    .borderRadius(Ds.radiusPill)
                    .backgroundColor(this.contextTag === item.value
                      ? $r('app.color.brand_soft') : $r('app.color.bg_fill'))
                    .accessibilityText(item.label)
                    .onClick(() => {
                      this.contextTag = item.value;
                    })
                }, (item: ContextChoice) => item.value)
              }
              .width('100%')
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          // 历史列表
          SectionTitle({ title: `历史${Formatters.vitalType(this.vitalType)}` })
          GroupCard({ pad: 0 }) {
            if (this.store.vitalsFor(this.memberId, this.vitalType).length === 0) {
              EmptyState({
                icon: $r('app.media.ic_vital'),
                title: '暂无记录',
                desc: '录入后会自动生成趋势微折线与曲线'
              })
            } else {
              ForEach(this.store.vitalsFor(this.memberId, this.vitalType), (record: VitalRecord, index: number) => {
                this.historyRow(record)
                if (index < this.store.vitalsFor(this.memberId, this.vitalType).length - 1) {
                  RowDivider({ indent: 14 })
                }
              }, (record: VitalRecord) => record.id)
            }
          }

          Text('体征数据仅用于个人健康归档，异常提示不构成诊断建议。')
            .fontSize(Ds.tiny())
            .lineHeight(Ds.fs(16))
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
            .padding({ left: 4 })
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
          label: this.saving ? '保存中…' : '保存',
          active: !this.saving,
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
  }
}
