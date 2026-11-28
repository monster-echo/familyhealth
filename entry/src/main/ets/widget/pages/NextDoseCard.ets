const storage = new LocalStorage();

/**
 * 「下次服药」桌面卡片（2×2 / 2×4）。
 *
 * 数据全部来自 FormBindingData 注入（LocalStorageProp），卡片自身不查库、不发网络请求。
 * 布局：2×2 只放「成员+时间 / 药名 / 进度 / 已服」；2×4 追加体征读数与更宽的进度条。
 * 尺寸差异：FormAbility 会按 formDimension 注入 wide（2×4=true）；卡片再用 onAreaChange 实测宽度兜底，
 * 避免 onUpdateForm 拿不到 dimension 时 2×4 退化成 2×2 布局。
 */
@Entry(storage)
@Component
struct NextDoseCard {
  @LocalStorageProp('empty') empty: boolean = true;
  @LocalStorageProp('memberName') memberName: string = '';
  @LocalStorageProp('memberRelation') memberRelation: string = '';
  @LocalStorageProp('nextTime') nextTime: string = '';
  @LocalStorageProp('nextDrug') nextDrug: string = '暂无计划';
  @LocalStorageProp('nextDose') nextDose: string = '';
  @LocalStorageProp('nextDoseId') nextDoseId: string = '';
  @LocalStorageProp('taken') taken: number = 0;
  @LocalStorageProp('total') total: number = 0;
  @LocalStorageProp('alert') alert: boolean = false;
  @LocalStorageProp('vitalLabel') vitalLabel: string = '';
  @LocalStorageProp('vitalText') vitalText: string = '';
  @LocalStorageProp('pending') pending: boolean = false;
  @LocalStorageProp('wide') wideFromForm: boolean = false;

  @State measuredWide: boolean = false;

  /** 2×4 宽布局：优先用 FormAbility 注入的 dimension 结果，其次用实测宽度。 */
  private wideLayout(): boolean {
    return this.wideFromForm || this.measuredWide;
  }

  private percent(): number {
    if (this.total <= 0) return 0;
    return Math.round((this.taken / this.total) * 100);
  }

  private headerText(): string {
    const relation: string = this.memberRelation.length > 0 ? ` · ${this.memberRelation}` : '';
    if (this.memberName.length === 0) return '家康档';
    return `${this.memberName}${relation}`;
  }

  /** 药名超过 8 个字截断，避免 2×2 卡片换行挤掉按钮。 */
  private shortDrug(): string {
    const name: string = this.nextDrug.length > 0 ? this.nextDrug : '暂无计划';
    return name.length > 8 ? `${name.substring(0, 8)}…` : name;
  }

  private actionText(): string {
    if (this.pending) return '待同步';
    if (this.total > 0 && this.taken >= this.total) return '今日完成';
    return '已服';
  }

  /** 整卡点击 → 今日页（tab=0）。 */
  private openToday(): void {
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: {
        'tab': '0'
      }
    });
  }

  /** 「已服」→ 只入待确认队列，由主进程校验后写库（卡片进程不直接改数据）。 */
  private confirmDose(): void {
    if (this.pending) return;
    if (this.total > 0 && this.taken >= this.total) {
      this.openToday();
      return;
    }
    if (this.nextDoseId.length === 0) return;
    postCardAction(this, {
      action: 'message',
      params: {
        'msg': 'confirm',
        'doseId': this.nextDoseId
      }
    });
  }

  private subText(): string {
    if (this.empty) return '点击添加用药计划';
    if (this.nextDose.length > 0) return this.nextDose;
    return `${this.taken}/${this.total} 次`;
  }

  @Builder
  progressBar(heightVal: number) {
    Stack({ alignContent: Alignment.Start }) {
      Row()
        .width('100%')
        .height(heightVal)
        .backgroundColor($r('app.color.progress_track'))
        .borderRadius(heightVal / 2)
      Row()
        .width(`${this.percent()}%`)
        .height(heightVal)
        .backgroundColor($r('app.color.brand_primary'))
        .borderRadius(heightVal / 2)
    }
    .width('100%')
    .height(heightVal)
  }

  @Builder
  doseButton() {
    Row() {
      Text(this.actionText())
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.pending || (this.total > 0 && this.taken >= this.total)
          ? $r('app.color.text_secondary')
          : Color.White)
    }
    .height(28)
    .padding({ left: 16, right: 16 })
    .justifyContent(FlexAlign.Center)
    .borderRadius(14)
    .backgroundColor(this.pending || (this.total > 0 && this.taken >= this.total)
      ? $r('app.color.bg_fill')
      : $r('app.color.brand_deep'))
    .onClick(() => {
      this.confirmDose();
    })
  }

  build() {
    Column() {
      Row() {
        Text(this.headerText())
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (this.alert) {
          Row()
            .width(6)
            .height(6)
            .borderRadius(3)
            .backgroundColor($r('app.color.warn'))
            .margin({ right: 4 })
        }
        Text(this.empty ? '' : this.nextTime)
          .fontSize(12)
          .fontColor(this.alert ? $r('app.color.warn') : $r('app.color.text_secondary'))
      }
      .width('100%')

      Blank()
        .layoutWeight(1)

      Column({ space: 3 }) {
        Text(this.empty ? '暂无用药计划' : this.shortDrug())
          .fontSize(this.wideLayout() ? 17 : 16)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(this.subText())
          .fontSize(11)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      if (this.wideLayout()) {
        Row() {
          this.progressBar(4)
          Text(`${this.taken}/${this.total}`)
            .fontSize(11)
            .fontColor($r('app.color.text_secondary'))
            .margin({ left: 8 })
          if (this.vitalText.length > 0) {
            Text(`${this.vitalLabel} ${this.vitalText}`)
              .fontSize(11)
              .fontColor($r('app.color.text_secondary'))
              .margin({ left: 12 })
          }
        }
        .width('100%')
        .margin({ top: 6 })
      } else {
        this.progressBar(3)
      }

      Row() {
        Blank()
        this.doseButton()
      }
      .width('100%')
      .margin({ top: 8 })
    }
    .width('100%')
    .height('100%')
    .padding(12)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor($r('app.color.bg_card'))
    .borderRadius(16)
    .clip(true)
    .onClick(() => {
      // 整卡点击进入今日页（tab=0）；「已服」按钮自己消费点击
      this.openToday();
    })
  }
}
