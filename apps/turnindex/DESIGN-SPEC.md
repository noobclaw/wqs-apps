# TurnIndex — DESIGN-SPEC（V10 视觉与交互设计规格）

## 1. 差异化视觉 DNA（全账号色相零撞车校验）
- **原型气质**：Editorial Broadcast Console & Transcript Ledger（广播级编辑台与访谈实录本）
- **主色相**：**`24°` Warm Broadcast Terracotta / Copper-Amber**（与同账号 `#26 Billstead 202°`、`#27 FormDock 235°`、`#28 LotMatte 148°`、`#30 TrackCrate 278°` 间距全部 > 50°！）
  - Light 模式：Canvas `#FAF7F2` · Surface `#FFFFFF` · Subtle `#F1EBE2` · Ink `#1C1714` · Muted `#695E56` · Accent `#C4511D` · Outline `#E2D9CE`
  - Dark 模式：Canvas `#171412` · Surface `#221E1B` · Subtle `#2D2723` · Ink `#F6F1EA` · Muted `#ACA197` · Accent `#F08A54` · Outline `#3B332D`
- **多说话人辅助色板**（WCAG ≥ 4.5:1）：Speaker A Terracotta `#C4511D` / `#F08A54`、Speaker B Slate Teal `#1E6F78` / `#55B8C4`、Speaker C Olive Ochre `#6E7428` / `#BAC25E`、Speaker D Deep Plum `#7D3C7A` / `#CE85CB`。
- **专属展示字体**：真实静态 OFL 字体 **`SpaceGrotesk-SemiBold.ttf`**（打包进 iOS `UIAppFonts` 与 Android `res/font/space_grotesk_semibold.ttf`，正文使用系统无衬线 + 等宽数字 `.monospacedDigit()` 时间戳）。
- **圆角阶梯**：`8 / 16 / 24pt`。
- **V9 真实数据自绘图形**：**`SpeakerTimelineBar`**（按真实发言时长分段的说话人彩色占比条 + 真实 PCM 振幅波形柱 + 当前播放游标指示线 + 总时长与总段数实时读数）。

## 2. V10 雕塑级 3D 图标规格（铁律五严格执行）
- 严禁：任何文字横杠、普通纸片/文件折角/便笺、纯色 2D 矢量扁平线稿、廉价发光霓虹、任何文字或数字。
- 必须由本地 Codex 独立渲染 3 套高定工业雕塑备选方案（1024×1024 + iOS 圆角实景对比板），对标 Teenage Engineering / Braun / Apple Design Award 实体工业材质：
  - **Option A（Rotary Broadcast Index Dial）**：深炭黑拉丝阳极氧化底盘上悬浮一枚精密 CNC 加工的赤陶铜与哑光陶瓷双层声波索引旋钮，带物理倒角刻度槽与真实棚拍柔光 AO 投影。
  - **Option B（Concentric Acoustic Baffle Rings）**：深暖曜石底座上错落悬浮三枚立体雕塑圆弧声学隔片（哑光暖白陶瓷 + 阳极赤陶铜 + 磨砂烟熏玻璃），象征多人声轨分离与索引。
  - **Option C（Stacked Tape-Reel & Pin Monolith）**：立体精雕极简磁带声轴双环雕塑（拉丝赤陶金属轴心 + 哑光白陶外壳 + 精密斜切定位销），一眼辨识会议/访谈音频工作台。

## 3. 四个核心界面信息架构（高保真视觉稿 + 实机严格对齐）
1. **Transcript Workbench（主工作台）**：顶部 `TurnIndex`（`SpaceGrotesk-SemiBold`）+ 分享卡按钮 + 设置齿轮；项目切换横滑胶囊（含内置 3 份样例与 `+ Import Audio`）；主卡片内置 **`SpeakerTimelineBar`** 波形与播放控制条；快捷栏（搜索 / 说话人花名册 / 专词词表 / 仅看标星）；可滚动时间戳对话流（说话人色标胶囊 + `[MM:SS]` 可点回听按钮 + 可点击内联编辑 + 标星图标）；底部显眼双 CTA（`Speakers & Glossary` / `Export Transcript`）。
2. **Speakers & Glossary Console（说话人批量改名与词表页）**：每个说话人一行色标+发言占比+实时改名输入框+合并目标选择；下半区「专有名词词表」列出替换规则并支持一键应用到当前项目/全库与撤销。
3. **Export & Backup Sheet（开放多格式导出页）**：格式选择（`TXT` / `Markdown` / `DOCX` / `Project ZIP`）、全库批量备份按钮（`Backup All Projects ZIP`）、免费剩余额度提示（`Free audio left · XX min`），单点直出系统分享面板。
4. **Paywall & Settings（买断墙与设置页）**：Paywall 顶部展示锁定 3D 雕塑大图、`TurnIndex Pro`、3 条核心权益、商店动态价格（`$19.99 One-Time`）、`Unlock TurnIndex Forever`、`Restore Purchases` & `Privacy Policy`。Settings 严格排序：Pro 卡片 → 第 1 行 `Language`（10 语即时切换）→ 第 2 行 `Privacy Policy`（`bigpump.cc`）→ 第 3 行 `Rate TurnIndex` → 第 4 行 `Contact Support` → 内嵌 1080×1350 分享卡与默认开启的 `Anonymize Speakers & Filenames` 开关。
