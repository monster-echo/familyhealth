import { promptAction } from '@kit.ArkUI';
import { CARD_SHADOW, Ds } from '../common/Design';
import { Formatters } from '../common/Formatters';
import { IndicatorFlag } from '../common/Types';

/**
 * 家康档统一 UI 组件库（HDS 克制风）。
 *
 * 约束：
 * - 颜色只允许用 app.color.* 资源（随深浅自动切换），语义色用 $r('app.color.warn' / 'danger')；
 * - 字号只允许 Ds.fs()/Ds.navTitle() 等方法（长辈模式 1.2× 自动生效）；
 * - 所有可点击组件必须写 accessibilityText（无障碍硬指标）。
 */

@ComponentV2
export struct NavBar {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param showLock: boolean = true;
  @Param trailingIcon: Resource | undefined = undefined;
  @Param trailingText: string = '';
  @Param onTrailing: () => void = () => {
  };
  @Param onLock: () => void = () => {
  };

  build() {
    Row() {
      Row({ space: 8 }) {
        Text(this.title)
          .fontSize(Ds.navTitle())
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(Ds.caption())
            .fontColor($r('app.color.text_secondary'))
            .maxLines(1)
        }
        if (this.showLock) {
          Image($r('app.media.ic_lock'))
            .width(15)
            .height(15)
            .fillColor($r('app.color.text_tertiary'))
            .margin({ left: 2 })
            .accessibilityText('端侧加密说明')
            .onClick(() => this.onLock())
        }
      }
      .layoutWeight(1)
      .justifyContent(FlexAlign.Start)

      if (this.trailingText.length > 0) {
        Text(this.trailingText)
          .fontSize(Ds.control())
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.brand_primary'))
          .padding({ left: 8, right: 4 })
          .accessibilityText(this.trailingText)
          .onClick(() => this.onTrailing())
      }
      if (this.trailingIcon !== undefined) {
        Button({ type: ButtonType.Circle }) {
          Image(this.trailingIcon)
            .width(18)
            .height(18)
            .fillColor($r('app.color.text_primary'))
        }
        .width(36)
        .height(36)
        .backgroundColor($r('app.color.lock_bg'))
        .onClick(() => this.onTrailing())
        .accessibilityText('操作')
      }
    }
    .width('100%')
    .padding({ left: Ds.gutter, right: Ds.gutter, top: 10, bottom: 6 })
    .alignItems(VerticalAlign.Center)
  }
}

/** 二级页面顶部：返回键 + 标题 + 可选右侧动作 */
@ComponentV2
export struct SubPageBar {
  @Param title: string = '';
  @Param rightText: string = '';
  @Param onRight: () => void = () => {
  };
  @Param onBack: () => void = () => {
  };

  build() {
    Row({ space: 10 }) {
      Button({ type: ButtonType.Circle }) {
        Image($r('app.media.ic_chevron_left'))
          .width(16)
          .height(16)
          .fillColor($r('app.color.text_primary'))
      }
      .width(36)
      .height(36)
      .backgroundColor($r('app.color.lock_bg'))
      .accessibilityText('返回')
      .onClick(() => this.onBack())

      Text(this.title)
        .fontSize(Ds.fs(17))
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      if (this.rightText.length > 0) {
        Text(this.rightText)
          .fontSize(Ds.fs(14))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.brand_primary'))
          .padding(6)
          .accessibilityText(this.rightText)
          .onClick(() => this.onRight())
      }
    }
    .width('100%')
    .height(52)
    .padding({ left: 12, right: 12 })
    .alignItems(VerticalAlign.Center)
  }
}

/** 卡片分组容器：圆角 16、1px 边框、白/深灰底 */
@ComponentV2
export struct GroupCard {
  @Param pad: number = 0;
  @Param gap: number = 0;
  @Param marginTop: number = 0;
  @BuilderParam content: () => void = this.emptyContent;

  @Builder
  emptyContent() {
  }

  build() {
    Column({ space: this.gap }) {
      this.content()
    }
    .width('100%')
    .padding(this.pad)
    .margin({ top: this.marginTop })
    .borderRadius(Ds.radiusCard)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 0.8, color: $r('app.color.card_border') })
  }
}

@ComponentV2
export struct RowDivider {
  @Param indent: number = 50;

  build() {
    Divider()
      .color($r('app.color.separator'))
      .strokeWidth(0.5)
      .margin({ left: this.indent })
  }
}

/** 标准设置/功能行：左侧标题+说明，右侧值/开关/chevron */
@ComponentV2
export struct RowItem {
  @Param icon: Resource | undefined = undefined;
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param value: string = '';
  @Param valueDanger: boolean = false;
  @Param titleDanger: boolean = false;
  @Param showChevron: boolean = true;
  @Param toggle: boolean = false;
  @Param showToggle: boolean = false;
  @Param rowHeight: number = 52;
  @Param onTap: () => void = () => {
  };
  @Param onToggle: (on: boolean) => void = () => {
  };

  build() {
    Row({ space: 12 }) {
      if (this.icon !== undefined) {
        Column() {
          Image(this.icon)
            .width(18)
            .height(18)
            .fillColor($r('app.color.brand_primary'))
        }
        .width(32)
        .height(32)
        .borderRadius(9)
        .backgroundColor($r('app.color.brand_soft'))
        .justifyContent(FlexAlign.Center)
      }

      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(Ds.listLabel())
          .fontWeight(FontWeight.Regular)
          .fontColor(this.titleDanger ? $r('app.color.danger') : $r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(Ds.caption())
            .fontColor($r('app.color.text_secondary'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.value.length > 0) {
        Text(this.value)
          .fontSize(Ds.fs(14))
          .fontColor(this.valueDanger ? $r('app.color.danger') : $r('app.color.text_secondary'))
          .maxLines(1)
      }

      if (this.showToggle) {
        Toggle({ type: ToggleType.Switch, isOn: this.toggle })
          .selectedColor($r('app.color.brand_primary'))
          .switchPointColor(Color.White)
          .onChange((on: boolean) => this.onToggle(on))
          .accessibilityText(`开关 ${this.title}`)
      } else if (this.showChevron) {
        Image($r('app.media.ic_chevron_right'))
          .width(16)
          .height(16)
          .fillColor($r('app.color.text_tertiary'))
      }
    }
    .width('100%')
    .height(this.rowHeight)
    .padding({ left: 14, right: 14 })
    .accessibilityText(this.title)
    .onClick(() => {
      if (!this.showToggle) this.onTap();
    })
  }
}

/** 区块标题 + 右侧纯文本动作 */
@ComponentV2
export struct SectionTitle {
  @Param title: string = '';
  @Param action: string = '';
  @Param onAction: () => void = () => {
  };

  build() {
    Row() {
      Text(this.title)
        .fontSize(Ds.caption())
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_secondary'))
        .layoutWeight(1)
      if (this.action.length > 0) {
        Text(this.action)
          .fontSize(Ds.caption())
          .fontColor($r('app.color.brand_primary'))
          .padding({ left: 8, top: 2, bottom: 2 })
          .accessibilityText(this.action)
          .onClick(() => this.onAction())
      }
    }
    .width('100%')
    .padding({ left: 4, right: 4 })
  }
}

/** 主操作胶囊按钮 */
@ComponentV2
export struct PillButton {
  @Param label: string = '';
  @Param variant: string = 'primary';
  @Param active: boolean = true;
  @Param fullWidth: boolean = true;
  @Param compact: boolean = false;
  @Param onTap: () => void = () => {
  };

  private bg(): ResourceColor {
    if (this.variant === 'primary') return $r('app.color.brand_primary');
    if (this.variant === 'danger') return $r('app.color.danger');
    return $r('app.color.bg_fill');
  }

  private fg(): ResourceColor {
    if (this.variant === 'primary') return $r('app.color.on_brand');
    if (this.variant === 'danger') return $r('app.color.on_danger');
    return $r('app.color.text_primary');
  }

  build() {
    Button(this.label)
      .width(this.fullWidth ? '100%' : undefined)
      .height(this.compact ? 34 : 48)
      .fontSize(Ds.fs(this.compact ? 13 : 15))
      .fontWeight(FontWeight.Medium)
      .fontColor(this.fg())
      .backgroundColor(this.bg())
      .borderRadius(Ds.radiusPill)
      .enabled(this.active)
      .opacity(this.active ? 1 : 0.4)
      .padding({ left: this.compact ? 16 : 20, right: this.compact ? 16 : 20 })
      .accessibilityText(this.label)
      .onClick(() => this.onTap())
  }
}

/** 36×36 圆形图标按钮 */
@ComponentV2
export struct IconButton {
  @Param icon: Resource = $r('app.media.ic_plus');
  @Param label: string = '';
  @Param accent: boolean = false;
  @Param onTap: () => void = () => {
  };

  build() {
    Button({ type: ButtonType.Circle }) {
      Image(this.icon)
        .width(18)
        .height(18)
        .fillColor(this.accent ? $r('app.color.on_brand') : $r('app.color.text_primary'))
    }
    .width(36)
    .height(36)
    .backgroundColor(this.accent ? $r('app.color.brand_primary') : $r('app.color.lock_bg'))
    .accessibilityText(this.label)
    .onClick(() => this.onTap())
  }
}

/** 分段控件（纯白滑块胶囊） */
@ComponentV2
export struct SegmentTabs {
  @Param options: string[] = [];
  @Param selected: number = 0;
  @Param onChange: (index: number) => void = () => {
  };

  build() {
    Row() {
      ForEach(this.options, (label: string, index: number) => {
        Text(label)
          .fontSize(Ds.control())
          .fontWeight(this.selected === index ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.selected === index ? $r('app.color.text_primary') : $r('app.color.text_secondary'))
          .layoutWeight(1)
          .height(30)
          .textAlign(TextAlign.Center)
          .borderRadius(Ds.radiusPill)
          .backgroundColor(this.selected === index ? $r('app.color.bg_elevated') : Color.Transparent)
          .shadow(this.selected === index ? { radius: 3, color: '#14000000', offsetY: 1 } : undefined)
          .accessibilityText(label)
          .onClick(() => this.onChange(index))
      }, (label: string) => label)
    }
    .width('100%')
    .padding(2)
    .borderRadius(Ds.radiusPill)
    .backgroundColor($r('app.color.bg_fill'))
  }
}

/** 搜索框：36 高、18 圆角、浅灰填充 */
@ComponentV2
export struct SearchBox {
  @Param placeholder: string = '搜索';
  @Param value: string = '';
  @Param onSearch: (text: string) => void = () => {
  };

  @Local text: string = '';

  aboutToAppear(): void {
    this.text = this.value;
  }

  build() {
    Row({ space: 8 }) {
      Image($r('app.media.ic_search'))
        .width(15)
        .height(15)
        .fillColor($r('app.color.text_tertiary'))
      TextInput({ text: this.text, placeholder: this.placeholder })
        .layoutWeight(1)
        .height(36)
        .padding(0)
        .backgroundColor(Color.Transparent)
        .fontSize(Ds.fs(14))
        .fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_tertiary'))
        .placeholderFont({ size: Ds.fs(14) })
        .onChange((text: string) => {
          this.text = text;
          this.onSearch(text);
        })
    }
    .width('100%')
    .height(36)
    .padding({ left: 12, right: 12 })
    .borderRadius(18)
    .backgroundColor($r('app.color.bg_fill'))
  }
}

/** 空状态 */
@ComponentV2
export struct EmptyState {
  @Param icon: Resource = $r('app.media.ic_report');
  @Param title: string = '';
  @Param desc: string = '';
  @Param action: string = '';
  @Param onAction: () => void = () => {
  };

  build() {
    Column({ space: 10 }) {
      Image(this.icon)
        .width(36)
        .height(36)
        .fillColor($r('app.color.text_tertiary'))
        .opacity(0.7)
      Text(this.title)
        .fontSize(Ds.fs(15))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
      if (this.desc.length > 0) {
        Text(this.desc)
          .fontSize(Ds.caption())
          .fontColor($r('app.color.text_secondary'))
          .textAlign(TextAlign.Center)
          .padding({ left: 32, right: 32 })
      }
      if (this.action.length > 0) {
        Button(this.action)
          .height(38)
          .fontSize(Ds.fs(14))
          .fontColor($r('app.color.brand_primary'))
          .backgroundColor($r('app.color.brand_soft'))
          .borderRadius(Ds.radiusPill)
          .padding({ left: 20, right: 20 })
          .margin({ top: 4 })
          .onClick(() => this.onAction())
      }
    }
    .width('100%')
    .padding({ top: 32, bottom: 32 })
    .justifyContent(FlexAlign.Center)
  }
}

/** 提示条：合规声明 / 异常提示，克制语义色 */
@ComponentV2
export struct InfoBanner {
  @Param text: string = '';
  @Param tone: string = 'neutral';

  private toneColor(): ResourceColor {
    if (this.tone === 'warn') return $r('app.color.warn');
    if (this.tone === 'danger') return $r('app.color.danger');
    return $r('app.color.text_tertiary');
  }

  build() {
    Text(this.text)
      .width('100%')
      .fontSize(Ds.caption())
      .lineHeight(Ds.fs(18))
      .fontColor(this.toneColor())
      .textAlign(TextAlign.Center)
      .padding({ left: 20, right: 20, top: 8, bottom: 8 })
  }
}

/** 异常标记：同时用箭头/文字 + 颜色，不只依赖颜色（无障碍） */
@ComponentV2
export struct FlagMark {
  @Param flag: IndicatorFlag = 'NORMAL';
  @Param isDark: boolean = false;

  build() {
    Row({ space: 2 }) {
      if (this.flag === 'HIGH' || this.flag === 'CRITICAL') {
        Text('↑')
          .fontSize(Ds.fs(13))
          .fontWeight(FontWeight.Bold)
          .fontColor(Formatters.flagColorStr(this.flag, this.isDark))
          .accessibilityText('偏高')
      } else if (this.flag === 'LOW') {
        Text('↓')
          .fontSize(Ds.fs(13))
          .fontWeight(FontWeight.Bold)
          .fontColor(Formatters.flagColorStr(this.flag, this.isDark))
          .accessibilityText('偏低')
      } else if (this.flag === 'UNKNOWN') {
        StatusDot({ color: $r('app.color.text_tertiary'), dotSize: 5 })
      }
    }
    .width(16)
    .justifyContent(FlexAlign.End)
  }
}

@ComponentV2
export struct StatusDot {
  @Param color: ResourceColor = Color.Gray;
  @Param dotSize: number = 6;

  build() {
    Column()
      .width(this.dotSize)
      .height(this.dotSize)
      .borderRadius(this.dotSize / 2)
      .backgroundColor(this.color)
  }
}

/** 成员头像：色块 + 姓氏首字，无图片依赖 */
@ComponentV2
export struct AvatarBadge {
  @Param name: string = '';
  @Param preset: number = 0;
  @Param selected: boolean = false;
  @Param avatarSize: number = 28;

  private colors(): string[] {
    return ['#0B6B62', '#0A4BB5', '#8A3E05', '#5B21B6', '#9D174D', '#334155'];
  }

  build() {
    Text(this.name.length > 0 ? this.name.substring(0, 1) : '?')
      .fontSize(this.avatarSize * 0.42)
      .fontWeight(FontWeight.Medium)
      .fontColor(Color.White)
      .width(this.avatarSize)
      .height(this.avatarSize)
      .textAlign(TextAlign.Center)
      .borderRadius(this.avatarSize / 2)
      .backgroundColor(this.colors()[Math.abs(this.preset) % 6])
      .border({ width: this.selected ? 2 : 0, color: $r('app.color.bg_elevated') })
  }
}

/** 成员切换胶囊：选中态品牌填充，异常成员在名字旁点 6px 呼吸圆点 */
@ComponentV2
export struct MemberChip {
  @Param name: string = '';
  @Param preset: number = 0;
  @Param selected: boolean = false;
  @Param alert: boolean = false;
  @Param onTap: () => void = () => {
  };

  build() {
    Row({ space: 6 }) {
      AvatarBadge({ name: this.name, preset: this.preset, selected: false, avatarSize: 22 })
      Text(this.name === '我' ? '本人' : this.name)
        .fontSize(Ds.control())
        .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.selected ? $r('app.color.on_brand') : $r('app.color.text_primary'))
        .maxLines(1)
      if (this.alert) {
        Column()
          .width(6)
          .height(6)
          .borderRadius(3)
          .backgroundColor(this.selected ? $r('app.color.on_danger') : $r('app.color.danger'))
      }
    }
    .height(34)
    .padding({ left: 4, right: 12 })
    .borderRadius(Ds.radiusPill)
    .backgroundColor(this.selected ? $r('app.color.brand_primary') : $r('app.color.bg_fill'))
    .accessibilityText(this.name === '我' ? '本人' : this.name)
    .onClick(() => this.onTap())
  }
}

/** 待办/提示胶囊标签 */
@ComponentV2
export struct Chip {
  @Param text: string = '';
  @Param active: boolean = false;
  @Param onTap: () => void = () => {
  };

  build() {
    Text(this.text)
      .fontSize(Ds.caption())
      .fontColor(this.active ? $r('app.color.brand_primary') : $r('app.color.text_secondary'))
      .height(30)
      .padding({ left: 12, right: 12 })
      .borderRadius(Ds.radiusPill)
      .backgroundColor(this.active ? $r('app.color.brand_soft') : $r('app.color.bg_fill'))
      .accessibilityText(this.text)
      .onClick(() => this.onTap())
  }
}

/** 半模态标题栏 */
@ComponentV2
export struct SheetHeader {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param onClose: () => void = () => {
  };

  build() {
    Row() {
      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(Ds.sheetTitle())
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(Ds.caption())
            .fontColor($r('app.color.text_secondary'))
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Button({ type: ButtonType.Circle }) {
        Image($r('app.media.ic_close'))
          .width(14)
          .height(14)
          .fillColor($r('app.color.text_secondary'))
      }
      .width(30)
      .height(30)
      .backgroundColor($r('app.color.bg_fill'))
      .accessibilityText('关闭')
      .onClick(() => this.onClose())
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 16, bottom: 8 })
  }
}

/** 单行键值展示（报告详情 / 体征详情） */
@ComponentV2
export struct KeyValueRow {
  @Param label: string = '';
  @Param value: string = '';
  @Param emphasize: boolean = false;

  build() {
    Row() {
      Text(this.label)
        .fontSize(Ds.fs(13))
        .fontColor($r('app.color.text_secondary'))
        .layoutWeight(1)
      Text(this.value)
        .fontSize(Ds.fs(13))
        .fontWeight(this.emphasize ? FontWeight.Medium : FontWeight.Regular)
        .fontColor($r('app.color.text_primary'))
        .textAlign(TextAlign.End)
        .constraintSize({ maxWidth: '62%' })
    }
    .width('100%')
    .height(Ds.vp(38))
    .padding({ left: 14, right: 14 })
  }
}

/** 表单输入行（用药计划 / 建档 / 体征录入） */
@ComponentV2
export struct FormField {
  @Param label: string = '';
  @Param placeholder: string = '';
  @Param value: string = '';
  @Param numeric: boolean = false;
  @Param onChange: (text: string) => void = () => {
  };

  @Local text: string = '';

  aboutToAppear(): void {
    this.text = this.value;
  }

  build() {
    Row({ space: 10 }) {
      Text(this.label)
        .fontSize(Ds.fs(14))
        .fontColor($r('app.color.text_secondary'))
        .width(84)
        .maxLines(1)
      TextInput({ text: this.text, placeholder: this.placeholder })
        .layoutWeight(1)
        .height(40)
        .fontSize(Ds.fs(14))
        .fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_tertiary'))
        .placeholderFont({ size: Ds.fs(14) })
        .type(this.numeric ? InputType.NUMBER_DECIMAL : InputType.Normal)
        .backgroundColor($r('app.color.input_bg'))
        .borderRadius(Ds.radiusInput)
        .padding({ left: 10, right: 10 })
        .onChange((text: string) => {
          this.text = text;
          this.onChange(text);
        })
    }
    .width('100%')
    .height(Ds.vp(52))
    .padding({ left: 14, right: 14 })
  }
}

/** 圆环进度（用系统 Ring 保证 60fps 与无障碍） */
@ComponentV2
export struct RingProgress {
  @Param progress: number = 0;
  @Param ringSize: number = 96;
  @Param stroke: number = 8;
  @Param color: ResourceColor = $r('app.color.brand_primary');
  @BuilderParam center: () => void = this.emptyCenter;

  @Builder
  emptyCenter() {
  }

  build() {
    Stack() {
      Progress({ value: Math.max(0, Math.min(1, this.progress)) * 100, total: 100, type: ProgressType.Ring })
        .width(this.ringSize)
        .height(this.ringSize)
        .color(this.color)
        .style({ strokeWidth: this.stroke })
        .backgroundColor($r('app.color.progress_track'))
      this.center()
    }
    .width(this.ringSize)
    .height(this.ringSize)
  }
}

/** 统一 toast（避免各页面写不同时长） */
export class FhToast {
  static show(message: string): void {
    try {
      promptAction.showToast({ message, duration: 1800 });
    } catch (_e) {
      // 非 UI 线程调用时静默失败
    }
  }
}

/** 统一卡片阴影常量出口，页面直接引用 */
export const FH_CARD_SHADOW: ShadowOptions = CARD_SHADOW;
