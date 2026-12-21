import XCTest
@testable import NinebotDebug

final class NinebotTeaAndFirmwareTests: XCTestCase {
    private var firmwareDir: URL {
        if let bundleDir = Bundle.main.resourceURL?.appendingPathComponent("Firmware"),
           FileManager.default.fileExists(atPath: bundleDir.path) {
            return bundleDir
        }
        return URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("NinebotDebugApp/Resources/Firmware")
    }

    func testTeaRoundTripAcrossMultipleKeyRolls() throws {
        // 3000 bytes crosses two 1024-byte key update boundaries
        var payload = Data(count: 3000)
        for i in 0..<payload.count {
            payload[i] = UInt8((i * 37 + 13) & 0xFF)
        }
        let tea = NinebotTea()
        let encrypted = tea.encrypt(payload)
        XCTAssertEqual(encrypted.count % 8, 0)
        let decrypted = try tea.decrypt(encrypted)
        XCTAssertEqual(decrypted.prefix(payload.count), payload)

        // Corrupt a byte -> checksum mismatch
        var corrupted = encrypted
        corrupted[1024] ^= 0x55
        XCTAssertThrowsError(try tea.decrypt(corrupted))
        XCTAssertThrowsError(try tea.decrypt(Data([1, 2, 3])))
    }

    func testBundledFirmwareCatalogVerificationAndZipFoundation() throws {
        // Verify ALL descriptors across all 15 profiles against actual copied .bin files
        XCTAssertEqual(FirmwareProfile.allCases.count, 15)
        var verifiedCount = 0
        for profile in FirmwareProfile.allCases {
            for asset in FirmwareCatalog.disAssets(for: profile) + FirmwareCatalog.tftAssets(for: profile) {
                let url = firmwareDir.appendingPathComponent(asset.fileName)
                XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "Missing asset: \(asset.fileName)")
                let data = try Data(contentsOf: url)
                let report = try FirmwareVerifier.verifyBuiltIn(data, against: asset)
                XCTAssertEqual(report.sha256, asset.expectedSha256)
                XCTAssertEqual(report.byteCount, asset.expectedSize)
                XCTAssertTrue(report.teaChecksumValid, "TEA checksum should pass for \(asset.fileName)")
                verifiedCount += 1
            }
        }
        XCTAssertGreaterThanOrEqual(verifiedCount, 33)

        // Verify newly added 2.9.1 VZ MIX and MZ1 30 profiles
        XCTAssertEqual(FirmwareCatalog.disAssets(for: .vzmix).count, 2)
        XCTAssertTrue(FirmwareCatalog.disAssets(for: .vzmix).allSatisfy(\.isThirdParty))
        XCTAssertTrue(FirmwareCatalog.tftAssets(for: .vzmix).isEmpty)
        XCTAssertEqual(FirmwareCatalog.disAssets(for: .mz130).count, 2)
        XCTAssertTrue(FirmwareCatalog.disAssets(for: .mz130).allSatisfy(\.isThirdParty))
        XCTAssertTrue(FirmwareCatalog.tftAssets(for: .mz130).isEmpty)

        // Specifically check MZ3_30_TFT_v607_stock.bin ZIPFoundation entry count (8 ZIP entries, matching Fz330TftSelfTest)
        let v607Url = firmwareDir.appendingPathComponent("MZ3_30_TFT_v607_stock.bin")
        let v607Data = try Data(contentsOf: v607Url)
        let v607Report = FirmwareVerifier.inspect(data: v607Data, board: .tft)
        XCTAssertTrue(v607Report.teaChecksumValid)
        XCTAssertEqual(v607Report.zipEntryCount, 8)

        // Specifically check MZMIX2024 TFT Practical Menu v19.4 RAW4TFT header & plain SHA-256 (matching Android 2.9.1 MzMixPowerPanelFirmwareSelfTest)
        let v19Url = firmwareDir.appendingPathComponent("TFT_Z019CYX25E8C8297_v341_practical_v19_4_blueEncrypt.bin")
        let v19Plain = try NinebotTea().decrypt(Data(contentsOf: v19Url))
        XCTAssertEqual(v19Plain.count, 1_812_780)
        XCTAssertEqual(NinebotProtocol.sha256Hex(v19Plain), "2d309bb9da2840f04d4dc0052061ee9841e0c6a743020c1ae579f22d15d60ff9")
        XCTAssertEqual(String(bytes: v19Plain.prefix(8), encoding: .ascii), "RAW4TFT\0")
        XCTAssertEqual(NinebotProtocol.uint32LE(v19Plain, at: 0x0C), 1_811_756)
        XCTAssertEqual(NinebotProtocol.uint32LE(v19Plain, at: 0x18), 1024)
    }

    func testCustomFirmwareValidationAndBlacklist() throws {
        XCTAssertThrowsError(try FirmwareVerifier.verifyCustom(Data(), board: .dis))
        XCTAssertTrue(FirmwareCatalog.isRemovedTftFirmware(
            sha256: "118da1b5c89878569c3b4229da0189fb0aa76cfa2024732cd48f87e06ab3772b"
        ))
        XCTAssertFalse(FirmwareCatalog.isRemovedTftFirmware(
            sha256: "6610f143cc2c11b0ede7815db923e775f0751aea42653995b7eb063c02583bfa"
        ))
    }
}
