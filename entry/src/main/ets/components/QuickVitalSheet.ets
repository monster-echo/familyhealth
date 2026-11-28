import { hilog } from '@kit.PerformanceAnalysisKit';
import { Ds } from '../common/Design';
import { Formatters } from '../common/Formatters';
import { FamilyMember, VitalType } from '../common/Types';
import { AppStore } from '../services/AppStore';
import { FhToast, PillButton, SegmentTabs, SheetHeader } from './DesignKit';

const TAG: string = 'FhQuickVital';

interface ContextOption {
  value: string;
  label: string;
}

/**
 * 今日页「记体征」半模态：血压双输入 / 血糖 / 心率 / 体重按类型切换 + 场景标签。
 *
 * 契约：@Param memberId / onSaved / onClose；保存调 store.addVital(memberId, type, primary, secondary, contextTag, 'MANUAL')。
 * onSaved 由宿主关闭面板并 Toast；onClose 仅响应右上角关闭。
 */
@ComponentV2
export struct QuickVitalSheet {
  @Param memberId: string = '';
  @Param onSaved: () => void = () => {
  };
  @Param onClose: () => void = () => {
  };

  @Local store: AppStore = AppStore.getInstance();
  @Local type: VitalType = 'BLOOD_PRESSURE';
  @Local primary: string = '';
  @Local secondary: string = '';
  @Local contextTag: string = '';
  @Local saving: boolean = false;

  private memberName(): string {
    const member: FamilyMember | null = this.store.getMember(this.memberId);
    return member !== null ? member.name : '当前成员';
  }

  private typeIndex(): number {
    if (this.type === 'BLOOD_GLUCOSE') return 1;
    if (this.type === 'HEART_RATE') return 2;
    if (this.type === 'WEIGHT') return 3;
    return 0;
  }

  private pickType(index: number): void {
    if (index === this.typeIndex()) return;
    if (index === 1) {
      this.type = 'BLOOD_GLUCOSE';
    } else if (index === 2) {
      this.type = 'HEART_RATE';
    } else if (index === 3) {
      this.type = 'WEIGHT';
    } else {
      this.type = 'BLOOD_PRESSURE';
    }
    // 单位切换后旧值不再有意义，清空避免误存
    this.primary = '';
    this.secondary = '';
    this.contextTag = '';
  }

  private unit(): string {
    return Formatters.vitalUnit(this.type);
  }

  private primaryPlaceholder(): string {
    if (this.type === 'BLOOD_PRESSURE') return '高压，如 120';
    if (this.type === 'BLOOD_GLUCOSE') return '如 5.6';
    if (this.type === 'HEART_RATE') return '如 72';
    return '如 65.5';
  }

  private contextOptions(): ContextOption[] {
    const list: ContextOption[] = [];
    const none: ContextOption = { value: '', label: '不选' };
    list.push(none);
    const tags: string[] = Formatters.contexts();
    for (let i = 0; i < tags.length; i++) {
      if (tags[i].length === 0) continue;
      const option: ContextOption = { value: tags[i], label: Formatters.contextLabel(tags[i]) };
      list.push(option);
    }
    return list;
  }

  private validNumber(text: string): number {
    const value: number = Number(text);
    if (text.trim().length === 0 || !Number.isFinite(value) || value <= 0) return -1;
    return value;
  }

  private async save(): Promise<void> {
    if (this.saving) return;
    const first: number = this.validNumber(this.primary);
    if (first < 0) {
      FhToast.show(this.type === 'BLOOD_PRESSURE' ? '请输入有效的高压值' : '请输入有效数值');
      return;
    }
    let second: number = 0;
    if (this.type === 'BLOOD_PRESSURE') {
      second = this.validNumber(this.secondary);
      if (second < 0) {
        FhToast.show('请输入有效的低压值');
        return;
      }
      if (first <= second) {
        FhToast.show('高压应大于低压');
        return;
      }
    }
    this.saving = true;
    try {
      await this.store.addVital(this.memberId, this.type, first, second, this.contextTag, 'MANUAL');
      this.onSaved();
    } catch (e) {
      hilog.error(0x0001, TAG, 'addVital failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('保存失败，请重试');
    } finally {
      this.saving = false;
    }
  }

  @Builder
  numericInput(placeholder: string, value: string, onChanged: (text: string) => void) {
    TextInput({ text: value, placeholder: placeholder })
      .layoutWeight(1)
      .height(46)
      .type(InputType.NUMBER_DECIMAL)
      .fontSize(Ds.fs(17))
      .fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.text_primary'))
      .placeholderColor($r('app.color.text_tertiary'))
      .placeholderFont({ size: Ds.fs(14) })
      .backgroundColor($r('app.color.input_bg'))
      .borderRadius(Ds.radiusInput)
      .padding({ left: 12, right: 12 })
      .onChange((text: string) => onChanged(text))
  }

  build() {
    Column() {
      SheetHeader({
        title: '记体征',
        subtitle: `${this.memberName()} · ${Formatters.vitalType(this.type)}`,
        onClose: () => this.onClose()
      })

      Scroll() {
        Column({ space: 14 }) {
          SegmentTabs({
            options: ['血压', '血糖', '心率', '体重'],
            selected: this.typeIndex(),
            onChange: (index: number) => this.pickType(index)
          })

          Row({ space: 8 }) {
            if (this.type === 'BLOOD_PRESSURE') {
              this.numericInput('高压', this.primary, (text: string) => {
                this.primary = text;
              })
              this.numericInput('低压', this.secondary, (text: string) => {
                this.secondary = text;
              })
              Text('mmHg')
                .fontSize(Ds.caption())
                .fontColor($r('app.color.text_secondary'))
            } else {
              this.numericInput(this.primaryPlaceholder(), this.primary, (text: string) => {
                this.primary = text;
              })
              Text(this.unit())
                .fontSize(Ds.fs(14))
                .fontColor($r('app.color.text_secondary'))
                .width(52)
                .textAlign(TextAlign.End)
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Column({ space: 6 }) {
            Text('场景')
              .fontSize(Ds.caption())
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.contextOptions(), (item: ContextOption) => {
                Text(item.label)
                  .fontSize(Ds.control())
                  .fontColor(this.contextTag === item.value
                    ? $r('app.color.brand_primary') : $r('app.color.text_secondary'))
                  .height(32)
                  .padding({ left: 12, right: 12 })
                  .margin({ right: 8, bottom: 8 })
                  .borderRadius(Ds.radiusPill)
                  .backgroundColor(this.contextTag === item.value
                    ? $r('app.color.brand_soft') : $r('app.color.bg_fill'))
                  .accessibilityText(`场景 ${item.label}`)
                  .onClick(() => {
                    this.contextTag = item.value;
                  })
              }, (item: ContextOption) => item.value.length > 0 ? item.value : 'none')
            }
            .width('100%')
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          Text(this.type === 'BLOOD_PRESSURE'
            ? '安静休息 5 分钟后测量更准确；本记录仅作健康归档参考。'
            : '测量前避免剧烈运动；本记录仅作健康归档参考。')
            .fontSize(Ds.tiny())
            .lineHeight(Ds.fs(16))
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')

          PillButton({
            label: this.saving ? '保存中…' : '保存记录',
            active: !this.saving,
            onTap: () => {
              this.save();
            }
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
}
