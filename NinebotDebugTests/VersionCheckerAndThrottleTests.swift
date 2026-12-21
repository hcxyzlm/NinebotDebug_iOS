import XCTest
@testable import NinebotDebug

final class VersionCheckerAndThrottleTests: XCTestCase {
    func testVersionCheckerStrictBooleanAndUrlValidation() throws {
        // Mirrors Android StartupNoticeSelfTest.java
        let sameVersion = try VersionChecker.parse(
            document: #"{"versionCode":72,"fd":true,"fdTitle":"寻犬","fdContent":"洪山区走失","fdContact":"QQ 123"}"#,
            currentVersionCode: 72
        )
        XCTAssertFalse(sameVersion.updateAvailable)
        XCTAssertTrue(sameVersion.startupNotice.enabled)
        XCTAssertEqual(sameVersion.startupNotice.title, "寻犬")

        XCTAssertFalse(try VersionChecker.parse(document: #"{"fd":false,"fdContent":"test"}"#, currentVersionCode: 72).startupNotice.enabled)
        XCTAssertFalse(try VersionChecker.parse(document: #"{"fd":"true","fdContent":"test"}"#, currentVersionCode: 72).startupNotice.enabled)
        XCTAssertFalse(try VersionChecker.parse(document: #"{"fd":1,"fdContent":"test"}"#, currentVersionCode: 72).startupNotice.enabled)
        XCTAssertFalse(try VersionChecker.parse(document: #"{"fd":true}"#, currentVersionCode: 72).startupNotice.enabled)
        XCTAssertFalse(try VersionChecker.parse(document: #"{}"#, currentVersionCode: 72).startupNotice.enabled)

        let newer = try VersionChecker.parse(
            document: #"{"versionCode":85,"versionName":"2.9.1","downloadUrl":"https://github.com/example"}"#,
            currentVersionCode: 84
        )
        XCTAssertTrue(newer.updateAvailable)
        XCTAssertFalse(newer.force)
        XCTAssertEqual(newer.downloadUrl, "https://github.com/example")

        let forced = try VersionChecker.parse(
            document: #"{"versionCode":85,"minSupportedVersionCode":85}"#,
            currentVersionCode: 84
        )
        XCTAssertTrue(forced.force)
        XCTAssertTrue(forced.updateAvailable)

        XCTAssertTrue(VersionChecker.normalizeDownloadUrl("javascript:alert(1)").isEmpty)
        XCTAssertTrue(VersionChecker.normalizeDownloadUrl("http://insecure.example.com").isEmpty)
        XCTAssertEqual(StartupNotice.secondsRemaining(deadline: 10.0, now: 5.1), 5)
        XCTAssertEqual(StartupNotice.secondsRemaining(deadline: 10.0, now: 10.5), 0)
    }

    func testVersionCheckerCacheExpiration() {
        let suiteName = "ninebot.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let now: TimeInterval = 1_700_000_000
        defaults.set(#"{"versionCode":84,"fd":true,"fdContent":"cached"}"#, forKey: "startup_remote_config.json")
        defaults.set(now - 3600, forKey: "startup_remote_config.saved_at")

        let valid = VersionChecker.cachedInfo(currentVersionCode: 84, defaults: defaults, now: now)
        XCTAssertEqual(valid?.startupNotice.content, "cached")

        let expired = VersionChecker.cachedInfo(currentVersionCode: 84, defaults: defaults, now: now + VersionChecker.cacheMaxAgeSeconds + 10)
        XCTAssertNil(expired)
    }

    func testThrottleLightingProtocolF2AndF3() throws {
        let settings = try ThrottleLightingProtocol.Settings(
            enabled: true,
            thresholdPercent: 75,
            source: .localHandleAd,
            r: 255, g: 105, b: 180,
            releasedRaw: 400,
            fullThrottleRaw: 3200
        )
        var frame = ThrottleLightingProtocol.setRequest(settings)
        frame[3] = 0x01; frame[4] = 0x3E; frame[5] = 0x71
        let decoded = try ThrottleLightingProtocol.parseSettings(frame)
        XCTAssertEqual(decoded, settings)

        // Enabling without distinct calibration endpoints must throw
        XCTAssertThrowsError(try ThrottleLightingProtocol.Settings(
            enabled: true, thresholdPercent: 50, source: .mcuHandle,
            r: 255, g: 0, b: 0, releasedRaw: 10, fullThrottleRaw: 10
        ))

        // Valid F3 inputs reply
        let f3 = Data([
            0x5A, 0xA5, 10, 0x01, 0x3E, 0x71, 0xF3,
            1, 0x0F, 128,
            0xE8, 0x03, // localHandleAd = 1000
            0xD0, 0x07, // vcuCanHandleAd = 2000
            0x88, 0x13, // vcu5vAd = 5000
            0xA5
        ])
        let inputs = try ThrottleLightingProtocol.parseInputs(f3)
        XCTAssertTrue(inputs.valid(for: .mcuHandle))
        XCTAssertEqual(inputs.mcuHandle, 128)
        XCTAssertEqual(inputs.localHandleAd, 1000)
        XCTAssertEqual(inputs.vcuCanHandleAd, 2000)
        XCTAssertEqual(inputs.vcu5vAd, 5000)
    }

    func testDistinctSecondColorAndPowerPeakHelpers() {
        let distinct = LightingProtocol.distinctSecondColor(zone: .parking, r: 0x00, g: 0xD7, b: 0xFF)
        XCTAssertNotEqual(distinct.r, 0x00)
        XCTAssertEqual(ContributorInfo.all.count, 11)
        XCTAssertEqual(PowerPeakProtocol.emptySnapshot().statusText, "等待取样")
        XCTAssertEqual(PowerPeakProtocol.emptySnapshot().percentText, "—")
    }

    func testGlitchSplashTimelineKeyframesAndRecovery() {
        XCTAssertEqual(GlitchSplashTimeline.durationMs, 2100.0)
        XCTAssertEqual(GlitchSplashTimeline.intensity(at: 0.0), 0.0, accuracy: 1e-6)
        XCTAssertEqual(GlitchSplashTimeline.intensity(at: 720.0 / 2100.0), 0.76, accuracy: 1e-5)
        XCTAssertEqual(GlitchSplashTimeline.direction(at: 720.0 / 2100.0), 1.0, accuracy: 1e-5)
        XCTAssertEqual(GlitchSplashTimeline.intensity(at: 920.0 / 2100.0), 1.0, accuracy: 1e-5)
        XCTAssertEqual(GlitchSplashTimeline.direction(at: 920.0 / 2100.0), -1.0, accuracy: 1e-5)
        XCTAssertEqual(GlitchSplashTimeline.intensity(at: 1110.0 / 2100.0), 0.48, accuracy: 1e-5)
        XCTAssertEqual(GlitchSplashTimeline.direction(at: 1110.0 / 2100.0), 0.7, accuracy: 1e-5)
        XCTAssertEqual(GlitchSplashTimeline.intensity(at: 1.0), 0.0, accuracy: 1e-6)

        // Clamping out-of-range progress
        XCTAssertEqual(GlitchSplashTimeline.intensity(at: -0.5), 0.0, accuracy: 1e-6)
        XCTAssertEqual(GlitchSplashTimeline.intensity(at: 2.0), 0.0, accuracy: 1e-6)

        // Recovery reveal (1280ms -> 1530ms) and progress fill (1280ms -> 2100ms)
        XCTAssertEqual(GlitchSplashTimeline.recoveryReveal(at: 1200.0 / 2100.0), 0.0, accuracy: 1e-6)
        XCTAssertGreaterThan(GlitchSplashTimeline.recoveryReveal(at: 1405.0 / 2100.0), 0.45)
        XCTAssertEqual(GlitchSplashTimeline.recoveryReveal(at: 1530.0 / 2100.0), 1.0, accuracy: 1e-6)
        XCTAssertEqual(GlitchSplashTimeline.recoveryFill(at: 1280.0 / 2100.0), 0.0, accuracy: 1e-6)
        XCTAssertEqual(GlitchSplashTimeline.recoveryFill(at: 1.0), 1.0, accuracy: 1e-6)
    }
}
