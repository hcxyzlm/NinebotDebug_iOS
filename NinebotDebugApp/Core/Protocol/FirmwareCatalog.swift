import Foundation

public enum FirmwareTargetBoard: String, Codable, Sendable {
    case dis = "DIS"
    case tft = "TFT"

    public var boardId: UInt8 {
        switch self {
        case .dis: return NinebotProtocol.disBoardId
        case .tft: return NinebotProtocol.tftBoardId
        }
    }
}

public enum FirmwareProfile: String, CaseIterable, Identifiable, Sendable {
    case mzmix2024 = "MZMIX2024"
    case mzmax2025 = "MZMAX2025"
    case mz330 = "MZ3 30"
    case fz330 = "FZ330"
    case fz3110 = "Fz3 110"
    case mmax2110P = "Mmax2 110P"
    case mmax110Mk2 = "MMax110MK2"
    case mzmix25 = "MZ MIX 25"
    case f2z110 = "F2z 110"
    case f2z110Max = "F2z 110 Max"
    case cz90 = "Cz90"
    case nzmix = "NZMIX"
    case f90m = "F90M / 老款 FZMix"
    case vzmix = "VZ MIX"
    case mz130 = "MZ1 30"

    public var id: String { rawValue }
    public var supportsMzMixLighting: Bool { self == .mzmix2024 }
    public var supportsMz3SpeedToggle: Bool { self == .mz330 }
}

public struct FirmwareAssetDescriptor: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let fileName: String
    public let expectedSize: Int
    public let expectedSha256: String
    public let targetBoard: FirmwareTargetBoard
    public let isStockRecovery: Bool
    public let isThirdParty: Bool

    public init(
        id: String,
        title: String,
        subtitle: String,
        fileName: String,
        expectedSize: Int,
        expectedSha256: String,
        targetBoard: FirmwareTargetBoard,
        isStockRecovery: Bool = false,
        isThirdParty: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.fileName = fileName
        self.expectedSize = expectedSize
        self.expectedSha256 = expectedSha256.lowercased()
        self.targetBoard = targetBoard
        self.isStockRecovery = isStockRecovery
        self.isThirdParty = isThirdParty
    }
}

/// Complete firmware catalog matching Android `VehicleHandshakeActivity.java` v2.9.0 (versionCode 84).
public enum FirmwareCatalog {
    public static let removedTftSha256Blacklist: Set<String> = [
        "118da1b5c89878569c3b4229da0189fb0aa76cfa2024732cd48f87e06ab3772b",
        "307c516bbffe4619661948175d943a4b8e32e494b2f229700e60fc4a478266c9",
        "f5c44dda8567b282472304ea97029e3a687de30df9f527a8e92e6b085e040389"
    ]

    public static func isRemovedTftFirmware(sha256: String) -> Bool {
        removedTftSha256Blacklist.contains(sha256.lowercased())
    }

    public static func disAssets(for profile: FirmwareProfile) -> [FirmwareAssetDescriptor] {
        switch profile {
        case .mzmix2024:
            return [
                FirmwareAssetDescriptor(
                    id: "mzmix2024-dis-speed",
                    title: "仅写入速度解锁",
                    subtitle: "DIS v601 · 只解除仪表速度显示上限",
                    fileName: "DIS_WMDLB25FKA0960_v601_speed.bin",
                    expectedSize: 385_024,
                    expectedSha256: "896707acff852ba2c8902ad6c9b424690130e72b3b2f5094ea0f0b3939b99973",
                    targetBoard: .dis
                ),
                FirmwareAssetDescriptor(
                    id: "mzmix2024-dis-lighting-v14",
                    title: "DIS 菜单配套固件 v14 TFT R4",
                    subtitle: "P 档 / 行车灯 / 功率爆闪 (1–10 Hz) · 配套 TFT v19.4 设置通讯",
                    fileName: "DIS_v601_v4_Lighting_BLE_v14_Settings_TFT_R4_blueEncrypt.bin",
                    expectedSize: 392_968,
                    expectedSha256: "77c36de59ecd2dcea6e660bf70fddbd4611982922536879fa5ba96feeff4fd5c",
                    targetBoard: .dis
                ),
                FirmwareAssetDescriptor(
                    id: "mzmix2024-dis-stock",
                    title: "恢复原厂固件",
                    subtitle: "DIS WMDLB25FKA0960 v601 原厂",
                    fileName: "DIS_WMDLB25FKA0960_v601_blueEncrypt.bin",
                    expectedSize: 385_024,
                    expectedSha256: "7b1fe3e991e46bd17ae0f5bfd817efcaa00b94a4c895b58752c1e3742321e6f5",
                    targetBoard: .dis,
                    isStockRecovery: true
                )
            ]
        case .mzmax2025:
            return [
                FirmwareAssetDescriptor(
                    id: "mzmax2025-dis-candidate",
                    title: "候选显示分支（未测试）",
                    subtitle: "第三方用户上传固件 · 尚未实车验证",
                    fileName: "MZMAX2025_DIS_candidate.bin",
                    expectedSize: 412_736,
                    expectedSha256: "1193810dc6e84fab9ebcdbff7bb91c771389c7f80ccad8a0d03e89953274480b",
                    targetBoard: .dis,
                    isThirdParty: true
                ),
                FirmwareAssetDescriptor(
                    id: "mzmax2025-dis-stock",
                    title: "恢复原厂固件",
                    subtitle: "MZMAX2025 复用校验一致的 v3.1.5 原厂 DIS",
                    fileName: "MZMIX25_stock.bin",
                    expectedSize: 412_736,
                    expectedSha256: "10c06f9fb2fafeeefa9d6b5b5f2a23a571afa5b0392d961de9343c7299b835fe",
                    targetBoard: .dis,
                    isStockRecovery: true
                )
            ]
        case .mz330:
            return [
                FirmwareAssetDescriptor(
                    id: "mz330-dis-speed",
                    title: "仅写入速度解锁",
                    subtitle: "MZ3 30 v2.37.8412 速度解锁",
                    fileName: "MZ3_30_speed.bin",
                    expectedSize: 418_104,
                    expectedSha256: "120cae28f60ea52fcf0f595800867916f84127822aebfc741eb09438649a6d24",
                    targetBoard: .dis
                ),
                FirmwareAssetDescriptor(
                    id: "mz330-dis-toggle",
                    title: "写入可控速度显示固件",
                    subtitle: "支持 0xFE 寄存器蓝牙实时切换",
                    fileName: "MZ3_30_speed_toggle.bin",
                    expectedSize: 418_160,
                    expectedSha256: "2525ee29e400560ed312f5c793b0e392b3385cfd13959441069f72be44a22919",
                    targetBoard: .dis
                ),
                FirmwareAssetDescriptor(
                    id: "mz330-dis-stock",
                    title: "恢复原厂固件",
                    subtitle: "MZ3 30 v2.37.8412 原厂",
                    fileName: "MZ3_30_original.bin",
                    expectedSize: 418_104,
                    expectedSha256: "05ce8df3d7e987291254e627da1e5dcac31f27fdbb03bb125ce5d23c099cd1ac",
                    targetBoard: .dis,
                    isStockRecovery: true
                )
            ]
        case .fz330:
            return [
                FirmwareAssetDescriptor(
                    id: "fz330-dis-speed",
                    title: "仅写入速度解锁",
                    subtitle: "FZ330 DIS 61358 显示解锁 v4",
                    fileName: "FZ330_DIS_61358_speed_v4.bin",
                    expectedSize: 404_728,
                    expectedSha256: "911364703f9833233b3b25f21ce02428cae53942d85f029fe1f1bcb85bf0f7f0",
                    targetBoard: .dis
                ),
                FirmwareAssetDescriptor(
                    id: "fz330-dis-stock",
                    title: "恢复原厂固件",
                    subtitle: "FZ330 DIS 61358 原厂",
                    fileName: "FZ330_DIS_61358_stock.bin",
                    expectedSize: 404_728,
                    expectedSha256: "87b9c481a582a1d8f7ee98728470778fda569b98ef75d44415e075ffdbc2d86d",
                    targetBoard: .dis,
                    isStockRecovery: true
                )
            ]
        case .fz3110:
            return [
                FirmwareAssetDescriptor(
                    id: "fz3110-dis-speed",
                    title: "仅写入速度解锁",
                    subtitle: "Fz3 110 DIS v14.1.11 实车验证",
                    fileName: "FZ3_110_DIS_v14_1_11_speed.bin",
                    expectedSize: 412_776,
                    expectedSha256: "50e9ca9994b63bfc79838fe1b64b61970be5cf5f5dddf9264849f0616ccc720e",
                    targetBoard: .dis
                ),
                FirmwareAssetDescriptor(
                    id: "fz3110-dis-stock",
                    title: "恢复原厂固件",
                    subtitle: "Fz3 110 DIS v14.1.11 原厂",
                    fileName: "FZ3_110_DIS_v14_1_11_stock.bin",
                    expectedSize: 412_776,
                    expectedSha256: "6517df9504977b51fd071415f57978ce337fef766abdae7f0cdf4d25277c25d4",
                    targetBoard: .dis,
                    isStockRecovery: true
                )
            ]
        case .mmax2110P:
            return [
                FirmwareAssetDescriptor(
                    id: "mmax2-dis-speed",
                    title: "仅写入速度解锁",
                    subtitle: "Mmax2 110P v6.4.1 · 第三方用户上传固件",
                    fileName: "MMAX2_110P_speed.bin",
                    expectedSize: 431_312,
                    expectedSha256: "0e463517e5e06d547525681e459807b21bc81496dd5c38d7d322e5e330a82641",
                    targetBoard: .dis,
                    isThirdParty: true
                ),
                FirmwareAssetDescriptor(
                    id: "mmax2-dis-stock",
                    title: "恢复原厂固件",
                    subtitle: "Mmax2 110P v6.4.1 原厂",
                    fileName: "MMAX2_110P_stock.bin",
                    expectedSize: 431_312,
                    expectedSha256: "412b037f2ddc043316cfb90625535be7cca685c630ff4b65d0d29f38c536d28c",
                    targetBoard: .dis,
                    isStockRecovery: true
                )
            ]
        case .mmax110Mk2:
            return [
                FirmwareAssetDescriptor(
                    id: "mmax110mk2-dis-stock",
                    title: "恢复原厂固件",
                    subtitle: "MMax110MK2 (2VDA) DIS 原厂",
                    fileName: "MMAX110_MK2_stock.bin",
                    expectedSize: 434_656,
                    expectedSha256: "ebfda3f868fcdd394e24c63cf28a8d69da78b1d9cd8ca5d5e1b7e5a50c9cbb86",
                    targetBoard: .dis,
                    isStockRecovery: true
                )
            ]
        case .mzmix25:
            return [
                FirmwareAssetDescriptor(
                    id: "mzmix25-dis-speed",
                    title: "仅写入速度解锁",
                    subtitle: "MZ MIX 25 / Mz110 v3.1.5 · 第三方用户上传固件",
                    fileName: "MZMIX25_speed.bin",
                    expectedSize: 412_736,
                    expectedSha256: "c0023c8fbddc0ad9cc258203511becc8228633adf437f8a322c0b1369bc519bc",
                    targetBoard: .dis,
                    isThirdParty: true
                ),
                FirmwareAssetDescriptor(
                    id: "mzmix25-dis-stock",
                    title: "恢复原厂固件",
                    subtitle: "MZ MIX 25 v3.1.5 原厂",
                    fileName: "MZMIX25_stock.bin",
                    expectedSize: 412_736,
                    expectedSha256: "10c06f9fb2fafeeefa9d6b5b5f2a23a571afa5b0392d961de9343c7299b835fe",
                    targetBoard: .dis,
                    isStockRecovery: true
                )
            ]
        case .f2z110:
            return [
                FirmwareAssetDescriptor(
                    id: "f2z110-dis-speed",
                    title: "仅写入速度解锁",
                    subtitle: "F2z 110 v865 解25（实车验证）",
                    fileName: "F2Z_DIS_v865_25.bin",
                    expectedSize: 412_840,
                    expectedSha256: "8ada27246f41818f41cc9333c0eff4798119b578fa7abb0e6c61165f21861672",
                    targetBoard: .dis
                ),
                FirmwareAssetDescriptor(
                    id: "f2z110-dis-rescue",
                    title: "跨容器兼容救砖包",
                    subtitle: "RAW MZMIXVC1 容器救砖恢复",
                    fileName: "F2Z_DIS_v865_rescue.bin",
                    expectedSize: 412_840,
                    expectedSha256: "3737f0a709b95820035c4f44ec458784eaab8545e5068dded0aa653a5baf72c9",
                    targetBoard: .dis
                ),
                FirmwareAssetDescriptor(
                    id: "f2z110-dis-stock",
                    title: "恢复原厂固件",
                    subtitle: "F2z 110 DIS v865 原厂",
                    fileName: "F2Z_DIS_v865_stock.bin",
                    expectedSize: 412_840,
                    expectedSha256: "67550fb0783ce6d202b0437d656d4a0c5049b34d567785166303061c66bea9d4",
                    targetBoard: .dis,
                    isStockRecovery: true
                )
            ]
        case .f2z110Max:
            return [
                FirmwareAssetDescriptor(
                    id: "f2z110max-dis-speed",
                    title: "仅写入速度解锁",
                    subtitle: "F2z 110 Max DIS 2401 显示解锁",
                    fileName: "F2Z_110MAX_DIS_2401_speed.bin",
                    expectedSize: 423_320,
                    expectedSha256: "30f8b20f906e0fbe3b8988970099cb7aa4873ebe4c53358f57671ee8e0fb37e0",
                    targetBoard: .dis
                ),
                FirmwareAssetDescriptor(
                    id: "f2z110max-dis-stock",
                    title: "恢复原厂固件",
                    subtitle: "F2z 110 Max DIS 2401 原厂",
                    fileName: "F2Z_110MAX_DIS_2401_stock.bin",
                    expectedSize: 423_320,
                    expectedSha256: "d75f06bab03a5d5c774066b00f5dfb3878c66dee5dfe8e1d795459dbad4740f2",
                    targetBoard: .dis,
                    isStockRecovery: true
                )
            ]
        case .cz90:
            return [
                FirmwareAssetDescriptor(
                    id: "cz90-dis-speed",
                    title: "仅写入速度解锁",
                    subtitle: "Cz90 DIS v1323 · 第三方用户上传固件",
                    fileName: "CZ90_DIS_v1323_speed.bin",
                    expectedSize: 438_024,
                    expectedSha256: "657e0498c52c3b9372eb41b84afc8543b04ec82545c63aaaa23d6df0c9bae927",
                    targetBoard: .dis,
                    isThirdParty: true
                ),
                FirmwareAssetDescriptor(
                    id: "cz90-dis-stock",
                    title: "恢复原厂固件",
                    subtitle: "Cz90 DIS v1323 原厂",
                    fileName: "CZ90_DIS_v1323_stock.bin",
                    expectedSize: 438_024,
                    expectedSha256: "9d214c1871fc2f4217e8e72eb7333d0ec6d1dfb6f70e89661e22c0fe2106c88d",
                    targetBoard: .dis,
                    isStockRecovery: true
                )
            ]
        case .nzmix:
            return [
                FirmwareAssetDescriptor(
                    id: "nzmix-dis-displayv4",
                    title: "第三方显示固件 · V1.3.14",
                    subtitle: "NZMIX DIS V1.3.14 displayv4（Zeus 提供）",
                    fileName: "NZMIX_DIS_v314_displayv4.bin",
                    expectedSize: 102_408,
                    expectedSha256: "d074a84e0ce663bb2f620964222ac7c4d69b177df6d53a136374b70f42503d67",
                    targetBoard: .dis,
                    isThirdParty: true
                ),
                FirmwareAssetDescriptor(
                    id: "nzmix-dis-boost",
                    title: "加速紫色爆闪解25",
                    subtitle: "第三方用户上传固件",
                    fileName: "NZMIX_DIS_ThirdParty_PurpleStrobe.bin",
                    expectedSize: 102_408,
                    expectedSha256: "6066979f355701cf663248c2269c828cb62013d2e1369154fe588c48b19c8747",
                    targetBoard: .dis,
                    isThirdParty: true
                ),
                FirmwareAssetDescriptor(
                    id: "nzmix-dis-stock",
                    title: "恢复原厂固件",
                    subtitle: "NZMIX DIS V1.3.14 原厂",
                    fileName: "NZMIX_DIS_v314_stock.bin",
                    expectedSize: 102_408,
                    expectedSha256: "3ac421aebd2fadc6026a8daa559b51108f7b76c91d9940c55c7da5866c98d380",
                    targetBoard: .dis,
                    isStockRecovery: true
                )
            ]
        case .f90m:
            return [
                FirmwareAssetDescriptor(
                    id: "f90m-dis-speed",
                    title: "仅写入速度解锁",
                    subtitle: "F90M DIS V2.5.11 · 第三方用户上传固件（未实车验证）",
                    fileName: "F90M_DIS_v2_5_11_speed.bin",
                    expectedSize: 103_688,
                    expectedSha256: "a55c25797249abb41282b1095c1d096d46562d8d8e8e663c3e4d99c56ea9a12c",
                    targetBoard: .dis,
                    isThirdParty: true
                ),
                FirmwareAssetDescriptor(
                    id: "f90m-dis-stock",
                    title: "恢复原厂固件",
                    subtitle: "F90M DIS V2.5.11 原厂",
                    fileName: "F90M_DIS_v2_5_11_stock.bin",
                    expectedSize: 103_688,
                    expectedSha256: "f81b55eac73154d1d172dd04fd499adad5d2af99d95bb5639476117db5721e17",
                    targetBoard: .dis,
                    isStockRecovery: true
                )
            ]
        case .vzmix:
            return [
                FirmwareAssetDescriptor(
                    id: "vzmix-dis-speed",
                    title: "解速固件 · v3.2.7",
                    subtitle: "VZ MIX DIS v3.2.7 · 第三方用户上传（未实车验证）",
                    fileName: "VZMIX_DIS_v3_2_7_speed.bin",
                    expectedSize: 99_888,
                    expectedSha256: "99d1da481d9b840d6dc93832f6f8b0e861500fe8c97161cdbf709e387fe23e62",
                    targetBoard: .dis,
                    isThirdParty: true
                ),
                FirmwareAssetDescriptor(
                    id: "vzmix-dis-stock",
                    title: "恢复原厂固件 · v3.2.7",
                    subtitle: "VZ MIX DIS v3.2.7 原厂 · 第三方用户上传（未实车验证）",
                    fileName: "VZMIX_DIS_v3_2_7_stock.bin",
                    expectedSize: 99_888,
                    expectedSha256: "c6fec3c61b19a26b4b8e0c13e858a9d1d9ef21780ac816309944a8869b08734c",
                    targetBoard: .dis,
                    isStockRecovery: true,
                    isThirdParty: true
                )
            ]
        case .mz130:
            return [
                FirmwareAssetDescriptor(
                    id: "mz130-dis-speed-kw",
                    title: "解速 + KW 固件 · v2.0.4",
                    subtitle: "MZ1 30 DIS v2.0.4 · 第三方用户上传（未实车验证）",
                    fileName: "MZ1_30_DIS_v2_0_4_speed_kw.bin",
                    expectedSize: 367_104,
                    expectedSha256: "af40988b50df9ca53ca9f7d3587661e673ca4394d25ab6a44b678f5dbd1028d5",
                    targetBoard: .dis,
                    isThirdParty: true
                ),
                FirmwareAssetDescriptor(
                    id: "mz130-dis-stock",
                    title: "恢复原厂固件 · v2.0.4",
                    subtitle: "MZ1 30 DIS v2.0.4 原厂 · 第三方用户上传（未实车验证）",
                    fileName: "MZ1_30_DIS_v2_0_4_stock.bin",
                    expectedSize: 367_104,
                    expectedSha256: "01f9ae9a0d97ad2ec249cd91a7e3d6f72966a82d85221165a961a26fa35de80b",
                    targetBoard: .dis,
                    isStockRecovery: true,
                    isThirdParty: true
                )
            ]
        }
    }

    public static func tftAssets(for profile: FirmwareProfile) -> [FirmwareAssetDescriptor] {
        let sharedV607Stock = FirmwareAssetDescriptor(
            id: "\(profile.rawValue)-tft-v607-stock",
            title: "恢复 TFT 原厂固件",
            subtitle: "TFT v607 原厂恢复载荷 (4.0 MB)",
            fileName: "MZ3_30_TFT_v607_stock.bin",
            expectedSize: 4_019_008,
            expectedSha256: "3b5a729d2f7977b278bd0588fa9f93934cd593255ccc00df68ff369f127c4034",
            targetBoard: .tft,
            isStockRecovery: true
        )

        switch profile {
        case .mzmix2024:
            return [
                FirmwareAssetDescriptor(
                    id: "mzmix2024-tft-menu-v19-4",
                    title: "菜单固件 v19.4",
                    subtitle: "MZMIX2024 TFT v341 · 电压/电流/功率显示与车辆设置",
                    fileName: "TFT_Z019CYX25E8C8297_v341_practical_v19_4_blueEncrypt.bin",
                    expectedSize: 1_812_784,
                    expectedSha256: "f18b363b4e31bec5e6acc3a830b90d7d8941900da47ac7914f30b1b695bedd76",
                    targetBoard: .tft
                ),
                FirmwareAssetDescriptor(
                    id: "mzmix2024-tft-stock",
                    title: "恢复 TFT 原厂固件",
                    subtitle: "TFT Z019CYX25E8C8297 v341 原厂",
                    fileName: "TFT_Z019CYX25E8C8297_v341_blueEncrypt.bin",
                    expectedSize: 1_791_280,
                    expectedSha256: "6610f143cc2c11b0ede7815db923e775f0751aea42653995b7eb063c02583bfa",
                    targetBoard: .tft,
                    isStockRecovery: true
                )
            ]
        case .mz330:
            return [
                FirmwareAssetDescriptor(
                    id: "mz330-tft-egg",
                    title: "TFT v607 彩蛋版",
                    subtitle: "MZ3 30 定制 TFT 固件",
                    fileName: "MZ3_30_TFT_v607_egg.bin",
                    expectedSize: 3_891_272,
                    expectedSha256: "7f2810f16761186f21523a213d3c5a3bdf3430c1408f0dd57ff5a4ada0223d93",
                    targetBoard: .tft
                ),
                sharedV607Stock
            ]
        case .mzmax2025, .fz330, .fz3110:
            return [sharedV607Stock]
        case .f2z110:
            return [
                FirmwareAssetDescriptor(
                    id: "f2z110-tft-v342",
                    title: "F2z 110 TFT v342 临时固件",
                    subtitle: "F2z 110 TFT 恢复/兼容包",
                    fileName: "F2Z_110MAX_TFT_v342.bin",
                    expectedSize: 1_791_552,
                    expectedSha256: "65973f1858607d63f0a0f2e98580fcb1f835e1afc5280c5bcfcae788775acfc1",
                    targetBoard: .tft,
                    isStockRecovery: true
                )
            ]
        case .mmax2110P, .mmax110Mk2, .mzmix25, .f2z110Max, .cz90, .nzmix, .f90m, .vzmix, .mz130:
            return []
        }
    }

    public static func recommendedLabel(sha256: String, board: FirmwareTargetBoard) -> String? {
        let lower = sha256.lowercased()
        for profile in FirmwareProfile.allCases {
            let list = board == .tft ? tftAssets(for: profile) : disAssets(for: profile)
            if let hit = list.first(where: { $0.expectedSha256 == lower }) {
                return "\(profile.rawValue) · \(hit.title)"
            }
        }
        return nil
    }
}
