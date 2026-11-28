import { pasteboard } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { Ds } from '../common/Design';
import { DocType } from '../common/Types';
import { AppStore } from '../services/AppStore';
import { ConsentDialog } from './ConsentDialog';
import {
  FhToast,
  GroupCard,
  NavBar,
  RowDivider,
  RowItem,
  SectionTitle,
  SheetHeader
} from './DesignKit';

const TAG: string = 'FhSettingsView';

/**
 * Tab 3「设置」。
 *
 * 严格 4 分组：会员与服务 / 通用 / 隐私与数据安全 / 关于与法律信息。
 * 开关直接调 AppStore setter（settings 整体替换后 @Trace 自动刷新）；
 * 隐私合规弹窗预览复用 ConsentDialog（不触发真实同意流程）；
 * 抹除 / 恢复演示数据均二次确认。
 */
@ComponentV2
export struct SettingsView {
  @Param onOpenPro: () => void = () => {
  };
  @Param onOpenFamilyShare: () => void = () => {
  };
  @Param onOpenPrivacy: () => void = () => {
  };
  @Param onOpenSecurity: () => void = () => {
  };
  @Param onOpenAbout: () => void = () => {
  };
  @Param onOpenLegal: (docType: DocType) => void = (docType: DocType) => {
  };
  @Param onOpenSummary: () => void = () => {
  };

  @Local store: AppStore = AppStore.getInstance();
  @Local showFeedback: boolean = false;
  @Local showConsentPreview: boolean = false;
  @Local busy: boolean = false;

  aboutToAppear(): void {
    this.store.refreshElderScale();
  }

  private isDarkMode(): boolean {
    return this.store.settings.themeMode === 'dark';
  }

  private themeSubtitle(): string {
    if (this.store.settings.themeMode === 'system') return '跟随系统';
    return this.isDarkMode() ? '已开启' : '已关闭';
  }

  private proValue(): string {
    return this.store.isPro ? 'Pro 已开通' : '免费版';
  }

  private memberCountText(): string {
    return `${this.store.members.length} 位成员`;
  }

  private setDark(on: boolean): void {
    this.store.setThemeMode(on ? 'dark' : 'light').catch((e: Error) => {
      hilog.error(0x0001, TAG, 'setThemeMode failed: %{public}s', e.message);
      FhToast.show('切换失败，请重试');
    });
  }

  private setLiveView(on: boolean): void {
    this.store.setLiveViewEnabled(on).catch((e: Error) => {
      hilog.error(0x0001, TAG, 'setLiveViewEnabled failed: %{public}s', e.message);
      FhToast.show('切换失败，请重试');
    });
  }

  private setElderMode(on: boolean): void {
    this.store.setElderMode(on).catch((e: Error) => {
      hilog.error(0x0001, TAG, 'setElderMode failed: %{public}s', e.message);
      FhToast.show('切换失败，请重试');
    });
  }

  private async exportBackup(): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    try {
      const path: string = await this.store.exportBackup();
      if (path.length === 0) {
        FhToast.show('导出失败，请稍后重试');
        return;
      }
      hilog.info(0x0001, TAG, 'backup exported: %{public}s', path);
      FhToast.show('已导出 JSON 备份（未加密，请妥善保管）');
    } catch (e) {
      hilog.error(0x0001, TAG, 'exportBackup failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('导出失败，请重试');
    } finally {
      this.busy = false;
    }
  }

  private confirmWipe(): void {
    this.getUIContext().showAlertDialog({
      title: '抹除全部本地数据',
      message: '此操作将销毁本地加密数据库与密钥，抹除后无法恢复。确认继续吗？',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '抹除',
        fontColor: $r('app.color.danger'),
        action: () => {
          this.wipeData();
        }
      }
    });
  }

  private async wipeData(): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    try {
      await this.store.wipeAllData();
      FhToast.show('本地数据已彻底抹除');
    } catch (e) {
      hilog.error(0x0001, TAG, 'wipeAllData failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('抹除失败，请重试');
    } finally {
      this.busy = false;
    }
  }

  private confirmRestore(): void {
    this.getUIContext().showAlertDialog({
      title: '恢复演示数据',
      message: '将重置为演示家庭数据，当前本地数据会被覆盖，确认继续吗？',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '恢复',
        fontColor: $r('app.color.brand_primary'),
        action: () => {
          this.restoreData();
        }
      }
    });
  }

  private async restoreData(): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    try {
      await this.store.restoreDemoData();
      FhToast.show('演示数据已恢复');
    } catch (e) {
      hilog.error(0x0001, TAG, 'restoreDemoData failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('恢复失败，请重试');
    } finally {
      this.busy = false;
    }
  }

  private copyEmail(): void {
    try {
      const data: pasteboard.PasteData =
        pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, AppConstants.FEEDBACK_EMAIL);
      pasteboard.getSystemPasteboard().setDataSync(data);
      FhToast.show('邮箱已复制');
    } catch (e) {
      hilog.error(0x0001, TAG, 'copy failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('复制失败，请手动记录');
    }
  }

  private openDoc(docType: DocType): void {
    this.onOpenLegal(docType);
  }

  @Builder
  feedbackSheet() {
    Column() {
      SheetHeader({
        title: '意见反馈',
        subtitle: '报告识别问题或功能建议，欢迎反馈',
        onClose: () => {
          this.showFeedback = false;
        }
      })

      Column({ space: 12 }) {
        Column({ space: 6 }) {
          Text('反馈邮箱')
            .fontSize(Ds.caption())
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
          Row({ space: 10 }) {
            Text(AppConstants.FEEDBACK_EMAIL)
              .fontSize(Ds.fs(16))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('复制')
              .fontSize(Ds.control())
              .fontColor($r('app.color.brand_primary'))
              .height(32)
              .padding({ left: 14, right: 14 })
              .borderRadius(Ds.radiusPill)
              .backgroundColor($r('app.color.brand_soft'))
              .accessibilityText('复制反馈邮箱')
              .onClick(() => this.copyEmail())
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 12, bottom: 12 })
          .borderRadius(Ds.radiusCard)
          .backgroundColor($r('app.color.bg_card'))
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        Text('请附上报告类型与识别错误内容；邮件中请勿发送完整健康数据。')
          .fontSize(Ds.caption())
          .lineHeight(Ds.fs(18))
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
        Text('我们会在 3 个工作日内回复。')
          .fontSize(Ds.caption())
          .lineHeight(Ds.fs(18))
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
      }
      .width('100%')
      .padding({ left: Ds.gutter, right: Ds.gutter, top: 4, bottom: 28 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .backgroundColor($r('app.color.bg_sheet'))
  }

  @Builder
  memberServiceGroup() {
    Column({ space: 8 }) {
      SectionTitle({ title: '会员与服务' })
      GroupCard({ pad: 0 }) {
        RowItem({
          title: '家康档 Pro',
          subtitle: '10 位成员 · 无限归档 · 漏服通知',
          value: this.proValue(),
          rowHeight: Ds.rowHeightNow(),
          onTap: () => this.onOpenPro()
        })
        RowDivider({ indent: 14 })
        RowItem({
          title: '家庭共享权限',
          subtitle: '按成员控制用药与归档授权',
          value: this.memberCountText(),
          rowHeight: Ds.rowHeightNow(),
          onTap: () => this.onOpenFamilyShare()
        })
        RowDivider({ indent: 14 })
        RowItem({
          title: '就诊摘要',
          subtitle: '复诊携带 · 一页速览',
          value: '导出',
          rowHeight: Ds.rowHeightNow(),
          onTap: () => this.onOpenSummary()
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  generalGroup() {
    Column({ space: 8 }) {
      SectionTitle({ title: '通用' })
      GroupCard({ pad: 0 }) {
        RowItem({
          title: '深色模式',
          subtitle: this.themeSubtitle(),
          showChevron: false,
          showToggle: true,
          toggle: this.isDarkMode(),
          rowHeight: Ds.rowHeightNow(),
          onToggle: (on: boolean) => this.setDark(on)
        })
        RowDivider({ indent: 14 })
        RowItem({
          title: '今日进度胶囊',
          subtitle: this.store.settings.liveViewEnabled ? '应用内展示今日服药进度' : '已关闭',
          showChevron: false,
          showToggle: true,
          toggle: this.store.settings.liveViewEnabled,
          rowHeight: Ds.rowHeightNow(),
          onToggle: (on: boolean) => this.setLiveView(on)
        })
        RowDivider({ indent: 14 })
        RowItem({
          title: '长辈大字模式',
          subtitle: this.store.elderMode ? '已开启 · 字号与行高 1.2×' : '标准字号',
          showChevron: false,
          showToggle: true,
          toggle: this.store.elderMode,
          rowHeight: Ds.rowHeightNow(),
          onToggle: (on: boolean) => this.setElderMode(on)
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  privacyGroup() {
    Column({ space: 8 }) {
      SectionTitle({ title: '隐私与数据安全' })
      GroupCard({ pad: 0 }) {
        RowItem({
          title: '隐私与安全',
          subtitle: '应用锁 · 权限 · 备份',
          rowHeight: Ds.rowHeightNow(),
          onTap: () => this.onOpenPrivacy()
        })
        RowDivider({ indent: 14 })
        RowItem({
          title: '系统权限管理',
          subtitle: '相机选择器 · 系统提醒 · 网络',
          value: '最小授权',
          rowHeight: Ds.rowHeightNow(),
          onTap: () => this.onOpenSecurity()
        })
        RowDivider({ indent: 14 })
        RowItem({
          title: '隐私合规弹窗预览',
          subtitle: '首启弹窗与协议入口',
          rowHeight: Ds.rowHeightNow(),
          onTap: () => {
            this.showConsentPreview = true;
          }
        })
        RowDivider({ indent: 14 })
        RowItem({
          title: '导出本地备份',
          subtitle: '导出 JSON 备份（未加密）',
          rowHeight: Ds.rowHeightNow(),
          onTap: () => {
            this.exportBackup();
          }
        })
        RowDivider({ indent: 14 })
        RowItem({
          title: '抹除全部本地数据',
          titleDanger: true,
          subtitle: '销毁本地加密数据库与密钥',
          rowHeight: Ds.rowHeightNow(),
          onTap: () => this.confirmWipe()
        })
        RowDivider({ indent: 14 })
        RowItem({
          title: '恢复演示数据',
          subtitle: '重置为演示家庭数据',
          rowHeight: Ds.rowHeightNow(),
          onTap: () => this.confirmRestore()
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  aboutGroup() {
    Column({ space: 8 }) {
      SectionTitle({ title: '关于与法律信息' })
      GroupCard({ pad: 0 }) {
        RowItem({
          title: '用户协议',
          rowHeight: Ds.rowHeightNow(),
          onTap: () => this.openDoc('agreement')
        })
        RowDivider({ indent: 14 })
        RowItem({
          title: '隐私政策',
          rowHeight: Ds.rowHeightNow(),
          onTap: () => this.openDoc('privacy')
        })
        RowDivider({ indent: 14 })
        RowItem({
          title: '个人信息收集清单',
          rowHeight: Ds.rowHeightNow(),
          onTap: () => this.openDoc('personal_info')
        })
        RowDivider({ indent: 14 })
        RowItem({
          title: '第三方信息共享清单',
          rowHeight: Ds.rowHeightNow(),
          onTap: () => this.openDoc('third_party')
        })
        RowDivider({ indent: 14 })
        RowItem({
          title: '意见反馈',
          subtitle: AppConstants.FEEDBACK_EMAIL,
          rowHeight: Ds.rowHeightNow(),
          onTap: () => {
            this.showFeedback = true;
          }
        })
        RowDivider({ indent: 14 })
        RowItem({
          title: '关于家康档',
          value: `Version ${AppConstants.VERSION_NAME}`,
          rowHeight: Ds.rowHeightNow(),
          onTap: () => this.onOpenAbout()
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Stack() {
      Column() {
        NavBar({
          title: '设置',
          showLock: false
        })

        Scroll() {
          Column({ space: 14 }) {
            this.memberServiceGroup()
            this.generalGroup()
            this.privacyGroup()
            this.aboutGroup()

            Text(`Version ${AppConstants.VERSION_NAME} (${AppConstants.VERSION_CODE}) · ${AppConstants.ICP}`)
              .fontSize(Ds.tiny())
              .fontColor($r('app.color.text_tertiary'))
              .textAlign(TextAlign.Center)
              .width('100%')
              .padding({ top: 6, bottom: 8 })
          }
          .width('100%')
          .padding({ left: Ds.gutter, right: Ds.gutter, top: 2, bottom: 28 })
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

      // 隐私合规弹窗预览：只做视觉与协议入口预览，不触发真实同意流程
      if (this.showConsentPreview) {
        ConsentDialog({
          onAccept: () => {
            this.showConsentPreview = false;
            FhToast.show('已完成合规授权');
          },
          onDecline: () => {
            this.showConsentPreview = false;
          },
          onOpenDoc: (docType: string) => {
            this.showConsentPreview = false;
            this.openDoc(docType as DocType);
          }
        })
      }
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
