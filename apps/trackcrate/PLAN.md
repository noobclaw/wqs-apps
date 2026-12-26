# TrackCrate — PLAN（G2 产品与架构定稿）

> **编号**：`#30` · **节点**：`Mac-2` · **账号**：`AppleID-2`（`qunsheng wang` / `32LC7XDUPD`）+ `GP-公司`
> **Bundle ID / Application ID**：`com.qunsheng.trackcrate` · **IAP**：`com.qunsheng.trackcrate.pro_unlock`（`$9.99` 一次性永久买断）
> **ASC 英文标题**：`Video to MP3: TrackCrate`（24 chars）· **Subtitle**：`Extract Audio from Video`（24 chars）
> **隐私政策 URL**：`https://bigpump.cc/privacy/` · **支持邮箱**：`lineascription@gmail.com`

---

## 1. 立项与竞品差评回指（铁律 15 · Round 9–11 实扒竞品评价）

精准承接 2026-12-23 `CapCut` 音频提取功能锁进 Pro 引发的 87% 低星逃离潮，并直击 `MP3 Converter -Audio Extractor`（49,173 评 / 30.8% 低星）的广告与订阅投诉：

| 痛点号 | 竞品原话证据 | TrackCrate 纯离线反杀方案 |
|---|---|---|
| `C-01` | CapCut 2★ (2026-12-23): *"We can't even extract audios anymore. That's ridiculous."* | **首屏即本地视频批量音轨提取队列**，支持从相册/文件批量导入本地 MP4/MOV/M4V，一键提取为 `MP3` / `M4A` / `WAV`。 |
| `C-02` | CapCut 3★ (2026-12-23): *"I had to switch software now so I can continue making edits because the extract audio feature is now CapCut Pro."* | 免费使用自己视频完成 **3 次完整高清音轨提取**（零水印、零限时长），之后仅 **`$9.99` 一次性永久买断**，彻底告别月费。 |
| `C-03` | MP3 Converter 3★ (2026-11-06): *"ADS RUIN THE APP..."* | **100% 零广告、零开屏弹窗、零追踪 SDK、100% 端侧离线运行**。 |
| `C-04` | MP3 Converter 1★ (2025-07-09): *"oh its only 9 bucks a year! Everything needs money now!"* | 无年费、无积分、无订阅，单一 `$9.99` 买断终身离线使用。 |

---

## 2. 防 4.3 与合规边界（绝不越界清单）

- **明确定位**：仅处理用户本机相册与本地文件里的视频文件，专注于**批量音轨提取、多音轨选择、格式转换（MP3/M4A/WAV）与导出完整性核验**。
- **严禁触碰**：严禁包含 YouTube/网页视频下载器、流媒体抓取或 DRM 绕过；不做人声降噪（避开他号工具）、不做音乐变速 A/B 循环练习器、不做会议语音转文字（避开同号 `#29 TurnIndex`）。

---

## 3. 核心功能架构（100% 端侧离线）

1. **首屏即提音工作台（冷启动 0 点击可用）**：内置 3 条真实可解码的微型本地 MP4/MOV 演示视频（含真实音轨、不同音频参数与时长），冷启动自动检测每条视频的音轨信息（编码格式、采样率、声道、时长、原视频体积），用户 0 点击即可试听预览并体验批量提取。
2. **真三格式音轨提取引擎（`MP3` / `M4A` / `WAV`）**：
   - **`M4A (AAC / Pass-Through)`**：源音轨为 AAC 且未修改比特率/采样率时启用 **Direct Pass-Through 直通无损复制**（0 重编码画质/音质零损、极速导出）；否则走原生 `AVAssetWriter`（iOS）/`MediaCodec+MediaMuxer`（Android）高效转码。
   - **`WAV (16-bit PCM)`**：原生解码为标准 RIFF/WAVE 16-bit 线性 PCM，带精确头部与字节校验。
   - **`MP3 (MPEG-1 Layer III)`**：端侧纯本地编码输出真实有效、可被系统原生播放器直接解码播放的 `.mp3` 文件（含标准 ID3v2 标签 + 合法 MPEG-1 Layer III 帧头 `0xFF 0xFB` 与精确时长，可选 `128 / 192 / 320 kbps`，零外部网络与零 GPL 污染，使用纯自研/MIT 许可编码逻辑）。
3. **多音轨选择、体积预估与完整性校验**：
   - 解析视频全部音轨（单轨/多轨），允许为每项指定要提取的音轨索引。
   - 顶部自绘 **`BitratePayloadMeter`** 实时对比「源视频总体积 vs 预计提取音频体积与节省比例」+ 提取后真实音频峰值波形条。
   - 每项导出后自动运行**输出完整性校验**（校验文件头 Magic Bytes、解码时长误差 ≤ 0.5s、非全零静音 RMS 检查），异常单条标红不中断整批并支持 `Retry Failed`。
4. **串行防 OOM 批队列 + 批量命名与 ZIP 导出**：逐条流式提取并原子持久化队列；支持自定义前缀批量命名（如 `track-001.mp3`）并打包单个 `.zip` 或单条直接分享/保存到「文件」。
5. **1080×1350 提音成果分享卡（铁律 10）**：首屏显眼分享按钮，展示提取格式、节省空间比例、峰值波形与 `Made with TrackCrate` 标识，**默认隐藏源视频文件名**（可开关）。
6. **变现与付费墙（铁律 4 & 19）**：免费用自有视频完成 **3 次完整提取**（无水印无广告）；第 4 次提取（或点设置 Pro 卡片）弹出付费墙，展示商店实时价格（`$9.99` 一次性买断）、解锁与恢复购买。
7. **10 语言 + 设置页规范（铁律 7）**：`en`（主语言）+ `zh-Hant` / `zh-Hans` / `ja` / `ko` / `de` / `fr` / `es` / `pt-BR` / `it`；设置页 Pro 卡片下第 1 行「语言」（App 内即时切换）、第 2 行「隐私政策」（`https://bigpump.cc/privacy/`）、第 3 行「评分」、第 4 行「联系支持」（`lineascription@gmail.com`）。
8. **好评引导（铁律 13）**：完成完整批量提取导出后，满足 ≥5 分钟启动 & ≥30 天冷却 & 无报错时触发：iOS 两步确认卡片调 `requestReview`；Android 直调 Play In-App Review API。
9. **权限与安全红线（铁律 8 & 9）**：纯 iPhone 竖屏（`TARGETED_DEVICE_FAMILY=1`）；iOS 用 `PHPickerViewController` / `UIDocumentPickerViewController` 无需申请全量相册读取权限；Android 源清单仅 `com.android.vending.BILLING`，零 `INTERNET`，零联网 API。
