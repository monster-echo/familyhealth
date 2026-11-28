import { common } from '@kit.AbilityKit';
import { StorageKeys } from '../common/Constants';
import { Ds } from '../common/Design';
import { Layout } from '../common/Layout';
import {
  BreakpointType,
  DocType,
  FamilyShareParams,
  Gender,
  LegalDocParams,
  MemberEditParams,
  PlanEditParams,
  Relation,
  ReportDetailParams,
  SummaryParams,
  TrendParams,
  VitalRecordParams,
  VitalType
} from '../common/Types';
import { AppStore } from '../services/AppStore';
import { ArchiveView } from '../components/ArchiveView';
import { ConsentDialog } from '../components/ConsentDialog';
import { OnboardingSheet } from '../components/OnboardingSheet';
import { ScanSheet } from '../components/ScanSheet';
import { SettingsView } from '../components/SettingsView';
import { TodayView } from '../components/TodayView';
import { FhToast } from '../components/DesignKit';

/**
 * 应用主框架：3 Tab（今日 / 医档 / 设置）+ 首启合规弹窗 + 建档引导 + 应用锁 + 全局扫描面板。
 *
 * 设计原则（文档 5.3）：底部导航严格收敛为 3 个 Tab，不设悬浮球；
 * 扫描是全局动作，由本页统一挂 bindSheet，今日/医档只负责触发。
 */
@Entry
@ComponentV2
struct Index {
  @Local store: AppStore = AppStore.getInstance();
  @Local activeTab: number = 0;
  @Local showScan: boolean = false;
  @Local showLiveSheet: boolean = false;
  @Local pin: string = '';
  @Local pinError: string = '';
  @Local busy: boolean = false;

  aboutToAppear(): void {
    const app = this.store;
    if (!app.initialized) {
      app.init(this.getUIContext().getHostContext() as common.UIAbilityContext).catch((e: Error) => {
        FhToast.show(`初始化失败：${e.message}`);
      });
    }
    this.consumeIntent();
  }

  onPageShow(): void {
    this.consumeIntent();
    // 每次回前台刷新一次今日剂量（跨天/漏服状态可能已变化）
    this.store.onAppForeground().catch(() => {
    });
  }

  private consumeIntent(): void {
    const tab = this.store.consumePendingTab();
    if (tab === '0' || tab === '1' || tab === '2') {
      this.activeTab = Number(tab);
    } else if (tab === '3') {
      this.activeTab = 2;
    }
    const action = this.store.consumePendingAction();
    if (action === 'scan') {
      this.activeTab = 1;
      this.showScan = true;
    }
  }

  private push(url: string, params?: Object): void {
    this.getUIContext().getRouter().pushUrl({ url, params });
  }

  private openLegal(docType: DocType): void {
    const params: LegalDocParams = { docType: docType };
    this.push('pages/LegalDocPage', params);
  }

  private openReport(reportId: string): void {
    const params: ReportDetailParams = { reportId: reportId };
    this.push('pages/ReportDetailPage', params);
  }

  private openTrend(standardCode: string): void {
    const params: TrendParams = { memberId: this.store.currentMemberId, standardCode: standardCode };
    this.push('pages/TrendPage', params);
  }

  private openMemberEdit(memberId: string): void {
    const params: MemberEditParams = { memberId: memberId };
    this.push('pages/MemberEditPage', params);
  }

  private openPlanEdit(planId: string): void {
    const params: PlanEditParams = { memberId: this.store.currentMemberId, planId: planId };
    this.push('pages/PlanEditPage', params);
  }

  private openVital(type: VitalType): void {
    const params: VitalRecordParams = { memberId: this.store.currentMemberId, vitalType: type };
    this.push('pages/VitalRecordPage', params);
  }

  private openSummary(): void {
    const params: SummaryParams = { memberId: this.store.currentMemberId };
    this.push('pages/SummaryPage', params);
  }

  private openFamilyShare(): void {
    const params: FamilyShareParams = { memberId: this.store.currentMemberId };
    this.push('pages/FamilySharePage', params);
  }

  private tabIcon(index: number): Resource {
    if (index === 0) return $r('app.media.ic_home');
    if (index === 1) return $r('app.media.ic_report');
    return $r('app.media.ic_settings');
  }

  private tabLabel(index: number): string {
    if (index === 0) return '今日';
    if (index === 1) return '医档';
    return '设置';
  }

  @Builder
  tabItem(index: number) {
    Column({ space: 3 }) {
      Image(this.tabIcon(index))
        .width(24)
        .height(24)
        .fillColor(this.activeTab === index ? $r('app.color.brand_primary') : $r('app.color.text_tertiary'))
      Text(this.tabLabel(index))
        .fontSize(Ds.tiny())
        .fontWeight(this.activeTab === index ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.activeTab === index ? $r('app.color.brand_primary') : $r('app.color.text_tertiary'))
    }
    .layoutWeight(1)
    .height(56)
    .justifyContent(FlexAlign.Center)
    .accessibilityText(this.tabLabel(index))
    .onClick(() => {
      this.activeTab = index;
    })
  }

  @Builder
  contentView() {
    if (this.activeTab === 0) {
      TodayView({
        onScan: () => {
          this.showScan = true;
        },
        onOpenReport: (reportId: string) => this.openReport(reportId),
        onOpenVitals: (type: VitalType) => {
          this.openVital(type);
        },
        onOpenFollowUp: () => {
          this.push('pages/FollowUpPage');
        },
        onOpenMemberEdit: (memberId: string) => this.openMemberEdit(memberId),
        onNewMember: () => this.openMemberEdit(''),
        onOpenPlans: () => {
          this.push('pages/MedicationHistoryPage');
        },
        onOpenPlanEdit: (planId: string) => this.openPlanEdit(planId),
        onOpenSecurity: () => {
          this.push('pages/PrivacySecurityPage');
        },
        onOpenLiveView: () => {
          this.showLiveSheet = true;
        }
      })
    } else if (this.activeTab === 1) {
      ArchiveView({
        onScan: () => {
          this.showScan = true;
        },
        onOpenReport: (reportId: string) => this.openReport(reportId),
        onOpenTrend: (standardCode: string) => this.openTrend(standardCode),
        onOpenMemberEdit: (memberId: string) => this.openMemberEdit(memberId),
        onNewMember: () => this.openMemberEdit(''),
        onOpenSummary: () => {
          this.openSummary();
        }
      })
    } else {
      SettingsView({
        onOpenPro: () => {
          this.push('pages/ProStorePage');
        },
        onOpenFamilyShare: () => {
          this.openFamilyShare();
        },
        onOpenPrivacy: () => {
          this.push('pages/PrivacySecurityPage');
        },
        onOpenSecurity: () => {
          this.push('pages/PrivacySecurityPage');
        },
        onOpenAbout: () => {
          this.push('pages/AboutPage');
        },
        onOpenLegal: (docType: DocType) => this.openLegal(docType),
        onOpenSummary: () => {
          this.openSummary();
        }
      })
    }
  }

  @Builder
  liveSheet() {
    Column({ space: 12 }) {
      Text('今日服药进度')
        .fontSize(Ds.sheetTitle())
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
      Text(`${this.store.todayTaken} / ${this.store.todayTotal} 已服 · 应用内胶囊与桌面卡片实时同步`)
        .fontSize(Ds.fs(14))
        .fontColor($r('app.color.text_secondary'))
      Row({ space: 8 }) {
        Text('已开启实况窗通知')
          .fontSize(Ds.fs(14))
          .fontColor($r('app.color.text_primary'))
          .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.store.settings.liveViewEnabled })
          .selectedColor($r('app.color.brand_primary'))
          .onChange((on: boolean) => {
            this.store.setLiveViewEnabled(on).catch(() => {
            });
          })
      }
      .width('100%')
      .padding(12)
      .borderRadius(Ds.radiusCard)
      .backgroundColor($r('app.color.bg_card'))

      Text('今日服药进度在应用内胶囊与桌面卡片同步展示，全部完成后显示完成态。')
        .fontSize(Ds.caption())
        .lineHeight(Ds.fs(18))
        .fontColor($r('app.color.text_tertiary'))
      Text('完整系统实况窗（状态栏/锁屏）需 Live View Kit，当前版本以应用内进度卡呈现。')
        .fontSize(Ds.caption())
        .lineHeight(Ds.fs(18))
        .fontColor($r('app.color.text_tertiary'))
      Text('关闭')
        .width('100%')
        .height(44)
        .textAlign(TextAlign.Center)
        .fontSize(Ds.fs(15))
        .fontColor($r('app.color.brand_primary'))
        .borderRadius(Ds.radiusPill)
        .backgroundColor($r('app.color.brand_soft'))
        .margin({ top: 4 })
        .onClick(() => {
          this.showLiveSheet = false;
        })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 20, bottom: 24 })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  scanSheet() {
    ScanSheet({
      memberId: this.store.currentMemberId,
      onArchived: (reportId: string) => {
        this.showScan = false;
        FhToast.show('已归档到医档');
        this.openReport(reportId);
      },
      onClose: () => {
        this.showScan = false;
      }
    })
  }

  @Builder
  lockScreen() {
    Column() {
      Blank()
      Image($r('app.media.ic_shield'))
        .width(40)
        .height(40)
        .fillColor($r('app.color.brand_primary'))
      Text('家康档已锁定')
        .fontSize(Ds.sheetTitle())
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .margin({ top: 10 })
      Text(this.pinError.length > 0 ? this.pinError : '输入 4 位安全密码解锁')
        .fontSize(Ds.caption())
        .fontColor(this.pinError.length > 0 ? $r('app.color.danger') : $r('app.color.text_secondary'))
        .margin({ top: 6 })

      Row({ space: 14 }) {
        ForEach([0, 1, 2, 3], (i: number) => {
          Column()
            .width(12)
            .height(12)
            .borderRadius(6)
            .backgroundColor(this.pin.length > i ? $r('app.color.brand_primary') : $r('app.color.progress_track'))
        }, (i: number) => `${i}`)
      }
      .margin({ top: 20 })

      Grid() {
        ForEach(['1', '2', '3', '4', '5', '6', '7', '8', '9', '', '0', '⌫'], (key: string) => {
          GridItem() {
            if (key.length > 0) {
              Text(key)
                .width(64)
                .height(64)
                .borderRadius(32)
                .textAlign(TextAlign.Center)
                .fontSize(Ds.fs(22))
                .fontColor($r('app.color.text_primary'))
                .backgroundColor($r('app.color.bg_card'))
                .accessibilityText(`按键 ${key}`)
                .onClick(() => this.onKey(key))
            }
          }
        }, (key: string, index: number) => `${key}_${index}`)
      }
      .columnsTemplate('1fr 1fr 1fr')
      .rowsGap(12)
      .columnsGap(24)
      .width(240)
      .margin({ top: 24 })

      Blank()
      Stack()
        .width(1)
        .height(1)
        .opacity(0)
        .bindSheet(this.store.initialized && !this.store.privacyAccepted, this.privacySheet(), {
          height: '86%',
          dragBar: true,
          showClose: false,
          preferType: SheetType.BOTTOM,
          backgroundColor: $r('app.color.bg_sheet')
        })
      Stack()
        .width(1)
        .height(1)
        .opacity(0)
        .bindSheet(this.store.privacyAccepted && !this.store.settings.onboarded, this.onboardingSheet(), {
          height: SheetSize.LARGE,
          dragBar: true,
          showClose: false,
          preferType: SheetType.BOTTOM,
          backgroundColor: $r('app.color.bg_sheet')
        })

    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_page'))
    .padding({ top: 60, bottom: 40 })
  }

  private onKey(key: string): void {
    if (this.busy) return;
    if (key === '⌫') {
      this.pin = this.pin.length > 0 ? this.pin.substring(0, this.pin.length - 1) : '';
      this.pinError = '';
      return;
    }
    if (this.pin.length >= 4) return;
    this.pin = `${this.pin}${key}`;
    if (this.pin.length === 4) {
      this.busy = true;
      const input = this.pin;
      this.store.verifyAppLock(input).then((ok: boolean) => {
        this.busy = false;
        if (ok) {
          this.pin = '';
          this.pinError = '';
        } else {
          this.pin = '';
          this.pinError = '密码错误，请重试';
        }
      }).catch(() => {
        this.busy = false;
        this.pin = '';
        this.pinError = '校验失败，请重试';
      });
    }
  }

  private bp(): BreakpointType {
    const width = AppStorage.get<number>(StorageKeys.WINDOW_WIDTH) ?? 360;
    if (width >= 1440) return 'xl';
    if (width >= 840) return 'lg';
    if (width >= 600) return 'md';
    return 'sm';
  }

  @Builder
  privacySheet() {
    ConsentDialog({
      onAccept: () => {
        this.store.acceptPrivacy().catch(() => {
        });
      },
      onDecline: () => {
        const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
        ctx.terminateSelf();
      },
      onOpenDoc: (docType: string) => this.openLegal(docType as DocType)
    })
  }

  @Builder
  onboardingSheet() {
    OnboardingSheet({
      onDone: (name: string, relation: Relation, gender: Gender, birthDate: string) => {
        this.store.finishOnboarding(name, relation, gender, birthDate).catch(() => {
        });
      },
      onSkip: () => {
        this.store.finishOnboarding('我', 'SELF', 'UNKNOWN', '').catch(() => {
        });
      }
    })
  }

  build() {
    Stack() {
      Column() {
        Column() {
          this.contentView()
        }
        .layoutWeight(1)
        .width('100%')
        .constraintSize({ maxWidth: Layout.readingMax(this.bp()) })
        .clip(true)

        Row() {
          this.tabItem(0)
          this.tabItem(1)
          this.tabItem(2)
        }
        .width('100%')
        .height(56)
        .backgroundColor($r('app.color.tab_bar'))
        .border({ width: { top: 0.5 }, color: $r('app.color.separator') })
      }
      .width('100%')
      .height('100%')
      .alignItems(HorizontalAlign.Center)
      .backgroundColor($r('app.color.bg_page'))


      if (this.store.appLocked) {
        this.lockScreen()
      }
      Stack()
        .width(1)
        .height(1)
        .opacity(0)
        .bindSheet(this.store.initialized && !this.store.privacyAccepted, this.privacySheet(), {
          height: '86%',
          dragBar: true,
          showClose: false,
          preferType: SheetType.BOTTOM,
          backgroundColor: $r('app.color.bg_sheet')
        })
      Stack()
        .width(1)
        .height(1)
        .opacity(0)
        .bindSheet(this.store.privacyAccepted && !this.store.settings.onboarded, this.onboardingSheet(), {
          height: SheetSize.LARGE,
          dragBar: true,
          showClose: false,
          preferType: SheetType.BOTTOM,
          backgroundColor: $r('app.color.bg_sheet')
        })

    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_page'))
    .bindSheet(this.showLiveSheet, this.liveSheet(), {
      height: SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: false,
      backgroundColor: $r('app.color.bg_sheet'),
      onDisappear: () => {
        this.showLiveSheet = false;
      }
    })
    .bindSheet(this.showScan, this.scanSheet(), {
      height: '88%',
      dragBar: true,
      showClose: false,
      backgroundColor: $r('app.color.bg_sheet'),
      onDisappear: () => {
        this.showScan = false;
      }
    })

  }
}
