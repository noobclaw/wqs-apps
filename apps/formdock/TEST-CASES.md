# FormDock — TEST-CASES（逐条反杀 Round 09–11 差评 `C-01`~`C-04` & 防 Apple 4.2）

> 类别：`U` 单元测试（Swift Testing / JUnit）｜`A` UI/集成自动测试（XCUITest / Compose UI Test）｜`M` 模拟器验图｜`D` 真机实测
> **铁律 14**：未测 = 不通过；每次出包前必须在 CI 生成 `qa/TC-RESULT-*.md` 并全量 PASS。

| 用例号 | 优先级 | 类别 | 来源需求 / 反杀差评 | 测试步骤与断言 |
|---|---|---|---|---|
| `TC-FLD-01` | P0 | U | PLAN §4 T-01 / 可复用词条库 | 创建 2 套 Field Profile（Personal/Business）与自定义字段 → 一键插入 PDF 页面 → 归一化坐标 `(0..1)` 精确落位且支持编辑/缩放/删除，原 Profile 数据不受污染。 |
| `TC-FLD-02` | P0 | U | PLAN §4 T-02 / 跨页一键复制 | 在 5 页 PDF 第 1 页放置签名缩写与日期 → 执行 `Duplicate to All Pages` 与 `Duplicate to Pages [2,4,5]` → 断言目标页均生成独立字段实例且坐标严格一致，不会重复覆盖原页已有实例。 |
| `TC-PDF-01` | P0 | U/A | PLAN §5 IN-04 / **反杀 C-01, C-04** | 导入多页（含 90° 旋转页 + CJK/德语长文本）测试 PDF → 填入文本、勾选框、日期与手写矢量签名 → 导出展平副本 → 断言：**原文件 SHA-256 逐字节未变**；导出文件 > 2KB、`pageCount == 原页数`、文本回读包含填入内容、零水印。 |
| `TC-PDF-02` | P0 | U | PLAN §2 / **数字证书告警** | 构造含 `/Sig` 与 `/ByteRange` 字典标记的已签名 PDF → 导入检查 → 断言检测到 `hasDigitalSignature == true` 并触发不可逆提示；普通无证书 PDF 返回 `false`。 |
| `TC-DAT-01` | P0 | U | PLAN §4 T-03 / **反杀 C-01 3小时丢稿** | 编辑 3 页表单（放置文本、签名、勾选框并微调位置）→ 模拟进程强杀后重新打开存储 → 断言 100% 字段、坐标、笔迹路径与页面映射完整无损恢复。 |
| `TC-DAT-02` | P0 | U | PLAN §6 / 档案便携备份恢复 | 导出 Field Vault JSON 备份 → 清空本地档案 → 导入恢复 → 断言所有 Profile 字段与签名路径 100% 复原，损坏 JSON 拒绝覆盖并回滚。 |
| `TC-CHK-01` | P0 | U/A | PLAN §5 IN-01 / 逐页核验槽 | 4 页 PDF 仅填 1、2、3 页未填第 4 页 → 断言 `DocumentInspectionBar` 计算 `filledPages = 3`, `blankPages = [4]`, `hasSignature = false` → 点击第 4 格直跳第 4 页，补签后状态转 `Ready`。 |
| `TC-IAP-01` | P0 | U/A | PLAN §6 / **反杀 C-02, C-03** | 免费状态导出第 1、2 份不同 PDF → 均无水印放行且不弹付费墙；重导同一份文档不扣额度；导出失败不扣额度；导出第 3 份新文档**先弹 Paywall**（含 Pro 列表、动态价格、Unlock、Restore、Privacy），严禁直接拉起付款。 |
| `TC-IAP-02` | P0 | A/D | PLAN §6 / 买断与恢复 | StoreKit Testing / Play Billing 沙盒完成 `com.qunsheng.formdock.pro_unlock` 购买 → 第 3 份立刻放行；重启保持永久解锁；重装点 `Restore Purchases` 恢复。 |
| `TC-L10N-01` | P0 | U | 铁律 7 / 10 语覆盖 | 校验 `en / zh-Hant / zh-Hans / ja / ko / de / fr / es / pt-BR / it` 10 语言键集合 100% 一致、无空值、无未翻译占位符。 |
| `TC-L10N-02` | P0 | A/M | 铁律 7 / 应用内切换 | 首屏点齿轮 → Settings 第 1 行实时切换 `en → zh-Hant → ja → de` 不跳系统设置；4 语截屏无溢出、无截断。 |
| `TC-SET-01` | P0 | A/M | 铁律 7 & AppleID-2 隔离 | Settings 第 1 行 Language、第 2 行 Privacy Policy（`https://bigpump.cc/privacy/`）不滚动可见；全仓 grep 严禁出现 `256btc.com`、`com.lauraco`、`com.noobclaw`、`laura`、`github.com`。 |
| `TC-SHR-01` | P0 | A/M | 铁律 10 / 成果分享卡 | 首屏显眼分享按钮 → 生成 `1080×1350` PNG 统计卡；默认隐藏文件名与个人字段；切换显示开关后卡片更新且与真实数据一致。 |
| `TC-REV-01` | P0 | U | 铁律 13 / 好评引导 | 首启 5 分钟内、报错态、付费墙不弹；完成第 2 份导出且冷却 ≥30 天触发（iOS 两步卡片；Android 直调 Play In-App Review API 无前置筛选卡）。 |
| `TC-UI-01` | P0 | M | 03-UIUX F10/F11/V1–V10 | 动态字体 2.0× 不拆词不溢出、浅/深模式对比度达标、iPhone 竖屏 `UIDeviceFamily=[1]`、首屏 ≤2 次点击开始填表、AppIcon 与 V10 审定 3D PBR 稿逐字节一致。 |
| `TC-OFF-01` | P0 | A/D | PLAN §7 / 纯离线零敏感权限 | 飞行模式全链路跑通；iOS 零相册读权限（仅分享卡存相册写权限 10 语）；Android 源清单仅 `BILLING` 且源码 0 联网 API。 |
