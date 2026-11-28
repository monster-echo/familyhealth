# 家康档 FamilyHealth

**把全家人的体检报告、化验指标、日常体征和用药计划，收进一台手机里的家庭健康档案。**

家康档是面向 HarmonyOS NEXT 的原生健康信息记录工具：拍下体检报告或化验单，在设备本地完成文字识别与结构化，按成员归档、按指标看趋势，到点提醒吃药，桌面卡片一抬眼就能看到下次服药。所有健康数据默认只保存在本机，不做诊断、不做云端健康档案、不接广告。

- 应用名称：家康档
- 包名：`tech.zhongbei.familyhealth`
- 版本：1.0.0（1000000）
- 平台：HarmonyOS NEXT（API 12+，手机 / 折叠屏 / 平板 / 2in1）
- 备案号：粤ICP备2026058800号-1A
- 运营者：深圳市中贝科技有限公司

> 本机验证（2026-11-28）：DevEco Studio 6.1.1 + HarmonyOS 6.1.1 SDK / API 24 构建通过；`build-profile.json5` 的 target/compile SDK 为 `6.1.1(24)`，`modelVersion` 为 `5.0.0`。

---

## 它能做什么

### V1.0 已实现

- **家庭档案**：本人、父母、配偶、子女分别建档（血型、过敏史、慢病标签、头像预设）；免费版 2 位成员，会员 10 位。
- **报告拍照归档**：系统相机选择器拍摄 / 系统相册选择器导入，Core Vision 端侧文字识别，结构化医院、日期、指标、数值、单位、参考区间，逐项可核对修改。
- **指标趋势**：同一指标按标准编码归并，折线图叠加报告原文参考区间带，点击数据点回到原报告。
- **日常体征**：血压（双值）、血糖、心率、体重，场景标签与 Sparkline 趋势。
- **用药计划与提醒**：药品、剂量、餐前餐后、时间、频次、疗程；系统代理提醒到点通知（通知条提供「稍后 10 分钟 / 关闭」，点通知回到应用一键记「已服」），记录依从率。
- **今日看板**：成员切换、双环服药进度、今日待服药卡、体征速览、复查待办。
- **服务卡片**：2×2 / 2×4 桌面卡片，展示下次服药与今日进度，卡片内可确认已服。
- **隐私与安全**：RDB 加密（S3）、报告原图 AES-GCM 加密、四位 PIN 应用锁、四份法律文本、数据导出、一键抹除。
- **体验**：深色模式、长辈大字模式、统一设计令牌与无障碍标签。

### V1.0 未接入（不要按已支持宣传）

- 手表端 HAP / Wear Engine 服药确认（仅数据模型与界面示意）；
- Push Kit 漏服远程推送（无服务端，漏服只在本机标记）；
- Health Service Kit 健康数据自动读取（体征全部手动录入）；
- 系统级 Live View Kit 实况窗（只有应用内今日页的进度胶囊，不产生状态栏/锁屏实况窗）；
- PDF Kit 就诊摘要导出（仅纯文本分享）；
- 家庭共享端到端加密同步（V1.0 仅本地邀请码与授权演示）。

详细边界见 [docs/architecture.md](docs/architecture.md) 第 9 节。

---

## 技术栈与架构

| 项 | 选型 |
|---|---|
| 语言 / 框架 | ArkTS + ArkUI（Stage 模型），状态管理 V2（`@ObservedV2` + `@Trace`、`@ComponentV2`） |
| 工程形态 | 单 `entry` HAP，无 native、无第三方依赖（`oh-package.json5` 为空） |
| 本地存储 | RelationalStore（`encrypt: true`，`securityLevel: S3`）+ Preferences 快照 + 沙箱加密文件 |
| 端侧 AI | Core Vision Kit 文字识别 + 本地规则引擎 / 指标同义词词典 |
| 系统能力 | Form Kit 服务卡片、系统代理提醒（ReminderAgent）、系统相机/相册选择器、IAP Kit |
| 构建 | hvigor + 裁剪版工具链 `~/harmony-cli`（`TOOLCHAIN_VERSION=26.0.0.105-4`） |
| CI | GitHub Actions：校验 → macOS 构建 → hap-sign-tool 签名 → Release |

架构图、RDB 表结构、OCR 流水线、提醒调度、E2EE 协议设计见 [docs/architecture.md](docs/architecture.md)。

---

## 快速开始

### 1. 准备工具链

使用裁剪版 HarmonyOS 工具链（与 CI 镜像同版本），默认放在 `~/harmony-cli`：

```bash
ls ~/harmony-cli/toolchain-version         # 期望 26.0.0.105-4
ls ~/harmony-cli/tools/hvigor/bin/hvigorw
ls ~/harmony-cli/sdk/default/sdk-pkg.json
```

Node 18+ 可用（本机示例为 `~/.local/node`，DevEco 自带 node 也可）：

```bash
export NODE_HOME="$HOME/.local/node"
export DEVECO_SDK_HOME="$HOME/harmony-cli/sdk"
export PATH="$HOME/harmony-cli/tools/hvigor/bin:$HOME/harmony-cli/tools/ohpm/bin:$NODE_HOME/bin:$PATH"
```

### 2. 构建未签名 HAP

```bash
./scripts/build-local.sh --unsigned
# 等价于：
hvigorw --mode module -p module=entry@default -p product=default -p buildMode=debug assembleHap --no-daemon
```

产物：`entry/build/default/outputs/default/` 下的 `*-unsigned.hap`。
未签名包不能直接 `hdc install`（会报 `install sign info inconsistent / 9568332`）。

### 3. 本地签名（真机验收）

把发布/调试证书放进 `.local/harmony-release/`（已在 `.gitignore`，不会提交）：

```text
.local/harmony-release/
├── familyhealth-debug.p12        # keystore
├── familyhealth-debug.cer        # 证书
├── familyhealth-debug.p7b        # Profile
└── secrets.env                   # HARMONY_KEY_ALIAS / HARMONY_KEYSTORE_PASSWORD / HARMONY_KEY_PASSWORD
```

```bash
./scripts/build-local.sh --sign debug
# → .local/harmony-release/familyhealth-debug-signed.hap
```

也可以用环境变量覆盖路径：`HARMONY_KEYSTORE`、`HARMONY_CERT`、`HARMONY_PROFILE`、`HARMONY_KEY_ALIAS`、`HARMONY_KEYSTORE_PASSWORD`、`HARMONY_KEY_PASSWORD`。没有证书时脚本会打印准备步骤并退出，不会留下半个产物。

### 4. 安装到真机 / 模拟器

```bash
hdc list targets
hdc install -r .local/harmony-release/familyhealth-debug-signed.hap
hdc shell aa start -a EntryAbility -b tech.zhongbei.familyhealth
```

### 5. 质量门禁

```bash
./scripts/check-whatsnew.sh                 # whatsnew/*.txt ≤ 500 字
python3 scripts/audit-icon-size.py          # 图标占位 ≥ 8vp
python3 scripts/audit-contrast.py           # WCAG AA 对比度表
```

> 当前 `audit-contrast.py` 会报出浅色/深色主题的 10 组不达标配色（品牌色小字、反白按钮、warn/danger 文字等），属于提审前必须修复的阻断项，详见 [docs/review-checklist.md](docs/review-checklist.md)。

---

## 签名与上架流程

1. **AGC 准备**：创建应用并绑定包名 `tech.zhongbei.familyhealth`；生成发布证书（`.cer`）与 Profile（`.p7b`），导出 keystore（`.p12`）。
2. **配置 GitHub Secrets**（仓库 Settings → Secrets and variables → Actions）：
   `HARMONY_KEYSTORE_B64`、`HARMONY_CERT_B64`、`HARMONY_PROFILE_B64`、`HARMONY_KEY_ALIAS`、`HARMONY_KEYSTORE_PASSWORD`、`HARMONY_KEY_PASSWORD`（前三项为 base64）。
3. **提交版本资料**：更新 `AppScope/app.json5`、`common/Constants.ets`、`whatsnew/<version>.txt`、`docs/release-notes-<version>.md`、`store-listings/release-notes.txt`，跑 `./scripts/check-whatsnew.sh`。
4. **打 tag 发布**：
   ```bash
   git tag v1.0.0 && git push origin v1.0.0            # 构建 + 签名 + GitHub Release
   git tag harmony-v1.0.0 && git push origin harmony-v1.0.0  # 同上，AppGallery 步骤目前为占位
   ```
5. **AGC 提审**：从 GitHub Release 下载签名 `.app`，在 AGC 控制台上传并提交审核；隐私政策 URL、截图、分级问卷见 [docs/store-listing.md](docs/store-listing.md) 与 [store-listings/](store-listings/)。

whatsnew 与发布说明：`whatsnew/1.0.0.txt`（≤ 500 字）、[docs/release-notes-1.0.0.md](docs/release-notes-1.0.0.md)。

---

## 目录结构

```text
FamilyHealth/
├── AppScope/                      # 应用级配置与图标
├── entry/src/main/
│   ├── ets/
│   │   ├── entryability/          # 入口 Ability（窗口、主题、首启）
│   │   ├── entryformability/      # 服务卡片扩展
│   │   ├── entrybackupability/    # 备份扩展
│   │   ├── pages/                 # 路由页面
│   │   ├── components/            # 三 Tab 视图与通用组件
│   │   ├── services/              # RDB / OCR / 提醒 / 加密 / IAP
│   │   └── common/                # 类型、常量、设计令牌、解析器
│   └── resources/
│       ├── base/ dark/            # 颜色、字符、图标、卡片配置
│       └── rawfile/legal/         # 四份法律文本
├── docs/                          # 架构、商店资料、审核清单、发布说明
├── scripts/                       # 构建、whatsnew 校验、图标/对比度审计
├── store-listings/                # 应用市场文案与截图计划
├── store-assets/                  # 1024×1024 应用图标
├── whatsnew/                      # 版本更新说明
└── .github/workflows/             # 发布流水线
```

---

## 合规声明

- 家康档是**个人与家庭健康信息记录工具**，不是医疗器械，**不提供疾病诊断、治疗建议或处方**；
- 所有指标异常提示仅表示与**报告原文标注的参考区间**不一致，用户应以医生意见为准；
- 报告识别在设备端完成，健康数据默认不上传、不建立云端档案；应用不接入广告 SDK 与第三方统计 SDK；
- 家庭共享、手表确认、实况窗、PDF 导出在 V1.0 未接入，应用与商店文案均不宣称已支持；
- 完整条款见应用内《用户协议》《隐私政策》《个人信息收集清单》《第三方信息共享清单》（`entry/src/main/resources/rawfile/legal/`）。

---

## 许可

版权所有 © 2026 深圳市中贝科技有限公司，保留所有权利。

本仓库未附带开源许可证文件；在获得书面许可前，不得复制、修改、分发或用于商业用途。应用不包含第三方开源组件（V1.0 无三方依赖），所使用的 HarmonyOS SDK 与系统 Kit 受华为相应许可协议约束。

---

## 反馈

- 邮箱：support@zhongbei.tech
- 应用内：设置 → 关于与法律信息 → 意见反馈
- 问题反馈请附设备型号、系统版本、应用版本与复现步骤；涉及报告识别的问题请说明报告版式，不要发送含真实姓名/就诊信息的原图。
