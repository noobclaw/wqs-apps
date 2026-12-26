# LotMatte — PLAN（产品与技术方案）

> 编号：`#28` · 认领节点：`Mac-2` · 目标账号：`AppleID-2`（`qunsheng wang`, Team `32LC7XDUPD`）+ `GP-公司`
> 打包仓：`noobclaw/wqs-apps@app/lotmatte` · Bundle ID / Package：`com.qunsheng.lotmatte`
> 商店标题（`en-US`）：`Background Remover: LotMatte`（28 字符）· 副标题：`Batch PNGs & White Backdrops`（28 字符）
> 独立隐私页：`https://bigpump.cc/privacy/`（与 `AppleID-1` 零关联）· 支持邮箱：`lineascription@gmail.com`

## 1. 一句话楔子与竞品差评反杀映射（铁律 15）
**楔子**：面向电商卖家、二手平台店主与商品摄影师的**纯离线批量商品抠图与统一画布工作台**——单张串行处理防闪退、真实无黑边透明 PNG 与纯白电商主图一键批量出图 + ZIP 导出，免费体验 5 张原尺寸无水印出图，`$14.99` 永久买断（零订阅、零云端上传、零登录）。

| 差评编号 | 竞品原始差评（Round 09–11 实扒） | LotMatte 反杀设计 | 对应验证用例 |
|---|---|---|---|
| `C-01` | Photoroom 1★（2026-12-21）：“Paid for pro and every time i try to do a batch of only 67 pictures the app constantly closes.” | **严格串行单图内存管线**（`autoreleasepool` / `bitmap.recycle()` 逐张解码→抠图→合成→写盘→释放）+ 每张完成原子落盘，支持单张失败重试与断点续跑。 | `TC-BAT-01`, `TC-DAT-01` |
| `C-02` | Photoroom 3★（2026-12-10）：“there's way less I can do even though I'm paying $90 a year.” | 免费用自己的商品图处理并导出 **5 张原尺寸无水印图片**（透明 PNG / 白底均可），单一 **`$14.99` 永久非消耗型买断**（`com.qunsheng.lotmatte.pro_unlock`），零订阅、零积分。 | `TC-IAP-01`, `TC-IAP-02` |
| `C-03` | Pixelcut 1★（2026-11-23）：“when I export my images as objects as PNGS, there is a weird black shadow which makes the photo horrible.” | **边缘去黑边净化（Straight-Alpha Color Decontamination）**，半透明边缘像素不做错误黑色预乘污染；黑白背景双检实时可见。 | `TC-PNG-01` |
| `C-04` | Magic Eraser 2★（2026-09-10）：“Now none of my images are downloading with a transparent background.” | **真 RGBA 透明底 PNG 导出校验**（导出后实测角落 `alpha == 0`、主体 `alpha == 255`），支持独立透明 PNG、白底 JPEG/PNG、统一尺寸画布与批量 ZIP 导出。 | `TC-PNG-01`, `TC-EXP-01` |

## 2. 核心功能与防 4.2 差异化壁垒
1. **首屏即工具（Darkroom 暗房灯台工作台）**：
   - 顶部为 V9 实数驱动 **`MatteCoverageStrip` 实景灯台检视条**（显示当前选中项的真实抠图主体占比 `%`、输出像素分辨率、Edge Halo 净化状态与批处理队列进度条），以及 4 键无缝背景验边切换（`Alpha 棋盘格` / `纯白 #FFFFFF` / `暗黑 #111315` / `影棚浅灰`）。
   - 下半部拇指区为批处理队列网格、统一画布参数条（比例 `1:1 / 4:5 / Original`、主体占比 `70% / 80% / 88%`、导出格式 `Transparent PNG / Pure White`、SKU 统一命名前缀）与主操作按钮（`Add Photos` / `Process Batch` / `Export`）。
   - 冷启动内置 3 张可直接动手的合成影棚商品示例（Ceramic Mug、Leather Watch、Brass Lamp），≤1 次点击立即可看实时抠图与透明/白底切换效果，绝不展示冷冰冰空状态！
2. **边缘精修画布（Edge Refine Studio）**：
   - 点击队列任意单张进入边缘精修视图：支持 `Keep（保留）` / `Erase（擦除）` 手动笔刷微调、笔刷大小调节、`Edge Feather` 柔边滑杆、`De-Halo` 去黑边开关、实时黑白/棋盘格验边切换、以及 `Undo / Reset` 撤销栈。
   - **原图零篡改红线**：所有处理都在 App 沙盒副本中进行，绝不修改用户相册原图。
3. **批处理队列与断点续跑**：
   - 串行逐张执行，实时进度反馈（当前第 `k / N` 张）、单张失败不中断整批并支持 `Retry Failed`、每张完成后原子写入持久化状态（重启 App 队列与结果零丢失）。
   - 统一批量命名（如 `sku-001.png`）+ 单张/批量保存相册 + 批量 **ZIP 打包导出**（Pro 解锁无上限，免费含 5 张导出额度）。
4. **内购、分享、好评与多语言标配（铁律 4/7/10/13）**：
   - **免费试用与买断**：免费处理并导出 **5 张原尺寸无水印图**（透明 PNG / 白底均可），第 6 张触发全屏付费页（动态读取 StoreKit 2 / Play Billing 真实价格，默认展示 `$14.99`，含 `Unlock LotMatte Forever` + `Restore Purchases` + `Privacy Policy`）。
   - **1080×1350 脱敏分享卡**：首屏显式 `square.and.arrow.up` 按钮，展示原图 vs 透明/白底抠图对比成果与 `Made with LotMatte`，`Hide Filenames` 脱敏开关默认 ON。
   - **好评引导**：首次完成批处理导出后（非首次启动 5 分钟内、距上次 ≥30 天）iOS 弹两步轻卡片→系统 `requestReview`；Android 仅用系统 In-App Review API。
   - **10 国语言全覆盖**：`en`（默认）、`zh-Hant`、`zh-Hans`、`ja`、`ko`、`de`、`fr`、`es`、`pt-BR`、`it`；Settings 首行 **Language** 即时切换，次行 **Privacy Policy**（`https://bigpump.cc/privacy/`）。

## 3. 技术架构（双端原生，100% 离线，零云成本）
- **iOS（SwiftUI · iOS 17+ · 纯 iPhone 竖屏 `UIDeviceFamily = [1]`）**：
  - `Vision` (`VNGenerateForegroundInstanceMaskRequest` on supported hardware) + 确定性端侧多线索前景分割引擎（在无神经引擎或模拟器环境下自动无缝兜底，保证真机高质量抠图与 CI 100% 可复现测试）+ `Core Image` / `Core Graphics` 边缘去黑边净化 + 真 Straight-Alpha 8-bit RGBA PNG 编码 + 纯 Swift 无依赖 ZIP 打包器 + `StoreKit 2`（`com.qunsheng.lotmatte.pro_unlock`）。
  - 权限红线：仅使用 `PHPickerViewController` 选图（**零相册读权限**），仅声明 `NSPhotoLibraryAddUsageDescription`（10 语言）用于保存成图；`ITSAppUsesNonExemptEncryption = false`。
- **Android（Kotlin + Jetpack Compose · API 26–35 · 编译 SDK 35）**：
  - 纯离线 Kotlin 端侧多线索商品分割与边缘去黑边引擎（边界背景色统计 + 对比度置信图 + 连通域主体提取 + 双边边缘平滑 + 去黑边直通 Alpha 净化 + 手动 Keep/Erase 蒙版合成）+ `java.util.zip.ZipOutputStream` 批量 ZIP 导出 + `Play Billing 7.1.1`（`com.qunsheng.lotmatte.pro_unlock`）。
  - 权限红线：源 `AndroidManifest.xml` 仅 `com.android.vending.BILLING`（零 `INTERNET`、零存储/相机危险权限，系统 Photo Picker 选图、MediaStore 保存）。

## 4. AppleID-2 强隔离与防撞车红线
- 独立包名：`com.qunsheng.lotmatte` · 商品 ID：`com.qunsheng.lotmatte.pro_unlock`
- 独立隐私页：`https://bigpump.cc/privacy/`
- 全仓 0 命中 `256btc.com`、`com.lauraco`、`com.noobclaw`、`laura`、`github.com`、`upgeo.ai`
- 不做 AI 生图、人像美颜、照片超分、通用压缩（彻底避开 `PixelLift` 与 `PicWorks`）。
