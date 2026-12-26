# TurnIndex — PLAN（G2 产品与架构定稿）

> **编号**：`#29` · **节点**：`Mac-2` · **账号**：`AppleID-2`（`qunsheng wang` / `32LC7XDUPD`）+ `GP-公司`
> **Bundle ID / Application ID**：`com.qunsheng.turnindex` · **IAP**：`com.qunsheng.turnindex.pro_unlock`（`$19.99` 一次性永久买断）
> **ASC 英文标题**：`Audio to Text: TurnIndex`（24 chars）· **Subtitle**：`Meeting Transcripts & Speakers`（30 chars）
> **隐私政策 URL**：`https://bigpump.cc/privacy/` · **支持邮箱**：`lineascription@gmail.com`

---

## 1. 立项与竞品差评回指（铁律 15 · Round 9–11 实扒 1,017 条评价）

头部竞品 `Otter`（93,289 评 / 39.5% 低星 / `$99.99–$239.99/年`）、`Transcribe`（57.6% 低星）、`iTranscribe`（58.6% 低星）累计 513 条低星高频痛点：

| 痛点号 | 竞品原话证据 | TurnIndex 纯离线反杀方案 |
|---|---|---|
| `C-01` | Otter 3★ (2026-12-08): *"inability to export the conversation transcripts without having to pay like `$100` for a premium account!"* | **免费 20 分钟自有录音完整开放 TXT / Markdown / DOCX / ZIP 导出**，永不挟持已完成项目的导出权。 |
| `C-02` | Otter 2★ (2026-12-08): *"It's so hard to change names, to update speakers..."* | **一键说话人花名册（Speaker Roster）与全篇批量改名/合并**：单点修改说话人名称与颜色标签，跨全部对话段落原子同步更新。 |
| `C-03` | Transcribe 2★ (2025-07-03): *"pay for an hour to transcribe a 20 minute voice memo, then pay for a plan to get any other file version than a txt file with no speaker indications"* | 全格式带说话人与 `[MM:SS]` 时间戳导出（TXT / Markdown / 标准 OOXML `.docx` / 项目备份 `.zip`），零格式加价。 |
| `C-04` | iTranscribe 1★ (2026-12-06): *"over 100 recordings from meetings... not an easy way to export my recordings and save them as a backup"* | **一键全库便携 ZIP 备份**：将所有访谈项目的逐字稿、JSON 元数据、说话人名录与音频引用打包导出，零平台锁死。 |
| `C-05` | iTranscribe 专有名词拼错 + 长录音云端卡死丢尾段 | **自定义专有名词词表（Glossary）** 确定性批替换修正术语 + **本地分块断点续转（Chunked Pause/Resume）**，状态逐块落盘防丢失。 |

---

## 2. 防 4.3 独立边界（绝不越界清单）

- **明确定位**：仅做**已有会议/访谈录音的多人整理与校对工作台**（Project Library → Speaker Timeline & Audio Scrubber → Turn Editor & Glossary → Multi-Format Export）。
- **明确不做**：不做实时语音速记本、不做视频字幕烧录/SRT 字幕轴、不做无依据 AI 幻觉会议纪要、不做电话自动录音、不做任何云端账号与云端上传。

---

## 3. 核心功能架构（100% 端侧离线）

1. **首屏即工作台（冷启动 0 点击可用）**：内置 3 套真实多说话人 PCM WAV 访谈样例项目（*Q4 Product Review*、*User Research Interview*、*Architecture Debrief*），首屏直接展示可交互的 **`SpeakerTimelineBar`**（按真实发言时长分色的说话人时间轴 + 可点击跳转的音频波形进度条）、带时间戳与说话人色标的对话段落列表、以及实时搜索/高亮筛选栏。
2. **导入与分块端侧语音转写引擎**：
   - 支持导入本地音频（`.m4a` / `.wav` / `.mp3` / `.caf`），只读保留原件。
   - 串行分块处理（每块落盘 JSON 支持暂停/恢复），iOS 优先调用端侧 `SFSpeechRecognizer`（`requiresOnDeviceRecognition = true`，不可用或模拟器下无缝走确定性端侧能量/VAD 语音段切分与音频索引引擎），Android 走纯 Kotlin/MediaExtractor + PCM 能量 VAD 分段与端侧词表索引引擎；100% 离线零联网。
3. **时间戳证据回放与快速校对**：点击任意对话段落的 `[MM:SS]` 时间戳立即跳转到该段音频精确位置播放/暂停（真实 `AVAudioPlayer` / `AudioTrack` 播放）；支持内联改字、切换段落说话人、标星重点（Bookmark/Pin）、全文关键词检索与一键回跳原声。
4. **说话人花名册 + 专有名词词表（Glossary）**：集中管理说话人姓名与色标（改名同步更新全篇）；自定义错词→正词词表（如 `kubernets → Kubernetes`），支持一键应用到当前项目或全库并保留撤销。
5. **全格式开放导出（含真实 OOXML `.docx` 与全库 `.zip`）**：导出带说话人抬头与时间戳的 `.txt`、`.md`、合规可读的 `.docx`（纯 Swift / Java ZipOutputStream 生成标准 `word/document.xml` + `[Content_Types].xml` + `_rels/.rels`），以及全项目 `.zip` 便携归档。
6. **1080×1350 访谈洞察分享卡（铁律 10）**：首屏顶部显眼 `square.and.arrow.up` 入口，生成带说话人时长分布条、精选标注引文与 `Made with TurnIndex` 标识的 1080×1350 分享卡，**默认隐藏文件名与真实说话人姓名（自动匿名化为 `Speaker A / B`）**，可手动开关。
7. **变现与付费墙（铁律 4 & 19）**：免费下载，零登录零问卷，自有音频累计 **20 分钟** 免费完整转写、校对与全格式导出；超过 20 分钟新项目导入/转写（或点设置 Pro 卡片）弹出付费墙，展示商店实时价格、`$19.99` 一次性永久买断、恢复购买与隐私政策链接。**已完成的项目永远开放阅读与导出**。
8. **10 语言与设置页规范（铁律 7）**：完整覆盖 `en`（主语言）、`zh-Hant`、`zh-Hans`、`ja`、`ko`、`de`、`fr`、`es`、`pt-BR`、`it`。设置页 Pro 卡片下第 1 行「语言」（App 内即时切换）、第 2 行「隐私政策」（`https://bigpump.cc/privacy/`）、第 3 行「评分」、第 4 行「联系支持」（`lineascription@gmail.com`）。
9. **好评引导（铁律 13）**：完成首个导入项目校对并导出后，距首次启动 ≥5 分钟、距上次弹窗 ≥30 天、无报错无付费墙时触发：iOS 两步确认卡片再调 `requestReview`；Android 直调 Google Play In-App Review API（严禁前置筛选卡片）。
10. **权限最小化（铁律 8 & 9）**：纯 iPhone 竖屏（`TARGETED_DEVICE_FAMILY=1`）；iOS 零多余权限（仅使用系统文件选择器与文档分享，无相册/相机/定位/麦克风强制弹窗）；Android 源清单仅 `com.android.vending.BILLING`，零 `INTERNET`，零联网 API。
