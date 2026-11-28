import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { Ds } from '../common/Design';
import { LegalDocParams } from '../common/Types';
import { IapProductDisplay, IapService } from '../services/IapService';
import { AppStore } from '../services/AppStore';
import { PillButton, SubPageBar } from '../components/DesignKit';

const TAG: string = 'FhProStorePage';

interface BenefitRow {
  title: string;
  free: string;
  pro: string;
}

/** 会员：权益对比、月/年卡选择、立即开通、恢复购买、会员协议入口。 */
@Entry
@ComponentV2
struct ProStorePage {
  @Local store: AppStore = AppStore.getInstance();
  @Local products: IapProductDisplay[] = IapService.defaultProducts;
  @Local selectedIndex: number = 0;
  @Local busy: boolean = false;
  @Local iapSupported: boolean = IapService.isSupported();

  aboutToAppear(): void {
    this.store.refreshElderScale();
    this.selectedIndex = this.products.length > 1 ? 1 : 0;
    if (!this.iapSupported) return;
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    IapService.queryProducts(ctx).then((list: IapProductDisplay[]) => {
      if (list.length > 0) {
        this.products = list;
        this.selectedIndex = list.length > 1 ? 1 : 0;
      }
    }).catch((e: Object) => {
      hilog.warn(0x0001, TAG, 'queryProducts failed');
    });
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private benefits(): BenefitRow[] {
    const a: BenefitRow = { title: '家庭成员上限', free: `${AppConstants.FREE_MEMBER_LIMIT} 位`, pro: `${AppConstants.PRO_MEMBER_LIMIT} 位` };
    const b: BenefitRow = { title: '端侧报告解析', free: '每月 5 份', pro: '无限次' };
    const c: BenefitRow = { title: '异地漏服通知', free: '仅本地查看', pro: '加密共享 + 告警' };
    const d: BenefitRow = { title: '就诊摘要导出', free: '试用 1 次', pro: '无限次 · 含打印' };
    return [a, b, c, d];
  }

  private tierLabel(): string {
    const tier = this.store.settings.proTier;
    if (tier === 'monthly') return '连续包月';
    if (tier === 'yearly') return '年度会员';
    return '免费版';
  }

  private selected(): IapProductDisplay | null {
    if (this.products.length === 0) return null;
    const idx: number = this.selectedIndex >= 0 && this.selectedIndex < this.products.length ? this.selectedIndex : 0;
    return this.products[idx];
  }

  private async buy(): Promise<void> {
    if (this.busy) return;
    if (!this.iapSupported) {
      this.notifyUnconfigured();
      return;
    }
    const product: IapProductDisplay | null = this.selected();
    if (product === null) {
      this.notifyUnconfigured();
      return;
    }
    this.busy = true;
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result = await IapService.purchase(ctx, product.productId);
      if (result.ok) {
        await this.store.setProTier(result.tier);
        this.notify(result.message.length > 0 ? result.message : '已开通家康档 Pro');
      } else {
        this.notify(result.message.length > 0 ? result.message : '当前环境未配置商品');
      }
    } catch (e) {
      hilog.error(0x0001, TAG, 'purchase failed: %{public}s', e instanceof Error ? e.message : '');
      this.notify('购买未完成，请稍后重试或使用「恢复购买」');
    } finally {
      this.busy = false;
    }
  }

  private async restore(): Promise<void> {
    if (this.busy) return;
    if (!this.iapSupported) {
      this.notifyUnconfigured();
      return;
    }
    this.busy = true;
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result = await IapService.restore(ctx);
      if (result.ok) {
        await this.store.setProTier(result.tier);
        this.notify(`已恢复${result.tier === 'yearly' ? '年度' : '月度'}会员`);
      } else {
        this.notify(result.message.length > 0 ? result.message : '未查询到可恢复的购买记录');
      }
    } catch (e) {
      hilog.error(0x0001, TAG, 'restore failed: %{public}s', e instanceof Error ? e.message : '');
      this.notify('恢复购买失败，请稍后重试');
    } finally {
      this.busy = false;
    }
  }

  private notifyUnconfigured(): void {
    this.notify('当前环境未配置商品：请在华为应用市场安装正式版本后开通');
  }

  private notify(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 2000 });
    } catch (e) {
      hilog.warn(0x0001, TAG, 'toast failed');
    }
  }

  private openAgreement(): void {
    const params: LegalDocParams = { docType: 'agreement' };
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/LegalDocPage',
      params: params
    });
  }

  @Builder
  headerCard() {
    Column({ space: 6 }) {
      Row({ space: 10 }) {
        Image($r('app.media.ic_pro'))
          .width(28)
          .height(28)
          .fillColor($r('app.color.brand_primary'))
        Column({ space: 2 }) {
          Text(this.store.isPro ? '家康档 Pro 已开通' : '家庭守护会员')
            .fontSize(Ds.fs(20))
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Text(this.store.isPro ? `${this.tierLabel()} · 一人开通，全家共享` : '一人开通，全家共享 · 不限成员数量')
            .fontSize(Ds.caption())
            .fontColor($r('app.color.text_secondary'))
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        if (this.store.isPro) {
          Text('已开通')
            .fontSize(Ds.tiny())
            .fontColor($r('app.color.success'))
            .padding({ left: 8, right: 8, top: 2, bottom: 2 })
            .borderRadius(4)
            .backgroundColor($r('app.color.bg_fill'))
        }
      }
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .borderRadius(Ds.radiusCard)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 0.8, color: $r('app.color.card_border') })
  }

  @Builder
  benefitTable() {
    Column({ space: 0 }) {
      Row() {
        Text('权益')
          .fontSize(Ds.caption())
          .fontColor($r('app.color.text_secondary'))
          .layoutWeight(2)
        Text('免费版')
          .fontSize(Ds.caption())
          .fontColor($r('app.color.text_secondary'))
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
        Text('Pro')
          .fontSize(Ds.caption())
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.brand_primary'))
          .layoutWeight(1)
          .textAlign(TextAlign.End)
      }
      .width('100%')
      .height(36)
      .padding({ left: 14, right: 14 })

      ForEach(this.benefits(), (row: BenefitRow, index: number) => {
        Divider()
          .color($r('app.color.separator'))
          .strokeWidth(0.5)
        Row() {
          Text(row.title)
            .fontSize(Ds.fs(13))
            .fontColor($r('app.color.text_primary'))
            .layoutWeight(2)
          Text(row.free)
            .fontSize(Ds.tiny())
            .fontColor($r('app.color.text_tertiary'))
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
          Text(row.pro)
            .fontSize(Ds.tiny())
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .layoutWeight(1)
            .textAlign(TextAlign.End)
        }
        .width('100%')
        .height(Ds.vp(44))
        .padding({ left: 14, right: 14 })
      }, (row: BenefitRow) => row.title)
    }
    .width('100%')
    .borderRadius(Ds.radiusCard)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 0.8, color: $r('app.color.card_border') })
  }

  @Builder
  planCard(prod: IapProductDisplay, index: number) {
    Column({ space: 6 }) {
      Text(prod.title)
        .fontSize(Ds.fs(14))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
        .maxLines(1)
      Text(prod.priceText)
        .fontSize(Ds.fs(20))
        .fontWeight(FontWeight.Bold)
        .fontColor(this.selectedIndex === index ? $r('app.color.brand_primary') : $r('app.color.text_primary'))
        .maxLines(1)
      Text(prod.period.length > 0 ? prod.period : '')
        .fontSize(Ds.tiny())
        .fontColor($r('app.color.text_secondary'))
      Text(prod.description)
        .fontSize(Ds.tiny())
        .lineHeight(Ds.fs(15))
        .fontColor($r('app.color.text_tertiary'))
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .padding(14)
    .borderRadius(Ds.radiusCard)
    .backgroundColor($r('app.color.bg_card'))
    .border({
      width: this.selectedIndex === index ? 1.6 : 0.8,
      color: this.selectedIndex === index ? $r('app.color.brand_primary') : $r('app.color.card_border')
    })
    .alignItems(HorizontalAlign.Start)
    .accessibilityText(`${prod.title} ${prod.priceText}`)
    .onClick(() => {
      this.selectedIndex = index;
    })
  }

  build() {
    Column() {
      SubPageBar({
        title: '家康档 Pro',
        onBack: () => {
          this.getUIContext().getRouter().back();
        }
      })

      Scroll() {
        Column({ space: 12 }) {
          this.headerCard()

          if (!this.iapSupported) {
            Text('当前环境未配置商品（模拟器或非上架版本），开通与恢复购买不可用。')
              .fontSize(Ds.caption())
              .lineHeight(Ds.fs(18))
              .fontColor($r('app.color.warn'))
              .width('100%')
              .padding(12)
              .borderRadius(Ds.radiusInput)
              .backgroundColor($r('app.color.bg_card'))
          }

          Text('权益对比')
            .fontSize(Ds.caption())
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
            .padding({ left: 4 })
          this.benefitTable()

          Text(this.store.isPro ? '当前方案' : '选择方案')
            .fontSize(Ds.caption())
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
            .padding({ left: 4, top: 4 })
          Row({ space: 10 }) {
            ForEach(this.products, (prod: IapProductDisplay, index: number) => {
              Column() {
                this.planCard(prod, index)
              }
              .layoutWeight(1)
            }, (prod: IapProductDisplay) => prod.productId)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)

          Text('自动续费可在华为账号「付款与账单 - 订阅」随时取消；换机登录同一账号后可点「恢复购买」同步权益。')
            .fontSize(Ds.tiny())
            .lineHeight(Ds.fs(16))
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
            .padding({ left: 4 })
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
        PillButton({
          label: this.store.isPro ? '已开通 · ' + this.tierLabel() : (this.busy ? '正在拉起支付…' : '立即开通'),
          active: !this.busy && !this.store.isPro,
          onTap: () => {
            this.buy();
          }
        })
        Row({ space: 16 }) {
          Text('恢复购买')
            .fontSize(Ds.caption())
            .fontColor($r('app.color.brand_primary'))
            .height(30)
            .padding({ left: 6, right: 6 })
            .accessibilityText('恢复购买')
            .onClick(() => {
              this.restore();
            })
          Text('·')
            .fontSize(Ds.caption())
            .fontColor($r('app.color.text_tertiary'))
          Text('《会员服务协议》')
            .fontSize(Ds.caption())
            .fontColor($r('app.color.text_secondary'))
            .height(30)
            .padding({ left: 6, right: 6 })
            .accessibilityText('会员服务协议')
            .onClick(() => {
              this.openAgreement();
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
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
