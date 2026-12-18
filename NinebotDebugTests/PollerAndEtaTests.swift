import XCTest
@testable import NinebotDebug

final class PollerAndEtaTests: XCTestCase {
    func testEtaEstimatorSmoothingAndFormatting() {
        var eta = EtaEstimator()
        eta.reset(now: 100.0)
        XCTAssertEqual(eta.update(packetIndex: 1, packetCount: 100, now: 100.5), "预计剩余 计算中")
        let mid = eta.update(packetIndex: 11, packetCount: 100, now: 105.5) // 10 packets in 5s => 0.5s/pkt => 45s left
        XCTAssertEqual(mid, "预计剩余 00:45")
        XCTAssertEqual(eta.update(packetIndex: 100, packetCount: 100, now: 150.0), "预计剩余 00:00")
        XCTAssertEqual(EtaEstimator.format(seconds: 3665), "1:01:05")
    }

    func testDiagnosticLogStoreCapturesSwiftyBeaverMessages() {
        let store = DiagnosticLogStore(maxEntries: 5)
        let logger = store.makeLogger(label: "ninebot.test")
        for i in 1...7 {
            logger.info("event-\(i)")
        }
        let entries = store.snapshot()
        XCTAssertEqual(entries.count, 5)
        XCTAssertEqual(entries.first?.message, "event-3")
        XCTAssertEqual(entries.last?.message, "event-7")
    }

    func testPowerDiagnosticPollerSingleInFlightAndPause() async {
        let poller = PowerDiagnosticPoller<Int>(successIntervalMs: 20, failureStepMs: 30, maxFailureBackoffMs: 60)
        let exp = expectation(description: "received samples")
        final class Box: @unchecked Sendable {
            var count = 0
            var fulfilled = false
        }
        let box = Box()
        poller.start(
            read: { 42 },
            onSample: { value in
                XCTAssertEqual(value, 42)
                box.count += 1
                if box.count >= 2 && !box.fulfilled {
                    box.fulfilled = true
                    exp.fulfill()
                }
            },
            onError: { _ in XCTFail("Unexpected error") }
        )
        await fulfillment(of: [exp], timeout: 2.0)
        poller.pause()
        XCTAssertFalse(poller.isRunning)
    }
}
