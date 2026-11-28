import { Ds } from '../common/Design';
import { PillButton } from './DesignKit';

/**
 * 首启隐私合规弹窗（华为应用市场标准首启弹窗）。
 *
 * 结构参考播放器 PrivacyConsentDialog，品牌色改为医护青；
 * 文案对齐文档 5.6/F13：端侧 Core Vision 解析、S3 加密、最小权限、不做医疗诊断。
 *
 * 合规要点：
 * - 不预置勾选（本弹窗不设勾选框，点「同意并继续」即视为明示同意）；
 * - 《用户协议》《隐私政策》全文可点，由宿主路由到 LegalDocPage；
 * - 「不同意并退出」为独立按钮，不与同意按钮合并。
 *
 * 由 Index 在 !privacyAccepted 时全屏挂载；设置页「隐私合规弹窗预览」复用同一组件。
 */
@ComponentV2
export struct ConsentDialog {
  @Param onAccept: () => void = () => {
  };
  @Param onDecline: () => void = () => {
  };
  @Param onOpenDoc: (docType: string) => void = (docType: string) => {
  };

  @Builder
  ruleItem(index: string, text: string) {
    Row({ space: 8 }) {
      Text(index)
        .fontSize(Ds.caption())
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.brand_primary'))
        .width(12)
      Text(text)
        .fontSize(Ds.fs(13))
        .lineHeight(Ds.fs(20))
        .fontColor($r('app.color.text_secondary'))
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // 遮罩：深色下也保持足够的对比度
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.scrim'))
        .backdropBlur(10)

      Column({ space: 14 }) {
        Row({ space: 10 }) {
          Column() {
            Image($r('app.media.ic_shield'))
              .width(20)
              .height(20)
              .fillColor($r('app.color.brand_primary'))
          }
          .width(38)
          .height(38)
          .borderRadius(10)
          .backgroundColor($r('app.color.brand_soft'))
          .justifyContent(FlexAlign.Center)

          Column({ space: 2 }) {
            Text('温馨提示')
              .fontSize(Ds.fs(17))
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary'))
            Text('欢迎使用家康档 · 家庭健康档案')
              .fontSize(Ds.caption())
              .fontColor($r('app.color.text_secondary'))
              .maxLines(1)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')

        Column({ space: 9 }) {
          Text('隐私与权限说明')
            .fontSize(Ds.fs(14))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
          this.ruleItem('1', '报告识别与指标抽取均在设备端侧完成（Core Vision），报告原图与本机数据库使用 S3 级加密存储，不上传云端。')
          this.ruleItem('2', '相机与相册通过系统安全选择器按需调用，应用不申请全局相机/相册权限；本应用仅声明网络访问与系统代理提醒两项权限，可随时在系统设置中撤回。')
          this.ruleItem('3', '本应用仅用于家庭健康信息记录，不提供医疗诊断、病情解读或处方建议。')
        }
        .width('100%')
        .padding(14)
        .borderRadius(12)
        .backgroundColor($r('app.color.bg_fill'))
        .alignItems(HorizontalAlign.Start)

        // 协议全文入口：Span 可点，逐项跳转法律文书页
        Text() {
          Span('点击阅读并同意 ')
          Span('《用户协议》')
            .fontColor($r('app.color.brand_primary'))
            .onClick(() => this.onOpenDoc('agreement'))
          Span(' 与 ')
          Span('《隐私政策》')
            .fontColor($r('app.color.brand_primary'))
            .onClick(() => this.onOpenDoc('privacy'))
        }
        .fontSize(Ds.fs(13))
        .lineHeight(Ds.fs(19))
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
        .accessibilityText('阅读用户协议与隐私政策')

        Row({ space: 10 }) {
          Column() {
            PillButton({
              label: '不同意并退出',
              variant: 'ghost',
              onTap: () => this.onDecline()
            })
          }
          .layoutWeight(1)

          Column() {
            PillButton({
              label: '同意并继续',
              onTap: () => this.onAccept()
            })
          }
          .layoutWeight(1)
        }
        .width('100%')
      }
      .width('90%')
      .constraintSize({ maxWidth: 460 })
      .padding({ left: 22, right: 22, top: 22, bottom: 20 })
      .borderRadius(22)
      .backgroundColor($r('app.color.bg_elevated'))
      .border({ width: 0.8, color: $r('app.color.card_border') })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
  }
}
