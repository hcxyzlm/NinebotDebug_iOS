import XCTest
@testable import NinebotDebug

final class ManualWifiHotspotTests: XCTestCase {
    func testTransportModesAndPendingActionSemantics() {
        XCTAssertTrue(TftTransportMode.wifiManual.usesWifi)
        XCTAssertTrue(TftTransportMode.wifiAuto.usesWifi)
        XCTAssertFalse(TftTransportMode.ble.usesWifi)
        XCTAssertTrue(TftTransportMode.wifiManual.channelDescription.contains("手动连热点"))

        let tftManual = PendingFlashAction(
            title: "TFT 写入",
            detail: "test",
            board: .tft,
            firmware: Data([0x01, 0x02]),
            tftTransport: .wifiManual
        )
        XCTAssertTrue(tftManual.preferWifi)

        let disAction = PendingFlashAction(
            title: "DIS 写入",
            detail: "test",
            board: .dis,
            firmware: Data([0x01, 0x02]),
            tftTransport: .wifiManual
        )
        XCTAssertFalse(disAction.preferWifi, "DIS board must never use Wi-Fi transport")
    }

    func testManualWifiPromptFormattingWithAndWithoutPassword() {
        let action = PendingFlashAction(
            title: "TFT 恢复原厂",
            detail: "detail",
            board: .tft,
            firmware: Data(repeating: 0xAA, count: 512),
            tftTransport: .wifiManual
        )

        let securedCreds = TftWifiCredentials(ssid: "Ninebot_TFT_1234", password: "88886666", ip: "192.168.1.1")
        let securedPrompt = ManualWifiHotspotPrompt(action: action, credentials: securedCreds, notice: nil)
        XCTAssertTrue(securedPrompt.hasPassword)
        XCTAssertEqual(securedPrompt.displayPassword, "88886666")
        XCTAssertEqual(securedPrompt.endpointText, "192.168.1.1:16868")
        XCTAssertTrue(securedPrompt.copyableSummary.contains("Ninebot_TFT_1234"))
        XCTAssertTrue(securedPrompt.copyableSummary.contains("88886666"))

        let openCreds = TftWifiCredentials(ssid: "Ninebot_Open", password: "", ip: "192.168.1.1")
        let openPrompt = ManualWifiHotspotPrompt(action: action, credentials: openCreds, notice: "fallback")
        XCTAssertFalse(openPrompt.hasPassword)
        XCTAssertEqual(openPrompt.displayPassword, "无密码（开放热点）")
        XCTAssertEqual(openPrompt.notice, "fallback")
    }

    func testWifiErrorClassificationAndManualModeValidation() async {
        let hotspotErr = TftWifiOtaClient.WifiOtaError.hotspotJoinFailed("missing entitlement")
        let tcpErr = TftWifiOtaClient.WifiOtaError.tcpFailed("connection refused")
        let protoErr = TftWifiOtaClient.WifiOtaError.protocolRejected("status=1")

        XCTAssertTrue(TftWifiOtaClient.shouldAutoPresentManualHotspot(for: hotspotErr))
        XCTAssertFalse(TftWifiOtaClient.shouldAutoPresentManualHotspot(for: tcpErr))
        XCTAssertFalse(TftWifiOtaClient.shouldAutoPresentManualHotspot(for: protoErr))

        XCTAssertTrue(TftWifiOtaClient.shouldOfferManualHotspotRetry(for: hotspotErr))
        XCTAssertTrue(TftWifiOtaClient.shouldOfferManualHotspotRetry(for: tcpErr))
        XCTAssertFalse(TftWifiOtaClient.shouldOfferManualHotspotRetry(for: protoErr))

        let store = DiagnosticLogStore()
        let client = TftWifiOtaClient(logger: store.makeLogger(label: "test.wifi"))

        do {
            try await client.flashTftFirmware(
                credentials: TftWifiCredentials(ssid: "", password: "123", ip: "192.168.1.1"),
                firmware: Data([0x01]),
                autoJoinHotspot: false,
                onStage: { _ in },
                onProgress: { _, _, _ in }
            )
            XCTFail("Expected invalidCredentials")
        } catch let error as TftWifiOtaClient.WifiOtaError {
            XCTAssertEqual(error, .invalidCredentials)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }

        do {
            try await client.flashTftFirmware(
                credentials: TftWifiCredentials(ssid: "NB_AP", password: "123", ip: "192.168.1.1"),
                firmware: Data(),
                autoJoinHotspot: false,
                onStage: { _ in },
                onProgress: { _, _, _ in }
            )
            XCTFail("Expected emptyFirmware")
        } catch let error as TftWifiOtaClient.WifiOtaError {
            XCTAssertEqual(error, .emptyFirmware)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    @MainActor
    func testViewModelAutoJoinFailureOpensManualHotspotSheetAndCancelClearsState() {
        let vm = VehicleSessionViewModel()
        vm.isAuthenticated = true
        let action = PendingFlashAction(
            title: "TFT · v607",
            detail: "detail",
            board: .tft,
            firmware: Data(repeating: 0x55, count: 256),
            tftTransport: .wifiAuto
        )
        let creds = TftWifiCredentials(ssid: "Ninebot_AP_01", password: "pass1234", ip: "192.168.1.1")

        vm.handleWifiFailure(
            action: action,
            credentials: creds,
            error: TftWifiOtaClient.WifiOtaError.hotspotJoinFailed("entitlement missing")
        )

        XCTAssertFalse(vm.progressFailed)
        XCTAssertNil(vm.wifiFallbackAction)
        XCTAssertEqual(vm.manualWifiPrompt?.credentials.ssid, "Ninebot_AP_01")
        XCTAssertEqual(vm.manualWifiPrompt?.credentials.password, "pass1234")
        XCTAssertNotNil(vm.manualWifiPrompt?.notice)

        vm.cancelManualWifiPrompt()
        XCTAssertNil(vm.manualWifiPrompt)
        XCTAssertFalse(vm.progressVisible)
        XCTAssertEqual(vm.statusText, "已取消 TFT 手动 Wi-Fi 写入")
    }

    @MainActor
    func testViewModelTcpFailureSupportsManualRetryAndNoCredsDisablesRetry() {
        let vm = VehicleSessionViewModel()
        vm.isAuthenticated = true
        let action = PendingFlashAction(
            title: "TFT · v341",
            detail: "detail",
            board: .tft,
            firmware: Data(repeating: 0x77, count: 256),
            tftTransport: .wifiManual
        )
        let creds = TftWifiCredentials(ssid: "Ninebot_AP_02", password: "pw8888", ip: "192.168.1.1")

        // Case 1: TCP failure after credentials fetched -> offers both manual retry & BLE fallback
        vm.handleWifiFailure(
            action: action,
            credentials: creds,
            error: TftWifiOtaClient.WifiOtaError.tcpFailed("无法连接 192.168.1.1:16868")
        )
        XCTAssertTrue(vm.progressFailed)
        XCTAssertNotNil(vm.wifiFallbackAction)
        XCTAssertTrue(vm.canRetryManualWifiFallback)
        XCTAssertEqual(vm.wifiFallbackCredentials?.ssid, "Ninebot_AP_02")

        // Tapping retry re-opens ManualWifiHotspotPrompt with preserved credentials and error notice
        vm.retryManualWifiFromFallback()
        XCTAssertNil(vm.wifiFallbackAction)
        XCTAssertFalse(vm.canRetryManualWifiFallback)
        XCTAssertEqual(vm.manualWifiPrompt?.credentials.ssid, "Ninebot_AP_02")
        XCTAssertTrue(vm.manualWifiPrompt?.notice?.contains("192.168.1.1:16868") == true)
        vm.cancelManualWifiPrompt()

        // Case 2: Failure before credentials fetched (e.g. vehicle doesn't support Wi-Fi) -> BLE fallback only
        vm.handleWifiFailure(
            action: action,
            credentials: nil,
            error: TftWifiOtaClient.WifiOtaError.invalidCredentials
        )
        XCTAssertNotNil(vm.wifiFallbackAction)
        XCTAssertNil(vm.wifiFallbackCredentials)
        XCTAssertFalse(vm.canRetryManualWifiFallback)

        vm.dismissWifiFallback()
        XCTAssertNil(vm.wifiFallbackAction)
    }
}
