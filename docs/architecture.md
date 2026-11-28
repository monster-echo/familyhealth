# 家康档 FamilyHealth 技术架构（V1.0）

| 项目 | 内容 |
|---|---|
| 文档版本 | V1.0 |
| 适用版本 | 1.0.0（versionCode 1000000） |
| 包名 | tech.zhongbei.familyhealth |
| 运行环境 | HarmonyOS NEXT，API 12+（本工程 compatibleSdkVersion 6.0.0(20)，targetSdkVersion 26.0.0） |
| 设备形态 | 手机 / 折叠屏 / 平板 / 2in1（单 entry HAP） |
| 状态 | 评审稿，随代码同步更新 |

> 本文只描述「V1.0 实际交付的实现」与「明确未接入的边界」。产品需求背景见 `../需求与设计文档.md`，接口约定见 `contracts/implementation-contract.md`，上架资料见 `store-listing.md`。

---

## 1. 定位与设计原则

家康档是**端侧健康信息记录工具**，不是医疗器械：拍照 → 端侧 OCR → 结构化确认 → 本地加密归档 → 趋势查看 → 用药提醒，全链路不依赖云端。架构上坚持四条原则：

1. **数据不出端**：无自建服务端、无云端数据库、无广告/统计 SDK；报告原图与结构化数据只写本机。
2. **端侧智能**：文字识别走设备侧系统能力，结构化靠本地规则引擎与同义词词典，不调用云端大模型。
3. **离线优先**：断网时除会员购买外全部功能可用；提醒走系统代理提醒，不常驻后台。
4. **单 HAP 交付**：V1.0 收敛为一个 `entry` HAP（Stage 模型），降低编译与签名复杂度；HSP/HAR 分层是 V1.1 的演进方向，不是当前交付物。

---

## 2. 工程结构

```text
FamilyHealth/
├── AppScope/                          # 应用级配置与图标
│   ├── app.json5                      # bundleName / versionName / versionCode / icon / label
│   └── resources/base/element/string.json
├── entry/                             # 唯一 HAP（手机/折叠屏/平板/2in1）
│   ├── build-profile.json5            # 模块构建选项（release 混淆关闭）
│   └── src/main/
│       ├── module.json5               # 入口 Ability、备份、卡片扩展、权限声明
│       ├── ets/
│       │   ├── entryability/          # EntryAbility：窗口/断点、主题、首启路由
│       │   ├── entrybackupability/    # 备份扩展（系统备份开关）
│       │   ├── entryformability/      # FormExtensionAbility：桌面卡片生命周期
│       │   ├── widget/                # 卡片 UI（2×2 / 2×4）
│       │   ├── pages/                 # 路由页面（Index 为唯一入口页）
│       │   ├── components/            # 可复用组件与三大 Tab 视图
│       │   ├── services/              # 数据与服务层（RDB/OCR/提醒/加密/IAP…）
│       │   └── common/                # 类型、常量、设计令牌、主题、格式器、解析器
│       └── resources/
│           ├── base/                  # 颜色/字号/字符串/图标/卡片配置
│           ├── dark/                  # 深色模式颜色
│           └── rawfile/legal/         # 四份法律文本（agreement/privacy/personal_info/third_party）
├── docs/                              # 架构、商店资料、审核清单、发布说明、契约
├── scripts/                           # 本地构建、whatsnew 校验、图标/对比度审计
├── whatsnew/                          # 应用市场更新说明（≤500 字）
├── store-listings/                    # 应用市场文案与截图计划
├── store-assets/                      # 1024×1024 应用图标等素材
└── .github/workflows/                 # CI：校验 → 构建 → 签名 → Release
```

### 2.1 各目录职责

| 路径 | 职责 | 备注 |
|---|---|---|
| `common/Types.ets` | 领域模型与路由参数（`FamilyMember`、`MedicalReport`、`LabIndicator`、`VitalRecord`、`MedicationPlan`、`DoseRecord`、`FollowUpReminder`、`FamilyShareGrant`、`AppSettings`） | 全部为纯 interface，可 JSON 序列化 |
| `common/Constants.ets` | 包名、版本、备案号、数据库名、免费/Pro 成员上限、演示数据 ID、免责声明文案、IAP 商品 ID | 改版本号/商品 ID 只改这里 |
| `common/Design.ets` | 字号、圆角、间距、行高与长辈模式 1.2× 缩放 | 页面禁止直接写字面量字号 |
| `common/ThemeManager.ets` | 深浅色切换、长辈大字模式与 `AppStorage` 同步 | 变化后刷新全局 token |
| `common/LegalMarkdown.ets` | 法律文本的极简 Markdown 解析（`#/##/###`、`- `、段落） | rawfile 只使用这三种语法 |
| `components/DesignKit.ets` | 通用卡片、列表行、按钮、开关、拾取器、状态标签等设计组件 | 统一 `accessibilityText` |
| `components/{TodayView,ArchiveView,SettingsView}.ets` | 今日 / 医档 / 设置三个 Tab 视图 | 只依赖 `AppStore` 与回调 |
| `components/{ScanSheet,TrendChart,Sparkline,PlanEditorSheet,MemberEditorSheet,ConsentDialog,OnboardingSheet,MemberSheet,QuickVitalSheet}.ets` | 扫描半模态、趋势图、隐私弹窗、引导与编辑面板 | 面板均为 `bindSheet`/`CustomDialog` |
| `pages/*.ets` | 二级页面路由（报告详情、趋势、成员编辑、用药计划、体征、家庭共享、会员、隐私安全、法律文书、关于、就诊摘要、复查、服药历史） | 参数见 `Types.ets` 的 `*Params` |
| `services/AppStore.ets` | 单例状态中心（`@ObservedV2` + `@Trace`），聚合数据库、设置与派生 getter | 页面只读、调用异步方法 |
| `services/HealthDatabase.ets` | RDB（RelationalStore）初始化、建表与 CRUD、设置读写、业务数据清理 | 唯一直接访问数据库的类 |
| `services/OcrService.ets` | Core Vision 端侧文字识别封装，失败返回空串 | `available` 标记能力可用性 |
| `services/ReportParser.ets` | 文本 → `ParsedReportDraft` 的纯函数解析与同义词归并 | 也负责示例报告与药盒文本 |
| `services/IndicatorDictionary.ets` | 标准指标编码词典与别名归并 | 趋势按 `standardCode` 归并 |
| `services/CryptoVault.ets` | 报告原图 AES-GCM 加解密与删除 | 只写沙箱加密目录 |
| `services/MedicationScheduler.ets` | 系统代理提醒的发布、取消与重排 | 不持有长连接 |
| `services/CardSnapshot.ets` | 卡片快照与待确认剂量队列读写（Preferences） | 卡片进程只读快照，不碰 RDB |
| `services/IapService.ets` | IAP Kit 封装，未配置商品时优雅降级 | 不缓存支付凭据 |
| `services/FamilyShareService.ets` | 邀请码生成/校验、授权范围、密钥封装占位 | V1.0 无远端同步 |
| `services/AppLockService.ets` | 应用锁 PIN 的加盐哈希与校验 | 只存哈希 |
| `services/DemoSeed.ets` | 首次同意隐私后写入演示家庭数据 | 由 `seedVersion` 控制补种 |
| `widget/` + `entryformability/` | 2×2 / 2×4 服务卡片 UI 与事件入口 | 卡片点击「已服」回流主应用 |

### 2.2 与需求文档三层架构的关系

需求文档 6.3 规划了 `HAP + HSP + HAR` 三层结构（phone_tablet / wear / features / common）。V1.0 出于交付风险与并行开发效率，**收敛为单个 entry HAP**，目录内按 `common / components / pages / services` 分层；模块边界由 `implementation-contract.md` 的接口约束保证。HSP/HAR 拆分、独立手表 HAP、`insightintents` 意图执行器留到 V1.1 之后。

---

## 3. 运行时分层与数据流

```text
┌──────────────────────────────────────────────────────────────┐
│ 表现层  pages/Index.ets（3 Tab + 路由 + 全局 Toast/弹窗）        │
│         components/{Today,Archive,Settings}View + DesignKit   │
└──────────────────────────┬───────────────────────────────────┘
                           │ @Local store / @Param 回调
┌──────────────────────────▼───────────────────────────────────┐
│ 状态层  services/AppStore.ets（@ObservedV2 单例）               │
│         @Trace 字段 + 派生 getter，异步方法统一 try/catch        │
└──────────────────────────┬───────────────────────────────────┘
                           │
┌──────────────────────────▼───────────────────────────────────┐
│ 服务层  HealthDatabase / OcrService / ReportParser /          │
│         MedicationScheduler / CryptoVault / CardSnapshot /    │
│         IapService / FamilyShareService / AppLockService      │
└───────┬──────────────────┬───────────────────┬───────────────┘
        │                  │                   │
┌───────▼───────┐  ┌───────▼────────┐  ┌───────▼──────────────┐
│ RDB（加密）    │  │ 沙箱文件（加密） │  │ Preferences（快照）   │
│ RelationalStore│  │ 报告原图 el2    │  │ 卡片快照 / 设置       │
│ S3 + encrypt  │  │ AES-GCM         │  │ 轻量 KV              │
└───────────────┘  └────────────────┘  └──────────────────────┘
```

- **单向数据流**：页面不直接改数据库，所有写操作经 `AppStore` 的异步方法 → 服务层 → 落库后重新装载 `@Trace` 字段，UI 自动刷新。
- **整体替换对象**：`settings`、`members` 等 `@Trace` 字段每次修改都替换为新对象（禁止原地改字段），否则 ArkUI V2 不触发刷新。
- **启动顺序**：`EntryAbility` 加载 → `AppStore.init(context)` → 建库/读设置 → 应用主题与大字 → 未同意隐私则停在同意弹窗；同意后 `loadAll()` + `seedIfNeeded()` → `initialized = true`。
- **离线可用**：除 `IapService` 外，服务层不发起网络请求；`IapService` 在无网络或未配置商品时返回不支持并提示。

---

## 4. 数据模型与 RDB 表结构

### 4.1 表清单

数据库 `familyhealth.db`（`AppConstants.DB_NAME`，版本 1，`securityLevel: S3`，`encrypt: true`）。逻辑表与 `Types.ets` 一一对应：

| 表名 | 对应模型 | 主键 | 关键列（实际列名为 snake_case） | 说明 |
|---|---|---|---|---|
| `member` | `FamilyMember` | `id` | `name`、`relation`、`gender`、`birth_date`、`blood_type`、`allergies_json`、`chronic_json`、`avatar_preset`、`is_shared_remote`、`updated_at` | 成员档案；本人固定 `member_self` |
| `report` | `MedicalReport` | `id` | `member_id`、`report_type`、`hospital_name`、`department`、`exam_date`、`image_paths_json`、`follow_up_date`、`abnormal_count`、`indicator_count`、`note`、`created_at`、`updated_at` | 报告主记录；`image_paths_json` 存加密后的相对路径 |
| `indicator` | `LabIndicator` | `id` | `report_id`、`member_id`、`standard_code`、`display_name`、`value_numeric`、`value_text`、`unit`、`ref_low`、`ref_high`、`ref_text`、`flag`、`ocr_confidence`、`exam_date` | 逐项指标；`standard_code` 用于趋势归并 |
| `vital` | `VitalRecord` | `id` | `member_id`、`vital_type`、`primary_value`、`secondary_value`、`unit`、`context_tag`、`source`、`measured_at` | 体征；血压主值为收缩压、副值为舒张压 |
| `medication_plan` | `MedicationPlan` | `id` | `member_id`、`drug_name`、`dosage_text`、`meal_timing`、`schedule_times_json`、`frequency`、`start_date`、`end_date`、`grace_minutes`、`is_active`、`note`、`created_at` | `schedule_times_json` 序列化为 JSON 文本 |
| `dose_record` | `DoseRecord` | `id` | `plan_id`、`member_id`、`planned_time`、`status`、`confirmed_at`、`confirm_channel`、`alert_sent` | 单次服药执行记录；近 90 天用于依从率 |
| `family_grant` | `FamilyShareGrant` | `grant_id` | `owner_member_id`、`guardian_name`、`scopes_json`、`invite_code`、`status`、`created_at` | 本地家庭共享授权记录；V1.0 不落远端 |
| `follow_up` | `FollowUpReminder` | `id` | `member_id`、`report_id`、`hospital_name`、`title`、`due_date`、`status`、`remind_days` | 复查提醒；由报告 `follow_up_date` 生成 |

### 4.2 排序与查询约定

- 报告、指标按 `examDate DESC`；体征按 `measuredAt DESC`；用药计划 `isActive DESC, createdAt DESC`；今日剂量按 `plannedTime ASC`；
- 趋势数据按 `standardCode` 过滤后 `examDate ASC`；服药历史取 `plannedTime >= now - 90d`；
- 成员切换时只重新装载当前成员的报告/指标/体征/计划/剂量/复查，避免一次查询全库；
- 删除成员级联删除其报告、指标、体征、计划、剂量、复查与授权；`SELF` 成员不可删除；
- 已建索引：`report(member_id, exam_date)`、`indicator(member_id, standard_code, exam_date)`、`dose_record(member_id, planned_time)`，其余按成员过滤全表扫描（数据量小）。

### 4.3 Preferences 与快照

| Key | 内容 | 消费方 |
|---|---|---|
| `familyhealth_prefs` → `appSettingsJson` | 主题、长辈模式、实况窗与通知开关、应用锁开关与 PIN 哈希、当前成员、会员等级、隐私同意、引导完成、`seedVersion`（整体 JSON 读写） | `AppStore` / 设置页 |
| `familyhealth_prefs` → `cardSnapshot` | `CardData`：成员称呼、下次服药时间/药名/剂量、已服/总数、异常标记、空态 | 桌面卡片（只读快照） |
| `familyhealth_prefs` → `pendingConfirmDoses` | 卡片/通知点进来的待确认剂量 ID 队列 | `AppStore` 启动后消费 |
| `familyhealth_prefs` → `vaultAesKeyB64` | 报告原图 AES-GCM 密钥（base64，见 5.3） | `CryptoVault` |

卡片进程与主应用通过 Preferences 解耦：卡片不打开 RDB、不初始化 `AppStore`，避免卡片刷新拖起数据库。

---

## 5. 加密与密钥方案

1. **数据库加密**：`RelationalStore` 初始化时 `encrypt: true`、`securityLevel: SecurityLevel.S3`，数据库由系统托管密钥加密，只有在设备首次解锁后才能访问；应用不自行派生数据库密钥。
   - **已知风险**：`HealthDatabase.init()` 在加密库初始化失败时会降级为 `S1` 普通库（模拟器/裁剪镜像兜底）。这与隐私政策「数据库加密 S3」的承诺冲突；提审前应由 lead 决定删除降级（直接报错）或在设置页明示「本机未启用加密存储」，二者必须选一。
2. **报告原图加密**：扫描/导入的图片先读入内存，经 `CryptoVault` 以 AES-GCM 加密后写入应用沙箱 `filesDir/reports/`；展示时解密到内存，页面销毁后释放。
3. **密钥管理（V1.0 实际实现）**：报告原图密钥由 `cryptoFramework` 生成 32 字节随机数，以 base64 存在应用私有 Preferences（`vaultAesKeyB64`）中，不硬编码、不写入图片文件、不随备份/日志导出，卸载应用随沙箱删除。**V1.1 计划迁移到 Asset Store Kit / HUKS 托管**（届时需要密钥迁移逻辑），在此之前隐私政策按「沙箱内密钥」如实描述，不宣称硬件密钥库。文件格式为 `FHE1`(4B) + IV(12B) + 密文 + authTag(16B)，扩展名 `.fhe`。
4. **应用锁**：四位 PIN 使用加盐哈希存储，只存哈希不存明文；校验失败不泄露原 PIN。应用锁是打开应用前的本地校验，不替代系统锁屏。
5. **导出与备份**：`exportBackup()` 生成 `.fhb` 文件（实际内容为 JSON 文本，非加密容器），保存在应用沙箱内，由用户通过系统分享另存；因为内容未加密，隐私政策中已明确提示用户妥善保管。
6. **防截屏**：V1.0 不做强制隐私窗口，依赖应用锁与系统锁屏；隐私窗口能力列入 V1.1。

> 合规要点：健康数据属于敏感个人信息，因此首启必须单独同意；数据默认不离开设备，是这套方案成立的前提。

---

## 6. OCR 与规则引擎流水线

```text
系统相机选择器 / 相册选择器 / 载入示例报告
        │  仅返回用户确认的图片 URI
        ▼
CryptoVault.encryptImage  → 沙箱加密原图（AES-GCM）
        │
        ▼
OcrService.recognize(imagePath)         // Core Vision Kit，端侧离线
        │  返回原始文本（失败返回空串）
        ▼
ReportParser.parse(rawText, fallback)   // 纯函数
   ├─ 医院/科室/日期/报告类型抽取
   ├─ 复查日期抽取（如「3 个月后复查」）
   ├─ 表格行重建：指标名 | 数值 | 单位 | 参考区间 | ↑↓
   ├─ IndicatorDictionary 同义词归并 → standardCode
   └─ 置信度 < 0.8 的字段标记待核对
        │
        ▼
ParsedReportDraft
        │  用户在 ScanSheet 中逐项核对/修改
        ▼
AppStore.addReport(memberId, draft, encryptedPaths)
   ├─ 写 report + indicator
   ├─ draft.followUpDate 非空 → 写 followup + 发布复查提醒
   └─ 刷新列表/趋势/卡片快照
```

- 识别失败或用户选择「载入示例报告」时走 `ReportParser.demoDraft(kind)`，保证演示与弱网环境可用；
- 异常标记只根据**报告原文的参考区间**比较，缺失参考区间时标记 `UNKNOWN`，不推断；
- 药盒识别复用同一 OCR 入口，`ReportParser.drugFromText` 只抽取药名与规格，不生成用法建议；
- 规则与同义词词典内置于 `IndicatorDictionary.ets`，V1.0 不做热更新（需求文档中的 JSON 规则下发是 V1.1 目标）。

---

## 7. 提醒调度

V1.0 使用系统代理提醒（`reminderAgentManager`），不申请长时任务、不常驻后台：

| 场景 | 触发 | 行为 |
|---|---|---|
| 服药提醒 | 保存/修改用药计划、跨天刷新今日剂量 | 按 `scheduleTimes` 为每条计划发布日历/闹钟型代理提醒；提醒文案只含时间、药名、剂量与餐前后 |
| 稍后提醒 | 用户点「稍后 10 分钟」 | 剂量状态置 `SNOOZED`，发布 10 分钟后的单次提醒 |
| 漏服判断 | 超过 `plannedTime + graceMinutes` 未确认 | 本地置 `MISSED` 并刷新今日页红点；V1.0 不向他人推送 |
| 复查提醒 | 报告带复查日期 | 到期前 7 天/1 天提醒（`FOLLOWUP_REMIND_DAYS`） |
| 卡片刷新 | 每次确认/跳过/切换成员 | 重写 `cardSnapshot` 并 `formProvider.updateForm` |

- 提醒幂等：`dose.alertSent` 防止同一次漏服重复告警；计划删除或停用时取消对应提醒；
- 通知按钮（`reminderAgentManager` 只支持两类按钮）：**稍后 10 分钟 / 关闭**；点通知本体拉起 `EntryAbility` 并带剂量 ID，进入今日页后由用户点「已服」完成确认（不能把「已服」做成通知第三按钮，这是系统能力限制，需求文档中的三按钮描述按实现修正）；
- 用户关闭通知权限时，提醒不可弹窗，但今日页与卡片仍展示待办状态。

---

## 8. 服务卡片与实况窗

### 8.1 Form Kit 服务卡片（V1.0 已实现）

- 卡片规格：2×2（下次服药单点确认）与 2×4（下次服药 + 今日进度）；配置见 `resources/base/profile/form_config.json`；
- 数据来源：`CardSnapshot` 只读 Preferences，不访问数据库；
- 交互：卡片内「已服」通过 `postCardAction` 拉起 `EntryFormAbility` → 主应用确认剂量 → 刷新快照与卡片；
- 刷新时机：应用内确认、切换成员、跨天首次打开、卡片定时刷新（系统限制内）。

### 8.2 Live View Kit 实况窗（V1.0 占位）

需求文档规划的「状态栏胶囊 + 锁屏实况窗」在 V1.0 **未接入 Live View Kit**：

- `settings.liveViewEnabled` 控制的是**应用内今日页顶部的进度胶囊**（`TodayView.liveCapsule()`），不是系统状态栏/锁屏实况窗，不调用 Live View Kit 接口；
- 今日服药进度由桌面卡片、应用内今日页（含进度胶囊）与通知承载；设置页「实况窗通知」行应在 V1.1 接入后改为真实能力，或改名为「今日进度胶囊」以免误导审核；
- `LIVE_SNAPSHOT_KEY` 已预留快照结构，V1.1 接入时直接消费，不改数据模型；
- 设置页对「实况窗通知」开关的说明必须与真实行为一致：开启后只在应用内显示进度胶囊，不产生系统状态栏/锁屏实况窗；审核资料中不得宣称已接入 Live View Kit。

---

## 9. 家庭共享与端到端加密协议

### 9.1 设计协议（目标态，V1.1+）

```text
数据所有者（长辈）                     守护人（子女）
   │  1. 生成设备密钥对（非对称，私钥不出设备）
   │  2. 创建 FamilyDataKey（随机对称密钥）
   │  3. 输入/扫描 6 位邀请码，交换设备公钥
   │──────────────────────────────────────────────▶
   │                        4. 用守护人公钥封装 FamilyDataKey
   │◀──────────────────────────────────────────────
   │  5. 写 grant（scopes：用药 / 体征 / 报告）
   │  6. 同步时仅上传 FamilyDataKey 加密后的密文 + 最小路由元数据
   │  7. 撤销授权：本地轮换新 FamilyDataKey，通知服务端销毁旧授权
```

- 云端只存密文与推送所需的最小元数据，无法解密健康内容；
- 授权按成员、按模块（MEDICATION / VITALS / REPORTS）精细控制，可随时撤销；
- 撤销后旧密钥立即失效，历史密文不再可解。

### 9.2 V1.0 实际边界（重要）

V1.0 **没有家庭同步服务端**，`FamilyShareService` 只做本地演示闭环：

- 生成 6 位邀请码，24 小时有效，写入本地 `grant` 记录并展示授权范围；
- 校验 6 位码格式后在本地生成 `ACTIVE` 授权，用于演示权限开关与撤销流程；
- `wrappedFamilyKey` 为占位字段，不做真实密钥封装与跨设备同步；
- 不向任何服务器发送档案、密钥或授权关系；
- 设置页与商店文案必须标注「家庭共享为本地演示 / 端到端加密同步在后续版本提供」，不得让用户误以为已跨设备同步。

### 9.3 未接入能力清单

| 能力 | V1.0 状态 | 说明 |
|---|---|---|
| Wear Engine + 手表 HAP | 未接入（占位） | 无 `wear` 模块；`ConfirmChannel.WATCH` 仅保留数据模型与界面示意，手表确认不会真实发生 |
| Push Kit + 漏服推送服务端 | 未接入（占位） | 无服务端与推送配置；漏服仅本机标记与展示 |
| Health Service Kit | 未接入（占位） | 体征全部手动录入；`VitalSource.HEALTH_KIT` 仅为模型预留 |
| Live View Kit | 未接入（占位） | 开关与快照结构预留，见 8.2 |
| PDF Kit | 未接入（占位） | 就诊摘要以纯文本分享；`SummaryPage` 不做 PDF 排版与打印 |
| Natural Language Kit / Core Speech Kit | 未接入 | 实体抽取由本地规则实现；长辈模式不做 TTS 播报 |
| Intents Kit 小艺意图 | 未接入 | 无意图注册，商店文案不得宣称支持语音记录 |
| HSP/HAR 分层与手表独立 HAP | 未拆分 | 单 entry HAP，见 2.2 |

---

## 10. 构建与发布流程

### 10.1 本地构建

工具链使用裁剪版 `~/harmony-cli`（`TOOLCHAIN_VERSION=26.0.0.105-4`，与 CI 镜像同版本）：

```bash
export DEVECO_SDK_HOME="$HOME/harmony-cli/sdk"
export NODE_HOME="$HOME/.local/node"      # 或 DevEco 自带 node
export PATH="$HOME/harmony-cli/tools/hvigor/bin:$HOME/harmony-cli/tools/ohpm/bin:$NODE_HOME/bin:$PATH"

# 未签名调试包
./scripts/build-local.sh --unsigned

# 本地签名（debug / release）
./scripts/build-local.sh --sign debug
./scripts/build-local.sh --sign release
```

- `--unsigned` 只执行 `hvigorw assembleHap`，产物在 `entry/build/default/outputs/default/`；
- `--sign` 在未签名 HAP 基础上调用 `hap-sign-tool.jar` 本地签名，证书/Profile 路径可用环境变量覆盖（见 README）；
- 仓库不提交任何签名材料（`.p7b` / `.p12` / `.cer` 均在 `.gitignore` 中）。

### 10.2 CI 发布

`.github/workflows/harmony-release.yml`：

```text
push tag v1.0.0 / harmony-v1.0.0
   │
   ├─ validate（ubuntu，约 30s）
   │    ├─ scripts/check-whatsnew.sh
   │    ├─ scripts/audit-icon-size.py
   │    └─ scripts/audit-contrast.py
   │
   ├─ build-harmony（macos-15）
   │    ├─ 下载并解包 harmony-cli 工具链（缓存）
   │    ├─ 剥离 signingConfigs → assembleHap + assembleApp（未签名）
   │    ├─ hap-sign-tool 签名 .app
   │    ├─ 上传 artifact
   │    └─ v* tag → 生成 GitHub Release
   │
   └─ publish-appgallery（占位，仅 harmony-v*）
        └─ 打印 AGC 上传说明；待 AGC API Client/应用 ID 配置后补全
```

- 版本号：tag → `versionName`；`versionCode = MAJOR×1000000 + MINOR×10000 + PATCH×100 + run_number`，保证递增；
- 签名 secrets：`HARMONY_KEYSTORE_B64`、`HARMONY_CERT_B64`、`HARMONY_PROFILE_B64`、`HARMONY_KEY_ALIAS`、`HARMONY_KEYSTORE_PASSWORD`、`HARMONY_KEY_PASSWORD`，需在仓库 Secrets 中配置后才能签名；
- 应用市场仍以 AGC 控制台人工提交审核为准，CI 只负责构建、签名与产物归档。

### 10.3 版本与资料对齐

改版本号需要同步：`AppScope/app.json5`、`common/Constants.ets`、`whatsnew/<version>.txt`、`docs/release-notes-<version>.md`、`store-listings/release-notes.txt`、README 版本说明。`scripts/check-whatsnew.sh` 会校验 `whatsnew/*.txt` 不超过 500 字。

---

## 11. 与 harmony-webdav-player 的借鉴关系

| 方面 | 播放器（harmony-webdav-player） | 家康档（本项目） | 关系 |
|---|---|---|---|
| 构建工具链 | 裁剪 DevEco 工具链 + 手动签名 | 同版本 `~/harmony-cli` + `scripts/build-local.sh` | 直接沿用 |
| CI | `harmony-release-github-runner.yml`（macos-15 + toolchain 镜像 + 签名 + Release） | 简化为 `harmony-release.yml`，无 native/无 llvm 依赖 | 沿用结构，去掉 NDK/软解相关步骤 |
| 法务资料 | `docs/legal/` 唯一源 + rawfile 镜像 | `docs/legal/README.md` 说明同步方式；rawfile 四篇是交付物 | 沿用「唯一源 + 镜像」组织方式 |
| 商店资料 | `docs/store-listing.md` + `store-assets/hero` | `docs/store-listing.md` + `store-listings/` 文案与截图计划 | 沿用字段与转化导向结构 |
| 发布脚本 | `build-signed-hap.sh`、`check-whatsnew.sh` | `build-local.sh`（新增 `--unsigned`）、同款 `check-whatsnew.sh` | 改造复用 |
| 质量审计 | 图标/对比度脚本 + AGENTS 图标红线 | `audit-icon-size.py`、`audit-contrast.py` | 同等门禁，规则适配本项目 |
| 工程记忆 | 只记代码里看不出来的坑 | `AGENTS.md` 同风格 | 沿用 |
| 技术栈 | C++ NDK 播放内核 + ArkTS | 纯 ArkTS，无 native、无三方依赖 | 不借鉴其 native 与媒体管线 |

**明确不借鉴**：播放器的 NDK/C++ 构建、FFmpeg 依赖、代理与网络协议栈。家康档没有 native 依赖，任何 `hvigorw assembleHap` 之外的交叉编译步骤都不应出现在本工程。

---

## 12. 已知限制与后续演进

| 限制 | 影响 | 计划 |
|---|---|---|
| 家庭共享无服务端 | 跨设备同步不可用，仅本地演示 | V1.1 接入轻量同步服务与 E2EE |
| 未接入手表 HAP / Wear Engine | 手表确认不可用，界面只做示意 | V1.1 单独评估穿戴工程 |
| 未接入 Live View Kit | 无状态栏胶囊与锁屏实时进度 | V1.1 接入，快照结构已预留 |
| 未接入 PDF Kit | 摘要只能纯文本分享 | V1.1 做一页 PDF 排版 |
| 备份文件未加密 | 导出后需用户自行保管 | V1.1 改为加密容器或明确风险提示 |
| OCR 规则内置 | 新版式支持需发版 | V1.1 词典 JSON 热更新（仅规则，不下发模型） |
| 单 HAP | 编译体积与增量构建一般 | 稳定后拆 HSP/HAR |
| 无云端崩溃上报 | 依赖本地 hilog 与用户反馈定位 | 保持 0 第三方 SDK 承诺，不引入 |

---

## 13. 验收与质量门禁

1. `hvigorw assembleHap` 0 error（lead 统一执行，不提交未编译通过的代码）；
2. 首启链路：隐私弹窗 → 同意 → 演示家庭数据（本人/爸爸/妈妈、报告、指标、今日服药进度、体征、复查提醒）；
3. 全链路可点：切成员 → 今日双环/已服 → 拍照/示例归档 → 医档列表 → 趋势 → 设置各分组 → 会员 → 隐私 → 法律文书；
4. 深浅色与长辈大字模式全页面无截断；异常只用语义色 + ↑↓ 符号 + 文字，不只依赖颜色；
5. 图标占位 ≥ 8vp（推荐 ≥ 12vp），`scripts/audit-icon-size.py` 通过；
6. 文本对比度 ≥ 4.5:1、大字号/图标 ≥ 3.0:1，`scripts/audit-contrast.py` 通过；
7. `scripts/check-whatsnew.sh` 通过；
8. 四份法律文本可被 `LegalMarkdown.parse` 正常渲染，且与实现（权限、共享、导出、删除）一致。
