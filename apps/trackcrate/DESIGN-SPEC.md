# TrackCrate — DESIGN-SPEC（V10 视觉与交互设计规格）

## 1. 差异化视觉 DNA（全账号 5 款色相完全错开）
- **原型气质**：Hi-Fi Mastering Crate & Signal Routing Deck（母带音频提取机架与文件箱）
- **主色相**：**`278°` Hi-Fi Studio Plum / Ultraviolet-Iris**（与同账号 `#26 202°`、`#27 235°`、`#28 148°`、`#29 24°` 间距全部 > 40°！）
  - Light 模式：Canvas `#F5F4F8` · Surface `#FFFFFF` · Subtle `#EAE7F2` · Ink `#161321` · Muted `#5C5670` · Accent `#6D28D9` · Outline `#DDD7EA`
  - Dark 模式：Canvas `#131218` · Surface `#1D1B26` · Subtle `#282534` · Ink `#F3F1FA` · Muted `#A6A0BA` · Accent `#A78BFA` · Outline `#363147`
- **辅助状态色**：Pass-Through 无损直通翡翠标 `#0F9D6E` / `#34D399`；WAV 母带琥珀标 `#B45309` / `#FBBF24`。
- **专属展示字体**：真实静态 OFL 字体 **`PlusJakartaSans-SemiBold.ttf`**（打包进 iOS `UIAppFonts` 与 Android `res/font/plus_jakarta_sans_semibold.ttf`，码率/体积/时长采用 `.monospacedDigit()`）。
- **圆角阶梯**：`6 / 14 / 22pt`。
- **V9 真实数据自绘图形**：**`BitratePayloadMeter`**（实时对比源视频体积与预计音频体积的双向柱状图 + 节省体积百分比读数 + 提取后真实音频波形包络条）。

## 2. V10 雕塑级 3D 图标规格（铁律五严格执行）
- 严禁：任何文字横杠、普通纸片/折角文档、纯色 2D 扁平音符/胶片剪贴画、廉价霓虹发光、任何文字或数字。
- 由本地 Codex 独立渲染 3 套 CNC 实体雕塑图标备选方案（1024×1024 + iOS 圆角实景对比板）：
  - **Option A（Machined Audio Jack & Wave Prism）**：深曜石紫黑金属底座上斜置一枚精密 CNC 阳极紫钛合金与拉丝银色 6.35mm 立体声母带插头雕塑环，环绕两道实体磨砂玻璃声学弧片，棚拍柔光 AO 阴影。
  - **Option B（Stacked Media-to-Wave Crate Monolith）**：深紫炭底板上悬浮两枚厚重雕塑构件——下层暗阳极铝合金取景框块，上层切离出一枚发散光晕的磨砂白陶/紫钛立体声波棱柱，具象表达「从视频中剥离纯净音轨」。
  - **Option C（Precision Studio Reel & Acoustic Cone）**：极简 CNC 实体精密铝陶声学振膜锥盆，内嵌阳极紫罗兰金属音圈环，纯硬件工业美学。

## 3. 四个核心界面信息架构
1. **Extraction Deck（主提音队列工作台）**：顶部 `TrackCrate`（`PlusJakartaSans-SemiBold`）+ 分享卡按钮 + 设置齿轮；主卡片展示 **`BitratePayloadMeter`**（原视频 vs 预计音频体积 + 波形试听条 + Pass-Through 徽章）；格式三段选择器（`MP3` / `M4A` / `WAV`）+ 码率/直通档位胶囊（`128k / 192k / 320k` 或 `Direct Copy`）；批量视频队列列表（缩略图/时长/音轨选择胶囊/完整性状态勾）；底部双 CTA（`+ Add Videos` / `Extract Batch`）。
2. **Track Inspector & Export Sheet（音轨参数与导出页）**：单条/批量音轨选择（Track 1 / Track 2）、自定义输出文件名前缀（`track-001.mp3`）、校验结果摘要（格式、时长、文件大小、非静音校验状态）、`Export ZIP` / `Share Selected` / `Remove Item`。
3. **Share Card（1080×1350 成果分享卡）**：展示源视频体积 → 纯净音频体积节省对比、真实峰值波形、`Made with TrackCrate`，默认开启 `Hide Filenames` 隐私开关。
4. **Paywall & Settings（买断墙与设置页）**：Paywall 顶部展示锁定 3D 雕塑大图、`TrackCrate Pro`、3 条核心权益、商店动态价格（`$9.99 One-Time`）、`Unlock TrackCrate Forever`、`Restore Purchases` & `Privacy Policy`。Settings 严格排序：Pro 卡片（显示 `Free extractions left · 3`）→ 第 1 行 `Language`（10 语即时切换）→ 第 2 行 `Privacy Policy`（`bigpump.cc`）→ 第 3 行 `Rate TrackCrate` → 第 4 行 `Contact Support` → 内嵌分享卡预览。
