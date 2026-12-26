# FormDock — ACCEPTANCE（验收出口标准）

## 阶段出口门禁（缺一不可）
- [x] **G2 设计定稿（铁律五 & V10）**：Codex 独立渲染 3 套 CNC 3D PBR 工业雕塑图标（0 纸片/0 横杠/0 扁平）+ iOS 圆角实景对比板 + 4 屏高保真 Blueprint UI 稿，Gemini 高分严审通过并拍板锁定 **`Option A`（Precision Brass Nib & Obsidian Collar · `apps/formdock/design/icon-option-a.png`）+ Blueprint 4 屏 UI**（2026-12-26）。
- [ ] **G3/G4 双端开发与单测**：iOS SwiftUI + Android Kotlin/Compose 严格按定稿实现，零编译错误/Lint 错误，全部 `U`/`A` 测试（含多页旋转 PDF 展平回读、原件 SHA-256 零篡改、跨页复制、证书签名检测、草稿防丢、2 份免费额度、10 语 100% 对齐）全部 PASS。
- [ ] **G5 独立基线审计**：Diff 100% 在白名单内，全仓 0 命中 `256btc.com`/`com.lauraco`/`com.noobclaw`/`laura`/`github.com`，隐私链接锁定 `https://upgeo.ai/privacy/`，iOS 纯 iPhone `UIDeviceFamily=[1]`，Android 源清单零危险权限且零联网 API。
- [ ] **G6/G6b 模拟器实跑与美观复查**：GitHub Actions 双端 CI 全绿，Gemini 逐张高分辨率亲眼审完 iOS 9/9 与 Android（含 2.0× 大字）真模拟器截屏，UIUX ≥85 且 0 否决项。
- [ ] **G8a/G8b 提审准备**：实测 `https://upgeo.ai/privacy/` HTTP 200，ASC 建项（`primaryLocale = en-US`、175 国、`$14.99` IAP `com.qunsheng.formdock.pro_unlock`、14 语 Title-First ASO、6 项英文 Review Notes、Build 图标逐像素核对）。
