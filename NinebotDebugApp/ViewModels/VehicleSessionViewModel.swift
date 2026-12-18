import CoreBluetooth
import Foundation
import SwiftUI
#if os(iOS)
import UIKit
#endif

public struct PendingFlashAction: Identifiable {
    public let id = UUID()
    public let title: String
    public let detail: String
    public let board: FirmwareTargetBoard
    public let firmware: Data
    public let tftTransport: TftTransportMode

    public var preferWifi: Bool {
        board == .tft && tftTransport.usesWifi
    }

    public init(
        title: String,
        detail: String,
        board: FirmwareTargetBoard,
        firmware: Data,
        tftTransport: TftTransportMode = .ble
    ) {
        self.title = title
        self.detail = detail
        self.board = board
        self.firmware = firmware
        self.tftTransport = tftTransport
    }
}

public struct ManualWifiHotspotPrompt: Identifiable {
    public let id = UUID()
    public let action: PendingFlashAction
    public let credentials: TftWifiCredentials
    public let notice: String?

    public init(action: PendingFlashAction, credentials: TftWifiCredentials, notice: String? = nil) {
        self.action = action
        self.credentials = credentials
        self.notice = notice
    }

    public var hasPassword: Bool {
        !credentials.password.isEmpty
    }

    public var displayPassword: String {
        hasPassword ? credentials.password : "无密码（开放热点）"
    }

    public var endpointText: String {
        "\(credentials.ip):\(TftWifiOtaClient.tcpPort)"
    }

    public var copyableSummary: String {
        "SSID: \(credentials.ssid)\n密码: \(displayPassword)\n目标地址: \(endpointText)"
    }
}

public struct ZonePresentation: Identifiable {
    public let zone: LightingProtocol.Zone
    public var id: Int { zone.rawValue }
}

public struct PowerPeakPresentation: Identifiable {
    public let id = UUID()
    public let snapshot: PowerPeakProtocol.Snapshot
}

public struct DisplayCapPresentation: Identifiable {
    public let id = UUID()
    public let enabled: Bool
}

@MainActor
public final class VehicleSessionViewModel: ObservableObject {
    @Published public var showDisclaimer = true
    @Published public var bluetoothState: CBManagerState = .unknown
    @Published public var isScanning = false
    @Published public var scannedVehicles: [ScannedVehicle] = []
    @Published public var showDevicePicker = false
    @Published public var isConnected = false
    @Published public var isAuthenticated = false
    @Published public var isOtaInProgress = false
    @Published public var isCommandBusy = false
    @Published public var connectedTitle = "连接你的九号"
    @Published public var connectedMeta = "开启蓝牙，发现附近车辆"
    @Published public var statusText = "等待连接车辆"
    @Published public var currentIdentity: VehicleIdentity?

    @Published public var selectedProfile: FirmwareProfile = .mzmix2024
    @Published public var customDisData: Data?
    @Published public var customDisName = ""
    @Published public var customDisSummary = ""
    @Published public var customTftData: Data?
    @Published public var customTftName = ""
    @Published public var customTftSummary = ""

    @Published public var progressVisible = false
    @Published public var progressTitle = ""
    @Published public var progressPercent = 0
    @Published public var progressDetail = ""
    @Published public var progressFailed = false

    @Published public var displayCapEnabled: Bool?
    @Published public var mz3SpeedUnlocked: Bool?
    @Published public var mz3SpeedStatusText = "连接 MZ3 30 后将自动读取当前速度显示状态（点击刷新）"
    @Published public var lightingSettings: LightingProtocol.Settings = LightingProtocol.defaults()

    // Full-screen feature sheets
    @Published public var activeLightingZone: ZonePresentation?
    @Published public var activePowerPeak: PowerPeakPresentation?
    @Published public var showPowerDiagnostic = false
    @Published public var activeDisplayCapSheet: DisplayCapPresentation?

    // Two-stage flash confirmation + manual Wi-Fi hotspot guidance + Wi-Fi fallback alerts
    @Published public var firstConfirmAction: PendingFlashAction?
    @Published public var secondConfirmAction: PendingFlashAction?
    @Published public var manualWifiPrompt: ManualWifiHotspotPrompt?
    @Published public var wifiFallbackAction: PendingFlashAction?
    @Published public var wifiFallbackCredentials: TftWifiCredentials?
    @Published public var canRetryManualWifiFallback = false
    @Published public var wifiFallbackReason = ""
    @Published public var alertMessage: String?

    @Published public var logs: [DiagnosticLogStore.Entry] = []

    public let logStore = DiagnosticLogStore()
    private let keyStore: PairingKeyStoring
    private let bleClient: VehicleBleClient
    private let wifiOtaClient: TftWifiOtaClient
    private var eta = EtaEstimator()
    private var logObserverId: UUID?

    public init() {
        self.keyStore = KeychainPairingKeyStore()
        let bleLogger = logStore.makeLogger(label: "ninebot.ble")
        let wifiLogger = logStore.makeLogger(label: "ninebot.wifi")
        self.bleClient = VehicleBleClient(logger: bleLogger)
        self.wifiOtaClient = TftWifiOtaClient(logger: wifiLogger)
        self.bleClient.delegate = self

        logObserverId = logStore.addObserver { [weak self] entry in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.logs.append(entry)
                if self.logs.count > 600 {
                    self.logs.removeFirst(self.logs.count - 600)
                }
            }
        }
    }

    deinit {
        if let id = logObserverId {
            logStore.removeObserver(id)
        }
    }

    public var isInteractiveBusy: Bool {
        isOtaInProgress || isCommandBusy
    }

    // MARK: - Scanning & Connection

    public func startScan(unfiltered: Bool) {
        guard !isScanning, !isInteractiveBusy else { return }
        isScanning = true
        scannedVehicles = []
        bleClient.startScan(unfiltered: unfiltered)
    }

    public func connect(to vehicle: ScannedVehicle) {
        showDevicePicker = false
        isScanning = false
        bleClient.stopScan()
        if let autoProfile = VehicleModelCatalog.autoSelectProfile(for: vehicle.name) {
            selectedProfile = autoProfile
        }
        connectedTitle = VehicleModelCatalog.displayName(vehicle.name) ?? vehicle.name ?? "Ninebot 车辆"
        connectedMeta = "\(vehicle.name ?? "未知设备") · 正在连接"
        isConnected = true
        bleClient.connect(vehicleId: vehicle.id, advertisedName: vehicle.name)
    }

    public func disconnect() {
        guard !isInteractiveBusy else { return }
        bleClient.disconnect()
    }

    public func pairOrLogin() {
        guard let identity = currentIdentity else {
            statusText = "尚未读取到车辆身份。"
            return
        }
        Task {
            if identity.savedKey, let savedKey = keyStore.load(vehicleKey: identity.serial) {
                do {
                    try await bleClient.login(identity: identity, key16: savedKey)
                    return
                } catch {
                    statusText = "已存密钥认证失败，转入临时配对…"
                }
            }
            do {
                let newKey = try await bleClient.pair(identity: identity)
                try keyStore.save(vehicleKey: identity.serial, key16: newKey)
                statusText = "配对及车辆认证成功，密钥已存入 iOS Keychain。"
            } catch {
                statusText = "配对失败：\(error.localizedDescription)"
                alertMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Firmware Loading & Double Confirmation

    public func requestBuiltInFlash(_ descriptor: FirmwareAssetDescriptor, tftTransport: TftTransportMode = .ble) {
        guard isAuthenticated, !isInteractiveBusy else {
            alertMessage = isAuthenticated ? "已有刷写或调试操作正在执行" : "请先完成车辆蓝牙认证"
            return
        }
        do {
            let data = try loadBundledFirmware(fileName: descriptor.fileName)
            let report = try FirmwareVerifier.verifyBuiltIn(data, against: descriptor)
            let effectiveTransport: TftTransportMode = descriptor.targetBoard == .tft ? tftTransport : .ble
            let channelLabel = descriptor.targetBoard == .tft ? effectiveTransport.channelDescription : "BLE GATT"
            firstConfirmAction = PendingFlashAction(
                title: "\(descriptor.targetBoard.rawValue) 写入：\(descriptor.title)",
                detail: "车型方案：\(selectedProfile.rawValue)\n文件：\(descriptor.fileName)\n大小：\(report.byteCount) B\nSHA-256：\(report.sha256.prefix(16))…\n通道：\(channelLabel)",
                board: descriptor.targetBoard,
                firmware: data,
                tftTransport: effectiveTransport
            )
        } catch {
            alertMessage = "固件校验失败：\(error.localizedDescription)"
        }
    }

    public func importCustomFirmware(url: URL, board: FirmwareTargetBoard) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let report = try FirmwareVerifier.verifyCustom(data, board: board)
            let summary = "\(url.lastPathComponent) · \(report.byteCount) B · \(report.recommendedLabel ?? "自定义固件")"
            if board == .dis {
                customDisData = data
                customDisName = url.lastPathComponent
                customDisSummary = summary
            } else {
                customTftData = data
                customTftName = url.lastPathComponent
                customTftSummary = summary
            }
            statusText = "已选择 \(summary)"
        } catch {
            alertMessage = "读取自定义固件失败：\(error.localizedDescription)"
        }
    }

    public func requestCustomFlash(board: FirmwareTargetBoard, tftTransport: TftTransportMode = .ble) {
        let data = board == .dis ? customDisData : customTftData
        let name = board == .dis ? customDisName : customTftName
        guard let data else { return }
        let sha = NinebotProtocol.sha256Hex(data)
        let effectiveTransport: TftTransportMode = board == .tft ? tftTransport : .ble
        let channelLabel = board == .tft ? effectiveTransport.channelDescription : "BLE GATT"
        firstConfirmAction = PendingFlashAction(
            title: "写入自定义 \(board.rawValue) 固件",
            detail: "文件：\(name)\n大小：\(data.count) B\nSHA-256：\(sha.prefix(16))…\n目标板：\(board.rawValue) (0x\(String(format: "%02X", board.boardId)))\n通道：\(channelLabel)",
            board: board,
            firmware: data,
            tftTransport: effectiveTransport
        )
    }

    public func advanceToSecondConfirmation() {
        secondConfirmAction = firstConfirmAction
        firstConfirmAction = nil
    }

    public func executeConfirmedFlash() {
        guard let action = secondConfirmAction else { return }
        secondConfirmAction = nil
        runFlash(action)
    }

    public func confirmManualWifiConnected() {
        guard let prompt = manualWifiPrompt else { return }
        manualWifiPrompt = nil
        runManualWifiTransfer(action: prompt.action, credentials: prompt.credentials)
    }

    public func cancelManualWifiPrompt() {
        guard manualWifiPrompt != nil else { return }
        manualWifiPrompt = nil
        progressVisible = false
        progressFailed = false
        statusText = "已取消 TFT 手动 Wi-Fi 写入"
    }

    public func fallbackToBleFromManualWifi() {
        guard let prompt = manualWifiPrompt else { return }
        manualWifiPrompt = nil
        let bleAction = PendingFlashAction(
            title: prompt.action.title,
            detail: prompt.action.detail,
            board: .tft,
            firmware: prompt.action.firmware,
            tftTransport: .ble
        )
        runFlash(bleAction)
    }

    public func retryManualWifiFromFallback() {
        guard let action = wifiFallbackAction, let creds = wifiFallbackCredentials else { return }
        let reason = wifiFallbackReason
        wifiFallbackAction = nil
        wifiFallbackCredentials = nil
        canRetryManualWifiFallback = false
        progressFailed = false
        progressDetail = "等待手动连接车机热点 \(creds.ssid)…"
        statusText = "请确认手机已连接热点 \(creds.ssid)，再点击开始高速写入"
        manualWifiPrompt = ManualWifiHotspotPrompt(
            action: action,
            credentials: creds,
            notice: reason.isEmpty ? nil : "上次连接未成功：\(reason)"
        )
    }

    public func dismissWifiFallback() {
        wifiFallbackAction = nil
        wifiFallbackCredentials = nil
        canRetryManualWifiFallback = false
    }

    public func executeWifiFallbackToBle() {
        guard let action = wifiFallbackAction else { return }
        dismissWifiFallback()
        let bleAction = PendingFlashAction(
            title: action.title,
            detail: action.detail,
            board: .tft,
            firmware: action.firmware,
            tftTransport: .ble
        )
        runFlash(bleAction)
    }

    /// Classifies a TFT Wi-Fi OTA failure and transitions ViewModel state cleanly:
    /// - Automatic hotspot join failures with credentials already fetched immediately open the manual hotspot sheet.
    /// - Other Wi-Fi / TCP errors present the fallback alert (preserving credentials for one-tap manual retry when applicable).
    public func handleWifiFailure(
        action: PendingFlashAction,
        credentials: TftWifiCredentials?,
        error: Error
    ) {
        let message = error.localizedDescription
        if let credentials, TftWifiOtaClient.shouldAutoPresentManualHotspot(for: error) {
            progressFailed = false
            progressDetail = "自动加入热点不可用，请手动连接热点 \(credentials.ssid)"
            statusText = "请手动连接车机 Wi-Fi：\(credentials.ssid)"
            manualWifiPrompt = ManualWifiHotspotPrompt(
                action: action,
                credentials: credentials,
                notice: "自动加入热点失败（未启用 Hotspot Configuration 权限或操作被取消）。请在系统设置手动连接以下车机热点后继续高速写入。"
            )
            return
        }

        progressFailed = true
        progressDetail = "失败 · \(message)"
        statusText = "写入失败：\(message)"
        if action.board == .tft && action.preferWifi && (isAuthenticated || credentials != nil) {
            wifiFallbackReason = message
            wifiFallbackAction = action
            wifiFallbackCredentials = credentials
            canRetryManualWifiFallback = credentials != nil && TftWifiOtaClient.shouldOfferManualHotspotRetry(for: error)
        } else {
            alertMessage = message
        }
    }

    private func runFlash(_ action: PendingFlashAction) {
        isOtaInProgress = true
        setIdleTimerDisabled(true)

        progressVisible = true
        progressFailed = false
        progressTitle = "\(action.title) · \(action.firmware.count) B"
        progressPercent = 0
        progressDetail = "固件已校验，准备写入 · 预计剩余 计算中"
        eta.reset()

        Task { [weak self] in
            guard let self else { return }
            defer {
                self.isOtaInProgress = false
                self.setIdleTimerDisabled(false)
            }
            var fetchedCredentials: TftWifiCredentials?
            do {
                if action.board == .dis {
                    try await bleClient.flashDisFirmware(
                        action.firmware,
                        onStage: { [weak self] msg in
                            Task { @MainActor in self?.statusText = msg }
                        },
                        onProgress: { [weak self] pct, idx, total in
                            Task { @MainActor in self?.updateProgress(channel: "DIS OTA", pct: pct, idx: idx, total: total) }
                        }
                    )
                    progressPercent = 100
                    progressDetail = "完成 · IAP CRC 已通过"
                } else if action.tftTransport == .wifiManual {
                    statusText = "正在通过蓝牙读取车机 Wi-Fi 热点信息 (0xE3/0xEB/0xEF)…"
                    let creds = try await bleClient.readTftWifiCredentials()
                    fetchedCredentials = creds
                    progressDetail = "已读取热点 \(creds.ssid)，等待手动连接…"
                    statusText = "请在系统设置连接车机 Wi-Fi：\(creds.ssid)"
                    manualWifiPrompt = ManualWifiHotspotPrompt(
                        action: action,
                        credentials: creds,
                        notice: nil
                    )
                } else if action.tftTransport == .wifiAuto {
                    statusText = "正在通过蓝牙读取车机 Wi-Fi 热点信息 (0xE3/0xEB/0xEF)…"
                    let creds = try await bleClient.readTftWifiCredentials()
                    fetchedCredentials = creds
                    try await wifiOtaClient.flashTftFirmware(
                        credentials: creds,
                        firmware: action.firmware,
                        autoJoinHotspot: true,
                        onStage: { [weak self] msg in
                            Task { @MainActor in self?.statusText = msg }
                        },
                        onProgress: { [weak self] pct, idx, total in
                            Task { @MainActor in self?.updateProgress(channel: "TFT Wi-Fi OTA", pct: pct, idx: idx, total: total) }
                        }
                    )
                    progressPercent = 100
                    progressDetail = "完成 · Wi-Fi 校验通过并已发送重启"
                } else {
                    try await bleClient.flashTftFirmwareOverBle(
                        action.firmware,
                        onStage: { [weak self] msg in
                            Task { @MainActor in self?.statusText = msg }
                        },
                        onProgress: { [weak self] pct, idx, total in
                            Task { @MainActor in self?.updateProgress(channel: "TFT OTA", pct: pct, idx: idx, total: total) }
                        }
                    )
                    progressPercent = 100
                    progressDetail = "完成 · IAP RESET 已发送"
                }
            } catch {
                if action.board == .tft && action.preferWifi {
                    handleWifiFailure(action: action, credentials: fetchedCredentials, error: error)
                } else {
                    progressFailed = true
                    progressDetail = "失败 · \(error.localizedDescription)"
                    statusText = "写入失败：\(error.localizedDescription)"
                    alertMessage = error.localizedDescription
                }
            }
        }
    }

    private func runManualWifiTransfer(action: PendingFlashAction, credentials: TftWifiCredentials) {
        isOtaInProgress = true
        setIdleTimerDisabled(true)

        progressVisible = true
        progressFailed = false
        progressTitle = "\(action.title) · \(action.firmware.count) B"
        progressPercent = 0
        progressDetail = "正在直连车机 TCP \(credentials.ip):\(TftWifiOtaClient.tcpPort)…"
        eta.reset()

        Task { [weak self] in
            guard let self else { return }
            defer {
                self.isOtaInProgress = false
                self.setIdleTimerDisabled(false)
            }
            do {
                try await wifiOtaClient.flashTftFirmware(
                    credentials: credentials,
                    firmware: action.firmware,
                    autoJoinHotspot: false,
                    onStage: { [weak self] msg in
                        Task { @MainActor in self?.statusText = msg }
                    },
                    onProgress: { [weak self] pct, idx, total in
                        Task { @MainActor in self?.updateProgress(channel: "TFT Wi-Fi OTA", pct: pct, idx: idx, total: total) }
                    }
                )
                progressPercent = 100
                progressDetail = "完成 · Wi-Fi 校验通过并已发送重启"
            } catch {
                handleWifiFailure(action: action, credentials: credentials, error: error)
            }
        }
    }

    // MARK: - MZMIX2024 Lighting / Power / DisplayCap & MZ3 Speed Toggle

    public func openLightingEditor(zone: LightingProtocol.Zone) {
        guard isAuthenticated, !isInteractiveBusy else { return }
        isCommandBusy = true
        statusText = "正在读取当前\(zone.title)设置…"
        Task {
            defer { isCommandBusy = false }
            if let live = try? await bleClient.readLighting() {
                lightingSettings = live
            }
            activeLightingZone = ZonePresentation(zone: zone)
        }
    }

    public func applyLightingAndWait(_ state: LightingProtocol.State) async throws -> LightingProtocol.Settings {
        let updated = try await bleClient.setLighting(state)
        lightingSettings = updated
        statusText = "\(state.zone.title)设置已应用"
        return updated
    }

    public func openPowerPeak() {
        guard isAuthenticated, !isInteractiveBusy else { return }
        isCommandBusy = true
        statusText = "正在读取功率触发灯效配置…"
        Task {
            defer { isCommandBusy = false }
            do {
                let snapshot = try await bleClient.readPowerPeak()
                activePowerPeak = PowerPeakPresentation(snapshot: snapshot)
            } catch {
                statusText = "未收到功率爆闪回执，请确认已刷入灯效固件 v14"
                alertMessage = "读取功率动画配置失败：\(error.localizedDescription)"
            }
        }
    }

    public func openDisplayCap() {
        guard isAuthenticated, !isInteractiveBusy else { return }
        isCommandBusy = true
        statusText = "正在读取仪表 25 km/h 显示状态…"
        Task {
            defer { isCommandBusy = false }
            do {
                let actual = try await bleClient.readDisplayCap()
                displayCapEnabled = actual
                activeDisplayCapSheet = DisplayCapPresentation(enabled: actual)
            } catch {
                displayCapEnabled = nil
                statusText = "未收到仪表显示修复回执，请使用配套灯效固件 v14。"
                alertMessage = "读取仪表显示状态失败：\(error.localizedDescription)"
            }
        }
    }

    public func setDisplayCapAndWait(_ enabled: Bool) async throws -> Bool {
        let actual = try await bleClient.setDisplayCap(enabled: enabled)
        displayCapEnabled = actual
        statusText = actual ? "已关闭 25 km/h 显示上限（重启后复位）" : "已恢复 25 km/h 显示上限"
        return actual
    }

    public nonisolated func readPowerDiagnosticSample() async throws -> PowerDiagnosticProtocol.Sample {
        try await bleClient.readPowerDiagnostic()
    }

    public nonisolated func readPowerPeakSnapshot() async throws -> PowerPeakProtocol.Snapshot {
        try await bleClient.readPowerPeak()
    }

    public nonisolated func applyPowerPeakSettings(_ settings: PowerPeakProtocol.Settings) async throws -> PowerPeakProtocol.Snapshot {
        try await bleClient.setPowerPeak(settings)
    }

    public nonisolated func clearPowerPeakSnapshot() async throws -> PowerPeakProtocol.Snapshot {
        try await bleClient.clearPowerPeak()
    }

    public func refreshMz3SpeedUnlockState() {
        guard isAuthenticated, !isInteractiveBusy else { return }
        mz3SpeedStatusText = "正在读取当前速度显示状态…"
        Task {
            do {
                let state = try await bleClient.readMz3SpeedUnlock()
                mz3SpeedUnlocked = state.unlocked
                mz3SpeedStatusText = state.unlocked
                    ? "当前状态：已解锁实际速度显示（0x\(String(format: "%04X", state.rawValue))）"
                    : "当前状态：未解锁（0x\(String(format: "%04X", state.rawValue))，点击刷新）"
            } catch {
                mz3SpeedStatusText = "读取失败：\(error.localizedDescription)（点击重试）"
            }
        }
    }

    public func toggleMz3SpeedUnlock(_ unlock: Bool) {
        guard isAuthenticated, !isInteractiveBusy else { return }
        isCommandBusy = true
        mz3SpeedStatusText = "正在写入并回读确认…"
        Task {
            defer { isCommandBusy = false }
            do {
                let state = try await bleClient.setMz3SpeedUnlock(unlock)
                mz3SpeedUnlocked = state.unlocked
                mz3SpeedStatusText = state.unlocked
                    ? "当前状态：已解锁实际速度显示（0x\(String(format: "%04X", state.rawValue))）"
                    : "当前状态：已恢复默认限幅（0x\(String(format: "%04X", state.rawValue))）"
                statusText = state.unlocked ? "MZ3 30 速度显示已解锁" : "MZ3 30 速度显示已恢复限幅"
            } catch {
                mz3SpeedStatusText = "写入失败：\(error.localizedDescription)"
                alertMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Helpers

    private func updateProgress(channel: String, pct: Int, idx: Int, total: Int) {
        progressPercent = pct
        let remain = eta.update(packetIndex: idx, packetCount: total)
        progressDetail = "\(channel) · \(idx) / \(total) 块 · \(remain)"
        statusText = "\(channel) \(pct)%  (\(idx)/\(total))"
    }

    private func loadBundledFirmware(fileName: String) throws -> Data {
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        guard let url = Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "Firmware")
            ?? Bundle.main.url(forResource: base, withExtension: ext) else {
            throw NSError(domain: "NinebotDebug", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "App 资源包中未找到固件 \(fileName)"
            ])
        }
        return try Data(contentsOf: url)
    }

    private func setIdleTimerDisabled(_ disabled: Bool) {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = disabled
        #endif
    }
}

extension VehicleSessionViewModel: VehicleBleClientDelegate {
    public nonisolated func bleClient(_ client: VehicleBleClient, didUpdateBluetoothState state: CBManagerState) {
        Task { @MainActor in self.bluetoothState = state }
    }

    public nonisolated func bleClient(_ client: VehicleBleClient, didDiscoverVehicles vehicles: [ScannedVehicle]) {
        Task { @MainActor in
            self.isScanning = false
            self.scannedVehicles = vehicles
            if vehicles.count == 1 && vehicles[0].isVehicleCandidate {
                self.connect(to: vehicles[0])
            } else if !vehicles.isEmpty {
                self.showDevicePicker = true
            }
        }
    }

    public nonisolated func bleClient(_ client: VehicleBleClient, didUpdateStatus message: String) {
        Task { @MainActor in self.statusText = message }
    }

    public nonisolated func bleClient(_ client: VehicleBleClient, didReceiveIdentity identity: VehicleIdentity) {
        Task { @MainActor in
            self.currentIdentity = identity
            self.connectedMeta = "SN \(NinebotProtocol.maskSerial(identity.serial)) · 等待配对/认证"
            if identity.savedKey, let saved = self.keyStore.load(vehicleKey: identity.serial) {
                Task {
                    try? await client.login(identity: identity, key16: saved)
                }
            }
        }
    }

    public nonisolated func bleClientDidAuthenticate(_ client: VehicleBleClient) {
        Task { @MainActor in
            self.isAuthenticated = true
            let masked = NinebotProtocol.maskSerial(self.currentIdentity?.serial)
            self.connectedMeta = "SN \(masked) · BLE 已认证 (maxWrite=\(client.maxWritePayloadLength)B)"
            self.statusText = "认证成功，已就绪"
            if self.selectedProfile == .mz330 {
                self.refreshMz3SpeedUnlockState()
            }
        }
    }

    public nonisolated func bleClient(_ client: VehicleBleClient, didDisconnect reason: String) {
        Task { @MainActor in
            self.isConnected = false
            self.isAuthenticated = false
            self.isCommandBusy = false
            self.currentIdentity = nil
            self.displayCapEnabled = nil
            self.mz3SpeedUnlocked = nil
            self.activeDisplayCapSheet = nil
            self.connectedTitle = "连接你的九号"
            self.connectedMeta = "开启蓝牙，发现附近车辆"
            self.statusText = reason
        }
    }
}
