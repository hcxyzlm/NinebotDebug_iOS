import Foundation
@preconcurrency import Dispatch
import Network
#if os(iOS)
import NetworkExtension
#endif

/// Transport mode selection for TFT firmware flashing.
public enum TftTransportMode: String, Sendable, Equatable, CaseIterable {
    /// Read SoftAP SSID/password via BLE, guide the user to connect in iOS Settings -> Wi-Fi,
    /// then flash over `NWConnection(.wifi)` directly without requiring the Hotspot Configuration entitlement.
    case wifiManual
    /// Attempt `NEHotspotConfigurationManager` automatic hotspot join first; automatically falls back
    /// to the manual hotspot guidance sheet if the entitlement is absent or system join fails.
    case wifiAuto
    /// Compatible BLE GATT OTA (`trans_mode=5`).
    case ble

    public var usesWifi: Bool {
        self != .ble
    }

    public var channelDescription: String {
        switch self {
        case .wifiManual: return "Wi-Fi P2P 高速（手动连热点 · 免签名权限）"
        case .wifiAuto: return "Wi-Fi P2P 高速（自动加入热点，失败可转手动/BLE）"
        case .ble: return "BLE GATT（trans_mode=5）"
        }
    }
}

/// High-speed TFT OTA client over the vehicle's Wi-Fi P2P GO SoftAP TCP server
/// (192.168.1.1:16868, plaintext 5A A5 com_protocol v3, 128-packet sliding window).
/// Uses `Network.framework` (`NWConnection` with `requiredInterfaceType = .wifi`) to prevent iOS
/// cellular interfaces from hijacking local 192.168.1.1 traffic.
public final class TftWifiOtaClient: @unchecked Sendable {
    public static let tcpPort: UInt16 = 16868
    public static let defaultIP = "192.168.1.1"

    private static let packetSize = 128
    private static let defaultWindow = 128

    public enum WifiOtaError: LocalizedError, Equatable {
        case invalidCredentials
        case emptyFirmware
        case hotspotJoinFailed(String)
        case tcpFailed(String)
        case checksumMismatch(expected: UInt16, actual: UInt16)
        case protocolRejected(String)

        public var errorDescription: String? {
            switch self {
            case .invalidCredentials: return "未获取到有效车机 Wi-Fi SSID"
            case .emptyFirmware: return "TFT 固件为空"
            case .hotspotJoinFailed(let msg): return msg
            case .tcpFailed(let msg): return msg
            case .checksumMismatch(let expected, let actual):
                return String(format: "TFT Wi-Fi 响应校验失败：expected=0x%04X actual=0x%04X", expected, actual)
            case .protocolRejected(let msg): return msg
            }
        }
    }

    /// Returns true when automatic `NEHotspotConfiguration` join failed (e.g. missing Hotspot Configuration
    /// entitlement on a free Apple ID or user tapped Cancel), meaning the UI should immediately open the
    /// manual Wi-Fi hotspot guidance sheet with the already-fetched credentials.
    public static func shouldAutoPresentManualHotspot(for error: Error) -> Bool {
        if case .hotspotJoinFailed = error as? WifiOtaError {
            return true
        }
        return false
    }

    /// Returns true when the error is Wi-Fi association or TCP reachability related so retrying via the
    /// manual hotspot guidance sheet makes sense.
    public static func shouldOfferManualHotspotRetry(for error: Error) -> Bool {
        switch error as? WifiOtaError {
        case .hotspotJoinFailed, .tcpFailed:
            return true
        default:
            return false
        }
    }

    private let logger: NinebotLogger

    public init(logger: NinebotLogger) {
        self.logger = logger
    }

    /// Plaintext com_protocol v3 frame encoder used over the WPA2 SoftAP TCP channel.
    public static func encodePlainTcpFrame(command: UInt8, index: UInt8, payload: Data = Data()) -> Data {
        let len = UInt8(payload.count)
        var frame = Data(capacity: 9 + payload.count)
        frame.append(0x5A)
        frame.append(0xA5)
        frame.append(len)
        frame.append(NinebotProtocol.appBtId)
        frame.append(NinebotProtocol.tftBoardId)
        frame.append(command)
        frame.append(index)
        frame.append(payload)

        var sum: UInt32 = 0
        for i in 2..<(7 + payload.count) {
            sum = sum &+ UInt32(frame[i])
        }
        let csum = UInt16((~sum) & 0xFFFF)
        frame.append(UInt8(csum & 0xFF))
        frame.append(UInt8((csum >> 8) & 0xFF))
        return frame
    }

    /// Validates checksum of a single plaintext TCP response frame.
    public static func validateTcpResponseChecksum(_ frame: Data) throws {
        guard frame.count >= 9, frame[0] == 0x5A, frame[1] == 0xA5 else {
            throw WifiOtaError.protocolRejected("TFT Wi-Fi 响应帧头非法")
        }
        let len = Int(frame[2])
        guard frame.count == 9 + len else {
            throw WifiOtaError.protocolRejected("TFT Wi-Fi 响应帧长度不一致")
        }
        var sum: UInt32 = 0
        for i in 2..<(7 + len) {
            sum = sum &+ UInt32(frame[i])
        }
        let expected = UInt16((~sum) & 0xFFFF)
        let actual = UInt16(frame[7 + len]) | (UInt16(frame[8 + len]) << 8)
        guard expected == actual else {
            throw WifiOtaError.checksumMismatch(expected: expected, actual: actual)
        }
    }

    public func flashTftFirmware(
        credentials: TftWifiCredentials,
        firmware: Data,
        autoJoinHotspot: Bool = true,
        onStage: @escaping @Sendable (String) -> Void,
        onProgress: @escaping @Sendable (_ percent: Int, _ packetIndex: Int, _ packetCount: Int) -> Void
    ) async throws {
        guard !credentials.ssid.isEmpty else { throw WifiOtaError.invalidCredentials }
        guard !firmware.isEmpty else { throw WifiOtaError.emptyFirmware }

        #if os(iOS)
        if autoJoinHotspot {
            onStage("正在连接车机 Wi-Fi：\(credentials.ssid)（请在系统弹窗点“加入”）…")
            try await joinHotspot(ssid: credentials.ssid, password: credentials.password)
            try await Task.sleep(nanoseconds: 350_000_000)
            onStage("Wi-Fi 已就绪，正在通过 Wi-Fi 网卡直连 TCP \(credentials.ip):\(Self.tcpPort)…")
        } else {
            onStage("正在通过已连接的车机 Wi-Fi（\(credentials.ssid)）直连 TCP \(credentials.ip):\(Self.tcpPort)…")
        }
        #else
        onStage("Wi-Fi 已就绪，正在通过 Wi-Fi 网卡直连 TCP \(credentials.ip):\(Self.tcpPort)…")
        #endif
        let stream = try await TcpStream.connect(host: credentials.ip, port: Self.tcpPort, logger: logger)
        defer {
            stream.close()
            #if os(iOS)
            if autoJoinHotspot {
                NEHotspotConfigurationManager.shared.removeConfiguration(forSSID: credentials.ssid)
            }
            #endif
        }

        // 1. IAP_BEGIN (cmd=0x07, payload = u32_le(size) + md5[16])
        let md5 = NinebotProtocol.md5Data(firmware)
        let crc = NinebotProtocol.calculateIapCrc(firmware)
        let beginPayload = NinebotProtocol.encodeUInt32LE(UInt32(firmware.count)) + md5
        onStage("TFT Wi-Fi OTA：发送 IAP BEGIN（size=\(firmware.count)）")
        try await stream.send(Self.encodePlainTcpFrame(command: NinebotProtocol.cmdIapBegin, index: 0, payload: beginPayload))

        let beginResp = try await stream.readTftResponse(timeoutSeconds: 8.0)
        guard beginResp[6] == 0 else {
            throw WifiOtaError.protocolRejected("TFT Wi-Fi IAP BEGIN 失败，status=\(beginResp[6])")
        }
        let beginData = Self.responsePayload(beginResp)
        var window = beginData.count >= 3 ? Int(NinebotProtocol.uint16LE(beginData, at: 1)) : Self.defaultWindow
        if window <= 0 || window > 255 { window = Self.defaultWindow }
        let resumeIndex = beginData.count >= 7 ? Int(NinebotProtocol.int32LE(beginData, at: 3)) : -1

        let packetCount = (firmware.count + Self.packetSize - 1) / Self.packetSize
        var packetIndex = resumeIndex >= 0 ? resumeIndex + 1 : 0
        guard packetIndex >= 0 && packetIndex <= packetCount else {
            throw WifiOtaError.protocolRejected("TFT Wi-Fi 断点索引非法：\(resumeIndex)/\(packetCount)")
        }
        onStage("TFT Wi-Fi IAP BEGIN 成功；window=\(window)，resume=\(resumeIndex)，共 \(packetCount) 包")

        // 2. IAP_WRITE (128B per packet, batch flush every 4 packets to match AP 512B/1024B kfifo)
        var retryCount = 0
        var lastPercent = -1
        while packetIndex < packetCount {
            let windowEnd = min(packetCount - 1, ((packetIndex / window) + 1) * window - 1)
            var batch = Data(capacity: 4 * 140)
            for idx in packetIndex...windowEnd {
                let offset = idx * Self.packetSize
                let length = min(Self.packetSize, firmware.count - offset)
                let chunk = Data(firmware[offset..<(offset + length)])
                batch.append(Self.encodePlainTcpFrame(
                    command: NinebotProtocol.cmdIapWrite,
                    index: UInt8((idx % window) & 0xFF),
                    payload: chunk
                ))
                if ((idx - packetIndex + 1) & 3) == 0 || idx == windowEnd {
                    try await stream.send(batch)
                    batch.removeAll(keepingCapacity: true)
                }
            }

            let writeResp = try await stream.readTftResponse(timeoutSeconds: 10.0)
            let ackStatus = writeResp[6]
            let respData = Self.responsePayload(writeResp)
            let ackedIndex = respData.count >= 4 ? Int(NinebotProtocol.int32LE(respData, at: 0)) : windowEnd

            if ackStatus == 5 && retryCount < 5 {
                retryCount += 1
                packetIndex = (ackedIndex >= -1 && ackedIndex < packetCount) ? ackedIndex + 1 : packetIndex
                onStage("TFT Wi-Fi 请求重传（\(retryCount)/5），从包 \(packetIndex) 继续")
                continue
            }
            guard ackStatus == 0 else {
                throw WifiOtaError.protocolRejected("TFT Wi-Fi IAP WRITE 失败，status=\(ackStatus)，packet=\(windowEnd)")
            }

            retryCount = 0
            packetIndex = windowEnd + 1
            let percent = min(99, packetIndex * 100 / packetCount)
            if percent != lastPercent || packetIndex == packetCount {
                lastPercent = percent
                onProgress(percent, packetIndex, packetCount)
            }
        }

        // 3. IAP_CRC (cmd=0x09)
        onStage("TFT Wi-Fi 传输完成，校验固件 MD5/CRC…")
        try await stream.send(Self.encodePlainTcpFrame(
            command: NinebotProtocol.cmdIapCrc,
            index: 0,
            payload: NinebotProtocol.encodeUInt32LE(crc)
        ))
        let verifyResp = try await stream.readTftResponse(timeoutSeconds: 20.0)
        guard verifyResp[6] == 0 else {
            throw WifiOtaError.protocolRejected("TFT Wi-Fi 校验失败，status=\(verifyResp[6])")
        }

        // 4. IAP_RESET (cmd=0x0A)
        onStage("TFT Wi-Fi 校验通过，发送重启刷写指令…")
        try await stream.send(Self.encodePlainTcpFrame(command: NinebotProtocol.cmdIapReset, index: 0))
        try await Task.sleep(nanoseconds: 600_000_000)
        onProgress(100, packetCount, packetCount)
        onStage("TFT Wi-Fi 高速 OTA 完成，等待仪表自动重启刷写")
    }

    private static func responsePayload(_ frame: Data) -> Data {
        let len = Int(frame[2])
        guard len > 0, frame.count >= 7 + len else { return Data() }
        return Data(frame[7..<(7 + len)])
    }

    #if os(iOS)
    private func joinHotspot(ssid: String, password: String) async throws {
        let config: NEHotspotConfiguration
        if password.isEmpty {
            config = NEHotspotConfiguration(ssid: ssid)
        } else {
            config = NEHotspotConfiguration(ssid: ssid, passphrase: password, isWEP: false)
        }
        config.joinOnce = true
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            NEHotspotConfigurationManager.shared.apply(config) { error in
                if let error = error as NSError? {
                    // Already associated with the target SoftAP is not an error
                    if error.domain == NEHotspotConfigurationErrorDomain,
                       error.code == NEHotspotConfigurationError.alreadyAssociated.rawValue {
                        cont.resume()
                    } else {
                        cont.resume(throwing: WifiOtaError.hotspotJoinFailed(
                            "加入车机 Wi-Fi 失败（\(error.localizedDescription)）。若使用免费签名，请在系统设置手动连接热点 \(ssid) 后重试，或切换蓝牙写入。"
                        ))
                    }
                } else {
                    cont.resume()
                }
            }
        }
    }
    #endif
}

// MARK: - Wi-Fi-Pinned NWConnection Stream Helper

private final class TcpStream: @unchecked Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "com.reawork.tftpatcher.wifi-ota")
    private var rxBuffer = Data()

    private init(connection: NWConnection) {
        self.connection = connection
    }

    static func connect(host: String, port: UInt16, logger: NinebotLogger) async throws -> TcpStream {
        var lastError: Error?
        for attempt in 1...3 {
            do {
                let tcpOptions = NWProtocolTCP.Options()
                tcpOptions.noDelay = true
                tcpOptions.connectionTimeout = 8
                let params = NWParameters(tls: nil, tcp: tcpOptions)
                params.requiredInterfaceType = .wifi

                let conn = NWConnection(
                    host: NWEndpoint.Host(host),
                    port: NWEndpoint.Port(rawValue: port)!,
                    using: params
                )
                try await waitReady(connection: conn)
                return TcpStream(connection: conn)
            } catch {
                lastError = error
                logger.warning("TCP 连接第 \(attempt)/3 次失败: \(error.localizedDescription)")
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
        }
        throw TftWifiOtaClient.WifiOtaError.tcpFailed(
            "无法连接车机 TCP \(host):\(port)（\(lastError?.localizedDescription ?? "未知错误")）"
        )
    }

    private final class AtomicFlag: @unchecked Sendable {
        var value = false
    }

    private static func waitReady(connection: NWConnection) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let queue = DispatchQueue(label: "com.reawork.tftpatcher.wifi-connect")
            let settled = AtomicFlag()
            connection.stateUpdateHandler = { state in
                guard !settled.value else { return }
                switch state {
                case .ready:
                    settled.value = true
                    connection.stateUpdateHandler = nil
                    cont.resume()
                case .failed(let error):
                    settled.value = true
                    connection.stateUpdateHandler = nil
                    connection.cancel()
                    cont.resume(throwing: error)
                case .cancelled:
                    settled.value = true
                    connection.stateUpdateHandler = nil
                    cont.resume(throwing: TftWifiOtaClient.WifiOtaError.tcpFailed("TCP 连接已取消"))
                default:
                    break
                }
            }
            connection.start(queue: queue)
        }
    }

    func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error {
                    cont.resume(throwing: TftWifiOtaClient.WifiOtaError.tcpFailed(error.localizedDescription))
                } else {
                    cont.resume()
                }
            })
        }
    }

    func readTftResponse(timeoutSeconds: TimeInterval) async throws -> Data {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while true {
            if let frame = try extractNextValidTftResponse() {
                return frame
            }
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else {
                throw TftWifiOtaClient.WifiOtaError.tcpFailed("等待车机 TCP 响应超时")
            }
            let chunk = try await receiveChunk(timeoutSeconds: remaining)
            rxBuffer.append(chunk)
        }
    }

    private func extractNextValidTftResponse() throws -> Data? {
        while rxBuffer.count >= 3 {
            if rxBuffer[0] != 0x5A || rxBuffer[1] != 0xA5 {
                rxBuffer.removeFirst()
                continue
            }
            let len = Int(rxBuffer[2])
            let total = 9 + len
            if rxBuffer.count < total {
                return nil
            }
            let frame = Data(rxBuffer.prefix(total))
            rxBuffer.removeFirst(total)
            try TftWifiOtaClient.validateTcpResponseChecksum(frame)
            if frame[3] == NinebotProtocol.tftBoardId && frame[5] == NinebotProtocol.cmdWifiResponse {
                return frame
            }
        }
        return nil
    }

    private func receiveChunk(timeoutSeconds: TimeInterval) async throws -> Data {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            let settled = AtomicFlag()
            let timer = DispatchWorkItem { [weak self] in
                guard !settled.value else { return }
                settled.value = true
                self?.connection.cancel()
                cont.resume(throwing: TftWifiOtaClient.WifiOtaError.tcpFailed("车机 TCP 读取超时"))
            }
            queue.asyncAfter(deadline: .now() + timeoutSeconds, execute: timer)

            connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, isComplete, error in
                self.queue.async {
                    guard !settled.value else { return }
                    settled.value = true
                    timer.cancel()
                    if let error {
                        cont.resume(throwing: TftWifiOtaClient.WifiOtaError.tcpFailed(error.localizedDescription))
                    } else if let data, !data.isEmpty {
                        cont.resume(returning: data)
                    } else if isComplete {
                        cont.resume(throwing: TftWifiOtaClient.WifiOtaError.tcpFailed("车机 TCP 连接已断开"))
                    } else {
                        cont.resume(returning: Data())
                    }
                }
            }
        }
    }

    func close() {
        connection.cancel()
    }
}
