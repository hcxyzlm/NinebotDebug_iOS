# NinebotDebug_iOS 全功能、深色 UI 与 CocoaPods 架构测试用例

- **日期**：2026-12-21（初版 2026-12-17）
- **涉及仓库 / 模块**：`/Users/zhuolm002/Github/NinebotDebug_iOS`（`Podfile`、`Podfile.lock`、`NinebotDebug.xcworkspace`、`NinebotDebug.xcodeproj`、`NinebotDebugApp/Core`、`NinebotDebugApp/Views`、`NinebotDebugTests`）
- **关联需求 / 方案 / Issue**：移除 Swift Package Manager (`Package.swift` / `NinebotCore`)，改为标准 **CocoaPods** 架构接入第三方开源库（`KeychainAccess`、`ZIPFoundation`、`SwiftyBeaver`），所有核心协议与业务代码直编入 `NinebotDebug` App Target，单元测试迁入原生 `NinebotDebugTests` XCTest Target，保持全功能与深色工业 UI 无损。
- **改动摘要**：
  1. 彻底删除 `Package.swift`、`Package.resolved`、`.swiftpm/`、`.build/` 及 `project.pbxproj` 中的全部 SwiftPM 引用。
  2. 将原 `Sources/NinebotCore/*` 迁入 `NinebotDebugApp/Core/`（16 个文件），原 `Tests/NinebotCoreTests/*` 迁入原生 `NinebotDebugTests/`（5 个测试文件），以 `@testable import NinebotDebug` 直接测试 App Target。
  3. 新增 `Podfile`（`platform :ios, '16.0'`、`use_frameworks! :linkage => :static`），通过 GitHub 直连标签引入 `KeychainAccess (v4.2.2)`、`ZIPFoundation (0.9.21)` 与 `SwiftyBeaver (2.1.1)`（替代 `swift-log`），并执行 `pod install --no-repo-update` 生成 `Podfile.lock` 与 `NinebotDebug.xcworkspace`。
  4. 同步修复 `TftWifiOtaClient.swift` 与 `VehicleSessionViewModel.swift` 中的 Swift 6 并发捕获告警，在 `iPhone 18 Pro (iOS 27.0)` 模拟器上实现 **零告警** 编译及 **20 / 20** 全部 XCTest 通过。

---

## 1. 自动化测试覆盖与执行结果

| 测试文件 / Harness | 覆盖场景 | 执行命令 | 执行结果 |
| :--- | :--- | :--- | :--- |
| CocoaPods 依赖解析与工作区集成 | 通过 `Podfile` 拉取 `KeychainAccess 4.2.2`、`SwiftyBeaver 2.1.1`、`ZIPFoundation 0.9.21`，生成 `Podfile.lock`、`Pods/` 与 `NinebotDebug.xcworkspace` | `cd /Users/zhuolm002/Github/NinebotDebug_iOS && pod install --no-repo-update` | 通过（3/3 Pods 安装完成，生成 `NinebotDebug.xcworkspace`） |
| `NinebotDebugTests/NinebotEncryption2Tests.swift` | Initial XOR 预通信加解密、AES-CTR + 4B CBC-MAC 向量、任意切分点/单字节分片/粘包重组、MAC 篡改检测、Counter/Session 异常边界、`InMemoryPairingKeyStore` 存取删 | `xcodebuild -workspace NinebotDebug.xcworkspace -scheme NinebotDebug -configuration Debug -destination "platform=iOS Simulator,id=2F5F94B3-3626-4EE2-93CA-D88095B12DAB" CODE_SIGNING_ALLOWED=NO test` | 通过（4/4） |
| `NinebotDebugTests/NinebotTeaAndFirmwareTests.swift` | 跨 1024B 动态密钥滚动的 TEA 加解密、从 `NinebotDebug.app` Bundle 读取全量 15 套车型全部 33 个内置推荐 `.bin` 资产（含 2.9.1 新增 `VZ MIX`、`MZ1 30`、`DIS v14 TFT R4` 与 `TFT v19.4`）进行大小/SHA-256/TEA 校验、`ZIPFoundation` 验证 TFT v607 8 个 ZIP 条目、TFT v19.4 `RAW4TFT` 头与明文 SHA-256 验证、黑名单 TFT 拦截 | 同上 | 通过（3/3） |
| `NinebotDebugTests/ExtensionProtocolsTests.swift` | 车型 SN 前缀匹配与 `2PDA` 不自动切换、`NBNavi*` 过滤、DIS 224B 严格 4KB Flash 扇区对齐、`0xF0`/`0xF1`/`0xF4`/`0xF5`/`0xF7` 协议编解码、Wi-Fi TCP 明文帧校验和 | 同上 | 通过（6/6） |
| `NinebotDebugTests/PollerAndEtaTests.swift` | `PowerDiagnosticPoller` 单并发轮询与暂停、`EtaEstimator` 0.82/0.18 EMA 估算与格式化、`DiagnosticLogStore`（`SwiftyBeaver`）日志缓冲上限与顺序 | 同上 | 通过（3/3） |
| `NinebotDebugTests/VersionCheckerAndThrottleTests.swift` | `version.json` 解析、字面量布尔 `fd` 强校验（拒绝 `"true"`/`1`/空内容）、强制更新、非 HTTPS 链接拦截、7 天缓存过期、`0xF2`/`0xF3` 油门协议边界、11 位贡献者列表与 `GlitchSplashTimeline` 2100ms 关键帧/恢复进度曲线验证 | 同上 | 通过（5/5） |
| `NinebotDebugTests/ManualWifiHotspotTests.swift` | `TftTransportMode` 三通道语义（`.wifiManual`/`.wifiAuto`/`.ble`）、`ManualWifiHotspotPrompt` 有密/开放热点格式化、错误分类（`hotspotJoinFailed` 自动切手动引导页、`tcpFailed` 保留凭证支持手动重试、无凭证仅回退 BLE）、`autoJoinHotspot: false` 入口空 SSID/空固件校验与取消清理 | 同上 | 通过（5/5） |
| 产物与无残余检查 | 校验 `NinebotDebug.app` 含 `Assets.car` (2.5M) 与全部 41 个 `Firmware/*.bin`；校验 `project.pbxproj`、`.gitignore` 与源码无任何 `Package.swift` / `SwiftPackage` / `NinebotCore` 残余 | `ls` / `grep` 校验 + 编译告警统计 | 通过（零编译告警、零 SwiftPM 残余、41 个固件资源完整打包） |

> 合计：`xcodebuild -workspace NinebotDebug.xcworkspace ... test` **26 / 26 全部通过（12.78s，零编译告警，`** TEST SUCCEEDED **`）**。涉及实体 iPhone 蓝牙射频、系统 Wi-Fi 热点切换及实车交互的场景在下表标记为「人工」。

---

## 2. 功能与回归测试用例矩阵

优先级定义：
- **P0**：阻塞工程集成、真机调试、启动流或实车刷写的核心主流程，必测
- **P1**：重要边界、异常容错、状态组合、自绘控件交互与核心回归，提测必测
- **P2**：边缘兼容、弱依赖场景、视觉细节抽测

| 编号 | 优先级 | 分类 | 场景描述 | 前置条件 | 操作步骤 | 预期结果（可判定） | 验证方式 |
| :--- | :---: | :--- | :--- | :--- | :--- | :--- | :---: |
| TC-00 | P0 | 工程与构建 | CocoaPods 工作区冷拉取、静态链接与 XCTest 宿主运行 | 本机安装 Xcode 与 CocoaPods 1.16+ | 1. 执行 `pod install --no-repo-update`<br>2. 打开 `NinebotDebug.xcworkspace` 执行 Build 与 Test（⌘U） | 无 SwiftPM 解析步骤；`KeychainAccess`/`ZIPFoundation`/`SwiftyBeaver` 静态链接成功；`NinebotDebug` 零告警编译且 26/26 `NinebotDebugTests` 全绿 | 自动 |
| TC-01 | P0 | 主流程 | 故障风开屏动画、远程公告 5 秒解锁与 2.9.1 更新公告流 | 冷启动 App（正常模式与开启“减弱动态效果”分别验证） | 1. 启动 App 观察 2100ms `GlitchSplashView`（眼标 RGB 分离、撕裂条、“九号调试”切片与底部进度条、“恶世科技”）<br>2. 若远端 `fd == true`，观察寻犬公告 5 秒倒计时<br>3. 确认 2.9.1 更新公告与免责声明 | 动画在 2.1s 内完成三段故障峰值（720/920/1110ms）与恢复条；开启减弱动态效果直接定格完成态；5 秒后可关闭寻犬弹窗；2.9.1 公告准确提示 TFT v19.4 与 DIS v14 TFT R4 配套刷写 | 自动（关键帧/解析）+ 人工（UI） |
| TC-02 | P0 | 主流程 | CoreBluetooth 扫描过滤、自动选型、首次配对与 Keychain 重连 | iPhone 真机开启蓝牙，车辆通电距离 < 2m | 1. 点击“扫描车辆”并连接目标车<br>2. 点击“配对认证”并在 60 秒内按下车端按键<br>3. 断开后再次连接 | `NBNavi*` 自动过滤；`0WDA`/`4LDA`/`36DC`/`36DB`/`0MDA` 自动切换车型方案；首次配对密钥经 CocoaPods `KeychainAccess` 存入 Keychain，二次连接自动登录 | 人工 |
| TC-03 | P0 | 主流程 | DIS 自适应 224B/128B 刷写与强制二次确认 | 已完成 BLE 认证，展开“原厂恢复”或“其他固件” | 1. 点击推荐 DIS 固件行<br>2. 核对一级确认弹窗文件/SHA-256 信息后点下一步<br>3. 确认二级弹窗 | 写入期间屏幕常亮，底部显示 5pt 绯红进度条与动态 EMA 剩余时间；`maxWrite >= 237` 走 224B 4KB 扇区对齐模式，否则走 128B；完成后 `IAP CRC` 通过并发送 `IAP RESET` | 自动（分包/校验）+ 人工（实车） |
| TC-04 | P0 | 主流程 | TFT Wi-Fi P2P 手动连热点高速刷写（免 Hotspot Configuration 权限） | 免费 Apple ID 签名（已移除 `Hotspot Configuration`），已 BLE 认证 | 1. 点击 TFT 固件，选择“Wi-Fi 高速写入（手动连热点 · 推荐）”并完成二次确认<br>2. 在 `ManualWifiHotspotSheet` 点击复制密码、点击“打开系统设置”手动连接车机 SSID<br>3. 切回 App 点击“已连接热点，开始高速写入” | BLE 读出车机 `SSID`/`密码`/`192.168.1.1:16868` 并完整展示；点开始后跳过 `NEHotspotConfigurationManager`，直接经 `NWConnection(.wifi)` 以 128 包滑动窗口高速写入并发送 `IAP RESET` | 自动（状态机/模型）+ 人工（实车） |
| TC-04b | P1 | 异常/容错 | 自动加入热点失败无缝转手动引导 + TCP 失败重试 / 回退蓝牙 | 未启用 `Hotspot Configuration` 时选“自动加入热点”；或未连上热点直接点“开始高速写入” | 1. 选“Wi-Fi 高速写入（自动加入热点）”观察权限报错后的跳转<br>2. 故意不连车机热点直接点“已连接热点，开始高速写入”<br>3. 在失败弹窗分别测试“手动连热点重试 Wi-Fi”与“改用蓝牙写入” | 自动加入失败时不卡死，自动弹出带黄色提示横幅与已读取凭证的 `ManualWifiHotspotSheet`；TCP 失败后弹窗提供“手动连热点重试 Wi-Fi”（无需重读 BLE）和“改用蓝牙写入”无缝切入 BLE `trans_mode=5` | 自动（状态机）+ 人工（实车） |
| TC-05 | P1 | 边界/状态组合 | 自绘 HSV 调色盘（P 档/行车灯）5 模式与双色自动避重 | `MZMIX2024` 已认证，进入“P 档灯”或“行车灯”全屏编辑页 | 1. 拖动 2D 饱和度/明度色域与底部色相条<br>2. 手动输入 6 位 HEX（如 `27B8FF`）及非法字符<br>3. 依次切换常亮/爆闪/呼吸/交替/彩虹 5 模式 | 色块预览与 HEX 双向同步，非法字符被过滤；爆闪显示 1–10 Hz 滑杆；交替自动确保颜色2与颜色1不撞色并展示双调色盘；彩虹隐藏调色盘；行车灯页显示“功率触发灯效 >”入口 | 人工 |
| TC-06 | P1 | 主流程 | 功率动画（`0xF5`）与功率诊断（`0xF4`）实时轮询与老化检测 | `MZMIX2024` 刷入灯效 v14 并完成认证 | 1. 在行车灯页点“功率触发灯效”进入功率动画页<br>2. 调整阈值与模式后点“应用设置”，再点“更多选项 -> 重新学习峰值”<br>3. 打开“功率诊断”点“开始读取”并模拟 2.5s 无新包 | 写入/清除峰值前先排空在途轮询避免 BLE 冲突，回执一致后自动恢复轮询；超过 2.5 秒无新回执时大号读数自动置为 `—` 并提示“等待更新” | 自动（协议/轮询）+ 人工（实车） |
| TC-07 | P1 | 主流程 | 25 km/h RAM 显示开关（`0xF7 v2`）与 MZ3 30 速度软开关（`0xFE`） | 分别连接对应车型并认证 | 1. MZMIX2024 点击“修复仪表25显示漏洞”切换开启/关闭<br>2. MZ3 30 切换“解锁实际速度显示”开关 | `0xF7` 写入后执行第二次独立回读确认，一致才更新状态；`0xFE` 写后延迟 150ms 回读校验 `0x5A01`/`0x5A00` 并更新状态文案 | 自动（协议）+ 人工（实车） |
| TC-08 | P1 | 异常/容错 | BLE Notify 分片/粘包重组、MAC 篡改拦截、黑名单固件拦截与 `SwiftyBeaver` 日志缓冲 | 运行 `NinebotDebugTests` 或使用“本地文件 -> 选择 TFT” | 1. 运行 `NinebotEncryption2Tests`、`NinebotTeaAndFirmwareTests` 与 `PollerAndEtaTests`<br>2. 尝试导入黑名单 TFT 固件 | 任意切分点/单字节/双帧粘包重组通过，密文篡改 1 bit 即 MAC 失败；黑名单 TFT 固件拦截；`DiagnosticLogStore` 通过 `SwiftyBeaver` 正常记录并按 FIFO 维持容量上限 | 自动 |
| TC-09 | P2 | 兼容性与视觉 | 深色工业 UI 还原度、设置页开源声明与 11 位贡献者页 | 在不同尺寸 iPhone（SE / Pro / Pro Max）运行 | 1. 检查顶栏 `NINEBOT DEBUG` + `2.9.1` 徽章、3×14pt 绯红小节标、自绘底部导航切换动效<br>2. 进入“设置 -> 关于 / 贡献人员”核对 `2.9.1 (Build 85)` 与 11 位成员头像<br>3. 核对“开源组件声明”与“运行记录”复制/清空 | 暗色背景 `#101216`、卡片 `#191C22`、强调色 `#EE4B58` 无割裂白底；开源组件声明准确展示 `KeychainAccess (CocoaPods 4.2.2)`、`ZIPFoundation (CocoaPods 0.9.21)`、`SwiftyBeaver (CocoaPods 2.1.1)` | 人工 |
| TC-10 | P0 | 主流程 | 2.9.1 新增车型方案（VZ MIX / MZ1 30）与 MZMIX2024 配套菜单固件提示 | 打开“固件中心”页面切换车型方案 | 1. 选择 `MZMIX2024`，核对精选卡标题与“其他固件”中 `TFT · 菜单固件 v19.4` 下方红色提示<br>2. 依次切换到 `VZ MIX` 与 `MZ1 30` 检查原厂恢复、解速（+KW）标签与 TFT 禁用态 | `MZMIX2024` 展示 `DIS 菜单配套固件 v14 TFT R4` 及 `TFT 菜单固件 v19.4` 红字配套提醒；`VZ MIX` 与 `MZ1 30` 原厂及解速项均带橙色“第三方上传”徽章，且 TFT 行显示暂无内置固件 | 自动（目录/SHA-256/TEA）+ 人工（UI） |

---

## 3. 回归风险与提测注意事项

- **高风险点**：
  - 切换为 CocoaPods 后，打开工程**必须双击 `NinebotDebug.xcworkspace`**（直接打开 `.xcodeproj` 会因缺少 `Pods` target 导致链接失败）。
  - 当前环境访问 `cdn.cocoapods.org` 会返回 403，因此 `Podfile` 采用 GitHub 直连 `:git =>` + `:tag =>` 方式，拉取依赖请执行 `pod install --no-repo-update` 避免触发 trunk CDN 同步。
  - `PowerPeakSheet` 与 `PowerDiagnosticSheet` 在页面关闭（`onDisappear`）或蓝牙断连时必须立刻暂停 `PowerDiagnosticPoller`，防止后台残余轮询占用 BLE 独占锁。
  - iOS `CoreBluetooth` 由系统自动协商 MTU，实车首次连接请在“运行记录”核对 `maxWriteWithoutResponse` 数值（`>= 237` 走 224B 扇区对齐高速模式，否则自动走 128B 兼容模式）。
- **环境与签名准备**：
  - 打开 `NinebotDebug.xcworkspace` 选择开发 Team 后连接实体 iPhone 运行；免费 Apple ID 请在 `Signing & Capabilities` 临时移除 `Hotspot Configuration` Capability（不影响 BLE 全部功能，TFT 可手动连热点或直接走 BLE 写入）。
- **未覆盖 / 环境限制说明**：
  - 当前环境无实体 iPhone 与真实九号车辆硬件，实车射频与真机 UI 联调项（TC-01~07、TC-09）需接入实体设备验证；全部加密、分包、TEA、ZIPFoundation、SwiftyBeaver 日志、版本解析与全量 29 个内置推荐固件已通过 `xcodebuild -workspace NinebotDebug.xcworkspace ... test` 在 iOS Simulator 上 100% 自动化覆盖。

---

## 4. 变更记录

| 日期 | 变更说明 |
| :--- | :--- |
| 2026-12-17 | 初版测试用例（覆盖 `NinebotDebug_iOS` 工程创建、GitHub 开源库集成、16 项 XCTest 与 Xcode iOS Simulator 构建验证） |
| 2026-12-18 | 补全全部剩余功能与高保真深色 UI 还原（开屏/远程公告、自绘 HSV 调色盘、功率动画 `0xF5`、功率诊断 `0xF4`、25 km/h 开关、油门协议 `0xF2/0xF3`、11 位贡献者页、品牌图标资源），单元测试增至 20/20 全部通过 |
| 2026-12-18 | 架构切换为纯 CocoaPods（移除 `Package.swift` / `NinebotCore`，新增 `Podfile` + `NinebotDebug.xcworkspace` + 原生 `NinebotDebugTests` Target，以 `SwiftyBeaver 2.1.1` 替代 `swift-log`，保留 `KeychainAccess 4.2.2` 与 `ZIPFoundation 0.9.21`），零告警编译且 `xcodebuild test` 20/20 全部通过 |
| 2026-12-18 | 新增 TFT Wi-Fi P2P 手动连热点高速写入模式（`TftTransportMode.wifiManual` + `ManualWifiHotspotSheet` + 自动加入失败无缝降级手动引导 + TCP 失败重试），免费 Apple ID 无需 `Hotspot Configuration` 权限即可全速 Wi-Fi 刷写 TFT；新增 5 项 `ManualWifiHotspotTests`，总计 25/25 全部通过（零编译告警） |
| 2026-12-18 | 恢复 `NinebotDebugApp/NinebotDebug.entitlements` 中的 `com.apple.developer.networking.HotspotConfiguration` 权限用于真机自动连热点调试（自动加入与手动连热点模式同时保留），`plutil -lint` 与 25/25 `xcodebuild test` 全部通过 |
| 2026-12-21 | 同步 Android 上游 `v2.9.1 (Build 85)` 全部更新：移植 `GlitchSplashView`（2100ms 故障风开屏动画）与 2.9.1 启动更新公告，升级 MZMIX2024 配套固件（`DIS v14 TFT R4` + `TFT v19.4` + 配套提示），新增 `VZ MIX` 与 `MZ1 30` 车型方案及 4 个第三方 `.bin` 固件（共 15 车型 / 41 个 `.bin`）；新增 `GlitchSplashTimeline` 及 2.9.1 全量固件测试，26/26 全部通过（零编译告警） |
