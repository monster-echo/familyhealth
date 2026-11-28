# 法务文本（家康档）

四份法律文本的唯一源文件就是应用内 rawfile：

```text
entry/src/main/resources/rawfile/legal/
├── agreement.md       《用户协议》
├── privacy.md         《隐私政策》
├── personal_info.md   《个人信息收集清单》
└── third_party.md     《第三方信息共享清单》
```

`pages/LegalDocPage.ets` 读取 rawfile，由 `common/LegalMarkdown.ets` 解析后渲染；不联网、不跳浏览器。线上（AGC 填写的隐私政策 URL）与应用内应保持一致，本目录不再放重复的 `.md`，避免两处漂移。

## 改完怎么同步

1. 直接改 `rawfile/legal/*.md`（本目录只维护这份说明）；
2. 线上版本：把文本同步到 `auth.zhongbei.tech/legal/...?app=familyhealth`（占位，待运营配置）。线上是纯文本渲染，不解析 Markdown：写入前去掉 `#`、`**`、反引号，`- ` 换成 `· `，空行保留；
3. 用浏览器打开线上 URL，确认标题、正文与生效日期；
4. 若 AGC 已填隐私政策 URL，改完需重新提交审核（AGC 会缓存上次提交的文本）。

## 格式约束（LegalMarkdown 只认这几种）

- 只支持 `# ` / `## ` / `### ` 标题、`- ` 列表、普通段落；
- 不支持 Markdown 表格、加粗、斜体、链接、代码块、引用块；写了会原样显示成文本；
- 数字编号行（`1. `）会按列表渲染，可用；
- 每篇 1500–3000 字，标题层级从 `#` 开始且只有一篇一个 `#`。

## 内容红线（改动前必读）

- 只能表述为「健康信息记录工具」，不得出现诊断、治疗、处方、用药建议、疑似疾病等结论性措辞；
- 指标异常只能写「与报告原文标注的参考区间不一致」，参考区间来源必须是报告原文；
- 权限描述必须与 `entry/src/main/module.json5` 一致：V1.0 只声明网络访问与系统代理提醒；相机/相册使用系统 picker，不申请权限；
- 数据流向必须与实现一致：端侧处理、不上传、无云端数据库、0 广告/统计 SDK；
- 未接入能力（手表、Push、Health Service Kit、Live View、PDF、家庭同步）必须写「未接入/后续版本」，不得暗示已支持；
- 备份导出 `.fhb` 实际为 JSON 文本而非加密容器，隐私政策与清单已如实说明，改实现时同步改文本；
- 版本号、备案号、联系方式（`support@zhongbei.tech`）、运营者（深圳市中贝科技有限公司）必须全篇一致。

## 与播放器工程的差异

播放器只有 privacy/terms 两份，线上由统一认证服务托管；家康档按华为健康类应用审核口径拆成四份（协议、隐私、个人信息清单、第三方清单），且必须以 rawfile 为准 —— AGC 审核会逐项对照实现检查。

## 自检

```bash
# 字数与格式
python3 - <<'PY'
import re, glob
for p in sorted(glob.glob('entry/src/main/resources/rawfile/legal/*.md')):
    s = open(p, encoding='utf-8').read()
    print(p, '汉字', len(re.findall(r'[\u4e00-\u9fff]', s)), '行数', s.count('\n') + 1)
PY
```

- 四篇都应在 1500–3000 字之间；
- 搜索「诊断 / 治疗 / 处方 / 用药建议 / 疑似」确认只出现在免责声明或否定语境；
- 全文搜索版本号 `1.0.0`、`1000000`、备案号、邮箱，确认无旧值残留。
