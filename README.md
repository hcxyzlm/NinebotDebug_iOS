# Ninebot Debug iOS

> 本项目基于原作者 **EVWD1337 / 恶世科技（ReaWork）** 开源的 Android 项目 [**NinebotDebug**](https://github.com/EVWD1337/NinebotDebug)（`v2.9.1 / versionCode 85`）进行 iOS 平台原生移植与适配开发，采用 **Swift + SwiftUI + CocoaPods** 实现（iOS 16.0+），完整还原深色工业美学设计与全部核心功能：故障风开屏动画与远程公告、BLE GATT 扫描与 Encryption2 认证、15 套车型 DIS/TFT 固件刷写与 Wi-Fi P2P 高速刷写（含免签名手动连热点模式）、自定义 HSV 调色盘灯效、功率动画/诊断、25 km/h 内存显示开关、MZ3 30 速度软开关与贡献者列表。

---

## 原作者与致谢

本项目是在原 Android 开源项目的基础上进行的 iOS 端移植与二次开发，全部核心协议逆向、Encryption2 / TEA 算法实现、车型固件目录、UI 视觉规范及社区推荐固件资产均源自原作者及原项目社区贡献者的长期积累，特此致谢：

- **原项目仓库**：[https://github.com/EVWD1337/NinebotDebug](https://github.com/EVWD1337/NinebotDebug)
- **原作者 / 团队**：**EVWD1337** · **恶世科技（ReaWork）**
- **原项目基准版本**：`v2.9.1 (versionCode 85)`
- **原项目开源协议**：MIT License（`Copyright (c) 2026 ReaWork`）
- **社区贡献者**：同时感谢原项目「贡献人员」列表中的全部 11 位社区贡献者在车型适配、固件提供与实车验证方面的付出。

---

## 集成的 GitHub 开源库（CocoaPods）

见 [`Podfile`](Podfile) 与 [`Podfile.lock`](Podfile.lock)（静态链接 `use_frameworks! :linkage => :static`）：

| 开源库 | GitHub 仓库 | 已锁定版本 | 用途 |
| :--- | :--- | :---: | :--- |
| **KeychainAccess** | `https://github.com/kishikawakatsumi/KeychainAccess` | `4.2.2` | 替代 AndroidKeyStore，按车辆 14 位 SN 硬件加密存储 Encryption2 16B 配对密钥 |
| **ZIPFoundation** | `https://github.com/weichsel/ZIPFoundation` | `0.9.21` | 纯 Swift ZIP 归档校验，离线核验 TFT v607 / D2X5 固件内层 ZIP 完整性 |
| **SwiftyBeaver** | `https://github.com/SwiftyBeaver/SwiftyBeaver` | `2.1.1` | 轻量纯 Swift 结构化日志框架，采集并实时呈现 BLE / OTA 运行记录 |

底层硬件与安全能力直接采用 Apple 原生框架：
- **CoreBluetooth**：Nordic UART / Ninebot 双 GATT 服务自动匹配、`canSendWriteWithoutResponse` 原生背压流控、依据 `maximumWriteValueLength` 自适应 DIS 224B 4KB 扇区对齐高速模式或 128B 兼容模式。
- **Network.framework + NetworkExtension**：支持**手动连热点免签名高速模式**（通过 BLE 读取车机 SSID/密码后在系统设置连接热点，无需 `Hotspot Configuration` 权限，免费 Apple ID 即可用）与 `NEHotspotConfigurationManager` 自动加入模式；统一走 `NWConnection(requiredInterfaceType: .wifi)` 避免 4G/5G 蜂窝网络抢路由，直连 `192.168.1.1:16868` 执行 128 包滑动窗口高速刷写；失败支持重试或一键回退 BLE 兼容模式。
- **CommonCrypto + CryptoKit**：硬件加速实现 Encryption2（Initial XOR + AES-128 CTR / 4B CBC-MAC + SHA-1）与 SHA-256 / MD5 校验。

---

## 目录结构

```text
NinebotDebug_iOS/
├── Podfile                                       # CocoaPods 依赖清单（KeychainAccess / ZIPFoundation / SwiftyBeaver）
├── Podfile.lock                                  # 锁定后的 Pod 依赖版本
├── NinebotDebug.xcworkspace/                     # CocoaPods 生成的工作区（请始终打开此文件）
├── NinebotDebug.xcodeproj/                       # Xcode iOS 工程（NinebotDebug App + NinebotDebugTests 目标）
├── Pods/                                         # CocoaPods 第三方库目录（Git 忽略，执行 pod install 生成）
├── NinebotDebugApp/
│   ├── Core/
│   │   ├── Crypto/
│   │   │   ├── NinebotEncryption2.swift          # Encryption2 Initial XOR + AES-CTR / 4B CBC-MAC
│   │   │   ├── NinebotTea.swift                  # 32 轮动态密钥滚动 TEA-CBC 固件加解密
│   │   │   └── PairingKeyStore.swift             # KeychainAccess 安全存储（按 SN 索引）
│   │   ├── Protocol/
│   │   │   ├── EncryptedNotificationBuffer.swift # 5A A5 密文分片重组与粘包拆分
│   │   │   ├── FrameCodec.swift                  # 明文帧构造、IAP CRC、4KB 扇区对齐分包器
│   │   │   ├── VehicleModelCatalog.swift         # 19 组 SN 前四位车型映射表与 2PDA 冲突保护
│   │   │   ├── FirmwareCatalog.swift             # 15 套车型方案（含 VZ MIX / MZ1 30）、精确大小/SHA-256 白名单与 TFT 黑名单
│   │   │   ├── FirmwareVerifier.swift            # SHA-256 + TEA + ZIPFoundation 校验
│   │   │   ├── ExtensionProtocols.swift          # 0xF0 / 0xF1 / 0xF4 / 0xF5 / 0xF7 扩展协议
│   │   │   └── ThrottleLightingProtocol.swift    # 0xF2 / 0xF3 油门爆闪与原始通道协议
│   │   ├── Transport/
│   │   │   ├── VehicleBleClient.swift            # CoreBluetooth 全功能蓝牙客户端
│   │   │   ├── TftWifiOtaClient.swift            # Wi-Fi P2P SoftAP + NWConnection TCP OTA
│   │   │   └── DiagnosticLogger.swift            # SwiftyBeaver 日志存储与 UI 实时订阅
│   │   └── Support/
│   │       ├── VersionChecker.swift              # Gitee version.json 远程更新 + 7 天缓存 + 寻犬公告 + 贡献者元数据
│   │       ├── PowerDiagnosticPoller.swift       # 单并发轮询器、线性退避与 drain 协调
│   │       └── EtaEstimator.swift                # 0.82/0.18 EMA 动态剩余时间估算
│   ├── Components/
│   │   ├── DesignSystem.swift                    # 深色工业主题 (#101216/#191C22/#EE4B58)、3×14pt 红条标题、折叠卡片、自绘滑杆
│   │   └── LightingColorPanelView.swift          # 自绘 2D HSV 色域 + 色相条 + HEX 输入 + 8 预设色块
│   ├── ViewModels/VehicleSessionViewModel.swift  # 全链路状态编排、二次确认、防息屏与 Wi-Fi 降级
│   ├── Views/
│   │   ├── SplashContainerView.swift             # 开屏容器、远程公告 5s 倒计时与 2.9.1 版本更新流
│   │   ├── GlitchSplashView.swift                # 2100ms 故障风开屏动画（RGB 色差、Logo 撕裂条、遮挡噪块与恢复进度条）
│   │   ├── RootTabView.swift                     # 顶栏版本号徽章 (2.9.1)、常驻状态/进度条与自绘底部导航
│   │   ├── VehicleView.swift                     # 车辆连接主卡、车型选择、MZMIX2024 灯光/诊断、MZ3 30 开关
│   │   ├── FirmwareView.swift                    # 精选 DIS 菜单配套固件 v14 TFT R4 + TFT v19.4 配套提示 + 四折叠区
│   │   ├── LightingEditorSheet.swift             # P 档/行车灯全屏编辑器（5 模式 + 1-10 Hz + 双色面板）
│   │   ├── PowerPeakSheet.swift                  # 功率动画全屏页（44pt 峰值读数 + 阈值 + 爆闪 + 重新学习）
│   │   ├── PowerDiagnosticSheet.swift            # 功率诊断全屏页（52pt raw 读数 + 回执老化检测）
│   │   ├── DisplayCapSheet.swift                 # 0xF7 v2 25 km/h 显示上限内存开关
│   │   ├── ManualWifiHotspotSheet.swift          # TFT 手动连热点高速引导页（免 Hotspot Configuration 权限）
│   │   ├── SettingsAndLogsView.swift             # 设置页、开源声明与完整日志面板
│   │   └── ContributorsView.swift                # 11 位贡献者与红底圆角首字母头像列表
│   └── Resources/
│       ├── Assets.xcassets/                      # AppIcon (1024×1024)、AppIconEye、LostDog
│       └── Firmware/                             # 41 个内置推荐固件 .bin 资产
├── NinebotDebugTests/                            # 26 项 Xcode 原生 XCTest 单元测试（与 Android 向量对齐）
└── docs/test-cases/                              # QA 测试用例与实测报告
```

---

## 快速构建与调试

```bash
# 1. 安装 CocoaPods 依赖并生成 NinebotDebug.xcworkspace
pod install --no-repo-update

# 2. 在 iOS Simulator 上构建并运行全部 26 项 XCTest 单元测试（含全量 15 套车型 / 33 个推荐固件校验）
xcodebuild -workspace NinebotDebug.xcworkspace \
           -scheme NinebotDebug \
           -configuration Debug \
           -destination "platform=iOS Simulator,name=iPhone 17 Pro" \
           CODE_SIGNING_ALLOWED=NO test
```

> **重要**：请始终双击打开 **`NinebotDebug.xcworkspace`**（不要直接打开 `NinebotDebug.xcodeproj`）。在 **Signing & Capabilities** 选择 Apple Developer Team 后连接实体 iPhone 即可真机运行调试；使用免费 Apple ID 移除 `Hotspot Configuration` 后，选择 **“Wi-Fi 高速写入（手动连热点 · 推荐）”** 依然可以享受完整的 128 包窗口 Wi-Fi 高速刷写 TFT。

---

## 免责声明与安全须知

1. **仅限学习与个人设备调试**：本软件及源代码仅供个人技术研究、学习交流及自有设备的本地维护与调试使用，严禁用于任何商业倒卖、非法改装或违反所在地法律法规的用途。
2. **刷写风险自担**：向车辆仪表控制器（DIS）或显示屏（TFT）写入固件属于高风险底层操作。刷写前请务必确认**车型代号、目标板 ID 与固件包严格匹配**，并保持车辆电量充足、手机靠近车辆且切勿中途断电。因误刷、断电、固件不兼容或使用第三方未知固件导致的仪表变砖、车辆无法启动、功能异常、失去官方保修或任何直接/间接财产与人身损失，均由使用者自行承担，本项目维护者及原作者不承担任何责任。
3. **遵守交通法规**：使用本工具进行的任何参数或显示调整，均不得用于规避当地道路交通安全法规与车辆管理规定；请严格遵守当地限速与安全骑行规范。
4. **完全免费，谨防受骗**：本项目秉承原项目免费开源原则，**不以任何形式收费**。任何渠道的付费贩卖、代刷收费或二次打包盈利行为均与本项目及原作者无关，请勿付费获取。
5. **第三方固件与知识产权**：自定义固件请使用者自行核验来源、完整性与合法授权。`Ninebot`、`Segway` 及相关品牌名称、车型标识与原厂固件知识产权均归各自权利人所有；本仓库应用源码沿用原项目的 **MIT License**。
