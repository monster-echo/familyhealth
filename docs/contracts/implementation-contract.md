# FamilyHealth 实现契约（v1，所有 agent 必须遵守）

> 本文件是并行开发的唯一接口约定。**改契约必须先改本文件并通知 lead**；页面/服务只能调用这里列出的 API。
> 产品需求与视觉基准：`../需求与设计文档.md` + `../prototype.html`（原型是交互与文案的唯一事实来源）。

## 0. 工程与命令

- 工程根：`/Users/monster/workspace/arkts/FamilyHealth`，单 `entry` HAP（Stage 模型），bundle `tech.zhongbei.familyhealth`。
- ArkUI **状态管理 V2**：`@ObservedV2` + `@Trace`（AppStore）、`@ComponentV2` + `@Param/@Local/@BuilderParam`（组件）、`@Entry @ComponentV2`（页面）。
- 构建（lead 统一执行，其他人不要跑构建）：
  ```bash
  export PATH="$HOME/harmony-cli/tools/hvigor/bin:$HOME/harmony-cli/tools/ohpm/bin:/path/to/node/bin:$PATH"
  export DEVECO_SDK_HOME="$HOME/harmony-cli/sdk"
  hvigorw --mode module -p module=entry@default -p product=default -p buildMode=debug assembleHap --no-daemon
  ```
- 语言红线：ArkTS 严格模式。禁止 `any`/`unknown` 断言逃逸、禁止解构声明、禁止对象字面量赋给非 interface 参数（必须显式类型）、禁止 `as` 强转成不相关类型、禁止可选链滥用后不判空、禁止在 build() 里做副作用。所有异步用 `async/await` + try/catch。
- 日志用 `hilog.info(0x0001, 'FhXxx', ...)`，禁止 console。
- 不许引入任何三方依赖（oh-package 保持空）。

## 1. 目录与文件所有权（**只写自己名下的文件**）

| Owner | 范围 |
|---|---|
| lead | `build-profile.json5`、`oh-package.json5`、`hvigor*`、`AppScope/**`、`entry/build-profile.json5`、`entry/src/main/module.json5`、`entry/src/main/resources/**`（colors/strings/floats/profile/media PNG）、`common/{Types,Constants,Design,ThemeManager,Layout,Formatters,LegalMarkdown}.ets`、`components/DesignKit.ets`、`pages/Index.ets`、`entryability/**`、构建与集成 |
| data-owner | `entry/src/main/ets/services/**` 全部（含 AppStore）、`entry/src/main/ets/entryformability/**`、`entry/src/main/ets/entrybackupability/**`、`entry/src/main/ets/widget/**`、`entry/src/main/resources/rawfile/**` 不写 |
| today-owner | `components/{TodayView,ArchiveView,SettingsView,ConsentDialog,OnboardingSheet,MemberSheet,QuickVitalSheet}.ets` |
| flow-owner | `pages/*.ets`（除 Index）+ `components/{ScanSheet,TrendChart,Sparkline,PlanEditorSheet,MemberEditorSheet}.ets` |
| docs-owner | `docs/**`、`README.md`、`AGENTS.md`、`store-assets/**`、`store-listings/**`、`.github/**`、`scripts/**` |

`entry/src/main/resources/rawfile/legal/*.md` 由 docs-owner 写；flow-owner 只读。

## 2. AppStore（`services/AppStore.ets`，data-owner 实现）

单例：`AppStore.getInstance()`。UI 用 `@Local store: AppStore = AppStore.getInstance()` 引用；`@Trace` 字段变化会自动刷新。

### 2.1 字段（全部 `@Trace`）

```ts
initialized: boolean
privacyAccepted: boolean
settings: AppSettings            // 每次修改整体替换对象，禁止原地改字段
members: FamilyMember[]
currentMemberId: string
reports: MedicalReport[]         // 当前成员，examDate 倒序
indicators: LabIndicator[]       // 当前成员，examDate 倒序
vitals: VitalRecord[]            // 当前成员，measuredAt 倒序
plans: MedicationPlan[]          // 当前成员，isActive 优先 + createdAt 倒序
todayDoses: DoseItem[]           // 当前成员今日，按 plannedTime 升序
doseHistory: DoseRecord[]        // 当前成员近 90 天
followUps: FollowUpReminder[]    // 当前成员，UPCOMING 优先，dueDate 升序
grants: FamilyShareGrant[]
invite: InviteInfo | null        // 正在展示的邀请
pendingConfirmDoseId: string     // 卡片/通知点「已服」带进来的待确认（'': 无）
appLocked: boolean
```

### 2.2 派生 getter

```ts
get currentMember(): FamilyMember                    // currentMemberId 不存在时回退 members[0]
get isPro(): boolean                                 // settings.proTier !== 'free'
get memberLimit(): number                            // isPro ? PRO_MEMBER_LIMIT : FREE_MEMBER_LIMIT
get todayTaken(): number
get todayTotal(): number
get todayProgress(): number                          // 0..1，total=0 时为 0
get isDark(): boolean                                // AppStorage(StorageKeys.IS_DARK)
get elderMode(): boolean                             // settings.elderMode
```

### 2.3 生命周期与设置

```ts
async init(context: common.UIAbilityContext): Promise<void>
  // DB init → 读 settings → 应用主题/大字模式 → privacyAccepted 则 loadAll+seed；最后 initialized=true
acceptPrivacy(): Promise<void>        // settings.privacyAccepted=true 落库，loadAll+seed
finishOnboarding(name: string, relation: Relation, gender: Gender, birthDate: string): Promise<void>
  // 建档本人（复用/创建 SELF 成员），settings.onboarded=true
setThemeMode(mode: ThemeMode): Promise<void>       // 同时 ThemeManager.applyMode
setElderMode(on: boolean): Promise<void>           // 同时 ThemeManager.applyElderMode
setLiveViewEnabled(on: boolean): Promise<void>
setNotificationEnabled(on: boolean): Promise<void>
setProTier(tier: ProTier): Promise<void>           // 仅 IAP 成功/恢复购买后调用
setAppLock(pin: string): Promise<void>             // 空字符串=关闭应用锁；仅存 4 位数字的加盐哈希
async verifyAppLock(pin: string): Promise<boolean>
lockNow(): void                                    // manifest 见 SettingsView 调用
refreshElderScale(): void                          // 页面 aboutToAppear 兜底同步 AppStorage
```

### 2.4 成员

```ts
selectMember(id: string): Promise<void>            // 切成员并重载 reports/indicators/vitals/plans/todayDoses/history/followUps，更新卡片快照
async saveMember(member: FamilyMember): Promise<boolean>   // 新增/更新；新增超 memberLimit 返回 false
async deleteMember(id: string): Promise<boolean>           // SELF 不可删；同时删其级联数据
membersWithAlert(): string[]                       // 今日有 PENDING 且已过点+宽限 的成员 id（今日页红点）
getMember(id: string): FamilyMember | null
memberStats(id: string): MemberStats
```

### 2.5 报告 / 指标 / 趋势

```ts
getReport(id: string): MedicalReport | null
reportIndicators(reportId: string): LabIndicator[]
async addReport(memberId: string, draft: ParsedReportDraft, encryptedImagePaths: string[]): Promise<MedicalReport>
  // 写 report + indicators + 复查提醒（draft.followUpDate 非空时）+ 刷新列表/趋势/卡片
async updateReportMeta(reportId: string, hospitalName: string, examDate: string, reportType: ReportType): Promise<void>
async updateIndicator(indicator: LabIndicator): Promise<void>
async deleteReport(reportId: string): Promise<void>
indicatorSummaries(): IndicatorSummary[]           // 按 standardCode 归并，latest + series + abnormalCount
seriesFor(standardCode: string): IndicatorPoint[]  // 该成员该指标按日期升序
indicatorById(id: string): LabIndicator | null
```

### 2.6 体征

```ts
async addVital(memberId: string, type: VitalType, primary: number, secondary: number, contextTag: string, source: VitalSource): Promise<void>
latestVital(memberId: string, type: VitalType): VitalRecord | null
vitalsFor(memberId: string, type: VitalType): VitalRecord[]     // measuredAt 倒序
vitalSeries(memberId: string, type: VitalType): VitalSeriesPoint[]  // 时间升序
async deleteVital(id: string): Promise<void>
```

### 2.7 用药

```ts
getPlan(id: string): MedicationPlan | null
async savePlan(plan: MedicationPlan): Promise<void>    // 新增/更新；重排今日 DoseRecord 与系统代理提醒
async deletePlan(id: string): Promise<void>            // 取消提醒
async setPlanActive(id: string, on: boolean): Promise<void>
async confirmDose(doseId: string, channel: ConfirmChannel): Promise<void>  // TAKEN + confirmedAt + 刷新卡片
async snoozeDose(doseId: string): Promise<void>        // SNOOZED（10 分钟后再提醒）
async skipDose(doseId: string): Promise<void>
adherence(days: number): number                        // 0..1，TAKEN / (TAKEN+MISSED+SKIPPED)
doseHistoryFor(planId: string): DoseRecord[]
```

### 2.8 复查

```ts
async completeFollowUp(id: string): Promise<void>
async dismissFollowUp(id: string): Promise<void>
```

### 2.9 家庭共享

```ts
async createInvite(memberId: string, scopes: ShareScope[]): Promise<InviteInfo>  // 24h 有效，6 位码
async cancelInvite(): Promise<void>
async acceptInvite(code: string): Promise<boolean>       // 演示：校验 6 位码后生成 ACTIVE 授权
async setGrantScope(grantId: string, scope: ShareScope, on: boolean): Promise<void>
async revokeGrant(grantId: string): Promise<void>
```

### 2.10 就诊摘要 / 数据安全

```ts
buildSummary(memberId: string): SummaryData    // 见 4.1
async wipeAllData(): Promise<void>             // 清空业务数据并重建默认 SELF 成员（保留 settings，置 seedVersion=0）
async restoreDemoData(): Promise<void>         // 重置为演示家庭（seed）
async exportBackup(): Promise<string>          // 返回生成的 .fhb 文件路径（沙箱内，JSON+提示，不做真实加密备份）
async exportSummaryText(memberId: string): Promise<string>  // 分享用纯文本
```

### 2.11 隐私/合规入口

```ts
openLegal(docType: DocType): void   // 不要实现跳转，由页面 router 跳（页面自己处理）
```

## 3. 服务层（data-owner）

```ts
// services/HealthDatabase.ets：RDB(RelationalStore, securityLevel S3, encrypt true) 建表与 CRUD
class HealthDatabase {
  async init(ctx: common.UIAbilityContext): Promise<void>
  // member/report/indicator/vital/plan/dose/grant/followup 的 getAllXxx/upsertXxx/deleteXxx（内部使用）
  async loadSettings(): Promise<AppSettings>
  async saveSettings(s: AppSettings): Promise<void>
  async clearBusinessData(): Promise<void>
}

// services/OcrService.ets
class OcrService {
  static readonly available: boolean              // Core Vision 是否可用（try import/调用）
  static async recognize(imagePath: string): Promise<string>  // 失败返回 ''
}

// services/ReportParser.ets：文本 → ParsedReportDraft（纯函数 + 同义词典）
class ReportParser {
  static parse(rawText: string, fallback: ParsedReportDraft | null): ParsedReportDraft
  static demoDraft(kind: number): ParsedReportDraft   // kind 0 体检/1 化验/2 处方，用于「载入示例报告」
  static demoRawText(kind: number): string
  static drugFromText(text: string): DrugDraft        // 药盒识别结果（drugName/dosageText）
}

// services/IndicatorDictionary.ets：标准指标词典 + 别名归并
// services/DemoSeed.ets：seedIfNeeded(store)（data-owner 自行与 HealthDatabase 配合）
// services/CryptoVault.ets：AES-GCM 加密报告原图（encryptImage/decryptImage/deleteImage）
// services/MedicationScheduler.ets：reminderAgentManager 发布/取消服药与复查提醒
// services/CardSnapshot.ets：CardData + Preferences 快照读写（卡片进程只读快照，不碰 RDB）
// services/IapService.ets：IAP Kit 封装（无商品配置时 isSupported=false 优雅降级）
// services/FamilyShareService.ets：邀请码生成/校验、密钥封装占位
// services/AppLockService.ets：PIN 加盐哈希（util + cryptoFramework 或自实现 SHA256）
```

### 3.1 CardData（卡片快照结构，widget 与 AppStore 共用）

```ts
export interface CardDose { time: string; drugName: string; dosageText: string }
export interface CardData {
  memberName: string; memberRelation: string;
  nextTime: string; nextDrug: string; nextDose: string;
  taken: number; total: number; alert: boolean;
  updatedAt: number; empty: boolean;
}
```

## 4. 页面与组件契约

### 4.1 通用数据

```ts
export interface SummaryData {
  memberName: string; relation: string; ageText: string; genderText: string;
  bloodType: string; allergies: string[]; chronicTags: string[];
  meds: string[];                 // "08:00 盐酸二甲双胍片 0.5g·1片"
  latestIndicators: Array<{ name: string; valueText: string; unit: string; refText: string; flag: IndicatorFlag; date: string }>;
  followUps: Array<{ title: string; dueDate: string }>;
  generatedAt: number;
}
```

### 4.2 Index → 三个 Tab 视图（today-owner 实现）

```ts
// components/TodayView.ets
@ComponentV2 export struct TodayView {
  @Param onScan: () => void
  @Param onOpenReport: (reportId: string) => void
  @Param onOpenVitals: (type: VitalType) => void
  @Param onOpenFollowUp: () => void
  @Param onOpenMemberEdit: (memberId: string) => void
  @Param onNewMember: () => void
  @Param onOpenPlans: () => void       // 打开今日用药计划 sheet（TodayView 内部）
  @Param onOpenPlanEdit: (planId: string) => void
  @Param onOpenSecurity: () => void
  @Param onOpenLiveView: () => void
}
// 内部：成员切换胶囊行、今日双环主卡、待服药卡（含 ✓已服）、体征 Sparkline 列表、复查待办、底部合规声明
// 记体征走内部 bindSheet（QuickVitalSheet），不再跳页

// components/ArchiveView.ets
@ComponentV2 export struct ArchiveView {
  @Param onScan: () => void
  @Param onOpenReport: (reportId: string) => void
  @Param onOpenTrend: (standardCode: string) => void
  @Param onOpenMemberEdit: (memberId: string) => void
  @Param onNewMember: () => void
  @Param onOpenSummary: () => void
}
// 内部：NavBar（成员名 + 相机钮）、SearchBox、SegmentTabs(化验指标|历史报告)、指标列表、报告列表、
//       扫描 bindSheet（ScanSheet 组件）、全屏趋势？趋势走路由 TrendPage

// components/SettingsView.ets
@ComponentV2 export struct SettingsView {
  @Param onOpenPro: () => void
  @Param onOpenFamilyShare: () => void
  @Param onOpenPrivacy: () => void
  @Param onOpenSecurity: () => void
  @Param onOpenAbout: () => void
  @Param onOpenLegal: (docType: DocType) => void
  @Param onOpenSummary: () => void
}
// 内部：4 分组（会员与服务 / 通用 / 隐私与数据安全 / 关于与法律），开关直接调 store setter
```

Index 负责：底部 3 Tab（今日/医档/设置）、首启 ConsentDialog、Onboarding、模块级 toasts、路由跳转、返回键、隐私窗口。

### 4.3 路由页面（flow-owner）

| 页面 | 文件 | 参数（Types.ets） | 要点 |
|---|---|---|---|
| 报告详情 | `pages/ReportDetailPage.ets` | `ReportDetailParams` | 原图/结构化切换（无原图时显示结构化）、逐项可编辑（低置信标黄）、异常高亮、复查日期、删除报告 |
| 指标趋势 | `pages/TrendPage.ets` | `TrendParams` | Canvas 折线 + 参考区间带 + 历史明细列表 + 点击跳报告；空态 |
| 成员编辑 | `pages/MemberEditPage.ets` | `MemberEditParams` | 姓名/关系/性别/生日/血型/过敏标签/慢病标签/头像预设；保存前校验 |
| 用药计划编辑 | `pages/PlanEditPage.ets` | `PlanEditParams` | 药名/剂量/餐前餐后/时间多选（HH:mm）/频次/起止日期/宽限；拍药盒 OCR（OcrService+ReportParser.drugFromText，失败给示例） |
| 体征记录 | `pages/VitalRecordPage.ets` | `VitalRecordParams` | 血压双值/血糖/心率/体重，场景标签，历史列表，删除；保存后返回 |
| 家庭共享 | `pages/FamilySharePage.ets` | `FamilyShareParams` | 成员授权范围开关、邀请码（QR 图案用 PatternPad 风格自绘）、撤销 |
| 会员 | `pages/ProStorePage.ets` | 无 | 权益对比、月/年卡、立即开通（IapService；不支持时明确提示）、恢复购买、协议入口 |
| 隐私与安全 | `pages/PrivacySecurityPage.ets` | 无 | 应用锁开关+PIN 设置、权限清单、隐私弹窗预览、导出备份、抹除数据二次确认 |
| 法律文书 | `pages/LegalDocPage.ets` | `LegalDocParams` | 读 `rawfile/legal/{agreement,privacy,personal_info,third_party}.md` + LegalMarkdown 渲染 |
| 关于 | `pages/AboutPage.ets` | 无 | 版本、合规声明、反馈、备案号 |
| 就诊摘要 | `pages/SummaryPage.ets` | `SummaryParams` | buildSummary 渲染 1 页摘要、分享文本、免责声明 |
| 复查提醒 | `pages/FollowUpPage.ets` | 无 | 列表 + 完成/忽略 |
| 服药历史 | `pages/MedicationHistoryPage.ets` | 无 | 近 30 天依从率 + 每日记录列表 |

### 4.4 组件（flow-owner）

```ts
// components/ScanSheet.ets：bindSheet 内容；步骤=选图/识别中/结构化确认
@ComponentV2 export struct ScanSheet {
  @Param memberId: string
  @Param onArchived: (reportId: string) => void
  @Param onClose: () => void
}
// 图片来源：photoAccessHelper.PhotoViewPicker（无需权限）+ cameraPicker.pick（@kit.CameraKit，无需权限）+「载入示例报告」
// 识别：OcrService.recognize → ReportParser.parse；失败/无图走 ReportParser.demoDraft(kind)
// 结构化确认：可编辑指标表格（名称/数值/单位/参考区间），异常高亮，低置信标黄，归档调 store.addReport

// components/TrendChart.ets
@ComponentV2 export struct TrendChart {
  @Param points: IndicatorPoint[]; @Param refLow: number; @Param refHigh: number;
  @Param unit: string; @Param isDark: boolean; @Param height: number
}

// components/Sparkline.ets
@ComponentV2 export struct Sparkline {
  @Param values: number[]; @Param color: ResourceColor; @Param width: number; @Param height: number
}
```

## 5. 设计规范（硬约束）

- 颜色只用 `$r('app.color.*')`；可用 token：`bg_page bg_card bg_elevated bg_fill bg_sheet brand_primary brand_soft brand_deep text_primary text_secondary text_tertiary separator warn danger success scrim toast_bg lock_bg tab_bar card_border avatar_tint progress_track input_bg chart_band chart_line chart_grid`（深浅都有）。
- 字号只用 `Ds.fs()`/`Ds.navTitle()`/`Ds.sheetTitle()`/`Ds.listLabel()`/`Ds.control()`/`Ds.caption()`/`Ds.tiny()`；`Ds.rowHeightNow()` 取行高。
- 圆角：卡片 `Ds.radiusCard(16)`、半模态顶部 28、胶囊 `Ds.radiusPill`、输入 10。
- 唯一强调色是 brand（医护青）；异常只用 `warn`/`danger` + ↑↓ 符号 + 文字，不许只靠颜色。
- 每个可点击组件必须 `.accessibilityText(...)`；图标占位 ≥ 16×16vp（IconButton 36、chevron 16）。
- 页面内边距：左右 `Ds.gutter`；底部 Tab 高 60 + 安全区；列表统一 `GroupCard` + `RowItem` + `RowDivider({indent: 50})`。
- 文案精炼 2–6 字（原型为准），不要副标题轰炸；合规声明只在今日页底部/报告结果页/关于页出现。
- 三 Tab 固定：`今日` `医档` `设置`（图标 ic_home / ic_report / ic_settings）。
- 动效：双环进度 550ms `cubic-bezier(0.22,1,0.36,1)`（用 animateTo + Curve 近似）；扫描激光线 2s 往复；模态 320ms 弹簧。禁止花哨渐变光斑。

## 6. 可用图标（`$r('app.media.X')`，均已生成 SVG，24×24，可 fillColor）

`ic_lock ic_chevron_left ic_chevron_right ic_chevron_down ic_close ic_search ic_plus ic_report ic_camera ic_scan ic_pill ic_heart ic_bell ic_share ic_trend ic_vital ic_family ic_shield ic_pro ic_check ic_clock ic_skip ic_trash ic_export ic_qr ic_edit ic_watch ic_user ic_info ic_home ic_folder ic_settings ic_arrow_up ic_download ic_shortcut_pill ic_shortcut_scan`

（需要新图标 → 通知 lead 生成，不要自己往 resources 里加。）

## 7. legal rawfile（docs-owner）

`entry/src/main/resources/rawfile/legal/{agreement,privacy,personal_info,third_party}.md`，中文、可被 `LegalMarkdown.parse` 解析（`#/##/###`、`- ` 列表、段落）。内容必须包含：不做诊断声明、端侧处理、S3 加密、权限清单、数据导出/删除、未成年人保护、0 广告 SDK。

## 8. 验收

1. `hvigorw assembleHap` 0 error（lead 执行）。
2. 首启：隐私弹窗 → 同意 → 演示家庭数据（本人/爸爸/妈妈 + 4 份报告 + 5 个指标 + 今日 2/4 服药 + 3 条体征 + 1 条复查提醒）。
3. 全链路可点：切成员 → 今日双环/已服 → 拍报告（示例/相册）→ 结构化归档 → 医档列表 → 趋势 → 设置各分组 → 会员页 → 隐私页 → 法律文书。
4. 深浅色 + 长辈大字模式全页面无截断；异常只用语义色+箭头。

## 9. 服务签名补充（v1.1，data-owner 必须按此实现，flow-owner 按此调用）

```ts
// services/IapService.ets
export interface IapProductDisplay {
  productId: string;
  title: string;        // 「家康档 Pro 月卡」
  priceText: string;    // 来自应用市场；未同步时用契约价格文案
  period: string;       // 「每月」/「每年」
  description: string;  // 权益一句话
}
export interface IapPurchaseResult {
  ok: boolean;
  tier: ProTier;        // 成功时为 'monthly' | 'yearly'
  message: string;      // 失败原因，可直接 Toast
}
export class IapService {
  static isSupported(): boolean;
  static readonly defaultProducts: IapProductDisplay[];   // [monthly, yearly]
  static async queryProducts(ctx: common.UIAbilityContext): Promise<IapProductDisplay[]>;
  static async purchase(ctx: common.UIAbilityContext, productId: string): Promise<IapPurchaseResult>;
  static async restore(ctx: common.UIAbilityContext): Promise<IapPurchaseResult>;
}

// services/CryptoVault.ets
export class CryptoVault {
  /** 入参可以是 photo picker uri 或沙箱路径；成功返回沙箱相对路径（如 reports/xxx.fhe），失败返回 '' */
  static async encryptImage(ctx: common.UIAbilityContext, sourceUriOrPath: string): Promise<string>;
  /** 解密到 cacheDir 临时文件，返回可直接给 Image() 的路径；失败返回 '' */
  static async decryptToTemp(ctx: common.UIAbilityContext, relativePath: string): Promise<string>;
  static async deleteImage(ctx: common.UIAbilityContext, relativePath: string): Promise<void>;
}
// ScanSheet 降级约定：encryptImage 返回 '' 时直接把原始 uri 存入 imagePaths 并注释 TODO；不得阻断归档。

// services/ReportParser.ets
export interface DrugDraft {
  drugName: string;
  dosageText: string;   // 如「0.5g · 1片」
  mealTiming: MealTiming;
  confidence: number;
}
export class ReportParser {
  static parse(rawText: string, fallback: ParsedReportDraft | null): ParsedReportDraft;
  static demoDraft(kind: number): ParsedReportDraft;
  static demoRawText(kind: number): string;
  static drugFromText(text: string): DrugDraft;
}

// services/OcrService.ets
export class OcrService {
  static available(): boolean;
  /** 入参既支持 photo picker uri（file://media/...）也支持沙箱路径；失败返回 '' */
  static async recognize(imageUriOrPath: string): Promise<string>;
}

// AppStore 供 EntryAbility/Index 使用的补充字段与方法（同样 @Trace/实现）
// currentBreakpoint: BreakpointType
// windowWidthVp: number; windowHeightVp: number
// pendingTab: string; pendingAction: string
// notifyExternalIntent(): void      // 外部 want 到达时通知 UI 切 Tab/触发动作
// onAppForeground(): Promise<void>  // 回前台：重算今日剂量与漏服、处理卡片待确认、刷新卡片快照
// onAppBackground(): void
// consumePendingTab(): string       // Index 取一次后清空
// consumePendingAction(): string

## 10. DesignKit 组件 API 定稿（v1.2，已通过编译；参数名与 ArkUI 内置属性重名的已重命名）

```ts
NavBar({ title, subtitle, showLock, trailingIcon?, trailingText, onTrailing, onLock })
SubPageBar({ title, rightText, onRight, onBack })
GroupCard({ pad?, gap?, marginTop? }) { /* 尾随子组件 */ }
RowDivider({ indent? })
RowItem({ icon?, title, subtitle?, value?, valueDanger?, titleDanger?, showChevron?, toggle?, showToggle?, rowHeight?, onTap, onToggle })
SectionTitle({ title, action?, onAction })
PillButton({ label, variant?: 'primary'|'ghost'|'danger', active?, fullWidth?, compact?, onTap })
IconButton({ icon, label, accent?, onTap })
SegmentTabs({ options: string[], selected, onChange: (i: number) => void })
SearchBox({ placeholder?, value?, onSearch: (t: string) => void })
EmptyState({ icon?, title, desc?, action?, onAction })
InfoBanner({ text, tone?: 'neutral'|'warn'|'danger' })
FlagMark({ flag, isDark })
StatusDot({ color, dotSize? })
AvatarBadge({ name, preset, selected?, avatarSize? })
MemberChip({ name, preset, selected?, alert?, onTap })
Chip({ text, active?, onTap })
SheetHeader({ title, subtitle?, onClose })
KeyValueRow({ label, value, emphasize? })
FormField({ label, placeholder?, value?, numeric?, onChange: (t: string) => void })
RingProgress({ progress, ringSize?, stroke?, color? }) { /* 尾随中心内容 */ }
FhToast.show(msg)
```

注意：`onClick`/`size`/`height`/`enabled` 作为 @Param 名会与 CustomComponent 内置属性冲突，**一律不要这样命名**；新组件回调统一用 `onTap`/`onAction`/`onChanged` 之类。
