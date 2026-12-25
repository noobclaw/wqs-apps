# Billstead — DESIGN-SPEC（铁律五 · 交由 Codex 独立出图，Gemini 严格审计）

> **强制铁律**：
> 1. 严禁 Gemini 自己画图；以下全部 Logo（3 套备选 + iOS 圆角实景拼图）与 UI 视觉稿一律交由本地 Codex（`gpt-6.3-astra` `high`）独立生成；
> 2. 生成后由 Gemini 逐张 `read_file` 亲眼按 **Apple Design Award 现代极简工业美学**（对标 Mercury / Things 3 / Linear / Craft / Teenage Engineering）严审，只要偏丑、廉价塑料感、元素堆砌或带文字一律打回重画！

---

## 一、Art Direction 与色相锁定（100% 独立于 AppleID-1）

- **原型（Archetype）**：**Editorial（编辑排版 · 瑞士金融账本极简风）**（全矩阵 0 占用）
- **核心色相**：**深石油青 Petrol Teal（`194°`）**（色相表空档 `190–210°`，与 AppleID-1 全部产品错开 ≥20°）
- **强调色面积**：严格 `≤ 10%`（克制、高级、有财务可信感）

### 色彩 Token（浅色 + 深色各一套，严禁纯 `#000000`）
| Token | 浅色 Light（瑞士纸本风） | 深色 Dark（石板墨夜风） | 用途 |
|---|---|---|---|
| `bgCanvas` | `#F7F6F2` | `#111417` | 底层画布（温润米白 / 深岩板灰） |
| `surfacePrimary` | `#FFFFFF` | `#1A1F24` | 主文档区、编辑器、单据行 |
| `surfaceSubtle` | `#EFECE6` | `#232A31` | 次级容器、分段条底槽、输入底 |
| `inkPrimary` | `#12171D` | `#F2F4F7` | 主文字、金额数字（对比度 ≥12:1） |
| `inkSecondary` | `#5B6570` | `#94A0AD` | 副标签、日期、单据编号（对比度 ≥4.8:1） |
| `borderHairline` | `#E3DFD7` | `#2C353E` | 1px 瑞士账本细分割线 |
| `accentBrand` | `#0F5E70` | `#2FA4BD` | 主按钮、选中态、品牌强调（`194°`） |
| `signalPaid` | `#157A4B` | `#34C77B` | 已结清（Paid） |
| `signalPending` | `#B45309` | `#F59E0B` | 待收款（Sent / Unpaid） |
| `signalOverdue` | `#B91C1C` | `#F87171` | 已逾期（Overdue） |

### 字体与排版 Token
- **展示字（OFL）**：`Source Serif 4`（SemiBold，用于品牌名、PDF 抬头与金额大标题，传递经典账本公信力；CJK 环境下自动回退系统宋/黑体）
- **正文字体**：iOS `SF Pro` / Android `Roboto`（严禁 Inter / Space Grotesk / DM Sans 等禁用默认字）
- **金额数字**：**强制等宽数字**（`monospacedDigit()` / `tnum`），小数点严格竖向对齐
- **3 个圆角 Token**：`4pt`（状态微标/徽章）、`10pt`（按钮/输入框/条目）、`16pt`（Sheet/PDF 纸张预览容器）
- **基准间距**：`8pt` 网格，列表行高 `64pt`，触控目标 `≥ 44pt`

### 首屏 Signature 自绘图形（V9 强制，真实数据驱动）
- **Receivables Ledger Bar（应收资金槽）**：横向高精密瑞士账本分段条（高度 `12pt`，圆角 `4pt`，3 段无缝拼接并带 `2pt` 白色微缝分隔：`Paid` 翡翠绿 + `Pending` 琥珀金 + `Overdue` 砖红），上方左侧显示总待收金额（大号等宽数字），右侧单行紧凑图例，点击任意分段直接联动下方列表过滤！

---

## 二、App Icon 设计规格（3 套截然不同的高定备选方案）

**绝对红线（触碰任一条直接打回重画）**：
- ❌ 严禁出现任何文字、字母（如 `B`）、美元符号 `$` 或数字；
- ❌ 严禁廉价卡通对勾、粗糙计算器按键、斜飞卡片、厚重 3D 镀金或紫粉霓虹发光；
- ✅ 必须是 **单一高辨识度极简几何图形 + 克制哑光质感渐变 + 柔和自然微阴影 + 充足留白（主体占画布 56%–66%）**，缩小到 **60×60px** 依然一眼认出！

请 Codex 独立生成 **3 套不同构图** 的 `1024×1024` 高清 PNG（用无头 Chrome 高清矢量渲染确保 0 锯齿、真实光影层次），并拼成一张 **`icon-comparison.png`（iOS 圆角实景对比图：展示 180px 大图 + 60px 浅色壁纸实景 + 60px 深色壁纸实景）**：
- **方案 A — 「Precision Ledger Fold（折角单据与刻度）」**：深石油青哑光底（`#0B4654` → `#126375` 微渐变），居中一枚温润象牙白极简纸张几何体，右上角一道利落的 45° 精密折角，纸面仅有 3 条长短递进的沉稳横线 + 底部 1 条翡翠绿/青色实心结算短杠（象征清晰账本与结清）。
- **方案 B — 「Dual-Layer Receipt Monolith（双层票据切口）」**：深石板墨底（`#151B21` → `#1E2730`），居中两片微错位叠加的极简圆角票据几何层——底层为石油青 `#1B7D92`，顶层为温润象牙白 `#F8F6F0` 带底部极简半圆裁切缺口与两道精密金额对齐线（象征 Estimate → Invoice 流转）。
- **方案 C — 「Swiss Balance Pillar（瑞士结算天平/柱标）」**：温润象牙白高定哑光底（`#F6F4EE` → `#ECE8DF`，类似 Things 3 亮底高辨识路线！），居中一枚深石油青 `#0E5A6D` 建筑感圆角印章框，内部以负空间刻出极简三段式结算阶梯柱与右上角一枚柔和琥珀金圆点（象征应收余额一目了然）。

---

## 三、核心 UI 高保真视觉稿规格（4 张 iPhone 竖屏 `390×844` @2x 高清渲染）

请 Codex 同批输出以下 **4 张高保真 UI 视觉稿**（保存至 `apps/billstead/design/`，并拼成一张总览对比图 `ui-overview.png` 供 Gemini 审计与用户拍板）：
1. **`ui-01-ledger-light.png`（首屏 · 浅色）**：
   - 顶栏克制无冗余卡片堆砌：左侧 `Billstead`（Source Serif 4）+ 右侧 2 个清晰图标按钮（`Share` 分享卡 + `Settings` 齿轮）；
   - 紧接 **Receivables Ledger Bar（应收资金槽）** 显示真实感数据（如 `$4,850.00 Outstanding` + Paid/Pending/Overdue 比例槽）；
   - 紧凑横向筛选胶囊（`All 6` / `Unpaid 3` / `Overdue 1` / `Estimates 2` / `Paid 2`）；
   - 干净瑞士细线分隔单据行（每行：客户名 + 单据号/到期日 + 右侧等宽金额 + 4pt 微色标）；
   - 底部拇指区悬浮主行动栏：**`+ New Invoice`**（深石油青主按钮）+ 紧凑 **`+ Estimate`** 次按钮。
2. **`ui-02-editor-pdf.png`（单据编辑 & 实时 PDF 纸张预览）**：
   - 顶部 Estimate / Invoice / Receipt 三态分段切换 + `Preview PDF`；
   - 紧凑表单（客户、日期/到期日、行项目列表支持加项、折扣/税率、实时 `Decimal` 小计/税额/总计）；
   - 下半部可展开/切换真实 A4 纸张比例 PDF 预览（带公司抬头、表格、签名、底栏总额）+ 一键 `Export / Print / Share PDF`。
3. **`ui-03-paywall.png`（永久买断付费页 · 铁律 4 & 19）**：
   - 清晰传达“3 Free Watermark-Free Docs Used · Pay Once, Own Forever”；
   - 4 条直击差评权益（Unlimited Invoices & Estimates / Zero Subscriptions Ever / Instant PDF Print & Share / Full ZIP/CSV Ownership Backup）；
   - 动态商店价格槽（示例 `$19.99 One-Time`）+ 主按钮 `Unlock Billstead Forever` + 清晰 `Restore Purchases` + `Privacy Policy` 链接。
4. **`ui-04-ledger-dark.png`（首屏 · 深色模式）**：验证深岩板灰 `#111417` + 亮石油青 `#2FA4BD` 对比度与层次感。
