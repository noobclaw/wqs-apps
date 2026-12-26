# Billstead — ACCEPTANCE（验收出口标准）

## 阶段出口门禁（缺一不可）
- [x] **G2 设计拍板（铁律五 & V10）**：Codex 独立产出 V3 3D PBR 工业雕塑图标三方案与 4 屏高保真 UI 稿，Gemini 高分严审通过并定稿 **`V3 Option A`（Ledger Monolith · `apps/billstead/design/icon-v3-a.png`）+ Swiss Editorial 4 屏 UI**（2026-12-25）。
- [x] **G3/G4 双端开发与单测**：iOS SwiftUI（Run `51881075990`，21/21 PASS，0 编译错误，10 语 125+1 全齐）与 Android Kotlin/Compose（Run `51883641056`，15/15 JVM/Robolectric + 2/2 API 35 模拟器真机测试 PASS，0 Lint 错误，AAB/APK 出包通过，10 语 109/109 全齐），报告已归档至 `qa/TC-RESULT-ios-51881075990.md` 与 `qa/TC-RESULT-android-51883641056.md`（2026-12-26）。
- [x] **G5 独立基线审计**：基线 Diff 100% 在白名单内、全仓防关联扫描 0 命中（零 `256btc.com`/`com.lauraco`/`com.noobclaw`/`laura`）、iOS 纯 iPhone 竖屏 `UIDeviceFamily=[1]` 实测通过、Android 源清单零危险权限且零联网 API 调用（2026-12-26）。
- [x] **G6/G6b 模拟器实跑与美观复查**：GitHub Actions 双端绿灯，Gemini 已逐张高分辨率亲眼审过 iOS 9/9（en 浅/深/编辑+PDF/付费页/设置/分享卡 + zh-Hant/ja/de）与 Android 实跑截屏（含 2.0×德语无障碍大字），UIUX 评分 ≥90 且 0 否决项（2026-12-26）。
- [ ] **G8e 独立功能全测（铁律 14）**：独立子代理补跑 en + zh 端到端完整操作校验并核对所有输出产物。
- [ ] **G8a/G8b 提审前八面审计 & 14 语 ASO**：替换 `AppConfig.privacyPolicyURL` 占位符为 `AppleID-2` 独立 HTTP 200 域名，ASC 建项（`primaryLocale == "en-US"`、175 国销售范围、`$19.99` IAP `com.qunsheng.billstead.pro_unlock`、6 项完整英文 Review Notes、Build `iconAssetToken` 逐像素校验）后提审。
