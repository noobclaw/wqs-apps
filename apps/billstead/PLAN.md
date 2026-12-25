# Billstead — PLAN（AppleID-2 独立首发 #26）

> 状态：🟢在做（G2 立项规格）　路线：**双端原生同步（iOS SwiftUI + Android Kotlin/Jetpack Compose）**
> Apple 账号：`AppleID-2`（`qunsheng wang`，Team `32LC7XDUPD`，`primaryLocale = en-US`）
> Android 账号：`GP-公司`　打包仓：`noobclaw/wqs-apps`（分支 `app/billstead`）
> Bundle ID / Package：`com.qunsheng.billstead`　永久买断商品 ID：`com.qunsheng.billstead.pro_unlock`
> 配套文档：`TEST-CASES.md` · `ACCEPTANCE.md` · `DESIGN-SPEC.md` · 调研实证：`noobclaw/laura/research/round-09-2026-12-25-mac2-top5-portfolio.md`

---

## 1. 一句话定位
个体承包商、维修工、自由职业者与小型服务商在完工现场，无需注册登录、无需联网、零月费订阅，30 秒开出专业 PDF 报价单/发票/收据并追踪未收余款。
- **en-US Title（24/30）**：`Invoice Maker: Billstead`
- **en-US Subtitle（30/30）**：`Estimates, Receipts & Balances`

## 2. 差异化楔子（逐条反杀 Round 09–11 实扒 1–3★ 差评）
`Invoice Simple`（12.2 万评，近期采样低星 **76.0%**）把 `$98/年` 无限版老用户中途违约限 10 张/月并逼涨到 `$219/年`（**C-01**），且 2,000+ 历史发票被锁无法访问（**C-02**）、更新后无法打印/发送 PDF（**C-03**）、编辑半小时文字丢失；`Invoice2go`（5.6 万评，低星 **44.0%**）涨价 50%（**C-04**）并因云端账号风控把 13 年老客户全部账单锁死。
**Billstead 反杀策略**：100% 本地离线 SQLite/SwiftData（永不封号、永不丢草稿、100% 数据所有权）、定点十进制 `Decimal` 算账零误差、报价单 1 键转正式发票再转收据、部分收款/逾期余额精确追踪、免费导出 3 张无水印正式 PDF 体验爽点，满意后单一 **`$19.99` 永久买断**（不到对手 1 年年费的 1/10），且历史单据与 CSV/ZIP 全量备份永久可导出。

## 3. 目标用户
| 人群 | 场景 | 证据（Round 09–11 实扒） |
|---|---|---|
| 蓝领个体承包商 / 维修工 | 现场出报价单（Estimate）→ 完工转正式发票（Invoice）→ 客户微信/邮件/打印付款 | `Invoice Simple` 122,867 评（76% 低星），大量抱怨打印/发邮件失效与 `$219/年` 涨价 |
| 自由职业者 / 独立顾问 / 摄影师 | 每月只开 2–15 张发票，痛恨 `$14–$22/月` 订阅税 | `Invoice2go` 2026-12-04 原话："used a handful of times, makes no sense to pay a monthly subscription" |
| 小微商家 / 老用户逃离潮 | 怕云端封号丢多年账单，要求本地可导出全量账本 | `Invoice2go` 2026-12-20 封号锁 13 年账单；`Invoice Simple` 2026-05-06 锁 2,000+ 张发票 |

## 4. 功能对照表（对标 Invoice Simple / Invoice2go）
| 编号 | 竞品功能 | 我们 | 做法与反杀点 |
|---|---|---|---|
| T-01 | 报价单 / 发票 / 收据 PDF | ↑ 更好 | 离线矢量 PDFKit / Android PdfDocument 极速生成，支持 A4 & US Letter，导出后自动回读校验页数 >0 且可打印/分享（反杀 C-03） |
| T-02 | 报价一键转发票 / 标已收款 | ↑ 更好 | Estimate → Invoice（保留关联号与原价对比）→ Partial/Full Payment → Paid Receipt，全链路定点十进制 `Decimal` |
| T-03 | 客户库与常用商品/服务库 | ↑ 更好 | 纯本地秒搜 + CSV 客户/项目批量导入导出，零账号锁死（反杀 C-02） |
| T-04 | 商业标志 / 签字 / 税率 / 折扣 / 币种 | ＝ 对齐 | 支持相册选本地 Logo、手写电子签名、多税率（Inclusive/Exclusive）、百分比/固定折扣、自定义货币与编号前缀 |
| T-05 | 草稿防丢与历史归档 | ↑ 更好 | 每输入字段实时本地落盘防闪退丢失（反杀 2026-11-25 失文差评）；即使未买断，已建单据永久可读可删可备份 |
| T-06 | 云端强制登录 / 在线收单 / 月订阅 | ✕ 不做 | 严禁登录、严禁收单/KYC/资金代管、严禁订阅与积分（规避合规风险与 C-01/C-04 差评） |

## 5. 核心创新
| 编号 | 创新 | 反杀痛点 | 里程碑 |
|---|---|---|---|
| IN-01 | **Receivables Ledger Bar（首屏真实资金槽）**：单条高对比瑞士账本分段条实时呈现「已收 / 待收 / 逾期」比例与金额 | 反杀传统列表堆砌大字统计卡，一眼看清谁欠钱 | M1 |
| IN-02 | **1-Tap Estimate → Invoice → Receipt 三态流转** + 部分收款流水（Partial Payment Ledger） | 反杀重复抄单与记不清尾款 | M1 |
| IN-03 | **Zero-Lock Portable Backup（防锁死便携备份）**：一键导出全量 `ZIP`（含所有 CSV 账表 + 客户表 + 项目表 + 已生成 PDF）并支持新机一键恢复 | 直杀 C-02（2,000 张发票被锁）与 Invoice2go 封号 | M1 |
| IN-04 | **Live Print & Share Pre-flight Verification**：PDF 生成后自动校验字节数/页数，直接支持系统 AirPrint 打印、邮件与系统分享面板 | 直杀 C-03（付了费无法打印/发邮件） | M1 |
| IN-05 | **1080×1350 脱敏经营成果卡分享（铁律 10）**：默认隐藏客户姓名与明细，仅展示本期已结算笔数/准时收款率/自定义品牌抬头 | 免费拉新 + 保护商业隐私 | M1 |

## 6. 核心循环、功能与页面
**核心循环**：冷启动进首屏账本 → 下半部拇指区点 `+ New Invoice` → 选/填客户与 1 条服务项（或 1 键试用预填示例）→ 实时预览 PDF → 打印/发送/分享（≤2 步看到专业 PDF）。

| 功能 | 免费版（Free GET） | Pro 永久买断（`$19.99`） |
|---|---|---|
| 创建并导出无水印正式 PDF（发票/报价/收据） | **前 3 份完整无水印**（失败不扣额度） | **无限份数** |
| Estimate → Invoice → Receipt 转换 | 完整可用（计入免费 3 份新单据额度） | 无限 |
| 部分收款记录与应收余额追踪 | 完整可用 | 无限 |
| 自定义公司 Logo + 手写签名 + 税率/折扣 | 完整可用 | 完整可用 |
| 客户库与常用商品库 | 最多 5 客户 / 10 项目 | 无限 + CSV 批量导入 |
| 便携 ZIP/CSV 全量备份与恢复 | **免费导出已有数据**（永不锁死） | 全量备份 + 新机恢复 |
| 1080×1350 经营成果分享卡 | 免费 | 免费 |
| 订阅 / 广告 / 强制注册 | 无 | 无 |

**页面清单（4 个核心视图，底部简洁 Tab 或极简顶/底操作）**：
1. **Ledger（首屏 = 工具本身）**：顶部品牌抬头 + 首屏明显分享按钮（`square.and.arrow.up`）+ 设置齿轮（`gearshape`）；核心为自绘 `Receivables Ledger Bar` 资金槽 + 状态筛选胶囊（All / Unpaid / Overdue / Paid / Estimates）+ 真实单据列表（支持左滑标已付/转发票）；下半部拇指区主按钮 **`+ New Invoice`** + 快捷 **`+ Estimate`**。
2. **Document Editor（单据编辑器 + 实时 PDF 预览）**：切换 Estimate / Invoice / Receipt、自动递增编号、客户选择、行项目（数量 × 单价 `Decimal`）、折扣/税率、备注/条款、签名、自动防丢保存，右上/底部一键 **`Preview & Send PDF`**。
3. **Clients & Items（客户与项目目录）**：快速维护常客信息、默认单价与单位，支持 CSV 导入导出。
4. **Settings（设置页，严格遵守铁律 7 & 13）**：
   - 顶部 Pro 解锁卡片（未购时点击进 Paywall；已购显示 `Billstead Pro · Unlocked Forever`）
   - **第 1 行：Language（语言切换，10 语立即生效，不跳系统设置）**
   - **第 2 行：Privacy Policy（独立域名隐私页，App 内 SFSafariViewController / Custom Tabs 打开，严禁 `256btc.com`）**
   - 商业抬头与默认设置（公司名、地址、Logo、默认币种、默认税率、编号前缀、默认纸张 A4/Letter）
   - Backup & Restore（全量 CSV / ZIP 导出与恢复）
   - **常驻行：Rate Billstead**（跳系统商店评分页）+ Support Feedback

## 7. 关键流程（直通 E2E 测试用例）
1. 冷启动无登录、无问卷、无付费墙 → 点示例或 `+ New Invoice` → 填 1 条 `$250.00` 项目 + 10% 税 → 精确算出 `$275.00` → 预览并导出无水印 PDF（免费额度 3→2）。
2. 新建 Estimate（`$1,200.00`）→ 一键 Convert to Invoice → 记录一笔部分收款 `$400.00` → 余额精确为 `$800.00` → 再记 `$800.00` → 自动转为 Paid 并可导出 Receipt PDF。
3. 导出第 4 份新单据触发 Paywall（展示 StoreKit 2 / Play Billing 实价、Pro 权益、Unlock、Restore Purchases、Privacy Policy）→ 模拟沙盒购买解锁 → 立刻放行导出第 4 份。
4. 在设置页第 1 行切换语言（`en` → `zh-Hans` → `ja` → `de`）→ 全界面 0 漏翻即时刷新且无截断。
5. 一键导出 ZIP 备份 → 清空/重装恢复 → 所有单据金额与客户零误差复原。

## 8. 招牌功能架构
- **金额引擎**：iOS 使用 Foundation `Decimal`（`NSDecimalNumber` / Bank-grade `NSDecimalRound` 半入 `.plain`），Android 使用 `java.math.BigDecimal`（`RoundingMode.HALF_UP`, scale 2），**严禁使用 `Double` / `Float` 计算金额**！
- **PDF 引擎**：iOS 使用 `UIGraphicsPDFRenderer` + `PDFKit` 矢量排版（支持分页、表格续页表头、矢量签名与高清 Logo 嵌入）；Android 使用 `android.graphics.pdf.PdfDocument` 同构版式。
- **持久化**：iOS SwiftData / GRDB SQLite（原子事务 + 草稿实时防丢）；Android Room SQLite（同构 Schema）。

## 9. 权限（极简零骚扰）
| 权限 | 何时请求 | 用途说明（en 源，10 语本地化） | 拒绝后 |
|---|---|---|---|
| 相册读取（选公司 Logo） | 仅用户点「添加公司 Logo」时使用 PHPicker（iOS 无需全相册权限！） | N/A（PHPicker 零权限弹窗） | 可不设 Logo 继续使用 |
| 保存图片到相册（仅分享卡存相册） | 仅用户点「保存成果卡到相册」时 | `Save your Billstead business summary card to Photos.` | 提示去系统设置，仍可直接走系统分享面板 |

## 10. 变现（铁律 4 & 19）
- **免费下载 GET** → **3 份完整无水印单据免费导出**（按“新建单据首次成功导出/打印/分享”计次；渲染失败或取消不扣次；编辑已导出单据重新导出不重复扣次；删除单据不退次以防刷额度）。
- **单一永久非消耗型 IAP**：`com.qunsheng.billstead.pro_unlock`，定价 **`$19.99`**（约为 `Invoice Simple` `$219/年` 的 9%，`Invoice2go` `$53.98/年` 的 37%）。
- 付费墙必含：Pro 权益列表、StoreKit 2 / Play Billing 实时价格（禁止写死）、`Unlock Forever`、`Restore Purchases`、独立隐私政策链接。

## 11. 好评引导（铁律 13）
- **触发时机**：用户成功导出第 2 份正式 PDF（或首次将一张发票标记为 Paid 且装机 ≥3 天），距上次弹窗 ≥30 天；首次启动 5 分钟内、出错态、付费墙一律不弹。
- **iOS 两步法**：轻量底部卡片「Enjoying Billstead?」→「Yes」调系统 `@Environment(\.requestReview)`；「Not yet」转邮件反馈（`lineascription@gmail.com`）。
- **Android 合规**：直接调用 Google Play In-App Review API，不加前置满意度筛选卡片。
- **设置页常驻**「Rate Billstead」入口。

## 12. 分享（铁律 10）
- 首屏右上明显 `square.and.arrow.up` 按钮 + 成果摘要页分享入口。
- 生成 `1080×1350` 高质感编辑排版风经营成果卡（带 `Made with Billstead`、结算单数、准时率、资金槽图形），**默认开启隐私脱敏开关（隐藏具体美元金额与客户名，用户可手动开启显示）**。

## 13. 10 种语言（铁律 7）
全量 100% 覆盖：`en`（源语言，ASC `primaryLocale = en-US`）、`zh-Hant`、`zh-Hans`、`ja`、`ko`、`de`、`fr`、`es`、`pt-BR`、`it`（含 App 内全部字符串、PDF 模板标签、权限说明、商店文案与 14 语 ASO 标题）。

## 14. 隐私与防关联红线（AppleID-2 强制）
- **独立隐私页常量**：预留独立域名常量 `AppConfig.privacyPolicyURL`（当前占位 `https://billstead-privacy.pending.invalid/privacy/`，**上线/提审前必须替换为 AppleID-2 专属独立域名实测 HTTP 200 URL**；**严禁出现 `256btc.com`、`github.com`、`laura`、`com.lauraco`、`com.noobclaw`**）。
- **只发 iPhone 竖屏**（`TARGETED_DEVICE_FAMILY=1`，`UIInterfaceOrientationPortrait`）。
- **零联网 / 零第三方 SDK / 零账号**，App Privacy 声明「不收集任何数据」。
