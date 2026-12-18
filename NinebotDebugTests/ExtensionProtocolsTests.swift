import XCTest
@testable import NinebotDebug

final class ExtensionProtocolsTests: XCTestCase {
    func testVehicleModelCatalogAndAutoSelection() {
        XCTAssertEqual(VehicleModelCatalog.displayName("0WDAB2422J3513"), "MzMIX 2024")
        XCTAssertEqual(VehicleModelCatalog.autoSelectProfile(for: "0WDAB2422J3513"), .mzmix2024)
        XCTAssertEqual(VehicleModelCatalog.autoSelectProfile(for: "4LDA1234567890"), .mz330)
        XCTAssertEqual(VehicleModelCatalog.autoSelectProfile(for: "36DC1234567890"), .fz330)
        XCTAssertEqual(VehicleModelCatalog.autoSelectProfile(for: "36DB1234567890"), .fz3110)
        XCTAssertEqual(VehicleModelCatalog.autoSelectProfile(for: "0MDA1234567890"), .cz90)

        // 2PDA maps to two models and must NOT auto-select
        XCTAssertEqual(VehicleModelCatalog.displayName("2PDA1234567890"), "MzMAX 2025 / MMAX2 110P")
        XCTAssertNil(VehicleModelCatalog.autoSelectProfile(for: "2PDA1234567890"))

        // NBNavi* navigation endpoint must be excluded from vehicle candidates
        XCTAssertFalse(VehicleModelCatalog.isVehicleCandidate("NBNavi_12345"))
        XCTAssertTrue(VehicleModelCatalog.isVehicleCandidate("0WDAB2422J3513"))
    }

    func testDisChunkPlanningRespects4KBSectorBoundaries() {
        let chunks = NinebotProtocol.planDisChunks(firmwareLength: 385_024, maxChunkLength: 224)
        var covered = 0
        for range in chunks {
            XCTAssertEqual(range.lowerBound, covered)
            XCTAssertGreaterThan(range.count, 0)
            XCTAssertLessThanOrEqual(range.count, 224)
            // Start and end-1 must reside in the same 4096-byte Flash sector
            XCTAssertEqual(range.lowerBound / 4096, (range.upperBound - 1) / 4096)
            covered = range.upperBound
        }
        XCTAssertEqual(covered, 385_024)
        // First 4096-byte sector splits into 18 * 224 + 64 = 19 chunks
        XCTAssertEqual(chunks[17].count, 224)
        XCTAssertEqual(chunks[18].count, 64)
        XCTAssertEqual(chunks[19].lowerBound, 4096)
    }

    func testDisplayCapProtocolV2Vectors() throws {
        XCTAssertEqual(DisplayCapProtocol.readRequest(), NinebotProtocol.dataFromHex("5AA5003E0170F7"))
        XCTAssertEqual(DisplayCapProtocol.setRequest(enabled: false), NinebotProtocol.dataFromHex("5AA5033E0170F70200A5"))
        XCTAssertEqual(DisplayCapProtocol.setRequest(enabled: true), NinebotProtocol.dataFromHex("5AA5033E0170F70201A5"))
        XCTAssertFalse(DisplayCapProtocol.isReply(NinebotProtocol.dataFromHex("5AA503013E71F7010019"))) // v1 rejected
        XCTAssertEqual(try DisplayCapProtocol.readEnabled(NinebotProtocol.dataFromHex("5AA503013E71F7020119")), true)
        XCTAssertEqual(try DisplayCapProtocol.readEnabled(NinebotProtocol.dataFromHex("5AA503013E71F7020019")), false)
    }

    func testLightingProtocolV4PackAndParse() throws {
        let p = try LightingProtocol.State(zone: .parking, mode: .rainbow, r: 10, g: 20, b: 30, secondR: 40, secondG: 50, secondB: 60, strobeHz: 10)
        let r = try LightingProtocol.State(zone: .running, mode: .alternating, r: 255, g: 0, b: 128, secondR: 0, secondG: 255, secondB: 64, strobeHz: 1)
        let req = LightingProtocol.setRequest(.init(parking: p, running: r))
        // Convert request header to reply header (0x01 -> 0x3E, cmd 0x71)
        var reply = req
        reply[3] = 0x01
        reply[4] = 0x3E
        reply[5] = 0x71
        let parsed = try LightingProtocol.parseReply(reply)
        XCTAssertEqual(parsed.parking, p)
        XCTAssertEqual(parsed.running, r)
        XCTAssertThrowsError(try LightingProtocol.State(zone: .parking, mode: .strobe, r: 0, g: 0, b: 0, strobeHz: 11))
    }

    func testPBreathAndPowerDiagnosticAndPowerPeakProtocols() throws {
        let pbReq = PBreathProtocol.setRequest(r: 0x11, g: 0x22, b: 0x33)
        var pbReply = pbReq
        pbReply[3] = 0x01; pbReply[4] = 0x3E; pbReply[5] = 0x71
        let rgb = try PBreathProtocol.readColor(pbReply)
        XCTAssertEqual(rgb.r, 0x11)
        XCTAssertEqual(rgb.g, 0x22)
        XCTAssertEqual(rgb.b, 0x33)

        // Valid F4 power snapshot: flags=7 (norm+raw+div), norm=50, raw=500, divisor=10, tick=100
        let f4 = Data([0x5A, 0xA5, 13, 0x01, 0x3E, 0x71, 0xF4, 1, 7,
                       50, 0, 0xF4, 0x01, 10, 0, 100, 0, 0, 0, 0xA5])
        let sample = try PowerDiagnosticProtocol.parseReply(f4)
        XCTAssertTrue(sample.isNormalizedValid)
        XCTAssertEqual(sample.raw, 500)
        XCTAssertEqual(sample.divisor, 10)
        XCTAssertEqual(sample.tick, 100)

        // Valid F5 power peak snapshot: enabled=1, threshold=50%, raw=600, peak=1000 => 60% (>50% thresholdMet)
        let f5Flags: UInt8 = UInt8(PowerPeakProtocol.rawValid | PowerPeakProtocol.peakValid | PowerPeakProtocol.thresholdMet | PowerPeakProtocol.sampled)
        let f5 = Data([
            0x5A, 0xA5, 21, 0x01, 0x3E, 0x71, 0xF5, 3,
            1, 50, LightingProtocol.packMode(.strobe, strobeHz: 5),
            255, 105, 180, 0, 215, 255,
            f5Flags,
            0x58, 0x02, // raw=600
            0xE8, 0x03, // peak=1000
            60,         // percent=60
            1, 0, 0, 0, // tick=1
            0xA5
        ])
        let snap = try PowerPeakProtocol.parseReply(f5)
        XCTAssertTrue(snap.settings.enabled)
        XCTAssertEqual(snap.percent, 60)
        XCTAssertEqual(snap.settings.strobeHz, 5)
    }

    func testWifiPlainTcpFrameChecksum() throws {
        let payload = NinebotProtocol.encodeUInt32LE(123_456)
        let frame = TftWifiOtaClient.encodePlainTcpFrame(command: NinebotProtocol.cmdIapBegin, index: 0, payload: payload)
        XCTAssertEqual(frame.count, 9 + payload.count)
        XCTAssertNoThrow(try TftWifiOtaClient.validateTcpResponseChecksum(frame))

        var corrupted = frame
        corrupted[frame.count - 1] ^= 0xFF
        XCTAssertThrowsError(try TftWifiOtaClient.validateTcpResponseChecksum(corrupted))
    }
}
