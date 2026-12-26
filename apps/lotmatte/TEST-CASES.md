# LotMatte — TEST-CASES（端到端验收用例）

| 用例编号 | 级别 | 类型 | 对应痛点/铁律 | 验证内容与通过标准 |
|---|---|---|---|---|
| `TC-PNG-01` | P0 | U/A | `C-03` & `C-04` | 对合成商品图执行抠图并导出透明 PNG：重新解码导出的 PNG 文件，断言像素格式含真实 Alpha 通道、4 个背景角落 `alpha == 0`、主体中心 `alpha == 255`、且半透明边缘像素经 De-Halo 净化无黑色预乘污染。 |
| `TC-PNG-02` | P0 | U/A | 统一电商白底 | 切换至 `Pure White` + `1:1` + `80%` 主体占比导出，重新解码输出图断言尺寸为正方形、背景角落 RGB 为 `(255,255,255)`、主体居中且完整保留不裁切。 |
| `TC-BAT-01` | P0 | U/A | `C-01` 串行批处理 | 批量加入 12+ 张测试图执行串行处理，断言逐张推进、单张失败时其余项继续完成并支持 `Retry Failed`、批量 ZIP 导出解压后文件数与自定义 SKU 命名（`prefix-001.png`）100% 匹配。 |
| `TC-REF-01` | P0 | U/A | 边缘精修与撤销 | 在边缘精修画布应用 `Keep` 与 `Erase` 笔刷后验证蒙版对应区域 Alpha 发生变化，执行 `Undo` 恢复精确一致，且原图文件 SHA-256 零变化。 |
| `TC-DAT-01` | P0 | U/A | 断点持久化 | 批量处理并修改参数后重启 App（重读持久化存储），队列项目、处理状态、SKU 前缀与自定义蒙版状态 100% 保留。 |
| `TC-IAP-01` | P0 | U/A | `C-02` & 铁律 4 | 免费用户可导出 5 张无水印图（透明 PNG/白底均可）；第 6 张触发付费页（绝不直接弹系统付款），重试同一张不重复扣额度。 |
| `TC-IAP-02` | P0 | U/A | StoreKit 2 / Billing | 沙盒购买 `com.qunsheng.lotmatte.pro_unlock` 后解锁无限批处理与 ZIP 导出；恢复购买后持久生效；待处理交易（pending）绝不提前放行。 |
| `TC-SHR-01` | P0 | U/A | 铁律 10 分享卡 | 生成 1080×1350 PNG 分享卡，断言默认 `Hide Filenames = true`、实际输出尺寸严格 `1080×1350`、首屏可见 `Share` 入口。 |
| `TC-REV-01` | P0 | U/A | 铁律 13 好评引导 | 首次启动 5 分钟内、报错态、付费墙不弹；完成首次批处理导出且满冷却条件（≥30 天）后满足触发条件。 |
| `TC-L10N-01` | P0 | U/A | 铁律 7 10 国语言 | iOS 10 套 `.lproj`（`Localizable` + `InfoPlist`）与 Android 10 套 `values-*` 键集 100% 对齐无空值；Settings 第 1 行 `Language`、第 2 行 `Privacy Policy`（`https://bigpump.cc/privacy/`）首屏可见；`en/zh-Hant/ja/de` 与 2.0× 大字截屏零截断。 |
| `TC-ISO-01` | P0 | A | AppleID-2 隔离 | 全仓 grep 0 命中 `256btc.com`/`com.lauraco`/`com.noobclaw`/`laura`/`github.com`/`upgeo.ai`；iOS `UIDeviceFamily=[1]`、无相册读权限；Android 源清单仅 `BILLING` 且零联网 API。 |
