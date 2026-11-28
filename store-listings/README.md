# store-listings：应用市场文案与截图计划

本目录是「可直接复制粘贴到 AGC」的纯文本文案，以及截图/素材的拍摄计划。人读版说明与审核备注在 [`../docs/store-listing.md`](../docs/store-listing.md)。

| 文件 | 用途 | 限制 |
|---|---|---|
| `short-description.txt` | 商店列表页一句话简介 | ≤ 80 字 |
| `full-description.txt` | 详情页完整介绍 | AGC 通常 ≤ 8000 字，本项目控制在 1200 字内 |
| `keywords.txt` | 搜索关键词（一行一个） | AGC 关键词 ≤ 100 字，按逗号拼接后核对 |
| `category.txt` | 分类与分级 | 运动健康 / 3+ |
| `release-notes.txt` | 当前版本更新说明 | ≤ 500 字，与 `whatsnew/1.0.0.txt` 一致 |
| `screenshot-plan.md` | 6 张截图的页面、文案、需构造数据 | 真机 1080×1920 或 1440×2560 |

## 使用顺序

1. 按 `screenshot-plan.md` 在真机准备演示数据并截图，存到 `store-screenshots/`（本地保留，不提交；`.gitignore` 已忽略）；
2. 图标用 `store-assets/app-icon-1024.png`（lead 已生成）；
3. 把 `short-description.txt`、`full-description.txt`、`keywords.txt`、`category.txt` 粘贴到 AGC；
4. 隐私政策 URL 用 `docs/store-listing.md` 里的占位地址，上线前由运营替换为真实地址；
5. 上传 .app 后，把 `release-notes.txt` 填入版本更新说明，并核对 AGC 自动抓取的隐私标签。

## 合规红线（改文案前必读）

- 不出现「诊断、治疗、处方、用药建议、疑似某病、医学建议」等措辞；
- 指标异常只能写「与报告原文参考区间不一致」，不得说「提示糖尿病风险」之类；
- 不宣称「手表确认、实况窗、PDF 导出、家庭共享同步、健康数据自动读取」等 V1.0 未接入能力；
- 不写「免费问诊、在线医生、健康咨询」等医疗服务；
- 不出现「永久免费」与具体价格冲突的表述；价格以应用内购买页为准；
- 截图不出现真实姓名、真实就诊信息、手机号与通知横幅。
