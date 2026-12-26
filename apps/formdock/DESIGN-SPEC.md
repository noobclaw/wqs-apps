# FormDock — DESIGN-SPEC（铁律五 & V10 · Codex 独立出图，Gemini 严审）

> **强制铁律（2026-12-25 升级版）**：
> 1. 严禁 Gemini 自己画图；Logo（3 套 3D PBR 雕塑方案 + 圆角实景对比板）与 4 屏高保真 UI 稿一律交由本地 Codex（`gpt-6.3-astra` `high`）独立生成；
> 2. **V10 一票否决禁画红线（适用所有 App）**：**严禁任何「文字横杠」、严禁任何「普通纸片/折角文档/便笺剪贴画图标」、严禁任何「纯色矢量扁平图/线条简笔画」、严禁双框（Double-Squircle）、严禁文字/字母/数字**！必须使用原生多线程 3D PBR 光线步进渲染（4×4 SSAA + CNC 锐利微倒角 + 棚拍柔光带 + ACES 电影色调映射）产出工业级雕塑质感。

---

## 一、Art Direction 与色相锁定（与 Billstead 194° 彻底错开 142°！）

- **原型（Archetype）**：**Blueprint（精密签审蓝图工作台）**（与 Billstead `Editorial` 彻底不同）
- **核心色相**：**精工钢笔黄铜琥珀 Drafting Brass（`52°`）** + **建筑石墨墨色 Graphite Slate**（命中 `03-UIUX.md` 空档 `50–65°` / 石墨中性，距 Billstead `194°` 错开 `142°`！）
- **强调色面积**：严格 `≤ 10%`

### 色彩 Token（浅色 + 深色各一套，严禁纯 `#000000`）
| Token | 浅色 Light（瑞士工程绘图纸） | 深色 Dark（精密暗台石墨） | 用途 |
|---|---|---|---|
| `bgCanvas` | `#F8F7F4` | `#121417` | 底层画布（温润工程纸 / 深石墨灰） |
| `surfacePrimary` | `#FFFFFF` | `#1B1F25` | 卡片、表单工作台、工具面板 |
| `surfaceSubtle` | `#EFECE5` | `#242A32` | 蓝图槽底、胶囊未选态、画布衬底 |
| `inkPrimary` | `#171A1F` | `#F3F4F6` | 主文字、文档标题、字段文本（对比度 ≥13:1） |
| `inkSecondary` | `#5E6570` | `#9CA3AF` | 页码、时间戳、辅助说明（对比度 ≥4.8:1） |
| `borderHairline` | `#DFDCD4` | `#2E3540` | 1px 精密蓝图标尺细线 |
| `accentBrass` | `#9A6B10` | `#E3AF3C` | 主操作按钮、当前签署页高亮、品牌强调（`52°`） |
| `signalSigned` | `#1D6F42` | `#34D399` | 已签署/校验通过（Verified） |
| `signalBlank` | `#B45309` | `#FBBF24` | 待签/空白页提醒（Needs Sign） |
| `signalCertWarn` | `#B91C1C` | `#F87171` | 已有数字证书签名告警（Cert Warning） |

### 字体与排版 Token（100% 独立于 Billstead）
- **展示字（OFL）**：**`Bricolage Grotesque`（SemiBold）**（现代精密几何-人文展示字，与 Billstead `Source Serif 4` 彻底区分，不在禁用清单内；CJK 环境自动回退系统黑体/圆体）
- **正文字体**：iOS `SF Pro` / Android `Roboto`
- **页码/字段计数**：强制等宽数字（`monospacedDigit()` / `tnum`）
- **3 个圆角 Token**：`2pt`（精密字段框/页码标尺微标）、`8pt`（按钮/输入框/文档行）、`14pt`（Sheet/画布预览框）— 与 Billstead `4/10/16pt` 错开！
- **V9 首屏自绘图形**：**Document Inspection Bar（逐页签审蓝图槽）**——将活跃合同的每一页渲染为精密等比例分段刻度格（已签满黄铜实色、有文本深石墨色、空白待签琥珀斜纹/浅槽），下方标注 `3/4 pages filled · 1 signature needed`，点击任一刻度格直跳该页！

---

## 二、App Icon V10 工业雕塑规格（3 套 CNC 3D PBR 方案，零纸片零横杠零扁平）

全部由 Codex 用多线程 Objective-C++ 3D PBR 光线步进渲染器（4×4 SSAA + CNC 锐利微倒角 `r=0.014–0.022` + 棚拍宽柔光带 + ACES 电影色调映射）生成 `1024×1024` 透明通道关闭的 sRGB PNG + `1800×960` iOS 实景对比板 `icon-comparison.png`（含浅/深壁纸 60px 缩略图）：

1. **`icon-option-a.png` — 「Precision Brass Nib & Obsidian Collar（精工钢笔黄铜尖与黑曜石环）」**：
   - 全出血深石墨阳极金属棚拍底（`#11151B` → `#1F2630`，极细拉丝纹理，无内框）。
   - 主体（占画布 64%）：一枚 **CNC 精密车削的 3D 拉丝香槟黄铜钢笔尖雕塑**（斜向 45° 朝向右上方或正立轴对称：两翼锐利倒角斜面、中央细长镂空导墨缝与圆孔通气孔、深邃内部 AO 阴影），底部嵌于一圈厚重哑光黑曜石阳极金属笔环之中，笔环边缘泛起清冷银白柔光带。**零纸片、零横杠、一眼高端签审工业工具！**
2. **`icon-option-b.png` — 「Octagonal Brass Signet & Smoked Glass Core（八角精工黄铜印玺与烟熏光学玻璃）」**：
   - 全出血温润瑞士工程象牙瓷亮底（`#F6F4EE` → `#E5E0D4`，Things 3 / Apple Keynote 亮底高定级，无内框）。
   - 主体（占画布 64%）：一枚坐落在亮瓷面上的 **CNC 精密八角拉丝黄铜签章底座**，带锐利阶梯外倒角与柔和投影；内嵌厚实深石墨光学烟熏玻璃圆镜，镜心浮雕一枚极简双翼几何 V 型笔锋金属印记。
3. **`icon-option-c.png` — 「Titanium Drafting Caliper & Amber Glass Nib（钛金属精密卡尺与琥珀液态玻璃锋）」**：
   - 全出血深青铜石墨棚拍底（`#181512` → `#2B251E`，无内框）。
   - 主体（占画布 64%）：两片精准咬合的 **CNC 哑光钛金属建筑几何卡翼** 托起中心一枚 **半透明琥珀黄铜液态光学玻璃棱镜尖**（真实内部折射光晕 + 锐利边缘高光），兼具精密填表定位与签审权威感。

---

## 三、核心 4 屏高保真 UI 视觉稿规格（iPhone 竖屏 `390×844` @2x + `ui-overview.png`）

1. **`ui-01-dock-light.png`（首屏签审台 · 浅色）**：
   - 顶栏克制：左侧 `FormDock`（Bricolage Grotesque）+ 右侧明显 `Share`（`square.and.arrow.up`）与 `Settings`（`gearshape`）；
   - 顶部活跃文档卡含自绘 **Document Inspection Bar**（例如 `Lease_Agreement_2026.pdf · 3/4 pages filled · Page 4 needs signature` + 4 格蓝图刻度槽 + 1 键 `Continue Signing`）；
   - 筛选胶囊（`All 4` / `Needs Sign 2` / `Signed 2`）+ 精工细线文档列表（含页数、字段数、证书告警微标）；
   - 底部拇指区主按钮 **`+ Import PDF`**（精工黄铜 `#9A6B10` 主键）+ **`Field Vault`** 次键。
2. **`ui-02-canvas-sign.png`（多页蓝图填表与签字工作台）**：
   - 顶栏文档锁头（`Lease_Agreement_2026.pdf · P.4/4` 防签错文件）+ `Check & Export`；
   - 紧接紧凑横向 **Page Inspection Strip**（4 页缩略刻度格，当前页黄铜高亮）；
   - 中央真实 PDF 表单页画布：已放置的文本字段（带 2pt 蓝图精准定位边框）、勾选框、手写签名框与 `Apply to All Pages` 快捷悬浮胶囊；
   - 底部精密工具栏：`Vault`（一键复用姓名/地址/公司）· `Sign` · `Text` · `Check` · `Date`。
3. **`ui-03-paywall.png`（永久买断付费页 · 铁律 4 & 19）**：
   - `2/2 Free watermark-free PDFs used · Pay Once. Own Forever.`；
   - 4 条直击差评权益（Unlimited Flattened PDF Exports / Reusable Field Vault & Multi-Signatures / 1-Tap Multi-Page Stamp / 100% Offline, Original PDFs Untouched）；
   - 动态商店价格槽（示例 `$14.99 One-Time`）+ 主按钮 `Unlock FormDock Forever` + 承诺小字（完整无裁切）+ `Restore Purchases` + `Privacy Policy`（`bigpump.cc`）。
4. **`ui-04-dock-dark.png`（首屏签审台 · 深色模式）**：深石墨 `#121417` + 亮黄铜 `#E3AF3C` 高对比验证。
