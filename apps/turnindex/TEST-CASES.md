# TurnIndex — TEST-CASES（按 PLAN 推导的可判定验收用例）

| 用例号 | 来源 | 平台 | 自动化验证内容与精确判定条件 |
|---|---|---|---|
| `TC-TRN-01` | PLAN §3.2 | iOS + Android | 真实 PCM WAV 音频分块 VAD 切分：生成含 3 段清晰人声波峰与静音间隔的真实 WAV 文件，运行端侧分块引擎，验证生成 ≥3 段带单调递增 `startMs < endMs` 时间戳的段落，且分块状态持久化后中断重启可无缝续转不丢已完成段。 |
| `TC-SPK-01` | PLAN §1 C-02 | iOS + Android | 说话人一键批量改名与合并：将 `Speaker 1` 改名为 `Dr. Sarah Lin`，验证该项目所有关联段落 100% 原子同步更新且磁盘重新读取一致；将 `Speaker 3` 合并进 `Speaker 2`，验证段落归属与 `SpeakerTimelineBar` 发言时长占比总和精确为 `100%`（±0.2%）。 |
| `TC-GLS-01` | PLAN §1 C-05 | iOS + Android | 专有名词词表替换与撤销：添加规则 `kubernets -> Kubernetes`，应用后验证目标段落精确替换、支持一键撤销恢复原文、且原音频文件 SHA-256 零修改。 |
| `TC-EXP-01` | PLAN §1 C-01/C-03/C-04 | iOS + Android | 全格式开放导出真实回读验证：分别导出 `.txt`、`.md`、`.docx`（解压 ZIP 验证存在 `[Content_Types].xml`、`_rels/.rels`、`word/document.xml` 且包含真实说话人名与段落正文）以及全库批量 `AllProjects.zip`（解压验证包含全部项目 JSON 与逐字稿且字节完整）。 |
| `TC-IAP-01` | PLAN §3.7 | iOS + Android | 20 分钟免费额度与买断门禁：累计导入/转写 ≤1200 秒免费放行且开放全格式导出；超过 1200 秒新项目触发 Paywall（不直接拉起付款）；已完成项目即使超额仍永远允许导出；StoreKit 2（`.storekit`）与 BillingManager 完整覆盖 Purchased / Pending / Restore 状态机。 |
| `TC-SHR-01` | PLAN §3.6 | iOS + Android | 1080×1350 分享卡验证：默认 `anonymize == true`（隐藏真实文件名与人名），输出 PNG 精确 `1080×1350` 像素、非空白。 |
| `TC-L10N-01` | PLAN §3.8 | iOS + Android | 10 语言（`en/zh-Hant/zh-Hans/ja/ko/de/fr/es/pt-BR/it`）全部 Key 100% 对齐非空；静态 `SpaceGrotesk-SemiBold.ttf` 真字形加载；iOS 9/9 + Android 11/11（含德语 2.0× 大字）真模拟器截屏完整跑出并逐张目视过关。 |
| `TC-REV-01` | PLAN §3.9 | iOS + Android | 好评时机门禁：启动 <5 分钟、距上次弹窗 <30 天、或当前处于错误/导出中/付费墙状态一律不触发；Android 绝无前置筛选卡片。 |
| `TC-ISO-01` | 隔离红线 | iOS + Android | 隐私政策锁定 `https://bigpump.cc/privacy/`，包名 `com.qunsheng.turnindex`，iOS 纯 iPhone `UIDeviceFamily=[1]`，Android 源清单仅 `BILLING` 且零网络 API，全仓零旧账号痕迹。 |
