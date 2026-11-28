import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { Ds } from '../common/Design';
import { LegalDocParams, PermissionRow } from '../common/Types';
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

const TAG: string = 'FhPrivacyPage';

/** 隐私与安全：应用锁 PIN、系统权限清单、合规弹窗预览、导出备份、抹除全部数据。 */
@Entry
@ComponentV2
struct PrivacySecurityPage {
  @Local store: AppStore = AppStore.getInstance();
  /** 底部面板：mode = 'pin' | 'consent' */
  @Local showSheet: boolean = false;
  @Local sheetMode: string = 'pin';
  @Local pin1: string = '';
  @Local pin2: string = '';
  @Local backupPath: string = '';
  @Local exporting: boolean = false;
  @Local pinBusy: boolean = false;

  aboutToAppear(): void {
    this.store.refreshElderScale();
  }

  onBackPress(): boolean {
    if (this.showSheet) {
      this.showSheet = false;
      return true;
    }
    this.getUIContext().getRouter().back();
    return true;
  }

  private permissions(): PermissionRow[] {
    const camera: PermissionRow = {
      title: '相机',
      desc: '拍摄化验单与药盒，调用系统相机选择器，应用不申请相机权限',
      state: '免权限'
    };
    const photo: PermissionRow = {
      title: '相册选择器',
      desc: '单张按需选取，应用无全局相册读取权限',
      state: '按需选择'
    };
    const health: PermissionRow = {
      title: '运动健康数据',
      desc: 'V1.0 未接入 Health Service Kit，体征由手动或手表演示入口记录',
      state: '未接入'
    };
    const reminder: PermissionRow = {
      title: '系统代理提醒',
      desc: '到点触发服药与复查提醒，不常驻后台',
      state: '已声明'
    };
    const network: PermissionRow = {
      title: '网络访问',
      desc: '仅会员购买与意见反馈使用，档案与 OCR 全程离线',
      state: '已声明'
    };
    return [camera, photo, health, reminder, network];
  }

  private onAppLockToggle(on: boolean): void {
    if (on) {
      this.pin1 = '';
      this.pin2 = '';
      this.sheetMode = 'pin';
      this.showSheet = true;
      return;
    }
    this.disableLock();
  }

  private async disableLock(): Promise<void> {
    try {
      await this.store.setAppLock('');
      FhToast.show(this.store.settings.appLockEnabled ? '关闭失败，请重试' : '已关闭应用锁');
    } catch (e) {
      hilog.error(0x0001, TAG, 'disable lock failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('操作失败，请重试');
    }
  }

  private async savePin(): Promise<void> {
    if (this.pinBusy) return;
    if (!/^\d{4}$/.test(this.pin1)) {
      FhToast.show('请输入 4 位数字密码');
      return;
    }
    if (this.pin1 !== this.pin2) {
      FhToast.show('两次输入的密码不一致');
      return;
    }
    this.pinBusy = true;
    try {
      await this.store.setAppLock(this.pin1);
      this.showSheet = false;
      this.pin1 = '';
      this.pin2 = '';
      FhToast.show(this.store.settings.appLockEnabled ? '应用锁已开启' : '设置失败，请重试');
    } catch (e) {
      hilog.error(0x0001, TAG, 'setAppLock failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('设置失败，请重试');
    } finally {
      this.pinBusy = false;
    }
  }

  private async exportBackup(): Promise<void> {
    if (this.exporting) return;
    this.exporting = true;
    try {
      const path: string = await this.store.exportBackup();
      this.backupPath = path;
      FhToast.show('已导出 JSON 备份（未加密，请妥善保管）');
      hilog.info(0x0001, TAG, 'backup exported');
    } catch (e) {
      hilog.error(0x0001, TAG, 'exportBackup failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('导出失败，请重试');
    } finally {
      this.exporting = false;
    }
  }

  private confirmWipe(): void {
    this.getUIContext().showAlertDialog({
      title: '抹除全部本地数据？',
      message: '将销毁本地加密数据库与报告原图密钥，抹除后无法恢复（应用设置保留）。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '抹除',
        fontColor: $r('app.color.danger'),
        action: () => {
          this.wipe();
        }
      }
    });
  }

  private async wipe(): Promise<void> {
    try {
      await this.store.wipeAllData();
      this.backupPath = '';
      FhToast.show('本地数据已抹除');
    } catch (e) {
      hilog.error(0x0001, TAG, 'wipeAllData failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('抹除失败，请重试');
    }
  }

  @Builder
  fieldLabel(text: string) {
    Text(text)
      .fontSize(Ds.caption())
      .fontColor($r('app.color.text_secondary'))
      .width('100%')
  }

  @Builder
  pinSheet() {
    Column({ space: 12 }) {
      SheetHeader({
        title: '设置应用锁',
        subtitle: '每次打开应用需输入 4 位数字密码',
        onClose: () => {
          this.showSheet = false;
        }
      })
      Column({ space: 8 }) {
        this.fieldLabel('输入 4 位密码')
        TextInput({ text: this.pin1, placeholder: '••••' })
          .width('100%')
          .height(48)
          .type(InputType.NUMBER_PASSWORD)
          .maxLength(4)
          .fontSize(Ds.fs(20))
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.input_bg'))
          .borderRadius(Ds.radiusInput)
          .padding({ left: 12, right: 12 })
          .onChange((text: string) => {
            this.pin1 = text;
          })
        this.fieldLabel('再次输入确认')
        TextInput({ text: this.pin2, placeholder: '••••' })
          .width('100%')
          .height(48)
          .type(InputType.NUMBER_PASSWORD)
          .maxLength(4)
          .fontSize(Ds.fs(20))
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.input_bg'))
          .borderRadius(Ds.radiusInput)
          .padding({ left: 12, right: 12 })
          .onChange((text: string) => {
            this.pin2 = text;
          })
        Text('密码仅以加盐哈希保存在本机，不会上传；忘记密码需抹除数据后重新开启。')
          .fontSize(Ds.tiny())
          .lineHeight(Ds.fs(16))
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
      }
      .width('100%')
      .padding({ left: Ds.gutter, right: Ds.gutter })
      .alignItems(HorizontalAlign.Start)

      Column() {
        PillButton({
          label: this.pinBusy ? '保存中…' : '开启应用锁',
          active: !this.pinBusy,
          onTap: () => {
            this.savePin();
          }
        })
      }
      .width('100%')
      .padding({ left: Ds.gutter, right: Ds.gutter, bottom: 16 })
    }
    .width('100%')
  }

  @Builder
  consentPreviewSheet() {
    Column({ space: 12 }) {
      SheetHeader({
        title: '隐私合规弹窗预览',
        subtitle: '华为应用市场标准首启弹窗',
        onClose: () => {
          this.showSheet = false;
        }
      })

      Column({ space: 10 }) {
        Text('温馨提示')
          .fontSize(Ds.sheetTitle())
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        Text('欢迎使用家康档。我们深知医疗健康记录属于高度敏感个人信息：')
          .fontSize(Ds.fs(13))
          .lineHeight(Ds.fs(20))
          .fontColor($r('app.color.text_secondary'))
        Text('1. 报告 OCR 识别与指标抽取均在设备端侧完成，原图存储于本地 S3 级加密沙箱，不上传第三方服务器；')
          .fontSize(Ds.fs(13))
          .lineHeight(Ds.fs(20))
          .fontColor($r('app.color.text_secondary'))
        Text('2. 相机与相册通过系统安全选择器调用，无需申请全局权限；本应用仅声明网络与系统代理提醒两项权限；')
          .fontSize(Ds.fs(13))
          .lineHeight(Ds.fs(20))
          .fontColor($r('app.color.text_secondary'))
        Text('3. 本应用仅作健康档案管理，不提供医疗诊断或处方建议。')
          .fontSize(Ds.fs(13))
          .lineHeight(Ds.fs(20))
          .fontColor($r('app.color.text_secondary'))
        Row({ space: 4 }) {
          Text('请阅读《用户协议》与《隐私政策》')
            .fontSize(Ds.caption())
            .fontColor($r('app.color.brand_primary'))
            .accessibilityText('查看法律文书')
            .onClick(() => {
              this.showSheet = false;
              const params: LegalDocParams = { docType: 'privacy' };
              this.getUIContext().getRouter().pushUrl({ url: 'pages/LegalDocPage', params: params });
            })
        }
        .width('100%')
        Row({ space: 10 }) {
          Column() {
            PillButton({
              label: '不同意并退出',
              variant: 'ghost',
              compact: true,
              onTap: () => {
                this.showSheet = false;
                FhToast.show('已模拟退出动作');
              }
            })
          }
          .layoutWeight(1)
          Column() {
            PillButton({
              label: '同意并继续',
              compact: true,
              onTap: () => {
                this.showSheet = false;
                FhToast.show('已完成合规授权（预览）');
              }
            })
          }
          .layoutWeight(1)
        }
        .width('100%')
      }
      .width('100%')
      .padding(16)
      .borderRadius(Ds.radiusCard)
      .backgroundColor($r('app.color.bg_card'))
      .border({ width: 0.8, color: $r('app.color.card_border') })
      .alignItems(HorizontalAlign.Start)
      .margin({ left: Ds.gutter, right: Ds.gutter })
    }
    .width('100%')
  }

  @Builder
  sheetBody() {
    if (this.sheetMode === 'pin') {
      this.pinSheet()
    } else {
      this.consentPreviewSheet()
    }
  }

  build() {
    Column() {
      SubPageBar({
        title: '隐私与安全',
        onBack: () => {
          this.getUIContext().getRouter().back();
        }
      })

      Scroll() {
        Column({ space: 12 }) {
          InfoBanner({
            text: this.store.dbEncrypted
              ? '数据默认只存本机：数据库 S3 级加密、原图端侧加密、OCR 全程离线，不含广告与统计 SDK。'
              : '数据默认只存本机：原图端侧加密、OCR 全程离线；当前设备数据库未启用系统加密，请勿录入敏感信息。',
            tone: this.store.dbEncrypted ? 'neutral' : 'warn'
          })

          SectionTitle({ title: '应用锁' })
          GroupCard({ pad: 0 }) {
            RowItem({
              icon: $r('app.media.ic_lock'),
              title: '应用锁',
              subtitle: this.store.settings.appLockEnabled ? '已开启 · 打开应用需输入 4 位密码' : '开启后每次打开需输入 4 位数字密码',
              showChevron: false,
              showToggle: true,
              toggle: this.store.settings.appLockEnabled,
              rowHeight: Ds.rowHeightNow(),
              onToggle: (on: boolean) => {
                this.onAppLockToggle(on);
              }
            })
          }

          SectionTitle({ title: '系统权限管理' })
          GroupCard({ pad: 0 }) {
            ForEach(this.permissions(), (row: PermissionRow, index: number) => {
              RowItem({
                title: row.title,
                subtitle: row.desc,
                value: row.state,
                showChevron: false,
                rowHeight: Ds.vp(62)
              })
              if (index < this.permissions().length - 1) {
                RowDivider({ indent: 14 })
              }
            }, (row: PermissionRow) => row.title)
          }

          SectionTitle({ title: '合规与数据' })
          GroupCard({ pad: 0 }) {
            RowItem({
              icon: $r('app.media.ic_lock'),
              title: '本地数据库加密',
              subtitle: this.store.dbEncrypted ? '系统 S3 级加密存储已启用' : '当前设备降级为 S1，建议勿录入敏感信息',
              value: this.store.dbEncrypted ? 'S3' : 'S1',
              showChevron: false,
              rowHeight: Ds.rowHeightNow()
            })
            RowDivider({ indent: 58 })
            RowItem({
              icon: $r('app.media.ic_shield'),
              title: '隐私合规弹窗预览',
              subtitle: '首启温馨提示与授权说明',
              showChevron: true,
              onTap: () => {
                this.sheetMode = 'consent';
                this.showSheet = true;
              }
            })
            RowDivider({ indent: 58 })
            RowItem({
              icon: $r('app.media.ic_export'),
              title: this.exporting ? '正在导出…' : '导出本地备份',
              subtitle: '导出 JSON 备份文件（未加密，沙箱内）',
              showChevron: true,
              onTap: () => {
                this.exportBackup();
              }
            })
            if (this.backupPath.length > 0) {
              Column({ space: 2 }) {
                Text('备份路径')
                  .fontSize(Ds.tiny())
                  .fontColor($r('app.color.text_secondary'))
                Text(this.backupPath)
                  .fontSize(Ds.tiny())
                  .fontColor($r('app.color.text_tertiary'))
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text('明文 JSON 备份，请自行妥善保管，勿随意分享')
                  .fontSize(Ds.tiny())
                  .fontColor($r('app.color.text_tertiary'))
              }
              .width('100%')
              .padding({ left: 58, right: 14, bottom: 10 })
              .alignItems(HorizontalAlign.Start)
            }
            RowDivider({ indent: 58 })
            RowItem({
              icon: $r('app.media.ic_trash'),
              title: '抹除全部本地数据',
              subtitle: '销毁本地数据库与原图密钥',
              titleDanger: true,
              valueDanger: true,
              showChevron: true,
              onTap: () => {
                this.confirmWipe();
              }
            })
          }

          Text(AppConstants.ENCRYPT_NOTE)
            .fontSize(Ds.tiny())
            .lineHeight(Ds.fs(17))
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
            .padding({ left: 4 })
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
    .bindSheet(this.showSheet, this.sheetBody(), {
      height: SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: false,
      backgroundColor: $r('app.color.bg_sheet'),
      onDisappear: () => {
        this.showSheet = false;
      }
    })
  }
}
