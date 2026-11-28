import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { Ds } from '../common/Design';
import { DocType, LegalDocParams } from '../common/Types';
import {
  FhToast,
  GroupCard,
  InfoBanner,
  PillButton,
  RowDivider,
  RowItem,
  SectionTitle,
  SheetHeader,
  SubPageBar
} from '../components/DesignKit';
import { AppStore } from '../services/AppStore';

const TAG: string = 'FhAboutPage';

/** 关于：品牌、版本、合规声明全文、意见反馈、备案号、法律文书入口。 */
@Entry
@ComponentV2
struct AboutPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local showFeedback: boolean = false;
  @Local feedbackText: string = '';
  @Local feedbackContact: string = '';

  aboutToAppear(): void {
    this.store.refreshElderScale();
  }

  onBackPress(): boolean {
    if (this.showFeedback) {
      this.showFeedback = false;
      return true;
    }
    this.getUIContext().getRouter().back();
    return true;
  }

  private openLegal(docType: DocType): void {
    const params: LegalDocParams = { docType: docType };
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/LegalDocPage',
      params: params
    });
  }

  private submitFeedback(): void {
    if (this.feedbackText.trim().length === 0) {
      FhToast.show('请填写反馈内容');
      return;
    }
    // 演示环境无服务端，仅本地校验后给出提交回执
    this.showFeedback = false;
    this.feedbackText = '';
    this.feedbackContact = '';
    FhToast.show('感谢反馈，已记录');
    hilog.info(0x0001, TAG, 'feedback submitted locally');
  }

  @Builder
  feedbackSheet() {
    Column({ space: 12 }) {
      SheetHeader({
        title: '意见反馈',
        subtitle: `或邮件联系 ${AppConstants.FEEDBACK_EMAIL}`,
        onClose: () => {
          this.showFeedback = false;
        }
      })

      TextArea({ text: this.feedbackText, placeholder: '请描述报告识别问题或功能建议…' })
        .width('100%')
        .height(112)
        .fontSize(Ds.fs(14))
        .fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_tertiary'))
        .placeholderFont({ size: Ds.fs(14) })
        .backgroundColor($r('app.color.input_bg'))
        .borderRadius(Ds.radiusInput)
        .padding(10)
        .onChange((text: string) => {
          this.feedbackText = text;
        })

      TextInput({ text: this.feedbackContact, placeholder: '联系邮箱（选填）' })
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
          this.feedbackContact = text;
        })

      PillButton({
        label: '提交反馈',
        onTap: () => {
          this.submitFeedback();
        }
      })

      Text('反馈内容仅在本机校验后记录，不会上传第三方服务器。')
        .fontSize(Ds.tiny())
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
        .textAlign(TextAlign.Center)
      Blank().height(8)
    }
    .width('100%')
    .padding({ left: Ds.gutter, right: Ds.gutter })
  }

  @Builder
  brandCard() {
    Column({ space: 10 }) {
      Image($r('app.media.foreground'))
        .width(64)
        .height(64)
        .objectFit(ImageFit.Contain)
        .borderRadius(16)
      Text(AppConstants.APP_LABEL)
        .fontSize(Ds.fs(20))
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
      Text(`Version ${AppConstants.VERSION_NAME} (${AppConstants.VERSION_CODE})`)
        .fontSize(Ds.caption())
        .fontColor($r('app.color.text_secondary'))
      Text('家庭健康档案与用药守护 · 端侧优先')
        .fontSize(Ds.tiny())
        .fontColor($r('app.color.text_tertiary'))
    }
    .width('100%')
    .padding({ top: 22, bottom: 18 })
    .justifyContent(FlexAlign.Center)
  }

  build() {
    Column() {
      SubPageBar({
        title: '关于家康档',
        onBack: () => {
          this.getUIContext().getRouter().back();
        }
      })

      Scroll() {
        Column({ space: 14 }) {
          GroupCard({ pad: 0 }) {
            this.brandCard()
          }

          SectionTitle({ title: '合规声明' })
          GroupCard({ pad: 14 }) {
            Text(AppConstants.DISCLAIMER)
              .fontSize(Ds.fs(13))
              .lineHeight(Ds.fs(21))
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
            Text(AppConstants.ENCRYPT_NOTE)
              .fontSize(Ds.fs(13))
              .lineHeight(Ds.fs(21))
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
              .margin({ top: 8 })
            Text('最小权限：相机（系统相机选择器，仅拍摄报告与药盒时）、相册 Picker（按需选择单张）、运动健康数据（仅在您主动授权读取时）、系统代理提醒（到点提醒）、网络（会员与反馈）。')
              .fontSize(Ds.fs(13))
              .lineHeight(Ds.fs(21))
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
              .margin({ top: 8 })
          }

          SectionTitle({ title: '法律信息' })
          GroupCard({ pad: 0 }) {
            RowItem({
              title: '用户协议',
              showChevron: true,
              onTap: () => {
                this.openLegal('agreement');
              }
            })
            RowDivider({ indent: 14 })
            RowItem({
              title: '隐私政策',
              showChevron: true,
              onTap: () => {
                this.openLegal('privacy');
              }
            })
            RowDivider({ indent: 14 })
            RowItem({
              title: '个人信息收集清单',
              showChevron: true,
              onTap: () => {
                this.openLegal('personal_info');
              }
            })
            RowDivider({ indent: 14 })
            RowItem({
              title: '第三方信息共享清单',
              showChevron: true,
              onTap: () => {
                this.openLegal('third_party');
              }
            })
          }

          SectionTitle({ title: '支持' })
          GroupCard({ pad: 0 }) {
            RowItem({
              icon: $r('app.media.ic_info'),
              title: '意见反馈',
              subtitle: AppConstants.FEEDBACK_EMAIL,
              showChevron: true,
              onTap: () => {
                this.showFeedback = true;
              }
            })
          }

          InfoBanner({ text: `${AppConstants.ICP} · 深圳市中贝科技有限公司` })

          Blank().height(12)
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
    .backgroundColor($r('app.color.bg_page'))
    .bindSheet(this.showFeedback, this.feedbackSheet(), {
      height: SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: false,
      backgroundColor: $r('app.color.bg_sheet'),
      onDisappear: () => {
        this.showFeedback = false;
      }
    })
  }
}
