# TurnIndex — ACCEPTANCE（验收出口门禁）

- [x] **G2 设计定稿（铁律五 & V10）**：Codex 独立渲染 3 套 CNC 3D 雕塑图标 + 圆角实景对比板 + 4 屏高保真 Broadcast Console UI 稿，Gemini 高分严审通过并拍板锁定 **`Option A`（Rotary Broadcast Index Dial · `apps/turnindex/design/icon-option-a.png`）+ 4 屏 Broadcast Console UI**（2026-12-26）。
- [ ] **G3/G4 双端开发与自动化单测**：iOS SwiftUI + Android Kotlin/Compose 严格按定稿实现，零编译/Lint 报错，全部 `TC-*`（WAV 分块转写、说话人批改名、专词词表、真实 `.docx`/`.zip` 导出回读、20 分钟免费额度、1080×1350 分享卡、StoreKit 2/Billing、10 语全覆盖）全部 PASS。
- [ ] **G5 独立基线审计**：Diff 100% 在白名单内，零旧账号关联标识，隐私页锁定 `https://bigpump.cc/privacy/`，iOS `UIDeviceFamily=[1]`，Android 源清单仅 `BILLING` 且零联网 API。
- [ ] **G6/G6b 真模拟器实跑与美观复查**：双端 GitHub Actions CI 全绿，Gemini 亲眼审完 iOS 与 Android（含德语 2.0× 大字）全部真实模拟器截屏，UIUX ≥ 85 且 0 否决项。
- [ ] **G8a/G8b ASC 上架准备**：ASC 建项（`primaryLocale=en-US`、175 国、`$19.99` IAP、14 语 Title-First ASO、6 项英文 Notes、App Privacy、5+1 张 6.7" 截图、TestFlight Build 实包图标目视核对）。
