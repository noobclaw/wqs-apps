# LotMatte — DESIGN-SPEC（视觉与图标设计简报 · G2）

> 严格遵守 `03-UIUX.md` 及 **V10 App 图标绝对禁画铁律**（0 文字横杠、0 纸片/文档剪贴画、0 纯色扁平矢量图）。所有图标与 4 屏高保真视觉稿由本地 Codex（`gpt-6.3-astra` `high`）独立渲染，Gemini 逐张高分辨率严格审计拍板。

## 1. Art Direction 决策表（5 项全填，与 `#26 Billstead` / `#27 FormDock` 完全隔离）

| 维度 | `#26 Billstead`（已锁定） | `#27 FormDock`（已锁定） | **`#28 LotMatte`（本款锁定）** |
|---|---|---|---|
| **视觉原型** | Editorial 瑞士编辑部 | Blueprint 工程制图 | **Darkroom 摄影暗房切割垫灯台** |
| **主色相（±20° 错开）** | `194°` Petrol Teal | `52°` Drafting Brass | **`148°` Studio Cutting-Mat Viridian（暗房切割垫翠绿）** |
| **展示字体（OFL）** | `SourceSerif4-Semibold` | `BricolageGrotesque-SemiBold` | **`Sora-SemiBold`（几何影棚展示无衬线，等宽数字 `tnum`）** |
| **3 级圆角 Token** | `4 / 12 / 20 pt` | `2 / 8 / 14 pt` | **`6 / 14 / 24 pt`** |
| **V9 自绘实数图形** | 应收账款构成条 | 带标尺刻度文档检视条 | **`MatteCoverageStrip` 实时透明通道覆盖率 + 黑白棋盘格灯台验边轨** |

### 色彩 Token（浅色 + 深色双套精调，强调色面积 ≤10%，正文对比度 ≥4.5:1）
- **Light（Studio Daylight Table）**：
  - `bgCanvas`: `#F4F4F0`（暖白影棚灯台纸底，绝非纯白刺眼）
  - `bgSurface`: `#FFFFFF`（卡面与灯台托盘）
  - `bgSubtle`: `#E9EAE3`（网格槽与未选背景）
  - `inkPrimary`: `#141816`（深墨石墨正文）
  - `inkSecondary`: `#525C57`（说明文字，对比度 ≥6.2:1）
  - `accentViridian`: `#127A4E`（`148°` 暗房切割垫翠绿，主操作按钮与选中态）
  - `borderHairline`: `#D7DBD5`
- **Dark（Darkroom Proofing Table，严禁纯 `#000`）**：
  - `bgCanvas`: `#131615`（深炭绿灰暗房台面）
  - `bgSurface`: `#1C211F`（卡面）
  - `bgSubtle`: `#262D2A`
  - `inkPrimary`: `#F1F4F2`
  - `inkSecondary`: `#9EAAA4`
  - `accentViridian`: `#3AD18F`（高对比翠绿高亮）
  - `borderHairline`: `#313A36`

### 密度与动效 Token
- 间距基准：`4 / 8 / 12 / 16 / 24 pt`，行高 `1.45`，触控目标 `≥44 pt`。
- 动效：`press 120ms`（按压 scale `0.97`）、`small 180ms`、`medium 280ms`、`sheet 380ms`，曲线 `(0.23,1,0.32,1)` / `(0.77,0,0.175,1)` / `(0.32,0.72,0,1)`；尊重 Reduce Motion。

## 2. V10 App 图标雕塑规格（Codex 生成 3 套 1024×1024 3D PBR 方案 + 圆角对比板）
- **绝对禁画红线**：严禁文字横杠、严禁纸片/相框折角剪贴画、严禁纯色扁平矢量图、严禁廉价发光魔棒/剪刀线条、严禁文字数字、严禁内嵌双圆角方框（iOS 系统自动裁切圆角，画布必须满幅铺底）。
- **物理材质与光影目标**（对标 Apple Design Award / Leica / Teenage Engineering 精工工业美学，主体占画布 58%–66%，紧致 CNC 倒角、棚拍柔和镜面高光、真实接触 AO 投影）：
  - **Option A — Machined Optical Aperture & Matte Jewel（精工光学光圈与磨砂晶体）**：深邃哑光阳极氧化石墨底板上，6 片相互咬合的 CNC 拉丝深钛合金光圈叶片（边缘带一圈极克制的翠绿阳极氧化倒角 `148°`），中央托起一块悬浮磨砂光学玻璃圆晶，折射细腻柔和的影棚光线。
  - **Option B — Precision Cutout Loupe & Calibrated Ring（暗房放大检视镜与校准环）**：哑光浅陶瓷/浅银灰暗房灯台底面上，一只立体精雕深炭黑阳极氧化金属光学放大镜筒，镜片内部呈现极其克制的立体半透明翠绿光晕折射与精密微距刻度滚花边缘。
  - **Option C — Layered Studio Matte Monolith（悬浮分层抠图光雕块）**：深墨绿灰阳极氧化金属底板上，三层精密错位悬浮的圆角物理材质薄块（底层深炭金属、中层半透明磨砂光学玻璃、顶层精致陶瓷白与翠绿精密金属定位销），一眼传达「主体与背景清晰分层抠离」的纯粹工业雕塑感。

## 3. 4 屏高保真 UI 视觉稿规格（390×844 @3x）
1. **Screen 1 — Light-Table Studio Workbench（首页 · 浅色）**：
   - 顶栏克制：左侧 `LotMatte`（`Sora-SemiBold`）+ 右侧直达 `Share` 按钮与 `Settings` 齿轮。
   - 核心区：**实时交互灯台画布**（展示精修后的立体商品主体 + 真实棋盘格透明通道），底部紧贴 **4 键背景验边胶囊**（`Alpha` / `White` / `Dark` / `Warm`）与 V9 **`MatteCoverageStrip`**（真实主体占比 `%`、分辨率、De-Halo 已净化标识）。
   - 下半部拇指区：横向商品批处理缩略图队列（含状态徽章）+ 统一输出参数胶囊（`1:1`、`80%`、`PNG`）+ 双主按钮（`Add Photos` + `Export Batch`）。
2. **Screen 2 — Edge Refine & Batch Queue（边缘精修 / 队列页 · 深色 Darkroom 模式）**：
   - 展示深色暗房验边模式下的商品蒙版叠加预览、底部拇指区 `Keep / Erase` 笔刷切换、笔刷半径与 `De-Halo` 净化开关、`Undo` 与 `Apply to Batch`。
3. **Screen 3 — Pro Unlock Paywall（付费墙 · 完整无裁切）**：
   - 顶部简洁价值标题 + 3 项核心买断权益（无限批量队列、批量 ZIP 与 SKU 命名、边缘精修与去黑边）+ 动态价格槽（`$14.99 One-Time`）+ 主按钮 `Unlock LotMatte Forever` + 承诺小字 + `Restore Purchases` + `Privacy Policy`（`bigpump.cc`）。
4. **Screen 4 — Settings & 1080×1350 Share Card**：
   - Settings 首屏不滚动直见：Pro 状态卡 → **第 1 行 `Language`** → **第 2 行 `Privacy Policy`** → `Rate LotMatte` → `Contact Support`。
   - 1080×1350 分享卡预览：Before / After 透明棋盘格对比 + `Hide Filenames` 默认 ON + `Made with LotMatte`。
