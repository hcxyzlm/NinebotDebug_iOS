@preconcurrency import CoreBluetooth
import Foundation

public struct ScannedVehicle: Identifiable, Sendable {
    public let id: UUID
    public let name: String?
    public let rssi: Int
    public let serviceUUIDs: [String]
    public let isVehicleCandidate: Bool
    public let modelLabel: String?

    public init(
        id: UUID,
        name: String?,
        rssi: Int,
        serviceUUIDs: [String]
    ) {
        self.id = id
        self.name = name
        self.rssi = rssi
        self.serviceUUIDs = serviceUUIDs
        self.isVehicleCandidate = VehicleModelCatalog.isVehicleCandidate(name)
        self.modelLabel = VehicleModelCatalog.scanLabel(name)
    }
}

public struct VehicleIdentity: Equatable, Sendable {
    public let savedKey: Bool
    public let authParameter: Data
    public let serialBytes: Data
    public let serial: String

    public init(savedKey: Bool, authParameter: Data, serialBytes: Data, serial: String) {
        self.savedKey = savedKey
        self.authParameter = authParameter
        self.serialBytes = serialBytes
        self.serial = serial
    }
}

public struct Mz3SpeedToggleState: Equatable, Sendable {
    public let unlocked: Bool
    public let rawValue: UInt16

    public init(unlocked: Bool, rawValue: UInt16) {
        self.unlocked = unlocked
        self.rawValue = rawValue
    }
}

public struct TftWifiCredentials: Equatable, Sendable {
    public let ssid: String
    public let password: String
    public let ip: String

    public init(ssid: String, password: String, ip: String = TftWifiOtaClient.defaultIP) {
        self.ssid = ssid
        self.password = password
        self.ip = ip.isEmpty ? TftWifiOtaClient.defaultIP : ip
    }
}

public protocol VehicleBleClientDelegate: AnyObject, Sendable {
    func bleClient(_ client: VehicleBleClient, didUpdateBluetoothState state: CBManagerState)
    func bleClient(_ client: VehicleBleClient, didDiscoverVehicles vehicles: [ScannedVehicle])
    func bleClient(_ client: VehicleBleClient, didUpdateStatus message: String)
    func bleClient(_ client: VehicleBleClient, didReceiveIdentity identity: VehicleIdentity)
    func bleClientDidAuthenticate(_ client: VehicleBleClient)
    func bleClient(_ client: VehicleBleClient, didDisconnect reason: String)
}

/// CoreBluetooth implementation of Ninebot GATT transport, Encryption2 handshake/pairing,
/// adaptive 224B/128B DIS OTA, windowed TFT BLE OTA, and all extension diagnostic commands.
public final class VehicleBleClient: NSObject, @unchecked Sendable {
    public enum BleError: LocalizedError {
        case bluetoothUnavailable(String)
        case missingAdvertisedName
        case notAuthenticated
        case operationInProgress
        case disconnected(String)
        case timeout(String)
        case protocolRejected(String)
        case macMismatch

        public var errorDescription: String? {
            switch self {
            case .bluetoothUnavailable(let msg): return msg
            case .missingAdvertisedName: return "蓝牙广播名称不可用，无法派生 Encryption2 初始密钥"
            case .notAuthenticated: return "车辆尚未完成 Encryption2 认证"
            case .operationInProgress: return "已有固件或诊断操作正在执行"
            case .disconnected(let reason): return reason
            case .timeout(let stage): return "\(stage) 响应超时"
            case .protocolRejected(let msg): return msg
            case .macMismatch: return "车辆响应 MAC 校验失败"
            }
        }
    }

    private static let serviceNordic = CBUUID(string: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E")
    private static let txNordic = CBUUID(string: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E")
    private static let rxNordic = CBUUID(string: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E")
    private static let serviceNinebot = CBUUID(string: "6E400001-0000-0000-006E-696E65626F74")
    private static let txNinebot = CBUUID(string: "6E400002-0000-0000-006E-696E65626F74")
    private static let rxNinebot = CBUUID(string: "6E400003-0000-0000-006E-696E65626F74")

    private final class PendingRequest: @unchecked Sendable {
        let predicate: (Data) -> Bool
        let initial: Bool
        let ignoreMacMismatch: Bool
        let interim: ((Data) -> Void)?
        let continuation: CheckedContinuation<Data, Error>
        var timeoutTask: DispatchWorkItem?
        var completed = false

        init(
            predicate: @escaping (Data) -> Bool,
            initial: Bool,
            ignoreMacMismatch: Bool,
            interim: ((Data) -> Void)?,
            continuation: CheckedContinuation<Data, Error>
        ) {
            self.predicate = predicate
            self.initial = initial
            self.ignoreMacMismatch = ignoreMacMismatch
            self.interim = interim
            self.continuation = continuation
        }
    }

    public weak var delegate: VehicleBleClientDelegate?
    private let queue = DispatchQueue(label: "com.reawork.tftpatcher.ble", qos: .userInitiated)
    private let logger: NinebotLogger
    private var central: CBCentralManager!
    private let receiveBuffer = EncryptedNotificationBuffer()

    private var discoveredPeripherals: [UUID: CBPeripheral] = [:]
    private var discoveredMeta: [UUID: ScannedVehicle] = [:]
    private var scanStopWorkItem: DispatchWorkItem?

    private var activePeripheral: CBPeripheral?
    private var txCharacteristic: CBCharacteristic?
    private var rxCharacteristic: CBCharacteristic?
    private var encryption: NinebotEncryption2?
    private var deviceName: String?
    private var counter: Int = 2
    private var highestReceived: Int = -1
    private var authenticated = false
    private var operationBusy = false
    private var pending: PendingRequest?
    private var writeReadyContinuation: CheckedContinuation<Void, Never>?
    private var writeAckContinuation: CheckedContinuation<Void, Error>?

    public private(set) var currentIdentity: VehicleIdentity?

    public var isAuthenticated: Bool {
        queue.sync { authenticated }
    }

    public var isBusy: Bool {
        queue.sync { operationBusy }
    }

    /// Maximum single ATT write payload reported by iOS CoreBluetooth (237+ enables 224B DIS fast mode).
    public var maxWritePayloadLength: Int {
        queue.sync {
            guard let peripheral = activePeripheral else { return 20 }
            return peripheral.maximumWriteValueLength(for: .withoutResponse)
        }
    }

    public init(logger: NinebotLogger) {
        self.logger = logger
        super.init()
        self.central = CBCentralManager(delegate: self, queue: queue)
    }

    // MARK: - Scan & Connect

    public func startScan(unfiltered: Bool, durationSeconds: TimeInterval = 8.0) {
        queue.async { [weak self] in
            guard let self else { return }
            guard self.central.state == .poweredOn else {
                self.delegate?.bleClient(self, didUpdateStatus: "蓝牙未开启或未授权，请在系统设置开启蓝牙。")
                return
            }
            self.scanStopWorkItem?.cancel()
            self.discoveredPeripherals.removeAll()
            self.discoveredMeta.removeAll()
            self.delegate?.bleClient(self, didUpdateStatus: unfiltered ? "无过滤扫描中：收集全部 BLE 广播…" : "扫描中，请让车辆仪表保持通电…")
            self.central.scanForPeripherals(
                withServices: nil,
                options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
            )
            let work = DispatchWorkItem { [weak self] in
                self?.stopScanInternal(unfiltered: unfiltered)
            }
            self.scanStopWorkItem = work
            self.queue.asyncAfter(deadline: .now() + durationSeconds, execute: work)
        }
    }

    public func stopScan() {
        queue.async { [weak self] in
            self?.scanStopWorkItem?.cancel()
            self?.central.stopScan()
        }
    }

    private func stopScanInternal(unfiltered: Bool) {
        central.stopScan()
        var list = Array(discoveredMeta.values)
        if !unfiltered {
            list = list.filter(\.isVehicleCandidate)
        }
        list.sort { $0.rssi > $1.rssi }
        delegate?.bleClient(self, didDiscoverVehicles: list)
        if list.isEmpty {
            delegate?.bleClient(self, didUpdateStatus: unfiltered ? "无过滤扫描未发现任何 BLE 设备。" : "未发现车辆主蓝牙，请靠近车辆重试。")
        } else {
            delegate?.bleClient(self, didUpdateStatus: "扫描完成，发现 \(list.count) 台设备。")
        }
    }

    public func connect(vehicleId: UUID, advertisedName: String?) {
        queue.async { [weak self] in
            guard let self else { return }
            self.disconnectInternal(reason: "正在重新建立车辆连接", notify: false)
            guard let peripheral = self.discoveredPeripherals[vehicleId] else {
                self.delegate?.bleClient(self, didDisconnect: "未找到选中的 BLE 外设缓存，请重新扫描")
                return
            }
            let resolvedName = (advertisedName?.isEmpty == false ? advertisedName : peripheral.name)
            guard let name = resolvedName, !name.isEmpty else {
                self.delegate?.bleClient(self, didDisconnect: BleError.missingAdvertisedName.localizedDescription)
                return
            }
            self.deviceName = name
            self.activePeripheral = peripheral
            peripheral.delegate = self
            self.logger.info("selected_device_name=\(name) id=\(vehicleId.uuidString.prefix(8))")
            self.delegate?.bleClient(self, didUpdateStatus: "正在建立 GATT 连接…")
            self.central.connect(peripheral, options: nil)
        }
    }

    public func disconnect(reason: String = "已断开车辆连接") {
        queue.async { [weak self] in
            self?.disconnectInternal(reason: reason, notify: true)
        }
    }

    private func disconnectInternal(reason: String, notify: Bool) {
        authenticated = false
        operationBusy = false
        currentIdentity = nil
        receiveBuffer.reset()
        counter = 2
        highestReceived = -1
        if let req = pending {
            pending = nil
            req.timeoutTask?.cancel()
            if !req.completed {
                req.completed = true
                req.continuation.resume(throwing: BleError.disconnected(reason))
            }
        }
        if let ack = writeAckContinuation {
            writeAckContinuation = nil
            ack.resume(throwing: BleError.disconnected(reason))
        }
        if let ready = writeReadyContinuation {
            writeReadyContinuation = nil
            ready.resume()
        }
        if let peripheral = activePeripheral {
            activePeripheral = nil
            txCharacteristic = nil
            rxCharacteristic = nil
            central.cancelPeripheralConnection(peripheral)
        }
        if notify {
            delegate?.bleClient(self, didDisconnect: reason)
        }
    }

    // MARK: - Encryption2 Precomm / Login / Pairing

    public func precomm() async throws -> VehicleIdentity {
        let plain = NinebotProtocol.dataFromHex("5AA5003E045B00")
        let response = try await sendInitialAndWait(
            plain: plain,
            timeoutSeconds: 6.0,
            stage: "Precomm",
            predicate: { frame in
                frame.count >= 37 && frame[3] == NinebotProtocol.authBoardId && frame[5] == NinebotProtocol.cmdPrecomm
            }
        )
        let savedKey = response[6] != 0
        let authParam = Data(response[7..<23])
        let serialBytes = Data(response[23..<37])
        let serial = String(bytes: serialBytes, encoding: .ascii)?
            .replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased() ?? ""
        guard serial.count == 14, serial.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }) else {
            throw BleError.protocolRejected("车辆未返回有效的 14 字节序列号")
        }
        let identity = VehicleIdentity(
            savedKey: savedKey,
            authParameter: authParam,
            serialBytes: serialBytes,
            serial: serial
        )
        queue.sync { self.currentIdentity = identity }
        delegate?.bleClient(self, didReceiveIdentity: identity)
        return identity
    }

    public func login(identity: VehicleIdentity, key16: Data) async throws {
        guard identity.savedKey else {
            throw BleError.protocolRejected("车辆没有已保存的 BLE 密码，请先临时配对")
        }
        delegate?.bleClient(self, didUpdateStatus: "正在使用本机 Keychain 密钥认证…")
        try queue.sync {
            guard let enc = self.encryption else { throw BleError.disconnected("加密上下文未初始化") }
            try enc.establish(password16: key16, auth16: identity.authParameter)
            self.counter = 2
            self.highestReceived = -1
        }
        try await authenticate(serialBytes: identity.serialBytes)
    }

    public func pair(identity: VehicleIdentity) async throws -> Data {
        var secret = NinebotEncryption2.randomBytes(32)
        defer {
            secret.resetBytes(in: 0..<secret.count)
        }
        let key16 = Data(secret.prefix(16))

        try queue.sync {
            guard let enc = self.encryption else { throw BleError.disconnected("加密上下文未初始化") }
            try enc.establish(password16: key16, auth16: identity.authParameter)
            self.counter = 2
            self.highestReceived = -1
        }

        delegate?.bleClient(self, didUpdateStatus: "正在准备临时配对…")
        let triggerFrame = NinebotProtocol.dataFromHex("5AA50E3E045D00") + identity.serialBytes
        for _ in 0..<3 {
            try await sendEncryptedNoWait(plain: triggerFrame)
            try await Task.sleep(nanoseconds: 510_000_000)
        }

        try queue.sync {
            guard let enc = self.encryption else { throw BleError.disconnected("加密上下文未初始化") }
            try enc.establishPairing(auth16: identity.authParameter)
            self.receiveBuffer.reset()
            self.highestReceived = -1
        }

        delegate?.bleClient(self, didUpdateStatus: "配对请求已发送，请在 60 秒内按下车辆按键确认…")
        let pairFrame = NinebotProtocol.dataFromHex("5AA5203E045C00") + secret
        let reply = try await sendEncryptedAndWait(
            plain: pairFrame,
            timeoutSeconds: 60.0,
            stage: "临时配对",
            ignoreMacMismatch: true,
            interim: { [weak self] frame in
                guard let self else { return }
                if frame.count >= 7 && frame[6] == 0 {
                    self.delegate?.bleClient(self, didUpdateStatus: "请在车辆按键上确认配对，最多等待 60 秒…")
                }
            },
            predicate: { frame in
                frame.count >= 7 && frame[3] == NinebotProtocol.authBoardId && frame[5] == NinebotProtocol.cmdPair && frame[6] != 0
            }
        )
        guard reply[6] == 1 else {
            throw BleError.protocolRejected("车辆拒绝临时配对")
        }

        try queue.sync {
            guard let enc = self.encryption else { throw BleError.disconnected("加密上下文未初始化") }
            try enc.establish(password16: key16, auth16: identity.authParameter)
            self.receiveBuffer.reset()
        }
        try await authenticate(serialBytes: identity.serialBytes)
        return key16
    }

    private func authenticate(serialBytes: Data) async throws {
        let authFrame = NinebotProtocol.dataFromHex("5AA50E3E045D00") + serialBytes
        let reply = try await sendEncryptedAndWait(
            plain: authFrame,
            timeoutSeconds: 6.0,
            stage: "车辆认证",
            ignoreMacMismatch: true,
            predicate: { frame in
                frame.count >= 7 && frame[3] == NinebotProtocol.authBoardId && frame[5] == NinebotProtocol.cmdAuth
            }
        )
        guard reply[6] == 1 else {
            throw BleError.protocolRejected("车辆拒绝认证")
        }
        queue.sync { self.authenticated = true }
        delegate?.bleClientDidAuthenticate(self)
    }

    // MARK: - DIS BLE OTA (Board 0x01, adaptive 224B sector-aligned or 128B standard)

    public func flashDisFirmware(
        _ firmware: Data,
        onStage: @escaping @Sendable (String) -> Void,
        onProgress: @escaping @Sendable (_ percent: Int, _ packetIndex: Int, _ packetCount: Int) -> Void
    ) async throws {
        try beginExclusiveOperation()
        defer { endExclusiveOperation() }

        guard !firmware.isEmpty else {
            throw BleError.protocolRejected("DIS 固件为空")
        }
        let maxWrite = maxWritePayloadLength
        let useFast224 = maxWrite >= NinebotProtocol.disFastMinWriteLength
        let maxChunk = useFast224 ? NinebotProtocol.disIapFastLength : NinebotProtocol.disIapStandardLength
        let chunks = NinebotProtocol.planDisChunks(firmwareLength: firmware.count, maxChunkLength: maxChunk)
        let packetCount = chunks.count
        let crc = NinebotProtocol.calculateIapCrc(firmware)

        onStage("DIS OTA：\(useFast224 ? "224B 扇区对齐高速模式" : "128B 兼容模式")（iOS maxWrite=\(maxWrite)B），size=\(firmware.count)，共 \(packetCount) 包")

        let beginResp = try await sendBoardIapAndWait(
            boardId: NinebotProtocol.disBoardId,
            command: NinebotProtocol.cmdIapBegin,
            index: 0,
            data: NinebotProtocol.encodeUInt32LE(UInt32(firmware.count)),
            timeoutSeconds: 3.0,
            stage: "DIS IAP BEGIN"
        )
        try requireIapSuccess(beginResp, stage: "DIS IAP BEGIN")

        var packetIndex = 0
        var retryCount = 0
        var lastPercent = -1
        while packetIndex < packetCount {
            let range = chunks[packetIndex]
            var chunk = Data(firmware[range])
            if !useFast224 && chunk.count < NinebotProtocol.disIapStandardLength {
                chunk.append(Data(count: NinebotProtocol.disIapStandardLength - chunk.count))
            }
            let resp = try await sendBoardIapAndWait(
                boardId: NinebotProtocol.disBoardId,
                command: NinebotProtocol.cmdIapWrite,
                index: UInt8(packetIndex & 0xFF),
                data: chunk,
                timeoutSeconds: 5.0,
                stage: "DIS IAP WRITE \(packetIndex)"
            )
            let status = resp[6]
            if status == 5 && retryCount < 3 {
                retryCount += 1
                onStage("DIS 请求重传，第 \(packetIndex + 1) 包，重试 \(retryCount)/3")
                continue
            }
            guard status == 0 else {
                throw BleError.protocolRejected("DIS IAP WRITE 失败，status=\(status)，packet=\(packetIndex)")
            }
            retryCount = 0
            packetIndex += 1
            let percent = min(99, packetIndex * 100 / packetCount)
            if percent != lastPercent || packetIndex == packetCount {
                lastPercent = percent
                onProgress(percent, packetIndex, packetCount)
            }
        }

        onStage(String(format: "DIS 分包完成，发送 IAP CRC 0x%08X", crc))
        let crcResp = try await sendBoardIapAndWait(
            boardId: NinebotProtocol.disBoardId,
            command: NinebotProtocol.cmdIapCrc,
            index: 0,
            data: NinebotProtocol.encodeUInt32LE(crc),
            timeoutSeconds: 5.0,
            stage: "DIS IAP CRC"
        )
        try requireIapSuccess(crcResp, stage: "DIS IAP CRC")

        onStage("DIS IAP CRC 成功，发送 IAP RESET")
        let resetFrame = try NinebotProtocol.buildBoardPlainFrame(
            boardId: NinebotProtocol.disBoardId,
            command: NinebotProtocol.cmdIapReset,
            index: 0
        )
        try await sendEncryptedNoWait(plain: resetFrame)
        try await Task.sleep(nanoseconds: 1_500_000_000)
        onProgress(100, packetCount, packetCount)
        onStage("DIS OTA 完成；若蓝牙断开，请等待仪表重启")
    }

    // MARK: - TFT BLE OTA (Board 0x23, trans_mode=5, windowed ACK + resume)

    public func flashTftFirmwareOverBle(
        _ firmware: Data,
        onStage: @escaping @Sendable (String) -> Void,
        onProgress: @escaping @Sendable (_ percent: Int, _ packetIndex: Int, _ packetCount: Int) -> Void
    ) async throws {
        try beginExclusiveOperation()
        defer { endExclusiveOperation() }

        guard !firmware.isEmpty else {
            throw BleError.protocolRejected("TFT 固件为空")
        }
        let md5 = NinebotProtocol.md5Data(firmware)
        let crc = NinebotProtocol.calculateIapCrc(firmware)
        let beginPayload = NinebotProtocol.encodeUInt32LE(UInt32(firmware.count)) + md5

        onStage("TFT BLE OTA：trans_mode=5，IAP BEGIN，size=\(firmware.count)")
        let beginResp = try await sendBoardIapAndWait(
            boardId: NinebotProtocol.tftBoardId,
            command: NinebotProtocol.cmdIapBegin,
            index: 0,
            data: beginPayload,
            timeoutSeconds: 5.0,
            stage: "TFT IAP BEGIN"
        )
        try requireIapSuccess(beginResp, stage: "TFT IAP BEGIN")

        let beginData = beginResp.count > 7 ? Data(beginResp.dropFirst(7)) : Data()
        let newProtocol = beginData.count >= 3
        let responsePacketCount = newProtocol ? Int(NinebotProtocol.uint16LE(beginData, at: 1)) : 0
        var resumeIndex = 0
        if newProtocol && beginData.count >= 7 && (beginData[6] & 0x80) == 0 {
            resumeIndex = Int(NinebotProtocol.int32LE(beginData, at: 3))
        }

        let packetCount = (firmware.count + NinebotProtocol.tftIapLength - 1) / NinebotProtocol.tftIapLength
        var packetIndex = resumeIndex > 0 ? resumeIndex + 1 : 0
        guard packetIndex >= 0 && packetIndex <= packetCount else {
            throw BleError.protocolRejected("TFT 断点索引非法：\(resumeIndex)/\(packetCount)")
        }
        onStage("TFT IAP BEGIN 成功；window=\(responsePacketCount)，resume=\(resumeIndex)，共 \(packetCount) 包")

        var retryCount = 0
        var lastPercent = -1
        while packetIndex < packetCount {
            let offset = packetIndex * NinebotProtocol.tftIapLength
            let length = min(NinebotProtocol.tftIapLength, firmware.count - offset)
            let chunk = Data(firmware[offset..<(offset + length)])
            let needResponse = !newProtocol
                || responsePacketCount == 0
                || (packetIndex + 1) % responsePacketCount == 0
                || packetIndex == packetCount - 1
            let indexField: UInt8 = !newProtocol
                ? UInt8(packetIndex & 0xFF)
                : (responsePacketCount > 0 ? UInt8((packetIndex % responsePacketCount) & 0xFF) : 0)

            var ackStatus: UInt8 = 0
            var acknowledgedIndex = packetIndex
            if needResponse {
                let minAck = (newProtocol && responsePacketCount > 0)
                    ? max(0, packetIndex - responsePacketCount + 1)
                    : packetIndex
                let resp = try await sendBoardIapAndWait(
                    boardId: NinebotProtocol.tftBoardId,
                    command: NinebotProtocol.cmdIapWrite,
                    index: indexField,
                    data: chunk,
                    timeoutSeconds: 5.0,
                    stage: "TFT IAP WRITE \(packetIndex)",
                    minimumAckIndex: minAck
                )
                ackStatus = resp[6]
                if resp.count >= 11 {
                    acknowledgedIndex = Int(NinebotProtocol.int32LE(resp, at: 7))
                }
            } else {
                let plain = try NinebotProtocol.buildBoardPlainFrame(
                    boardId: NinebotProtocol.tftBoardId,
                    command: NinebotProtocol.cmdIapWrite,
                    index: indexField,
                    data: chunk
                )
                try await sendEncryptedNoWait(plain: plain)
            }

            if ackStatus == 5 && retryCount < 3 {
                retryCount += 1
                packetIndex = (acknowledgedIndex >= 0 && acknowledgedIndex < packetCount)
                    ? acknowledgedIndex + 1
                    : packetIndex + 1
                onStage("TFT 请求重传（\(retryCount)/3），从包 \(packetIndex) 继续")
                continue
            }
            guard ackStatus == 0 else {
                throw BleError.protocolRejected("TFT IAP WRITE 失败，status=\(ackStatus)，packet=\(packetIndex)")
            }

            retryCount = 0
            packetIndex += 1
            let percent = min(99, packetIndex * 100 / packetCount)
            if percent != lastPercent || packetIndex == packetCount {
                lastPercent = percent
                onProgress(percent, packetIndex, packetCount)
            }
            if packetIndex < packetCount {
                try await Task.sleep(nanoseconds: 10_000_000)
            }
        }

        onStage(String(format: "TFT 分包完成，发送 IAP CRC 0x%08X", crc))
        let crcResp = try await sendBoardIapAndWait(
            boardId: NinebotProtocol.tftBoardId,
            command: NinebotProtocol.cmdIapCrc,
            index: 0,
            data: NinebotProtocol.encodeUInt32LE(crc),
            timeoutSeconds: 5.0,
            stage: "TFT IAP CRC"
        )
        try requireIapSuccess(crcResp, stage: "TFT IAP CRC")

        onStage("TFT IAP CRC 成功，发送 IAP RESET")
        let reset = try NinebotProtocol.buildBoardPlainFrame(
            boardId: NinebotProtocol.tftBoardId,
            command: NinebotProtocol.cmdIapReset,
            index: 0
        )
        try await sendEncryptedNoWait(plain: reset)
        try await Task.sleep(nanoseconds: 1_500_000_000)
        onProgress(100, packetCount, packetCount)
        onStage("TFT BLE OTA 完成；等待仪表重启")
    }

    // MARK: - TFT Wi-Fi Credentials Read (0xE3 / 0xEB / 0xEF)

    public func readTftWifiCredentials() async throws -> TftWifiCredentials {
        try beginExclusiveOperation()
        defer { endExclusiveOperation() }

        let ssidReq = try NinebotProtocol.buildBoardPlainFrame(
            boardId: NinebotProtocol.tftBoardId,
            command: NinebotProtocol.cmdRead,
            index: NinebotProtocol.tftWifiSsidReg,
            data: Data([0x10])
        )
        let ssidFrame = try await sendEncryptedAndWait(
            plain: ssidReq,
            timeoutSeconds: 3.5,
            stage: "读取车机 Wi-Fi SSID",
            disconnectOnTimeout: false,
            predicate: { Self.isTftReadAck($0, reg: NinebotProtocol.tftWifiSsidReg) }
        )
        let ssid = Self.extractAsciiString(from: ssidFrame, offset: 7, maxLen: Int(ssidFrame[2]))
        guard !ssid.isEmpty else {
            throw BleError.protocolRejected("车机未返回有效 Wi-Fi SSID（可能不支持 Wi-Fi 高速刷写）")
        }

        let passReq = try NinebotProtocol.buildBoardPlainFrame(
            boardId: NinebotProtocol.tftBoardId,
            command: NinebotProtocol.cmdRead,
            index: NinebotProtocol.tftWifiPassReg,
            data: Data([0x08])
        )
        let passFrame = try await sendEncryptedAndWait(
            plain: passReq,
            timeoutSeconds: 3.5,
            stage: "读取车机 Wi-Fi 密码",
            disconnectOnTimeout: false,
            predicate: { Self.isTftReadAck($0, reg: NinebotProtocol.tftWifiPassReg) }
        )
        let password = Self.extractAsciiString(from: passFrame, offset: 7, maxLen: Int(passFrame[2]))

        var ip = TftWifiOtaClient.defaultIP
        if let ipReq = try? NinebotProtocol.buildBoardPlainFrame(
            boardId: NinebotProtocol.tftBoardId,
            command: NinebotProtocol.cmdRead,
            index: NinebotProtocol.tftWifiIpReg,
            data: Data([0x04])
        ), let ipFrame = try? await sendEncryptedAndWait(
            plain: ipReq,
            timeoutSeconds: 2.5,
            stage: "读取车机 Wi-Fi IP",
            disconnectOnTimeout: false,
            predicate: { Self.isTftReadAck($0, reg: NinebotProtocol.tftWifiIpReg) }
        ), ipFrame.count >= 11 && ipFrame[2] >= 4 {
            let (b0, b1, b2, b3) = (ipFrame[7], ipFrame[8], ipFrame[9], ipFrame[10])
            if (b0 | b1 | b2 | b3) != 0 {
                ip = (b0 == 192 && b1 == 168)
                    ? "\(b0).\(b1).\(b2).\(b3)"
                    : "\(b3).\(b2).\(b1).\(b0)"
            }
        }
        return TftWifiCredentials(ssid: ssid, password: password, ip: ip)
    }

    // MARK: - Extension Commands (Lighting / DisplayCap / Power / MZ3 Speed Toggle)

    public func readLighting() async throws -> LightingProtocol.Settings {
        try beginExclusiveOperation()
        defer { endExclusiveOperation() }
        let reply = try await sendEncryptedAndWait(
            plain: LightingProtocol.readRequest(),
            timeoutSeconds: 5.0,
            stage: "读取灯效",
            disconnectOnTimeout: false,
            predicate: LightingProtocol.isReply
        )
        return try LightingProtocol.parseReply(reply)
    }

    public func setLighting(_ changed: LightingProtocol.State) async throws -> LightingProtocol.Settings {
        try beginExclusiveOperation()
        defer { endExclusiveOperation() }
        let currentReply = try await sendEncryptedAndWait(
            plain: LightingProtocol.readRequest(),
            timeoutSeconds: 5.0,
            stage: "读取当前灯效",
            disconnectOnTimeout: false,
            predicate: LightingProtocol.isReply
        )
        let expected = try LightingProtocol.parseReply(currentReply).replacing(changed)
        let writeReply = try await sendEncryptedAndWait(
            plain: LightingProtocol.setRequest(expected),
            timeoutSeconds: 5.0,
            stage: "写入灯效",
            disconnectOnTimeout: false,
            predicate: LightingProtocol.isReply
        )
        let actual = try LightingProtocol.parseReply(writeReply)
        guard actual == expected else {
            throw BleError.protocolRejected("固件回执的模式或颜色与请求不一致")
        }
        return actual
    }

    public func readDisplayCap() async throws -> Bool {
        try beginExclusiveOperation()
        defer { endExclusiveOperation() }
        let reply = try await sendEncryptedAndWait(
            plain: DisplayCapProtocol.readRequest(),
            timeoutSeconds: 2.0,
            stage: "读取 25 km/h 显示开关",
            disconnectOnTimeout: false,
            predicate: DisplayCapProtocol.isReply
        )
        return try DisplayCapProtocol.readEnabled(reply)
    }

    public func setDisplayCap(enabled: Bool) async throws -> Bool {
        try beginExclusiveOperation()
        defer { endExclusiveOperation() }
        let writeReply = try await sendEncryptedAndWait(
            plain: DisplayCapProtocol.setRequest(enabled: enabled),
            timeoutSeconds: 2.0,
            stage: "写入 25 km/h 显示开关",
            disconnectOnTimeout: false,
            predicate: DisplayCapProtocol.isReply
        )
        guard try DisplayCapProtocol.readEnabled(writeReply) == enabled else {
            throw BleError.protocolRejected("仪表显示修复写入未确认")
        }
        // Independent read-back verification (matching Android behavior)
        let verifyReply = try await sendEncryptedAndWait(
            plain: DisplayCapProtocol.readRequest(),
            timeoutSeconds: 2.0,
            stage: "回读 25 km/h 显示开关",
            disconnectOnTimeout: false,
            predicate: DisplayCapProtocol.isReply
        )
        let actual = try DisplayCapProtocol.readEnabled(verifyReply)
        guard actual == enabled else {
            throw BleError.protocolRejected("仪表显示修复读取与写入不一致")
        }
        return actual
    }

    public func readPowerDiagnostic() async throws -> PowerDiagnosticProtocol.Sample {
        try beginExclusiveOperation()
        defer { endExclusiveOperation() }
        let reply = try await sendEncryptedAndWait(
            plain: PowerDiagnosticProtocol.readRequest(),
            timeoutSeconds: 2.0,
            stage: "读取功率诊断",
            disconnectOnTimeout: false,
            predicate: PowerDiagnosticProtocol.isReply
        )
        return try PowerDiagnosticProtocol.parseReply(reply)
    }

    public func resetLighting(zone: LightingProtocol.Zone) async throws -> LightingProtocol.Settings {
        try await setLighting(LightingProtocol.defaultState(for: zone))
    }

    public func readPowerPeak() async throws -> PowerPeakProtocol.Snapshot {
        try await exchangePowerPeak(settings: nil, clearPeak: false)
    }

    public func setPowerPeak(_ value: PowerPeakProtocol.Settings) async throws -> PowerPeakProtocol.Snapshot {
        try await exchangePowerPeak(settings: value, clearPeak: false)
    }

    public func clearPowerPeak() async throws -> PowerPeakProtocol.Snapshot {
        try await exchangePowerPeak(settings: nil, clearPeak: true)
    }

    private func exchangePowerPeak(settings: PowerPeakProtocol.Settings?, clearPeak: Bool) async throws -> PowerPeakProtocol.Snapshot {
        try beginExclusiveOperation()
        defer { endExclusiveOperation() }
        let request: Data
        if clearPeak {
            request = PowerPeakProtocol.clearPeakRequest()
        } else if let settings {
            request = PowerPeakProtocol.setRequest(settings)
        } else {
            request = PowerPeakProtocol.readRequest()
        }
        let replyFrame = try await sendEncryptedAndWait(
            plain: request,
            timeoutSeconds: 2.0,
            stage: clearPeak ? "清除功率峰值" : (settings == nil ? "读取功率爆闪" : "写入功率爆闪"),
            disconnectOnTimeout: false,
            predicate: PowerPeakProtocol.isReply
        )
        let snapshot = try PowerPeakProtocol.parseReply(replyFrame)
        if let settings, snapshot.settings != settings {
            throw BleError.protocolRejected("功率爆闪设置回执与请求不一致")
        }
        if clearPeak && (snapshot.flags != 0 || snapshot.raw != 0 || snapshot.peak != 0 || snapshot.tick != 0) {
            throw BleError.protocolRejected("峰值清除回执未确认清空学习状态")
        }
        return snapshot
    }

    public func readThrottleFlash() async throws -> ThrottleLightingProtocol.Settings {
        try beginExclusiveOperation()
        defer { endExclusiveOperation() }
        let reply = try await sendEncryptedAndWait(
            plain: ThrottleLightingProtocol.readSettingsRequest(),
            timeoutSeconds: 5.0,
            stage: "读取油门爆闪",
            disconnectOnTimeout: false,
            predicate: ThrottleLightingProtocol.isSettingsReply
        )
        return try ThrottleLightingProtocol.parseSettings(reply)
    }

    public func setThrottleFlash(_ setting: ThrottleLightingProtocol.Settings) async throws -> ThrottleLightingProtocol.Settings {
        try beginExclusiveOperation()
        defer { endExclusiveOperation() }
        let reply = try await sendEncryptedAndWait(
            plain: ThrottleLightingProtocol.setRequest(setting),
            timeoutSeconds: 5.0,
            stage: "写入油门爆闪",
            disconnectOnTimeout: false,
            predicate: ThrottleLightingProtocol.isSettingsReply
        )
        let actual = try ThrottleLightingProtocol.parseSettings(reply)
        guard actual == setting else {
            throw BleError.protocolRejected("油门爆闪回执与请求不一致")
        }
        return actual
    }

    public func readThrottleInputs() async throws -> ThrottleLightingProtocol.Inputs {
        try beginExclusiveOperation()
        defer { endExclusiveOperation() }
        let reply = try await sendEncryptedAndWait(
            plain: ThrottleLightingProtocol.readInputsRequest(),
            timeoutSeconds: 5.0,
            stage: "读取油门原始通道",
            disconnectOnTimeout: false,
            predicate: ThrottleLightingProtocol.isInputsReply
        )
        return try ThrottleLightingProtocol.parseInputs(reply)
    }

    public func readPBreathColor() async throws -> (r: UInt8, g: UInt8, b: UInt8) {
        try beginExclusiveOperation()
        defer { endExclusiveOperation() }
        let reply = try await sendEncryptedAndWait(
            plain: PBreathProtocol.readRequest(),
            timeoutSeconds: 5.0,
            stage: "读取 P 档呼吸灯",
            disconnectOnTimeout: false,
            predicate: PBreathProtocol.isReply
        )
        return try PBreathProtocol.readColor(reply)
    }

    public func setPBreathColor(r: UInt8, g: UInt8, b: UInt8) async throws -> (r: UInt8, g: UInt8, b: UInt8) {
        try beginExclusiveOperation()
        defer { endExclusiveOperation() }
        let reply = try await sendEncryptedAndWait(
            plain: PBreathProtocol.setRequest(r: r, g: g, b: b),
            timeoutSeconds: 5.0,
            stage: "写入 P 档呼吸灯",
            disconnectOnTimeout: false,
            predicate: PBreathProtocol.isReply
        )
        let actual = try PBreathProtocol.readColor(reply)
        guard actual.r == r && actual.g == g && actual.b == b else {
            throw BleError.protocolRejected("固件回执颜色与请求不一致")
        }
        return actual
    }

    public func resetPBreathColor() async throws -> (r: UInt8, g: UInt8, b: UInt8) {
        try beginExclusiveOperation()
        defer { endExclusiveOperation() }
        let reply = try await sendEncryptedAndWait(
            plain: PBreathProtocol.resetRequest(),
            timeoutSeconds: 5.0,
            stage: "重置 P 档呼吸灯",
            disconnectOnTimeout: false,
            predicate: PBreathProtocol.isReply
        )
        return try PBreathProtocol.readColor(reply)
    }

    public func setHandleRgbColors(rgb1: Data, rgb2: Data) async throws {
        guard rgb1.count == 4 && rgb2.count == 4 else {
            throw BleError.protocolRejected("灯条颜色必须为 4 字节 RGBA/RGBW 数据")
        }
        try beginExclusiveOperation()
        defer { endExclusiveOperation() }
        let frame1 = try NinebotProtocol.buildBoardPlainFrame(
            boardId: NinebotProtocol.disBoardId,
            command: NinebotProtocol.cmdWriteNoResponse,
            index: 142,
            data: rgb1
        )
        try await sendEncryptedNoWait(plain: frame1)
        try await Task.sleep(nanoseconds: 120_000_000)
        let frame2 = try NinebotProtocol.buildBoardPlainFrame(
            boardId: NinebotProtocol.disBoardId,
            command: NinebotProtocol.cmdWriteNoResponse,
            index: 157,
            data: rgb2
        )
        try await sendEncryptedNoWait(plain: frame2)
    }

    public func readMz3SpeedUnlock() async throws -> Mz3SpeedToggleState {
        try beginExclusiveOperation()
        defer { endExclusiveOperation() }
        return try await readMz3SpeedUnlockLocked()
    }

    public func setMz3SpeedUnlock(_ unlock: Bool) async throws -> Mz3SpeedToggleState {
        try beginExclusiveOperation()
        defer { endExclusiveOperation() }
        let magic = unlock ? NinebotProtocol.mz3SpeedUnlockMagic : NinebotProtocol.mz3SpeedLockMagic
        let req = try NinebotProtocol.buildBoardPlainFrame(
            boardId: NinebotProtocol.disBoardId,
            command: NinebotProtocol.cmdWrite,
            index: NinebotProtocol.mz3SpeedToggleReg,
            data: NinebotProtocol.encodeUInt16LE(magic)
        )
        _ = try await sendEncryptedAndWait(
            plain: req,
            timeoutSeconds: 3.0,
            stage: "写入 MZ3 速度开关",
            disconnectOnTimeout: false,
            predicate: Self.isMz3WriteAck
        )
        try await Task.sleep(nanoseconds: 150_000_000)
        let state = try await readMz3SpeedUnlockLocked()
        guard state.unlocked == unlock else {
            throw BleError.protocolRejected(
                String(format: "写入校验不一致（回读 0x%04X），请确认已刷入 MZ3 30 可控速度显示固件", state.rawValue)
            )
        }
        return state
    }

    private func readMz3SpeedUnlockLocked() async throws -> Mz3SpeedToggleState {
        let req = try NinebotProtocol.buildBoardPlainFrame(
            boardId: NinebotProtocol.disBoardId,
            command: NinebotProtocol.cmdRead,
            index: NinebotProtocol.mz3SpeedToggleReg,
            data: Data([0x02])
        )
        let reply = try await sendEncryptedAndWait(
            plain: req,
            timeoutSeconds: 3.0,
            stage: "读取 MZ3 速度开关",
            disconnectOnTimeout: false,
            predicate: { frame in
                frame.count >= 9
                    && frame[3] == NinebotProtocol.disBoardId
                    && frame[4] == NinebotProtocol.appBtId
                    && frame[5] == NinebotProtocol.cmdReadAck
                    && frame[6] == NinebotProtocol.mz3SpeedToggleReg
            }
        )
        let raw = NinebotProtocol.uint16LE(reply, at: 7)
        return Mz3SpeedToggleState(unlocked: raw == NinebotProtocol.mz3SpeedUnlockMagic, rawValue: raw)
    }

    // MARK: - Low-level Framed Request/Response

    private func beginExclusiveOperation() throws {
        try queue.sync {
            guard authenticated else { throw BleError.notAuthenticated }
            guard !operationBusy && pending == nil else { throw BleError.operationInProgress }
            operationBusy = true
        }
    }

    private func endExclusiveOperation() {
        queue.sync { operationBusy = false }
    }

    private func sendBoardIapAndWait(
        boardId: UInt8,
        command: UInt8,
        index: UInt8,
        data: Data,
        timeoutSeconds: TimeInterval,
        stage: String,
        minimumAckIndex: Int = -1
    ) async throws -> Data {
        let plain = try NinebotProtocol.buildBoardPlainFrame(
            boardId: boardId,
            command: command,
            index: index,
            data: data
        )
        return try await sendEncryptedAndWait(
            plain: plain,
            timeoutSeconds: timeoutSeconds,
            stage: stage,
            predicate: { frame in
                guard frame.count >= 7,
                      frame[3] == boardId,
                      frame[4] == NinebotProtocol.appBtId,
                      frame[5] >= NinebotProtocol.cmdIapBegin && frame[5] <= 11 else {
                    return false
                }
                if minimumAckIndex < 0 || frame[6] != 0 || frame.count < 11 {
                    return true
                }
                return Int(NinebotProtocol.int32LE(frame, at: 7)) >= minimumAckIndex
            }
        )
    }

    private func sendInitialAndWait(
        plain: Data,
        timeoutSeconds: TimeInterval,
        stage: String,
        predicate: @escaping (Data) -> Bool
    ) async throws -> Data {
        let wire: Data = try queue.sync {
            guard let enc = self.encryption else { throw BleError.disconnected("加密未初始化") }
            return try enc.encryptInitial(plain)
        }
        return try await performPendingRequest(
            wire: wire,
            initial: true,
            timeoutSeconds: timeoutSeconds,
            stage: stage,
            disconnectOnTimeout: true,
            ignoreMacMismatch: false,
            interim: nil,
            predicate: predicate
        )
    }

    private func sendEncryptedAndWait(
        plain: Data,
        timeoutSeconds: TimeInterval,
        stage: String,
        disconnectOnTimeout: Bool = true,
        ignoreMacMismatch: Bool = false,
        interim: ((Data) -> Void)? = nil,
        predicate: @escaping (Data) -> Bool
    ) async throws -> Data {
        let wire: Data = try queue.sync {
            guard let enc = self.encryption else { throw BleError.disconnected("蓝牙未连接") }
            let ctr = try self.nextCounterLocked()
            return try enc.encryptFrame(counter: ctr, plainFrame: plain)
        }
        return try await performPendingRequest(
            wire: wire,
            initial: false,
            timeoutSeconds: timeoutSeconds,
            stage: stage,
            disconnectOnTimeout: disconnectOnTimeout,
            ignoreMacMismatch: ignoreMacMismatch,
            interim: interim,
            predicate: predicate
        )
    }

    private func sendEncryptedNoWait(plain: Data) async throws {
        let wire: Data = try queue.sync {
            guard let enc = self.encryption else { throw BleError.disconnected("蓝牙未连接") }
            let ctr = try self.nextCounterLocked()
            return try enc.encryptFrame(counter: ctr, plainFrame: plain)
        }
        try await writeWire(wire)
    }

    private func performPendingRequest(
        wire: Data,
        initial: Bool,
        timeoutSeconds: TimeInterval,
        stage: String,
        disconnectOnTimeout: Bool,
        ignoreMacMismatch: Bool,
        interim: ((Data) -> Void)?,
        predicate: @escaping (Data) -> Bool
    ) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: BleError.disconnected("BLE 客户端已释放"))
                    return
                }
                guard self.activePeripheral != nil, self.txCharacteristic != nil else {
                    continuation.resume(throwing: BleError.disconnected("蓝牙通道不可用"))
                    return
                }
                guard self.pending == nil else {
                    continuation.resume(throwing: BleError.operationInProgress)
                    return
                }
                let req = PendingRequest(
                    predicate: predicate,
                    initial: initial,
                    ignoreMacMismatch: ignoreMacMismatch,
                    interim: interim,
                    continuation: continuation
                )
                self.pending = req
                let timeout = DispatchWorkItem { [weak self] in
                    guard let self, self.pending === req, !req.completed else { return }
                    self.pending = nil
                    req.completed = true
                    if disconnectOnTimeout {
                        self.logger.warning("响应超时，已断开连接: \(stage)")
                        self.disconnectInternal(reason: "\(stage) 响应超时，已断开连接", notify: true)
                    } else {
                        self.logger.warning("响应超时（保持连接）: \(stage)")
                    }
                    req.continuation.resume(throwing: BleError.timeout(stage))
                }
                req.timeoutTask = timeout
                self.queue.asyncAfter(deadline: .now() + timeoutSeconds, execute: timeout)

                Task {
                    do {
                        try await self.writeWire(wire)
                    } catch {
                        self.queue.async {
                            if self.pending === req, !req.completed {
                                self.pending = nil
                                req.timeoutTask?.cancel()
                                req.completed = true
                                req.continuation.resume(throwing: error)
                            }
                        }
                    }
                }
            }
        }
    }

    /// Backpressure-aware BLE write leveraging iOS CoreBluetooth's native `canSendWriteWithoutResponse`.
    private func writeWire(_ data: Data) async throws {
        let (peripheral, tx, writeType): (CBPeripheral, CBCharacteristic, CBCharacteristicWriteType) = try queue.sync {
            guard let p = self.activePeripheral, let c = self.txCharacteristic else {
                throw BleError.disconnected("蓝牙写入通道不可用")
            }
            let type: CBCharacteristicWriteType = c.properties.contains(.writeWithoutResponse)
                ? .withoutResponse
                : .withResponse
            return (p, c, type)
        }

        if writeType == .withoutResponse {
            await waitUntilReadyToSendWithoutResponse(peripheral: peripheral)
            queue.sync {
                peripheral.writeValue(data, for: tx, type: .withoutResponse)
            }
        } else {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                queue.async { [weak self] in
                    guard let self else {
                        cont.resume(throwing: BleError.disconnected("BLE 客户端已释放"))
                        return
                    }
                    self.writeAckContinuation = cont
                    peripheral.writeValue(data, for: tx, type: .withResponse)
                }
            }
        }
    }

    private func waitUntilReadyToSendWithoutResponse(peripheral: CBPeripheral) async {
        let readyNow = queue.sync { peripheral.canSendWriteWithoutResponse }
        if readyNow { return }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            queue.async { [weak self] in
                if peripheral.canSendWriteWithoutResponse {
                    cont.resume()
                } else {
                    self?.writeReadyContinuation = cont
                }
            }
        }
    }

    private func nextCounterLocked() throws -> Int {
        guard counter <= 0xFFFF else {
            throw BleError.protocolRejected("Encryption2 counter 已耗尽，请重新连接")
        }
        let value = counter
        counter += 1
        return value
    }

    private func dispatchWireFrame(_ wire: Data) {
        guard let req = pending, !req.completed, let enc = encryption else { return }
        do {
            let plain: Data
            if req.initial {
                plain = try enc.decryptInitial(wire)
            } else {
                let decoded = try enc.decryptFrame(wire)
                if !decoded.valid {
                    if req.ignoreMacMismatch {
                        logger.debug("忽略配对/切换密钥期间的旧会话响应帧（MAC 不匹配）")
                        return
                    }
                    throw BleError.macMismatch
                }
                if decoded.counter <= highestReceived {
                    return
                }
                highestReceived = decoded.counter
                counter = max(counter, decoded.counter + 1)
                plain = decoded.plain
            }
            guard plain.count >= 7, plain.count == Int(plain[2]) + 7 else {
                throw BleError.protocolRejected("车辆响应长度字段不一致")
            }
            if req.predicate(plain) {
                pending = nil
                req.timeoutTask?.cancel()
                req.completed = true
                req.continuation.resume(returning: plain)
            } else {
                req.interim?(plain)
            }
        } catch {
            pending = nil
            req.timeoutTask?.cancel()
            req.completed = true
            req.continuation.resume(throwing: error)
            disconnectInternal(reason: error.localizedDescription, notify: true)
        }
    }

    private func requireIapSuccess(_ response: Data, stage: String) throws {
        guard response.count >= 7 else {
            throw BleError.protocolRejected("\(stage) 应答过短")
        }
        if response[6] != 0 {
            throw BleError.protocolRejected("\(stage) 被设备拒绝，status=\(response[6])")
        }
    }

    private static func isTftReadAck(_ frame: Data, reg: UInt8) -> Bool {
        frame.count >= 7
            && frame[3] == NinebotProtocol.tftBoardId
            && frame[4] == NinebotProtocol.appBtId
            && frame[5] == NinebotProtocol.cmdReadAck
            && frame[6] == reg
    }

    private static func isMz3WriteAck(_ frame: Data) -> Bool {
        guard frame.count >= 7,
              frame[3] == NinebotProtocol.disBoardId,
              frame[4] == NinebotProtocol.appBtId,
              frame[5] == NinebotProtocol.cmdWriteAck else {
            return false
        }
        if frame[6] == NinebotProtocol.mz3SpeedToggleReg { return true }
        if frame.count >= 8 && frame[7] == NinebotProtocol.mz3SpeedToggleReg { return true }
        return frame.count == 7 && frame[6] == 0
    }

    private static func extractAsciiString(from data: Data, offset: Int, maxLen: Int) -> String {
        let end = min(data.count, offset + maxLen)
        guard offset < end else { return "" }
        let slice = data[offset..<end].prefix(while: { $0 != 0 })
        return (String(bytes: slice, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - CBCentralManagerDelegate & CBPeripheralDelegate

extension VehicleBleClient: CBCentralManagerDelegate, CBPeripheralDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        logger.info("CoreBluetooth state=\(central.state.rawValue)")
        delegate?.bleClient(self, didUpdateBluetoothState: central.state)
    }

    public func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let advName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let existing = discoveredMeta[peripheral.identifier]
        let name = (advName?.isEmpty == false) ? advName : (peripheral.name ?? existing?.name)
        var serviceSet = Set(existing?.serviceUUIDs ?? [])
        if let uuids = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] {
            for u in uuids { serviceSet.insert(u.uuidString) }
        }
        discoveredPeripherals[peripheral.identifier] = peripheral
        discoveredMeta[peripheral.identifier] = ScannedVehicle(
            id: peripheral.identifier,
            name: name,
            rssi: RSSI.intValue,
            serviceUUIDs: Array(serviceSet).sorted()
        )
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral === activePeripheral else { return }
        let maxLen = peripheral.maximumWriteValueLength(for: .withoutResponse)
        logger.info("GATT 已连接，iOS 自动协商 maxWriteWithoutResponse=\(maxLen)B")
        delegate?.bleClient(self, didUpdateStatus: "GATT 已连接，正在发现 Ninebot 服务…")
        peripheral.discoverServices([Self.serviceNordic, Self.serviceNinebot])
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peripheral === activePeripheral else { return }
        disconnectInternal(reason: "GATT 连接失败：\(error?.localizedDescription ?? "未知错误")", notify: true)
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral === activePeripheral else { return }
        disconnectInternal(reason: error == nil ? "车辆蓝牙已断开" : "蓝牙异常断开：\(error!.localizedDescription)", notify: true)
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === activePeripheral else { return }
        if let error {
            disconnectInternal(reason: "服务发现失败：\(error.localizedDescription)", notify: true)
            return
        }
        let services = peripheral.services ?? []
        if let nordic = services.first(where: { $0.uuid == Self.serviceNordic }) {
            logger.info("匹配 Nordic UART service=\(nordic.uuid.uuidString)")
            peripheral.discoverCharacteristics([Self.txNordic, Self.rxNordic], for: nordic)
        } else if let ninebot = services.first(where: { $0.uuid == Self.serviceNinebot }) {
            logger.info("匹配 Ninebot service=\(ninebot.uuid.uuidString)")
            peripheral.discoverCharacteristics([Self.txNinebot, Self.rxNinebot], for: ninebot)
        } else {
            disconnectInternal(reason: "该设备没有官方 Ninebot GATT 服务；未发送握手", notify: true)
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral === activePeripheral else { return }
        if let error {
            disconnectInternal(reason: "特征发现失败：\(error.localizedDescription)", notify: true)
            return
        }
        let chars = service.characteristics ?? []
        let expectedTx = service.uuid == Self.serviceNordic ? Self.txNordic : Self.txNinebot
        let expectedRx = service.uuid == Self.serviceNordic ? Self.rxNordic : Self.rxNinebot
        txCharacteristic = chars.first(where: { $0.uuid == expectedTx })
        rxCharacteristic = chars.first(where: { $0.uuid == expectedRx })
        guard let rx = rxCharacteristic, txCharacteristic != nil else {
            disconnectInternal(reason: "Ninebot GATT 服务缺少预期的写入/通知特征", notify: true)
            return
        }
        peripheral.setNotifyValue(true, for: rx)
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === activePeripheral else { return }
        if let error {
            disconnectInternal(reason: "启用车辆通知失败：\(error.localizedDescription)", notify: true)
            return
        }
        guard characteristic.isNotifying, let name = deviceName else { return }
        do {
            encryption = try NinebotEncryption2(bluetoothName: name)
            delegate?.bleClient(self, didUpdateStatus: "蓝牙通道已连接，正在识别车辆…")
            Task {
                do {
                    _ = try await self.precomm()
                } catch {
                    self.queue.async {
                        if self.activePeripheral === peripheral {
                            self.disconnectInternal(reason: error.localizedDescription, notify: true)
                        }
                    }
                }
            }
        } catch {
            disconnectInternal(reason: "Encryption2 初始化失败：\(error.localizedDescription)", notify: true)
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === activePeripheral, error == nil, let value = characteristic.value else { return }
        for wire in receiveBuffer.append(value) {
            dispatchWireFrame(wire)
        }
    }

    public func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        guard peripheral === activePeripheral else { return }
        if let cont = writeReadyContinuation {
            writeReadyContinuation = nil
            cont.resume()
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === activePeripheral else { return }
        if let cont = writeAckContinuation {
            writeAckContinuation = nil
            if let error {
                cont.resume(throwing: error)
            } else {
                cont.resume()
            }
        }
    }
}
