# Billstead — ACCEPTANCE（验收出口标准）

## 阶段出口门禁（缺一不可）
- [x] **G2 设计拍板（铁律五 & V10）**：Codex 独立产出 V3 3D PBR 工业雕塑图标三方案与 4 屏高保真 UI 稿，Gemini 高分严审通过并定稿 **`V3 Option A`（Ledger Monolith · `apps/billstead/design/icon-v3-a.png`）+ Swiss Editorial 4 屏 UI**（2026-12-25）。
- [ ] **G3/G4 双端开发与单测**：iOS SwiftUI + Android Kotlin/Compose 严格按审定稿实现，零编译警告/错误，全部 `U` 类单元测试（含 `Decimal` 金融精度、PDF 生成回读、ZIP 备份恢复、免费 3 份额度状态机、10 语 100% 覆盖）全部 PASS。
- [ ] **G5 独立基线审计**：基线 Diff 零越权、全仓 grep 零 `256btc.com`/`com.lauraco`/`com.noobclaw`/`laura` 残留、纯 iPhone 竖屏、无多余权限。
- [ ] **G6/G6b 模拟器实跑与美观复查**：GitHub Actions CI 绿灯 + iOS 模拟器 `en / zh-Hant / ja / de` 四语实跑截屏由 Gemini 亲眼 `read_file` 审过，UIUX 评分 ≥75 且 0 否决项。
- [ ] **G8e 独立功能全测（铁律 14）**：独立验证每个功能点与输出 PDF/ZIP/分享卡真实产物，en + zh 全 PASS，产出 `qa/TC-RESULT-<build>.md`。
- [ ] **G8a/G8b 提审前八面审计 & 14 语 ASO**：确认 `primaryLocale == "en-US"`、175 国（或按 DSA 状态）销售范围、独立隐私页实测 HTTP 200、6 项完整英文 Review Notes、Build 图标与定稿逐像素一致。
