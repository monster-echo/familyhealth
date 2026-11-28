import { Ds } from '../common/Design';
import { Formatters } from '../common/Formatters';
import { Gender, Relation } from '../common/Types';
import { PillButton } from './DesignKit';

interface ChoiceItem {
  value: string;
  label: string;
}

/**
 * 首启同意隐私后的「建立本人档案」引导。
 *
 * 三步：姓名 → 性别/生日 → 确认；关系固定为本人（SELF），完成后由宿主调用
 * store.finishOnboarding(name, 'SELF', gender, birthDate) 落库并关闭本面板。
 * 文案克制，不做健康宣导；「跳过，先看看」等价于建档「我 / SELF / 未知 / 空生日」。
 */
@ComponentV2
export struct OnboardingSheet {
  @Param onDone: (name: string, relation: Relation, gender: Gender, birthDate: string) => void =
    (name: string, relation: Relation, gender: Gender, birthDate: string) => {
    };
  @Param onSkip: () => void = () => {
  };

  @Local step: number = 0;
  @Local name: string = '我';
  @Local gender: Gender = 'UNKNOWN';
  @Local birthDate: string = '';

  private stepTitle(): string {
    if (this.step === 0) return '怎么称呼您';
    if (this.step === 1) return '性别与生日';
    return '确认建档';
  }

  private genderOptions(): ChoiceItem[] {
    const m: ChoiceItem = { value: 'M', label: '男' };
    const f: ChoiceItem = { value: 'F', label: '女' };
    const u: ChoiceItem = { value: 'UNKNOWN', label: '暂不填写' };
    return [m, f, u];
  }

  private pickGender(value: string): void {
    if (value === 'M') {
      this.gender = 'M';
    } else if (value === 'F') {
      this.gender = 'F';
    } else {
      this.gender = 'UNKNOWN';
    }
  }

  private dateValid(): boolean {
    if (this.birthDate.length === 0) return true;
    if (!/^\d{4}-\d{2}-\d{2}$/.test(this.birthDate)) return false;
    return Formatters.parseDate(this.birthDate) > 0;
  }

  private canNext(): boolean {
    if (this.step === 0) return this.name.trim().length > 0;
    if (this.step === 1) return this.dateValid();
    return true;
  }

  private goNext(): void {
    if (!this.canNext()) return;
    if (this.step < 2) {
      this.step = this.step + 1;
      return;
    }
    this.onDone(this.name.trim(), 'SELF', this.gender, this.birthDate);
  }

  private goBack(): void {
    if (this.step === 0) return;
    this.step = this.step - 1;
  }

  @Builder
  stepDots() {
    Row({ space: 7 }) {
      ForEach([0, 1, 2], (index: number) => {
        Column()
          .width(this.step === index ? 18 : 6)
          .height(6)
          .borderRadius(3)
          .backgroundColor(this.step >= index ? $r('app.color.brand_primary') : $r('app.color.progress_track'))
      }, (index: number) => `${index}`)
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  genderChips() {
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(this.genderOptions(), (item: ChoiceItem) => {
        Text(item.label)
          .fontSize(Ds.control())
          .fontWeight(this.gender === item.value ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.gender === item.value ? $r('app.color.brand_primary') : $r('app.color.text_secondary'))
          .height(34)
          .padding({ left: 14, right: 14 })
          .margin({ right: 8, bottom: 8 })
          .borderRadius(Ds.radiusPill)
          .backgroundColor(this.gender === item.value ? $r('app.color.brand_soft') : $r('app.color.bg_fill'))
          .accessibilityText(`性别 ${item.label}`)
          .onClick(() => this.pickGender(item.value))
      }, (item: ChoiceItem) => item.value)
    }
    .width('100%')
  }

  @Builder
  nameStep() {
    Column({ space: 8 }) {
      Text('姓名')
        .fontSize(Ds.caption())
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
      TextInput({ text: this.name, placeholder: '如：我' })
        .width('100%')
        .height(44)
        .fontSize(Ds.fs(15))
        .fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_tertiary'))
        .placeholderFont({ size: Ds.fs(15) })
        .backgroundColor($r('app.color.input_bg'))
        .borderRadius(Ds.radiusInput)
        .padding({ left: 12, right: 12 })
        .onChange((text: string) => {
          this.name = text;
        })
      Text('仅用于在本机区分家庭成员，可随时在档案中修改。')
        .fontSize(Ds.tiny())
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  profileStep() {
    Column({ space: 12 }) {
      Column({ space: 6 }) {
        Text('性别')
          .fontSize(Ds.caption())
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
        this.genderChips()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Column({ space: 6 }) {
        Text('生日（YYYY-MM-DD，可留空）')
          .fontSize(Ds.caption())
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
        TextInput({ text: this.birthDate, placeholder: '如：1990-06-01' })
          .width('100%')
          .height(44)
          .fontSize(Ds.fs(15))
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_tertiary'))
          .placeholderFont({ size: Ds.fs(15) })
          .backgroundColor($r('app.color.input_bg'))
          .borderRadius(Ds.radiusInput)
          .padding({ left: 12, right: 12 })
          .onChange((text: string) => {
            this.birthDate = text;
          })
        Text(this.birthDate.length > 0 && this.dateValid()
          ? `年龄 ${Formatters.age(this.birthDate)}`
          : '生日用于计算年龄，可稍后补充')
          .fontSize(Ds.tiny())
          .fontColor(this.birthDate.length > 0 && !this.dateValid()
            ? $r('app.color.warn') : $r('app.color.text_tertiary'))
          .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  confirmStep() {
    Column({ space: 2 }) {
      Row() {
        Text('姓名')
          .fontSize(Ds.fs(14))
          .fontColor($r('app.color.text_secondary'))
          .layoutWeight(1)
        Text(this.name.trim().length > 0 ? this.name.trim() : '我')
          .fontSize(Ds.fs(14))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
      }
      .width('100%')
      .height(40)

      Row() {
        Text('关系')
          .fontSize(Ds.fs(14))
          .fontColor($r('app.color.text_secondary'))
          .layoutWeight(1)
        Text('本人')
          .fontSize(Ds.fs(14))
          .fontColor($r('app.color.text_primary'))
      }
      .width('100%')
      .height(40)

      Row() {
        Text('性别')
          .fontSize(Ds.fs(14))
          .fontColor($r('app.color.text_secondary'))
          .layoutWeight(1)
        Text(Formatters.genderLabel(this.gender))
          .fontSize(Ds.fs(14))
          .fontColor($r('app.color.text_primary'))
      }
      .width('100%')
      .height(40)

      Row() {
        Text('生日')
          .fontSize(Ds.fs(14))
          .fontColor($r('app.color.text_secondary'))
          .layoutWeight(1)
        Text(this.birthDate.length > 0 ? this.birthDate : '未填写')
          .fontSize(Ds.fs(14))
          .fontColor(this.birthDate.length > 0 ? $r('app.color.text_primary') : $r('app.color.text_tertiary'))
      }
      .width('100%')
      .height(40)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 2, bottom: 2 })
    .borderRadius(Ds.radiusCard)
    .backgroundColor($r('app.color.bg_fill'))
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.scrim'))
        .backdropBlur(10)

      Column({ space: 16 }) {
        Row({ space: 10 }) {
          Column() {
            Text(this.name.length > 0 ? this.name.substring(0, 1) : '我')
              .fontSize(Ds.fs(17))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.bg_page'))
          }
          .width(38)
          .height(38)
          .borderRadius(19)
          .backgroundColor($r('app.color.brand_deep'))
          .justifyContent(FlexAlign.Center)

          Column({ space: 2 }) {
            Text('建立本人档案')
              .fontSize(Ds.fs(17))
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary'))
            Text(this.stepTitle())
              .fontSize(Ds.caption())
              .fontColor($r('app.color.text_secondary'))
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')

        this.stepDots()

        if (this.step === 0) {
          this.nameStep()
        } else if (this.step === 1) {
          this.profileStep()
        } else {
          this.confirmStep()
        }

        Row({ space: 10 }) {
          if (this.step > 0) {
            Column() {
              PillButton({
                label: '上一步',
                variant: 'ghost',
                onTap: () => this.goBack()
              })
            }
            .layoutWeight(1)
          }
          Column() {
            PillButton({
              label: this.step === 2 ? '完成建档' : '下一步',
              active: this.canNext(),
              onTap: () => this.goNext()
            })
          }
          .layoutWeight(1)
        }
        .width('100%')

        Text('跳过，先看看')
          .fontSize(Ds.caption())
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .textAlign(TextAlign.Center)
          .accessibilityText('跳过建档，先看看')
          .onClick(() => this.onSkip())
      }
      .width('90%')
      .constraintSize({ maxWidth: 440 })
      .padding({ left: 22, right: 22, top: 22, bottom: 16 })
      .borderRadius(22)
      .backgroundColor($r('app.color.bg_elevated'))
      .border({ width: 0.8, color: $r('app.color.card_border') })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
  }
}
