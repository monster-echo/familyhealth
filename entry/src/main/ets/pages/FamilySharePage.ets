import { pasteboard } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Ds } from '../common/Design';
import { Formatters } from '../common/Formatters';
import { FamilyShareGrant, FamilyShareParams, InviteInfo, ShareScope } from '../common/Types';
import {
  EmptyState,
  FhToast,
  GroupCard,
  InfoBanner,
  PillButton,
  RowDivider,
  RowItem,
  SectionTitle,
  SubPageBar
} from '../components/DesignKit';
import { AppStore } from '../services/AppStore';

const TAG: string = 'FhFamilySharePage';

/**
 * 演示邀请码二维码：不用三方库，按 code 哈希生成 25×25 伪 QR 点阵
 * （含三个定位角 + 校正时序线，仅为视觉占位，扫码无真实协议）。
 */
@ComponentV2
struct InviteQr {
  @Param code: string = '';
  @Param qrSize: number = 132;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);

  private cssColor(res: Resource): string {
    try {
      const host = this.getUIContext().getHostContext();
      if (host) {
        const argb: number = host.resourceManager.getColorSync(res.id) >>> 0;
        const a: number = (argb >>> 24) & 0xFF;
        const r: number = (argb >>> 16) & 0xFF;
        const g: number = (argb >>> 8) & 0xFF;
        const b: number = argb & 0xFF;
        return `rgba(${r},${g},${b},${Math.round((a / 255) * 100) / 100})`;
      }
    } catch (e) {
      hilog.warn(0x0001, TAG, 'resolve qr color failed');
    }
    return 'rgba(28,28,30,1)';
  }

  private hashSeed(text: string): number {
    let h: number = 2166136261;
    for (let i = 0; i < text.length; i++) {
      h = Math.imul(h ^ text.charCodeAt(i), 16777619);
    }
    return h >>> 0;
  }

  private inFinder(x: number, y: number, n: number): boolean {
    if (x < 8 && y < 8) return true;
    if (x >= n - 8 && y < 8) return true;
    if (x < 8 && y >= n - 8) return true;
    return false;
  }

  private draw(): void {
    try {
      const n: number = 25;
      const size: number = this.qrSize;
      const cell: number = size / n;
      this.ctx.clearRect(0, 0, size, size);
      const fg: string = this.cssColor($r('app.color.text_primary'));

      // 三个定位角（7×7 外框 + 3×3 实心）
      const corners: number[][] = [[0, 0], [n - 7, 0], [0, n - 7]];
      for (let c = 0; c < corners.length; c++) {
        const cx: number = corners[c][0];
        const cy: number = corners[c][1];
        this.ctx.fillStyle = fg;
        this.ctx.fillRect(cx * cell, cy * cell, 7 * cell, 7 * cell);
        this.ctx.clearRect((cx + 1) * cell, (cy + 1) * cell, 5 * cell, 5 * cell);
        this.ctx.fillRect((cx + 2) * cell, (cy + 2) * cell, 3 * cell, 3 * cell);
      }

      // 数据区：确定伪随机点阵（同一 code 永远同一图案）
      let seed: number = this.hashSeed(this.code);
      if (seed === 0) seed = 1;
      for (let y = 0; y < n; y++) {
        for (let x = 0; x < n; x++) {
          if (this.inFinder(x, y, n)) continue;
          seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
          const bit: number = (seed >>> 16) & 1;
          const isTiming: boolean = (x === 6 || y === 6);
          const on: boolean = isTiming ? ((x === 6 ? y : x) % 2 === 0) : bit === 1;
          if (on) {
            this.ctx.fillStyle = fg;
            this.ctx.fillRect(x * cell, y * cell, cell, cell);
          }
        }
      }
    } catch (e) {
      hilog.warn(0x0001, TAG, 'draw qr failed: %{public}s', e instanceof Error ? e.message : '');
    }
  }

  build() {
    Canvas(this.ctx)
      .width(this.qrSize)
      .height(this.qrSize)
      .backgroundColor($r('app.color.bg_card'))
      .borderRadius(8)
      .onReady(() => {
        this.draw();
      })
      .accessibilityText('演示邀请码二维码')
  }
}

/** 家庭共享：按成员授权范围、邀请码、模拟接受、已授权列表与撤销。 */
@Entry
@ComponentV2
struct FamilySharePage {
  @Local store: AppStore = AppStore.getInstance();
  @Local memberId: string = '';
  @Local scopeMed: boolean = false;
  @Local scopeReports: boolean = false;
  @Local inviteCode: string = '';
  @Local busy: boolean = false;
  @Local showInvite: boolean = false;

  aboutToAppear(): void {
    this.store.refreshElderScale();
    const params = this.getUIContext().getRouter().getParams() as FamilyShareParams | undefined;
    if (params !== undefined) {
      this.memberId = params.memberId;
    }
    if (this.memberId.length === 0) {
      this.memberId = this.store.currentMemberId;
    }
    this.syncFromGrants();
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private memberName(): string {
    const member = this.store.getMember(this.memberId);
    return member !== null ? member.name : this.store.currentMember.name;
  }

  private memberGrants(): FamilyShareGrant[] {
    const out: FamilyShareGrant[] = [];
    for (let i = 0; i < this.store.grants.length; i++) {
      const g: FamilyShareGrant = this.store.grants[i];
      if (g.ownerMemberId === this.memberId) {
        out.push(g);
      }
    }
    return out;
  }

  private syncFromGrants(): void {
    const grants: FamilyShareGrant[] = this.memberGrants();
    let med: boolean = false;
    let reports: boolean = false;
    for (let i = 0; i < grants.length; i++) {
      for (let s = 0; s < grants[i].scopes.length; s++) {
        if (grants[i].scopes[s] === 'MEDICATION') med = true;
        if (grants[i].scopes[s] === 'REPORTS') reports = true;
      }
    }
    this.scopeMed = med;
    this.scopeReports = reports;
    const invite: InviteInfo | null = this.store.invite;
    if (invite !== null && invite.memberId === this.memberId) {
      this.inviteCode = invite.code;
      this.showInvite = true;
    }
  }

  private selectedScopes(): ShareScope[] {
    const scopes: ShareScope[] = [];
    if (this.scopeMed) scopes.push('MEDICATION');
    if (this.scopeReports) scopes.push('REPORTS');
    return scopes;
  }

  private async toggleScope(scope: ShareScope, on: boolean): Promise<void> {
    if (scope === 'MEDICATION') {
      this.scopeMed = on;
    } else {
      this.scopeReports = on;
    }
    try {
      const grants: FamilyShareGrant[] = this.memberGrants();
      if (grants.length > 0) {
        for (let i = 0; i < grants.length; i++) {
          await this.store.setGrantScope(grants[i].grantId, scope, on);
        }
        FhToast.show('已更新授权范围');
        return;
      }
      // 还没有家人接受授权：刷新待接受的邀请码范围
      if (this.inviteCode.length > 0) {
        await this.refreshInvite();
      }
    } catch (e) {
      hilog.error(0x0001, TAG, 'setGrantScope failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('授权更新失败，请重试');
    }
  }

  private async refreshInvite(): Promise<void> {
    const scopes: ShareScope[] = this.selectedScopes();
    if (scopes.length === 0) {
      FhToast.show('请至少选择一个授权范围');
      return;
    }
    try {
      const invite: InviteInfo = await this.store.createInvite(this.memberId, scopes);
      this.inviteCode = invite.code;
      this.showInvite = true;
    } catch (e) {
      hilog.error(0x0001, TAG, 'createInvite failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('生成邀请码失败，请重试');
    }
  }

  private async copyCode(): Promise<void> {
    if (this.inviteCode.length === 0) return;
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.inviteCode);
      await pasteboard.getSystemPasteboard().setData(data);
      FhToast.show('邀请码已复制');
    } catch (e) {
      hilog.warn(0x0001, TAG, 'copy failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('复制失败，请手动记录');
    }
  }

  private async simulateAccept(): Promise<void> {
    if (this.inviteCode.length === 0 || this.busy) return;
    this.busy = true;
    try {
      const ok: boolean = await this.store.acceptInvite(this.inviteCode);
      if (ok) {
        FhToast.show('模拟家人已接受，授权生效');
        this.showInvite = false;
        this.inviteCode = '';
        this.scopeMed = false;
        this.scopeReports = false;
        this.syncFromGrants();
      } else {
        FhToast.show('邀请码无效或已过期');
      }
    } catch (e) {
      hilog.error(0x0001, TAG, 'acceptInvite failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('接受邀请失败，请重试');
    } finally {
      this.busy = false;
    }
  }

  private confirmRevoke(grant: FamilyShareGrant): void {
    this.getUIContext().showAlertDialog({
      title: `撤销「${grant.guardianName}」的授权？`,
      message: '撤销后该家人将无法继续查看此成员的共享数据，本机记录保留。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '撤销授权',
        fontColor: $r('app.color.danger'),
        action: () => {
          this.revoke(grant.grantId);
        }
      }
    });
  }

  private async revoke(grantId: string): Promise<void> {
    try {
      await this.store.revokeGrant(grantId);
      FhToast.show('已撤销授权');
      this.syncFromGrants();
    } catch (e) {
      hilog.error(0x0001, TAG, 'revokeGrant failed: %{public}s', e instanceof Error ? e.message : '');
      FhToast.show('撤销失败，请重试');
    }
  }

  private scopeLabels(grant: FamilyShareGrant): string {
    const labels: string[] = [];
    for (let i = 0; i < grant.scopes.length; i++) {
      labels.push(Formatters.shareScope(grant.scopes[i]));
    }
    return labels.length > 0 ? labels.join(' · ') : '未设置范围';
  }

  @Builder
  inviteCard() {
    Column({ space: 12 }) {
      Row() {
        Text('邀请码')
          .fontSize(Ds.listLabel())
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Blank()
        Text('演示邀请码 · 24 小时有效')
          .fontSize(Ds.tiny())
          .fontColor($r('app.color.text_tertiary'))
      }
      .width('100%')

      ForEach([this.inviteCode], (code: string) => {
        InviteQr({ code: code, qrSize: 132 })
      }, (code: string) => code)

      Text(this.spacedCode())
        .fontSize(Ds.fs(24))
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .letterSpacing(4)
        .width('100%')
        .textAlign(TextAlign.Center)

      Text('让家人在自己手机上输入该码，即可获得所选范围的只读权限')
        .fontSize(Ds.tiny())
        .lineHeight(Ds.fs(16))
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
        .textAlign(TextAlign.Center)

      Row({ space: 10 }) {
        Column() {
          PillButton({
            label: '复制邀请码',
            variant: 'ghost',
            compact: true,
            onTap: () => {
              this.copyCode();
            }
          })
        }
        .layoutWeight(1)
        Column() {
          PillButton({
            label: this.busy ? '处理中…' : '模拟家人接受',
            compact: true,
            active: !this.busy,
            onTap: () => {
              this.simulateAccept();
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
  }

  private spacedCode(): string {
    let out: string = '';
    for (let i = 0; i < this.inviteCode.length; i++) {
      out = out + this.inviteCode.substring(i, i + 1);
      if (i < this.inviteCode.length - 1) out = out + ' ';
    }
    return out;
  }

  @Builder
  grantRow(grant: FamilyShareGrant, index: number) {
    Column({ space: 4 }) {
      Row() {
        Text(grant.guardianName.length > 0 ? grant.guardianName : '家人')
          .fontSize(Ds.listLabel())
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Blank()
        Text(grant.status === 'ACTIVE' ? '已授权' : grant.status)
          .fontSize(Ds.tiny())
          .fontColor(grant.status === 'ACTIVE' ? $r('app.color.success') : $r('app.color.text_tertiary'))
      }
      .width('100%')
      Text(this.scopeLabels(grant))
        .fontSize(Ds.tiny())
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
      Row() {
        Text(`建立于 ${Formatters.ymd(grant.createdAt)}`)
          .fontSize(Ds.tiny())
          .fontColor($r('app.color.text_tertiary'))
          .layoutWeight(1)
        Text('撤销授权')
          .fontSize(Ds.tiny())
          .fontColor($r('app.color.danger'))
          .height(28)
          .padding({ left: 12, right: 12 })
          .accessibilityText(`撤销 ${grant.guardianName} 的授权`)
          .onClick(() => {
            this.confirmRevoke(grant);
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 10, bottom: 8 })
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      SubPageBar({
        title: '家庭共享',
        onBack: () => {
          this.getUIContext().getRouter().back();
        }
      })

      Scroll() {
        Column({ space: 12 }) {
          InfoBanner({
            text: '共享采用端到端加密，只同步所选范围内的结构化数据；数据所有人可随时单方撤销并轮换密钥。',
            tone: 'neutral'
          })

          SectionTitle({ title: `${this.memberName()} · 授权范围` })
          GroupCard({ pad: 0 }) {
            RowItem({
              icon: $r('app.media.ic_pill'),
              title: '用药与漏服提醒',
              subtitle: '共享服药计划、打卡与漏服事件',
              showChevron: false,
              showToggle: true,
              toggle: this.scopeMed,
              rowHeight: Ds.rowHeightNow(),
              onToggle: (on: boolean) => {
                this.toggleScope('MEDICATION', on);
              }
            })
            RowDivider({ indent: 58 })
            RowItem({
              icon: $r('app.media.ic_report'),
              title: '化验与体检归档',
              subtitle: '只读取结构化指标，不含原图',
              showChevron: false,
              showToggle: true,
              toggle: this.scopeReports,
              rowHeight: Ds.rowHeightNow(),
              onToggle: (on: boolean) => {
                this.toggleScope('REPORTS', on);
              }
            })
          }

          if (this.showInvite && this.inviteCode.length > 0) {
            this.inviteCard()
          } else {
            GroupCard({ pad: 0 }) {
              EmptyState({
                icon: $r('app.media.ic_qr'),
                title: '邀请家人查看',
                desc: '选择上方授权范围后生成 6 位邀请码，家人输入即可获得只读权限',
                action: '生成邀请码',
                onAction: () => {
                  this.refreshInvite();
                }
              })
            }
          }

          SectionTitle({ title: `已授权（${this.memberGrants().length}）` })
          GroupCard({ pad: 0 }) {
            if (this.memberGrants().length === 0) {
              EmptyState({
                icon: $r('app.media.ic_family'),
                title: '暂无已授权家人',
                desc: '演示环境下用「模拟家人接受」生成一条授权记录'
              })
            } else {
              ForEach(this.memberGrants(), (grant: FamilyShareGrant, index: number) => {
                this.grantRow(grant, index)
                if (index < this.memberGrants().length - 1) {
                  RowDivider({ indent: 14 })
                }
              }, (grant: FamilyShareGrant) => grant.grantId)
            }
          }

          Text('仅演示：邀请码与授权关系保存在本机，真实跨设备同步需接入家庭同步服务。')
            .fontSize(Ds.tiny())
            .lineHeight(Ds.fs(16))
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
            .padding({ left: 4 })
        }
        .width('100%')
        .padding({ left: Ds.gutter, right: Ds.gutter, top: 4, bottom: 28 })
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
