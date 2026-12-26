# LotMatte — ACCEPTANCE（验收出口标准）

## 阶段出口门禁（缺一不可）
- [x] **G2 设计定稿（铁律五 & V10）**：Codex 独立渲染 3 套 CNC 3D PBR 雕塑图标（0 纸片/0 横杠/0 扁平）+ iOS 圆角实景对比板 + 4 屏高保真 Darkroom 灯台 UI 稿，Gemini 高分严审通过并拍板锁定 **`Option C`（Layered Matte Isolation Monolith · `apps/lotmatte/design/icon-option-c.png`）+ Darkroom 4 屏 UI**（2026-12-26）。
- [ ] **G3/G4 双端开发与单测**：iOS SwiftUI + Android Kotlin/Compose 严格按定稿实现，零编译错误/Lint 错误，全部 `TC-*` 测试（真透明 PNG 回读、去黑边净化、白底统一画布、串行批处理与 ZIP 导出、笔刷精修撤销、5 张免费额度、StoreKit 2/Billing、10 语对齐）全部 PASS。
- [ ] **G5 独立基线审计**：Diff 100% 在白名单内，全仓 0 命中 `256btc.com`/`com.lauraco`/`com.noobclaw`/`laura`/`github.com`/`upgeo.ai`，隐私链接锁定 `https://bigpump.cc/privacy/`，iOS 纯 iPhone `UIDeviceFamily=[1]`，Android 源清单仅 `BILLING` 且零联网 API。
- [ ] **G6/G6b 模拟器实跑与美观复查**：GitHub Actions 双端 CI 全绿，Gemini 高分辨率亲眼审完 iOS 9/9 与 Android（含 2.0× 德语大字）真模拟器截屏，UIUX ≥85 且 0 否决项。
- [ ] **G8a/G8b 提审准备**：ASC 建项（`primaryLocale = en-US`、175 国、`$14.99` IAP `com.qunsheng.lotmatte.pro_unlock`、14 语 Title-First ASO、6 项英文 Review Notes、Build 图标逐像素核对）。
