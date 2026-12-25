# Billstead — TEST-CASES（从 PLAN.md 逐条推导 + 对应 Round 09–11 差评 `C-01`~`C-04`）

> 类别：`U` 单元测试（Swift Testing / JUnit）｜`A` UI/集成自动测试（XCUITest / Compose UI Test）｜`M` 模拟器人工/脚本验图｜`D` 真机实测（TestFlight / APK）
> **铁律 14**：未测 = 不通过；每次出包前必须在 CI 生成 `qa/TC-RESULT-<build>.md` 并全量 PASS。

| 用例号 | 优先级 | 类别 | 来源需求 / 反杀差评 | 测试步骤与断言 |
|---|---|---|---|---|
| `TC-FIN-01` | P0 | U | PLAN §8 / Decimal 精度 | 3 条行项目含小数单价（`$33.33 × 3`, `$19.99 × 2`, `$0.10 × 7`）+ 8.25% 税 + 5% 折扣 → 断言 `Decimal` 计算结果与独立手算精确到分（0 浮点漂移）。 |
| `TC-FIN-02` | P0 | U | PLAN §4 T-02 / 部分收款 | `$1,200.00` 发票记录 `$400.00` 部分付款 → 余额 `$800.00`、状态 `Partial`；再记录 `$800.00` → 余额 `$0.00`、状态自动变 `Paid`；超额付款被拦截并提示原因。 |
| `TC-FIN-03` | P0 | U | PLAN §4 T-02 / 报价转发票 | Estimate `EST-001` 一键转 Invoice `INV-001` → 保留全部行项目、客户、税率、折扣与来源引用；原 Estimate 标记为 `Converted`，金额不可错位。 |
| `TC-FIN-04` | P0 | U | PLAN §6 / 逾期状态判定 | 到期日早于今天且余额 > 0 的发票自动归入 `Overdue`；已结清或草稿不计入 `Overdue`；首屏资金槽 Paid/Pending/Overdue 金额之和严格等于账本总额。 |
| `TC-PDF-01` | P0 | U/A | PLAN §4 T-01 / **反杀 C-03** | 生成含 25 条行项目（跨多页）+ 本地 Logo + 手写签名 + CJK/德语长字符的 PDF → 断言文件存在、字节 > 2KB、`PDFDocument.pageCount >= 2`、文本提取包含发票号与精确总额、无水印。 |
| `TC-PDF-02` | P0 | A | PLAN §4 T-01 / **反杀 C-03** | 分别生成 A4（595×842pt）与 US Letter（612×792pt）PDF → 断言页面媒体框尺寸误差 ≤ 1pt，且可拉起系统分享/打印动作不崩溃。 |
| `TC-DAT-01` | P0 | U | PLAN §4 T-05 / **反杀失文差评** | 编辑单据中途模拟进程终止重启 → 断言草稿字段、客户与已添加行项目 100% 保留。 |
| `TC-DAT-02` | P0 | U/A | PLAN §5 IN-03 / **反杀 C-02** | 写入 50 张单据（含客户/项目/部分收款）→ 一键导出便携 `ZIP` 备份 → 清空数据库 → 导入该 `ZIP` 恢复 → 断言 50 张单据金额、状态、收款流水 100% 一致且包含可读 CSV 文件。 |
| `TC-IAP-01` | P0 | U/A | PLAN §10 / **反杀 C-01, C-04** | 免费状态导出第 1、2、3 张不同单据 → 均无水印放行且不弹付费墙；重新导出已导出单据不额外扣额度；渲染失败不扣额度；导出第 4 张新单据时**先弹 Paywall**（含 Pro 列表、动态价格、Unlock、Restore、Privacy），严禁直接拉起系统付款。 |
| `TC-IAP-02` | P0 | A/D | PLAN §10 / 购买与恢复 | StoreKit Testing / Play Billing 沙盒完成 `com.qunsheng.billstead.pro_unlock` 购买 → 第 4 张单据立刻放行；重启 App 权益保持；卸载重装点 `Restore Purchases` 恢复永久解锁。 |
| `TC-L10N-01` | P0 | U | 铁律 7 / 10 语覆盖 | 脚本校验 `en / zh-Hant / zh-Hans / ja / ko / de / fr / es / pt-BR / it` 10 套本地化文件键集合 100% 一致、无空值、无未翻译占位符。 |
| `TC-L10N-02` | P0 | A/M | 铁律 7 / 应用内切换 | 首屏点击齿轮 → Settings 第 1 行切换语言（en → zh-Hant → ja → de）→ 立即生效不跳系统设置；4 语截屏无文字截断、无溢出。 |
| `TC-SET-01` | P0 | A/M | 铁律 7 & AppleID-2 隔离 | Settings 第 1 行为 Language、第 2 行为 Privacy Policy（不滚动可见）；源码/配置全量 grep 严禁出现 `256btc.com`、`com.lauraco`、`com.noobclaw`、`laura`、`github.com`。 |
| `TC-SHR-01` | P0 | A/M | 铁律 10 / 成果分享卡 | 首屏直接点分享按钮 → 生成 `1080×1350` PNG 卡片；默认隐藏客户名与具体金额；开启显示开关后卡片数字与真实数据一致。 |
| `TC-REV-01` | P0 | U | 铁律 13 / 好评引导 | 首次启动 5 分钟内、错误态、付费墙均不弹；达成成就条件且冷却 ≥30 天弹出两步卡片（iOS），点 Yes 触发系统 review，点 No 跳反馈邮件；Android 仅调用 In-App Review API。 |
| `TC-UI-01` | P0 | M | 03-UIUX F10/F11/V1–V9 | 动态字体 2.0× 不溢出、浅色+深色模式对比度达标、iPhone 竖屏锁死（`UIDeviceFamily=[1]`）、首屏 ≤2 次点击看到第一个 PDF。 |
| `TC-OFF-01` | P0 | A/D | PLAN §14 / 纯离线零权限 | 飞行模式下完整跑通创建、计算、PDF 导出、打印预览、ZIP 备份恢复；核验 Android Manifest 严禁多余敏感权限，iOS Info.plist 权限说明齐全 10 语。 |
