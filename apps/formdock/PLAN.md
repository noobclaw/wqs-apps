# FormDock — PLAN（AppleID-2 独立作品 #27）

> 状态：🟢在做（G2 立项规格）　路线：**双端原生同步（iOS SwiftUI + Android Kotlin/Jetpack Compose）**
> Apple 账号：`AppleID-2`（`qunsheng wang`，Team `32LC7XDUPD`，`primaryLocale = en-US`）
> Android 账号：`GP-公司`　打包仓：`noobclaw/wqs-apps`（分支 `app/formdock`）
> Bundle ID / Package：`com.qunsheng.formdock`　永久买断商品 ID：`com.qunsheng.formdock.pro_unlock`
> 独立隐私页：`https://bigpump.cc/privacy/`（与 `AppleID-1` 零关联）
> 配套文档：`DESIGN-SPEC.md` · `TEST-CASES.md` · `ACCEPTANCE.md` · 调研实证：`noobclaw/laura/research/round-09-2026-12-25-mac2-top5-portfolio.md`

---

## 1. 一句话定位
让职场人、租客、房东、自由职业者与小微企业主在手机上离线打开任意 PDF 表单/合同，用**可复用个人/商务字段库**一键填入姓名/地址/公司/日期、插入多套手写签名并**跨页一键复制到所有页**，签署前逐页核验防漏填签错文件，零注册、零云端上传、零月费订阅。
- **en-US Title（27/30）**：`Fill and Sign PDF: FormDock`
- **en-US Subtitle（30/30）**：`Reuse Fields, Check Every Page`

## 2. 差异化楔子（逐条反杀 Round 09–11 实扒 1–3★ 差评 & 彻底突破 Apple Markup 4.2 门槛）
`PDF Expert`（21.7 万评，采样低星 **76.0%**）存在关闭 App 导致 3 小时表单修改全部丢失（**C-01**）且违背老买断承诺逼转年费订阅（**C-02**）；`PDF Editor ®`（低星 **76.6%**）假借 3 天免费试用立刻扣 `$80`（**C-03**）；`Signeasy`（3.4 万评，`$139/年`，低星 **38.0%**）在签字时卡死转圈甚至打开错误文档（**C-04**）。
**FormDock 反杀策略**：
1. **彻底超越系统 Markup（0% Apple 4.2 风险）**：独创 **Reusable Field Vault（可复用多档案填表词条库）** + **Multi-Page Batch Stamp（跨页一键复制签名/缩写/日期/页脚）** + **Pre-Sign Page Inspection Strip（签署前逐页完整度核验槽）**；
2. **毫秒级草稿防丢 + 原件严格只读（反杀 C-01）**：每次放置/拖动/缩放/修改任意字段立即原子落盘 SQLite，强杀进程重启 100% 恢复；源 PDF 只读不覆写，导出永远生成独立展平签名副本；
3. **签错防呆与数字证书签名告警（反杀 C-04）**：文件锁头明确展示当前文件名与页数；若导入 PDF 已含密码学数字签名（`/Sig` / `/ByteRange`），弹窗明示修改展平可能破坏原数字签名有效性（不冒充 CA 电子公证）；
4. **透明买断零陷阱（反杀 C-02 & C-03）**：免费下载用自己的真实 PDF 完整体验填表、复用词条、签名并导出 **2 份无水印正式签署 PDF**，满意后单一 **`$14.99` 永久买断**（无试用扣款陷阱、无订阅）。

## 3. 目标用户
| 人群 | 场景 | 证据（Round 09–11 实扒） |
|---|---|---|
| 职场人 / 租客 / 家长 | 经常填报销单、租房协议、入职表、W-9/授权书，每次重打姓名/地址/电话/邮箱烦透了 | `fill and sign pdf` #1 仅 182 评，`sign pdf documents` 前 5 有 4 款 `<50` 评 |
| 独立承包商 / 中介 / 顾问 | 10–30 页合同每页底部都要签缩写+日期，痛恨 Signeasy `$139/年` 和打开错文件 | `Signeasy` 2026-10-07 1★："opens a different document to sign" |
| 隐私敏感型专业人士 | 拒绝把身份证号/合同/税表上传第三方云端，且怕 PDF Expert 闪退丢 3 小时进度 | `PDF Expert` 2026-02-19 1★："worked on a pdf for 3 hours... all the changed was not saved" |

## 4. 功能对照表（对标 PDF Expert / Signeasy / Apple Markup）
| 编号 | 竞品功能 | 我们 | 做法与反杀点 |
|---|---|---|---|
| T-01 | 导入本地 PDF 填表、手写签名、勾选框、日期 | ↑ 更好 | 离线矢量渲染 + 可复用字段库 1 键填入（免重复打字），兼容 A4/Letter/旋转页与 CJK 字符 |
| T-02 | 多页合同批量签缩写/日期 | ↑ 更好 | 选中任意已放签名/日期/文本字段，一键 `Duplicate to All Pages` 或按页码区间批量复制（系统 Markup 无此功能） |
| T-03 | 草稿自动保存与原件保护 | ↑ 更好 | 每次字段变动原子持久化防强杀丢失（反杀 C-01）；原 PDF 只读，导出独立展平副本并自动回读校验页数与批注 |
| T-04 | 签署前核验与安全提示 | ↑ 更好 | 首屏/工作台自绘 **Page Inspection Strip** 标出空白未填页；检测已有数字证书签名并给出不可逆提示（反杀 C-04） |
| T-05 | 便携备份与字段档案导出 | ↑ 更好 | 支持导出/恢复可复用档案（Profile Fields）与签名元数据，永不锁死用户数据 |
| T-06 | 云端账户 / CA 公证 / 订阅制 / 通用 PDF 合并扫描 | ✕ 不做 | 严禁登录、严禁订阅/假试用扣款（反杀 C-02/C-03）、不承诺法律公证、不做通用 PDF 合并/扫描/OCR/脱敏（零冲突于其他产品） |

## 5. 核心创新
| 编号 | 创新 | 反杀痛点 | 里程碑 |
|---|---|---|---|
| IN-01 | **Document Inspection Bar（首屏/工作台真实逐页核验槽，V9 自绘）**：高精密蓝图分段槽直观展示每页填充状态（已签黄铜色 / 已填深墨色 / 空白警示琥珀虚线），点击任意格直跳该页 | 反杀漏签漏填与系统 Markup 无全局进度 | M1 |
| IN-02 | **Reusable Field Vault（可复用多档案字段库）**：支持多套 Profile（Personal / Business），点击词条胶囊直接落盘到当前 PDF 页 | 反杀反复手打长地址/公司名/邮箱/税号 | M1 |
| IN-03 | **1-Tap Multi-Page Stamp（跨页一键复制）**：一键把缩写签名、签署日期或审阅章精确复制到全部或指定页的相同归一化坐标 | 10× 效率碾压 Apple Markup | M1 |
| IN-04 | **Immutable Source + Post-Export Flattened Readback Verification**：绝不污染原 PDF，导出展平副本后自动重新打开校验页数相等、文件 > 2KB、非空且包含文本内容 | 直杀 C-01 丢稿与 C-04 错乱导出 | M1 |
| IN-05 | **1080×1350 脱敏签审统计分享卡（铁律 10）**：默认隐藏所有文件名与个人字段，仅展示已完成签审份数、逐页核验通过率与省下手动填写次数 | 免费拉新 + 绝对隐私保护 | M1 |

## 6. 核心循环与定价
**核心循环**：冷启动进首屏签审工作台（自带真实示例合同可直接 1 键试用 + 明显 `Import PDF` 主键）→ 点选文档进蓝图画布 → 底部工具栏点词条库/签名/勾选/日期落位 → 一键跨页复制 → 点 `Check & Export PDF` 过逐页核验清单 → 导出/打印/分享（≤2 次点击进入真实填表体验）。

| 功能 | 免费版（Free GET） | Pro 永久买断（`$14.99`） |
|---|---|---|
| 导入自有 PDF、完整填表、复用词条、签名与勾选 | 完整可用 | 完整可用 |
| 导出无水印展平签署 PDF（含打印/分享） | **前 2 份完整无水印**（按独立文档计次；失败不扣；同文档重导不扣） | **无限份数** |
| 可复用字段档案（Profile Vault） | 1 套档案（含 8 字段）+ 1 套签名 | 无限档案与字段 + 多套签名/缩写 |
| 跨页一键复制（Multi-Page Stamp） | 完整可用（前 2 份可导出） | 无限 |
| 已有文档与原件访问 | 永久可读可查 | 永久可读可查 |
| 1080×1350 脱敏分享卡 | 免费 | 免费 |

**4 个核心界面**：
1. **Dock（首屏 = 工具本身）**：顶部 `Bricolage Grotesque` 抬头 + 首屏明显分享按钮（`square.and.arrow.up`）+ 设置齿轮（`gearshape`）；核心为当前活跃草稿的 **Document Inspection Bar** 逐页核验槽 + 状态筛选胶囊（All / Needs Sign / Ready / Signed）+ 精工蓝图文档列表（含页数、已填字段数、证书告警微标）；底部拇指区主按钮 **`+ Import PDF`** + 快捷 **`Field Vault`**。
2. **Sign Canvas（多页 PDF 填表与签署工作台）**：顶部文件名锁头 + 页码跳转条（Inspection Strip）；中间真矢量可缩放 PDF 页面 + 可拖拽/缩放字段叠加层（Text / Signature / Initials / Date / Checkmark）；底部蓝图工具栏（`Profile Fields` / `Sign` / `Text` / `Check` / `Date` / `All Pages`）+ `Check & Export`。
3. **Field Vault & Signatures（可复用档案与签名库）**：维护 Personal / Business 字段词条与手写矢量签名/缩写（支持高采样贝塞尔平滑笔迹与笔色切换：黑/蓝/深青）。
4. **Settings（设置页，严格遵守铁律 7 & 13）**：
   - 顶部 Pro 解锁卡
   - **第 1 行：Language（10 语言实时切换，不跳系统设置）**
   - **第 2 行：Privacy Policy（`https://bigpump.cc/privacy/`，App 内打开）**
   - Default Signature Ink & Date Format（默认墨水色、日期格式）
   - Backup & Restore Vault（导出/导入字段档案 JSON 备份）
   - **常驻行：Rate FormDock** + Send Feedback（`lineascription@gmail.com`）+ Fonts & Licenses

## 7. 招牌技术架构
- **坐标与旋转无关引擎**：所有叠加字段均以相对于页面 `CropBox` 的归一化坐标 `(xNorm, yNorm, wNorm, hNorm)` 存储，导出时自动适配页面旋转（`0° / 90° / 180° / 270°`）与 A4 / US Letter / 非标尺寸。
- **iOS 引擎**：`PDFKit` + `CoreGraphics` 矢量展平渲染（保留原 PDF 矢量内容并叠加真实抗锯齿文本与矢量签名路径，支持多页与 CJK/欧文），`SQLite/Atomic JSON` 实时防丢持久化，`StoreKit 2`（`com.qunsheng.formdock.pro_unlock`）。
- **Android 引擎**：`Jetpack Compose` + `Room SQLite` + Android 原生 `PdfRenderer` 预览 + `PdfDocument` 逐页高分回绘叠加矢量字段与签名导出（纯 Android SDK 零 GPL 许可风险！兼容多页、旋转页与 CJK 文本），`Google Play Billing 7.1.1` + `Play In-App Review 2.0.2`（无前置筛选卡）。
- **权限极简**：iOS 仅在保存分享卡到相册时请求 `NSPhotoLibraryAddUsageDescription`（10 语），导入 PDF 走系统 `UIDocumentPickerViewController` 零权限弹窗；Android 导入/导出走系统 SAF（`OpenDocument` / `CreateDocument`）零存储权限，源 Manifest 仅 `com.android.vending.BILLING`。

## 8. 隐私、多语言、分享与好评（四件套强制）
- **10 种语言 100% 覆盖**：`en`（`primaryLocale = en-US`）、`zh-Hant`、`zh-Hans`、`ja`、`ko`、`de`、`fr`、`es`、`pt-BR`、`it`。
- **独立隐私页**：固定 **`https://bigpump.cc/privacy/`**（零 `256btc.com` / `laura` / `com.lauraco` / `com.noobclaw` / `github.com`）。
- **分享卡**：首屏可见 `square.and.arrow.up` -> `1080×1350` 蓝图风签审统计卡，**隐私脱敏默认开启**（隐藏所有文档名与个人字段）。
- **好评引导**：完成第 2 份签署 PDF 导出（且非首次启动 5 分钟内、非报错/付费页、冷却 ≥30 天）触发：iOS 两步卡片（`Enjoying FormDock?` → Yes 调系统 review / Not yet 转邮件反馈）；Android 直调 Play In-App Review API。
- **只发 iPhone 竖屏**（`TARGETED_DEVICE_FAMILY=1`）。
