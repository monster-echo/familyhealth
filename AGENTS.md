# 家康档 FamilyHealth 工程记忆

适用 `tech.zhongbei.familyhealth`。只记代码里看不出来、下次会再踩的经验；产品需求看 `需求与设计文档.md`，接口约定看 `docs/contracts/implementation-contract.md`，架构看 `docs/architecture.md`。

## 构建 / 装机 / 截图

```bash
# 未签名构建（默认 debug，保留 hilog）
./scripts/build-local.sh --unsigned
# → entry/build/default/outputs/default/entry-default-unsigned.hap

# 本地签名（证书在 .local/harmony-release，gitignored）
./scripts/build-local.sh --sign debug
# → .local/harmony-release/familyhealth-debug-signed.hap

export PATH="$HOME/.local/node/bin:/Users/monster/harmony-cli/sdk/default/openharmony/toolchains:$PATH"
hdc list targets
hdc install -r .local/harmony-release/familyhealth-debug-signed.hap
hdc shell aa start -a EntryAbility -b tech.zhongbei.familyhealth
hdc shell "snapshot_display -f /data/local/tmp/fh.jpeg"   # 后缀必须 .jpeg，再 hdc file recv
```

- 工具链是裁剪版 `~/harmony-cli`（`26.0.0.105-4`），没有 bundled node，必须自备 Node 18+（本机 `~/node24` 已验证）；`scripts/build-local.sh` 会自动找 `$NODE_HOME`、`command -v node`、`~/.local/node`、DevEco 内置 node。hvigor 不带 `DEVECO_SDK_HOME` 会报 `00303217`。
- 未签名 HAP 不能直装（`install sign info inconsistent / 9568332`）；release profile 也不能 hdc 直装（`9568322`）。真机验收一律用 debug 签名包。
- `scripts/build-local.sh` 没有证书时会打印准备步骤并 `exit 2`，不是崩溃；只想验编译就用 `--unsigned`。
- 模拟器/真机截图前先确认当前成员是「爸爸」，演示数据的今日进度是 2/4，截图才和商店素材一致。
- 改 `AppScope/app.json5` 版本号会覆盖 CI 的 `versionCode`；本地验证版本号改完记得改回或只在 tag 构建时改。

## 界面图标（评审硬指标）

- 华为评审按**图标实际占位**验收，不看 `fontSize`：≥8vp 必须，≥12vp 推荐。门禁：
  ```bash
  python3 scripts/audit-icon-size.py   # 必须 PASS
  ```
- `SymbolGlyph` 的 advance box 约为字号的 0.5 倍：`fontSize(14)` 的 chevron 组件框只有约 7.5×14vp，会击穿 8vp 强制线。**chevron/返回键统一用 16×16vp 的 `ic_chevron_{left,right}.svg` + `.fillColor(token)`**，展开态 `.rotate({ angle: 90 })`。
- 不要给 `SymbolGlyph` 加 `.width()/.height()` 硬缩框（会压扁字形）；要固定占位就用 Image。
- 图标按钮（`IconButton`）是 36×36vp，图标本体 18vp；`Image` 的 `.width()/.height()` 不要低于 8vp，装饰点（`StatusDot`）用非 Image 组件画不受此限。

## 对比度（提审阻断项，先看这里）

- 门禁：`python3 scripts/audit-contrast.py`（正文 ≥4.5、大字号/图标 ≥3.0），**当前 PASS**；`color.json` 由 lead 维护，不要为了让脚本通过去改阈值或删配对。
- 已踩过的坑（现已修）：深色主题 `brand_primary = #2DD4BF` 很亮，主按钮 `Color.White` 白字仅 1.86:1；浅色 `#FF9500`（warn）对白底 2.2:1、`#FF3B30`（danger）正文 3.55:1。现约定：浅色 `brand_primary=#0B7C72`（白字 5.1）、`danger=#C62828`、`warn=#B45309`；深色主按钮用 `on_brand=#04211E` 深字、危险按钮用 `on_danger`；语义色只用于大号数值/图标/色块。
- 新增颜色必须同时加到 base 与 dark 的 `color.json`，并在 `scripts/audit-contrast.py` 的 PAIRS 里补配对；`PillButton` 的 primary/danger 已改用 `on_brand`/`on_danger`，不要写回 `Color.White`。

## ArkTS / ArkUI V2 坑

- 状态管理 V2：`@ObservedV2` 类里只有 `@Trace` 字段会触发刷新；`settings` 等对象必须**整体替换**（`store.settings = { ...settings, themeMode }`），原地改字段 UI 不动。
- `@ComponentV2` 用 `@Param`（单向）/`@Local`（本地）；父组件传函数回调必须是 `@Param onXxx: () => void = () => {}`，默认值不能省，否则构造时报错。
- `@Builder` 才能传给 `bindSheet`/`@BuilderParam`；普通方法里写 UI 不行。`bindSheet` 内容高度用 `SheetSize`/`detents`，不要在里面起异步副作用。
- 禁止解构声明、对象字面量直接赋给非 interface 形参、`any`/`unknown` 逃逸、`as` 乱转；严格模式会全红。
- `build()` 里不能有副作用（发请求、写库、改状态）；`aboutToAppear` 里做的初始化要判空 + `try/catch`。
- 字体：全局只用 `Ds.fs()`/`navTitle()`/`listLabel()`…；长辈模式放大靠 `Ds.scale()`（`AppStorage('fh_elderScale')`），不要手写 `fontSize(15)`。
- 颜色只用 `$r('app.color.*')`；`Color.White` 仅限品牌/危险按钮反白（注意对比度）。深浅色靠 base/dark `color.json` 自动切换，不要在页面里判断 `isDark` 改颜色。
- 列表用 `ForEach` 必须给稳定 key（id/UUID），不要用 index；长列表用 `LazyForEach` + `IDataSource`。
- 动画统一 `animateTo({ duration, curve })`；双环 550ms `cubic-bezier(0.22,1,0.36,1)` 近似，扫描激光 2s 往复。
- 日志用 `hilog.info(0x0001, 'FhXxx', ...)`，禁止 `console.log`。
- 无三方依赖：`oh-package.json5` 保持空；不要 import 未声明的 Kit。

## RDB / 存储

- `HealthDatabase.init()` 必须在 `AppStore.init()` 最前面 await；RDB 用 `securityLevel: S3` + `encrypt: true`，初始化前不能访问任何表。
- 所有业务写操作走 `AppStore` 的 async 方法 → 服务层 → 落库后重新装载 `@Trace` 列表；不要在页面里直接开 RDB。
- 删除成员要级联删除 report/indicator/vital/plan/dose/followup/grant；`member_self` 不可删。
- 报告原图路径存**相对路径**（相对 `filesDir/reports`），换设备/重装后绝对路径失效；读图先 `CryptoVault.decryptImage` 到内存。
- 设置与卡片快照放 Preferences：卡片进程（`entryformability` + `widget`）**只读快照，不 import HealthDatabase / AppStore**，否则卡片刷新会拉起数据库甚至崩溃。

## 演示数据 seed

- 只有 `settings.privacyAccepted === true` 后才 seed；首启隐私弹窗点「不同意并退出」不能写任何业务数据。
- 固定 ID：`member_self` / `member_father` / `member_mother`（见 `AppConstants.DEMO_*`），seed 幂等；用户删掉演示成员后不能因为 `seedVersion` 逻辑又被补回来。
- `seedVersion` 升到新值会补种缺失的演示内容；改演示数据时同步升 `AppConstants.SEED_VERSION`。
- 「恢复演示数据」= 重置为演示家庭；「抹除全部」= 清空业务数据 + 重建空 `member_self`，两者不要混。
- 演示数据要覆盖商店截图：本人陈然 36 岁；爸爸陈建国 **70 岁**（1956-06-02）4 条剂量（2 已服）、指标 GLU 6.8↑/HbA1c 6.5↑/TC/Cr、3 条体征、1 条复查；妈妈李秀兰 66 岁 3 条剂量（**0 已服，07:00 一条 MISSED**，今日页成员胶囊显示红点）。改动后需同步升 `SEED_VERSION`（当前 3），旧库不会自动刷新。

## 提醒 / 卡片

- 服药提醒用系统代理提醒（`reminderAgentManager`），保存/修改计划、跨天刷新时**先取消旧提醒再重新发布**，否则会叠出多次通知。
- `reminderAgentManager` 的通知按钮只有「稍后 / 关闭」两类，**不能放「已服」第三按钮**；点通知本体携带剂量 ID 拉起 `EntryAbility`，落到 `store.pendingConfirmDoseId`（或 `pendingConfirmDoses` 队列），由今日页二次确认后再 `confirmDose`，不要直接改库。
- 设置页「实况窗通知」开关控制的是应用内今日页胶囊（`TodayView.liveCapsule()`），不是系统实况窗；文案别写成系统级实况窗。
- `PUBLISH_AGENT_REMINDER` 在 `module.json5` 声明；首次保存计划时申请，拒绝后应用内仍要有倒计时/待办，不能崩。
- 卡片刷新：任何剂量状态变化 → 重写 `cardSnapshot` → `formProvider.updateForm`；卡片点击「已服」走 `postCardAction`，不要依赖卡片内直接写 RDB。
- 卡片尺寸 2×2 / 2×4 的布局分开写，别指望一套自适应；文案长度按「药名 8 字内」截断。

## 发布约定

- tag：`v1.0.0` → 构建 + 签名 + GitHub Release；`harmony-v1.0.0` → 同上并预留 AppGallery（当前为占位 job）。
- CI 版本号：`MAJOR*1000000 + MINOR*10000 + PATCH*100 + RUN_NUMBER - 1`，首次构建正好 1000000。
- `whatsnew/*.txt` ≤ 500 字，打 tag 前跑 `./scripts/check-whatsnew.sh`；文件必须已提交（CI 读提交版）。
- 签名 secrets：`HARMONY_KEYSTORE_B64` / `HARMONY_CERT_B64` / `HARMONY_PROFILE_B64` / `HARMONY_KEY_ALIAS` / `HARMONY_KEYSTORE_PASSWORD` / `HARMONY_KEY_PASSWORD`，缺一个 build job 直接报错。
- 改版本号要同步：`AppScope/app.json5`、`common/Constants.ets`、`whatsnew/<v>.txt`、`docs/release-notes-<v>.md`、`store-listings/release-notes.txt`。
- 四个 rawfile 法律文本改动后，记得同步线上隐私政策 URL（占位 `auth.zhongbei.tech`），并重跑 `docs/legal/README.md` 里的自检命令。
- 商店文案禁止写「手表确认 / 实况窗 / PDF 导出 / 家庭共享同步」等 V1.0 未接入能力；提审前全文搜一遍 `docs/store-listing.md` 与 `store-listings/`。
