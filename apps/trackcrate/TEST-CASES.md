# TrackCrate — TEST-CASES（按 PLAN 推导的可判定验收用例）

| 用例号 | 来源 | 平台 | 自动化验证内容与精确判定条件 |
|---|---|---|---|
| `TC-EXT-01` | PLAN §3.2 | iOS + Android | 真三格式提取回读验证：输入真实合成带正弦波音轨的本地 `.mp4`/`.mov` 视频，分别提取为 `M4A`（直通/AAC）、`WAV`（RIFF/WAVE 16-bit PCM 头完整）与 `MP3`（有效 ID3v2 / `0xFF 0xFB` MPEG-1 Layer III 帧头且可被系统原生音频解码器读出非空波形与准确时长误差 ≤0.5s），确认非全零静音（RMS > 0.01）。 |
| `TC-PAS-01` | PLAN §3.2 | iOS + Android | AAC 直通无损判定：当源视频音轨为 AAC 且用户选 `M4A · Direct Copy` 时，引擎精确走 Pass-Through 路径（标记 `passthrough == true`）且输出音频时长与源音轨一致，原视频文件 SHA-256 零修改。 |
| `TC-BAT-01` | PLAN §3.3/3.4 | iOS + Android | 批量串行队列、损坏容错与 ZIP 导出：创建含 12 个视频任务（其中第 4 条故意损坏）的队列，逐条串行提取并持久化；验证 11 条成功、第 4 条标记 `FAILED` 且不中断其余任务；修复第 4 条后 `Retry Failed` 全部就绪；导出自定义前缀 `clip-001.mp3`~`clip-012.mp3` ZIP 并解压逐文件校验魔数与字节完整性。 |
| `TC-MTR-01` | PLAN §3.3 | iOS + Android | 多音轨解析与体积预估：验证 `BitratePayloadMeter` 按真实比特率与时长精确计算预计 MP3/M4A/WAV 输出体积（误差 ≤10%）及节省体积百分比。 |
| `TC-IAP-01` | PLAN §3.6 | iOS + Android | 3 次免费提取额度与买断门禁：前 3 次完整提取免费放行；第 4 次触发 Paywall（绝不直接拉起付款）；StoreKit 2（`.storekit`）与 BillingManager 完整覆盖 Purchased / Pending / Restore 状态机。 |
| `TC-SHR-01` | PLAN §3.5 | iOS + Android | 1080×1350 分享卡验证：默认 `hideFilenames == true`，输出 PNG 精确 `1080×1350` 像素、非空白。 |
| `TC-L10N-01` | PLAN §3.7 | iOS + Android | 10 语言（`en/zh-Hant/zh-Hans/ja/ko/de/fr/es/pt-BR/it`）全部 Key 100% 对齐非空；静态 `PlusJakartaSans-SemiBold.ttf` 真字形加载；iOS 9/9 + Android 11/11（含德语 2.0× 大字）真模拟器截屏完整跑出并逐张目视过关。 |
| `TC-REV-01` | PLAN §3.8 | iOS + Android | 好评时机门禁：启动 <5 分钟、距上次弹窗 <30 天、或当前处于错误/导出中/付费墙状态一律不触发；Android 绝无前置筛选卡片。 |
| `TC-ISO-01` | 隔离红线 | iOS + Android | 隐私政策锁定 `https://bigpump.cc/privacy/`，包名 `com.qunsheng.trackcrate`，iOS 纯 iPhone `UIDeviceFamily=[1]`，Android 源清单仅 `BILLING` 且零网络 API，全仓零旧账号痕迹、零下载器/DRM 绕过代码。 |
