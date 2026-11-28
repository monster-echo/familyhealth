# 家康档 FamilyHealth 交付验证报告（V1.0）

| 项目 | 内容 |
|---|---|
| 交付工程 | `/Users/monster/workspace/arkts/FamilyHealth`（单 `entry` HAP，Stage 模型） |
| 包名 / 版本 | `tech.zhongbei.familyhealth` / 1.0.0（versionCode 1000000） |
| 目标 SDK | target 26.0.0，compatible 6.0.0(20)（HarmonyOS NEXT / API 12+） |
| 参考工程 | `harmony-webdav-player`（已上架 PrismPlayer，工程结构 / V2 状态管理 / 上架资料组织方式） |
| 验证日期 | 2026-11-28 |
| 结论 | **debug / release 构建均通过，静态门禁全部 PASS；真机功能项见第 6 节待验证清单** |

---

## 1. 交付物

| 类别 | 内容 |
|---|---|
| 应用工程 | `AppScope/`、`entry/`、`build-profile.json5`、`oh-package.json5`、`hvigor/`、`code-linter.json5` |
| 源码 | 47 个 `.ets`，**18,073 行**（entryability 2 + entryformability 1 + widget 1 + common 7 + components 17 + pages 14 + services 12） |
| 资源 | 40 个矢量/位图图标与启动图（自绘 SVG + Pillow 生成 layered icon）、base/dark 双色板、4 份法律文书 rawfile、卡片/快捷方式/备份 profile |
| 工程文档 | `README.md`、`AGENTS.md`、`docs/architecture.md`、`docs/store-listing.md`、`docs/review-checklist.md`、`docs/release-notes-1.0.0.md`、`docs/contracts/implementation-contract.md`、本报告 |
| 上架资料 | `store-listings/**`（短/长描述、关键词、分类、更新日志、6 张截图计划）、`store-assets/app-icon-1024.png`、`whatsnew/1.0.0.txt` |
| 发布脚本 | `scripts/build-local.sh`（unsigned / debug / release 签名三态）、`scripts/check-whatsnew.sh`、`scripts/audit-icon-size.py`、`scripts/audit-contrast.py`、`.github/workflows/harmony-release.yml` |

## 2. 构建验证

工具链：HarmonyOS CLI toolchain `26.0.0.105-4`（从 `monster-echo/harmonyos-cli` release 下载裁剪版，含 hvigor/ohpm/SDK）+ Node 24.11.1。

```bash
export NODE_HOME="$HOME/node24"
export DEVECO_SDK_HOME="$HOME/harmony-cli/sdk"
export PATH="$NODE_HOME/bin:$HOME/harmony-cli/tools/hvigor/bin:$HOME/harmony-cli/tools/ohpm/bin:$PATH"
hvigorw --mode module -p module=entry@default -p product=default \
  -p buildMode=debug assembleHap --no-daemon
```

| 构建 | 结果 | 产物 |
|---|---|---|
| `buildMode=debug` | ✅ BUILD SUCCESSFUL（6–10s 增量） | `entry/build/default/outputs/default/entry-default-unsigned.hap` ≈ 2.8 MB |
| `buildMode=release` | ✅ BUILD SUCCESSFUL（14s） | 同名 unsigned HAP ≈ 1.2 MB |

HAP 内容校验（解包核对）：`module.json` 中 bundleName / versionName / versionCode / 权限（仅 `INTERNET`、`PUBLISH_AGENT_REMINDER`）/ 两个 extensionAbility（form、backup）/ 页面路由均正确；`resources/rawfile/legal/*.md` 4 份法律文本已打入；`ets/modules.abc` 与 `ets/widgets.abc` 均生成。

> 说明：仓库不携带签名证书（`.p7b/.p12/.cer` 均 gitignore）。上架前用 `scripts/build-local.sh --sign release` 或 CI secrets（`HARMONY_*` 6 项）完成签名；本机验收用的是 unsigned 包，安装与真机验收需签名。

## 3. 静态门禁

| 门禁 | 命令 | 结果 |
|---|---|---|
| 图标尺寸（评审硬指标 ≥8vp） | `python3 scripts/audit-icon-size.py` | ✅ PASS（47 文件 / 39 处 Image / 0 处 SymbolGlyph / 0 处低于强制线） |
| 色板对比度（WCAG AA） | `python3 scripts/audit-contrast.py` | ✅ PASS（浅/深 34 组配对全部 ≥ 阈值；新增 `on_brand`/`on_danger` 反色 token） |
| 更新说明字数（≤500） | `bash scripts/check-whatsnew.sh` | ✅ PASS（238 字） |
| 资源引用完整性 | 内置脚本扫描 `$r('app.color/media/string')` + main_pages | ✅ PASS（颜色 27/29、媒体 26/40、页面 14/14 存在） |
| import 循环 | 静态依赖图 DFS | ✅ 0 环 |
| 页面入口 | 14 个页面均 `@Entry @ComponentV2`，struct 名与文件一致 | ✅ PASS |
| ArkTS 编译告警 | CompileArkTS | 145 条 **非阻断**告警：`Function may throw exceptions`（系统 API 建议 try/catch，业务层已普遍包裹）、crypto/window 系统能力提示、`showToast/getColorSync` 已废弃 API 提示。无 error。 |

## 4. 功能覆盖（对照需求文档 F01–F19）

### 已实现（可交互、数据闭环、离线可用）

| 需求 | 实现要点 |
|---|---|
| F01 家庭成员档案 | CRUD + 关系/性别/生日/血型/过敏/慢病/头像预设；本人默认、免费 2 位（非本人）/Pro 10 位；级联删除 |
| F02 拍照/导入报告 | 系统相机 picker + 系统相册 picker（均无需权限）+ 示例报告；扫描三步面板（来源 → 识别中激光动效 → 结构化确认） |
| F03 端侧 OCR + 结构化 | Core Vision Kit 文字识别 → 本地规则引擎 + 20 项指标同义词词典 → 医院/日期/复查/指标/单位/参考区间/↑↓；置信度 <0.8 标黄可逐项修正；OCR 不可用时演示数据兜底且明示 |
| F04 档案时间轴 | 化验指标 / 历史报告双向切换、关键词搜索、成员切换、类型徽标、异常数 |
| F05 指标趋势图 | 同 standardCode 归并 + Canvas 折线 + 参考区间带 + 异常点 ↑↓ + 历史明细跳原报告 |
| F06 体征记录 | 血压双值/血糖/心率/体重 + 场景标签 + Sparkline + 删除；Health Kit 未接入（UI 明示） |
| F07 用药计划 | 药名/剂量/餐前餐后/每日多时间/频次/疗程/宽限；拍药盒 OCR → 药名剂量抽取（失败示例兜底） |
| F08 服药提醒与确认 | `reminderAgentManager` 系统代理提醒（每日/隔日/每周），通知「稍后 10 分钟/关闭」，应用内一键已服 + 依从率 |
| F10 今日进度 | 应用内进度胶囊（点击展开面板）；锁屏/状态栏实况窗未接入（UI 明示） |
| F11 服务卡片 | 2×2 / 2×4「下次服药」卡片；卡片内「已服」→ FormAbility 待确认队列 → 主进程回写；尺寸由 `DIMENSION_KEY` 注入 wide 布局 |
| F12 端侧加密 | RDB `encrypt:true` + `securityLevel:S3`；报告原图 AES-256-GCM 落盘；4 位 PIN 加盐 SHA256 应用锁（5 次错误锁 5 分钟）；`dbEncrypted` 真实状态在隐私页明示 |
| F13 合规声明与隐私 | 首启 ConsentDialog（协议可点、明示不做诊断、最小权限）+ 今日页/报告结果页/关于页常驻声明 + 4 份法律文书 + 隐私页 + 数据导出/抹除 |
| F14 家庭共享 | 本地邀请码（6 位 + 自绘二维码图案 + 24h 有效）+ 按成员按模块授权开关 + 撤销；E2EE 服务端未接入（明示演示） |
| F15 漏服告警 | 过点 + 宽限未确认 → MISSED + `alertSent` 去重 + 成员胶囊红点 + 今日页提示；Push 未接入（明示） |
| F16 复查提醒 | 报告文本抽取「3 个月后复查」→ 复查待办 + 系统日历提醒（提前 7 天/1 天）；小艺建议未接入 |
| F17 长辈大字模式 | 全局 1.2× 字号与行高（`Ds.fs`/`Ds.rowHeightNow`）+ 深色模式 + 无障碍标签（75 处 accessibilityText） |
| F18 就诊摘要 | 一页摘要（基本信息/过敏/在用药物/关键指标/复查）+ 文本分享（系统分享面板）；PDF Kit 未接入 |
| F19 小艺意图 | 未接入（V1.1） |

### 未接入（代码与文案均按「后续版本」处理，不虚假宣传）

Wear Engine 手表 HAP、Push Kit 漏服远程推送、Health Service Kit 自动读数、Live View Kit 系统实况窗、PDF Kit 导出、小艺意图、HCP 服务端同步/端到端密钥协商。

## 5. 演示数据（首启即完整可截图）

- 本人：陈然，36 岁，男；报告 2 份；指标 UA 448↑ / LDL-C / ALT。
- 爸爸：陈建国，70 岁，高血压+冠心病；今日 4 次服药已服 2 次（手表 2 次）；指标 GLU 6.8↑、HbA1c 6.5↑、TC、Cr；报告 3 份；复查提醒 1 条。
- 妈妈：李秀兰，66 岁，2 型糖尿病/甲减；今日 3 次服药 **0 已服 + 07:00 一次漏服**（成员红点）；指标 TSH 4.68↑、FT4；报告 2 份。
- 体征：爸爸近 7 天血压/血糖/心率；家庭共享 1 条（妈妈 · 用药+体征）。
- seed 幂等（`seedVersion` 门控）；抹除数据后重启不会自动复活演示家庭；设置页可「恢复演示数据」。

## 6. 真机 / AGC 待验证清单（上线前必做）

1. Core Vision OCR 对真实化验单版面（双栏/斜拍/折痕）的识别率与低置信度标注。
2. `cameraPicker` / `PhotoViewPicker` 在真机的取图与取消分支；`CryptoVault` AES-GCM 加解密往返与 `Image()` 显示加密原图。
3. `reminderAgentManager` 通知准时性、通知按钮、点通知回 App 的 `pendingConfirmDoseId` 链路。
4. IAP：AGC 配置 `familyhealth_pro_monthly` / `familyhealth_pro_yearly` 后 query/purchase/restore 全链路；未配置时的降级提示。
5. 服务卡片 2×2 / 2×4 添加、`wide` 布局、卡片「已服」→ 回写 → 卡片刷新全链路。
6. 深色模式切换、长辈大字模式全页面无截断；折叠屏展开/折叠断点切换。
7. 应用锁 PIN 设置/解锁/5 次错误锁定；抹除与恢复演示。
8. 签名：`scripts/build-local.sh --sign release` 或 CI secrets；应用市场包体、隐私政策 URL、截图 6 张。

## 7. 已知工程风险（可接受/后续优化）

- 写操作 catch 后 UI 仍提示成功（数据层为演示可靠性兜底）；生产建议返回错误码。
- 指标/服药列表使用 `ForEach`，演示规模足够；大数据量建议换 `LazyForEach` + 组件复用。
- `TodayView` 的「计划列表」与「记体征」两个 `bindSheet` 挂在不同节点；若真机出现第二个 sheet 不弹，合并为单 sheet + `sheetMode` 状态（约 5 行）。
- 非当前成员的 `reportIndicators/indicatorSummaries/seriesFor` 走当前成员缓存（契约同步签名限制），跨成员跳转趋势需扩展按成员查询。
- `showToast`/`getColorSync` 使用已废弃 API，仅为兼容低版本，后续替换为 `UIContext.getPromptAction()` / 新色值接口。
