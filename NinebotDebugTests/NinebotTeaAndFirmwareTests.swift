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
        // Verify ALL descriptors across all 13 profiles against actual copied .bin files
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
        XCTAssertGreaterThanOrEqual(verifiedCount, 28)

        // Specifically check MZ3_30_TFT_v607_stock.bin ZIPFoundation entry count (8 ZIP entries, matching Fz330TftSelfTest)
        let v607Url = firmwareDir.appendingPathComponent("MZ3_30_TFT_v607_stock.bin")
        let v607Data = try Data(contentsOf: v607Url)
        let v607Report = FirmwareVerifier.inspect(data: v607Data, board: .tft)
        XCTAssertTrue(v607Report.teaChecksumValid)
        XCTAssertEqual(v607Report.zipEntryCount, 8)

        // Specifically check MZMIX2024 TFT Power Panel v17 RAW4TFT header (matching MzMixPowerPanelFirmwareSelfTest)
        let v17Url = firmwareDir.appendingPathComponent("TFT_Z019CYX25E8C8297_v341_power_panel_v17_blueEncrypt.bin")
        let v17Plain = try NinebotTea().decrypt(Data(contentsOf: v17Url))
        XCTAssertEqual(v17Plain.count, 1_796_396)
        XCTAssertEqual(String(bytes: v17Plain.prefix(8), encoding: .ascii), "RAW4TFT\0")
        XCTAssertEqual(NinebotProtocol.uint32LE(v17Plain, at: 0x0C), 1_795_372)
        XCTAssertEqual(NinebotProtocol.uint32LE(v17Plain, at: 0x18), 1024)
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
