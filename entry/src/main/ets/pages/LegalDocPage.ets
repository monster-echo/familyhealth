import { hilog } from '@kit.PerformanceAnalysisKit';
import { util } from '@kit.ArkTS';
import { Ds } from '../common/Design';
import { LegalBlock, LegalMarkdown } from '../common/LegalMarkdown';
import { DocType, LegalDocParams } from '../common/Types';
import { SubPageBar } from '../components/DesignKit';
import { AppStore } from '../services/AppStore';

const TAG: string = 'FhLegalDocPage';
const FALLBACK_TEXT: string = '协议正文缺失，请更新到最新版本后重试。';

/** 法律文书：读 rawfile/legal/*.md → LegalMarkdown.parse → 渲染 h1/h2/p/li。 */
@Entry
@ComponentV2
struct LegalDocPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local docType: DocType = 'privacy';
  @Local blocks: LegalBlock[] = [];
  @Local loadFailed: boolean = false;

  aboutToAppear(): void {
    // 兜底同步长辈大字模式（页面从任何入口进入都保持同一字号倍率）
    this.store.refreshElderScale();
    const params = this.getUIContext().getRouter().getParams() as LegalDocParams | undefined;
    if (params !== undefined && params.docType !== undefined) {
      this.docType = params.docType;
    }
    this.blocks = this.loadBlocks();
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private titleOf(docType: DocType): string {
    if (docType === 'agreement') return '用户协议';
    if (docType === 'privacy') return '隐私政策';
    if (docType === 'personal_info') return '个人信息收集清单';
    return '第三方信息共享清单';
  }

  private rawfileName(docType: DocType): string {
    if (docType === 'agreement') return 'legal/agreement.md';
    if (docType === 'privacy') return 'legal/privacy.md';
    if (docType === 'personal_info') return 'legal/personal_info.md';
    return 'legal/third_party.md';
  }

  private loadBlocks(): LegalBlock[] {
    try {
      const host = this.getUIContext().getHostContext();
      if (!host) {
        this.loadFailed = true;
        return [{ type: 'p', text: FALLBACK_TEXT }];
      }
      const raw: Uint8Array = host.resourceManager.getRawFileContentSync(this.rawfileName(this.docType));
      const text: string = util.TextDecoder.create('utf-8').decodeToString(raw);
      const blocks: LegalBlock[] = LegalMarkdown.parse(text);
      this.loadFailed = blocks.length === 0;
      if (blocks.length === 0) {
        return [{ type: 'p', text: FALLBACK_TEXT }];
      }
      return blocks;
    } catch (e) {
      hilog.warn(0x0001, TAG, 'load rawfile failed: %{public}s', e instanceof Error ? e.message : '');
      this.loadFailed = true;
      return [{ type: 'p', text: FALLBACK_TEXT }];
    }
  }

  @Builder
  blockView(block: LegalBlock) {
    if (block.type === 'h1') {
      Text(block.text)
        .fontSize(Ds.fs(20))
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
        .margin({ top: 6, bottom: 6 })
    } else if (block.type === 'h2') {
      Text(block.text)
        .fontSize(Ds.fs(15))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
        .margin({ top: 16, bottom: 4 })
    } else if (block.type === 'li') {
      Row({ space: 8 }) {
        Text('·')
          .fontSize(Ds.fs(14))
          .lineHeight(Ds.fs(22))
          .fontColor($r('app.color.brand_primary'))
        Text(block.text)
          .fontSize(Ds.fs(14))
          .lineHeight(Ds.fs(22))
          .fontColor($r('app.color.text_secondary'))
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .padding({ top: 2, bottom: 2 })
    } else {
      Text(block.text)
        .fontSize(Ds.fs(14))
        .lineHeight(Ds.fs(23))
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
        .margin({ top: 2 })
    }
  }

  build() {
    Column() {
      SubPageBar({
        title: this.titleOf(this.docType),
        onBack: () => {
          this.getUIContext().getRouter().back();
        }
      })

      Scroll() {
        Column({ space: 2 }) {
          if (this.loadFailed) {
            Text('协议正文缺失，请更新到最新版本后重试。')
              .fontSize(Ds.caption())
              .fontColor($r('app.color.warn'))
              .width('100%')
              .margin({ bottom: 6 })
          }
          Text('家康档 FamilyHealth · 本页面内容随应用包内置，无需联网')
            .fontSize(Ds.tiny())
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
            .margin({ bottom: 8 })
          ForEach(this.blocks, (block: LegalBlock, index: number) => {
            this.blockView(block)
          }, (block: LegalBlock, index: number) => `${index}_${block.type}_${block.text.length}`)
          Blank().height(28)
        }
        .width('100%')
        .padding({ left: Ds.gutter, right: Ds.gutter, top: 6 })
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
    .backgroundColor($r('app.color.bg_page'))
  }
}
