import Foundation

/// DIS F2 throttle-strobe calibration storage and F3 raw throttle channels.
/// Mirrors `ThrottleLightingProtocol.java`.
public enum ThrottleLightingProtocol {
    public static let settingsIndex: UInt8 = 0xF2
    public static let inputsIndex: UInt8 = 0xF3
    public static let version: UInt8 = 1
    public static let marker: UInt8 = 0xA5

    public enum Source: Int, CaseIterable, Sendable {
        case mcuHandle = 0
        case localHandleAd = 1
        case vcuCanHandleAd = 2

        public var maxRaw: Int { self == .mcuHandle ? 255 : 65_535 }
    }

    public struct Settings: Equatable, Sendable {
        public let enabled: Bool
        public let thresholdPercent: Int
        public let source: Source
        public let r: UInt8, g: UInt8, b: UInt8
        public let releasedRaw: Int
        public let fullThrottleRaw: Int

        public init(
            enabled: Bool,
            thresholdPercent: Int,
            source: Source,
            r: UInt8, g: UInt8, b: UInt8,
            releasedRaw: Int,
            fullThrottleRaw: Int
        ) throws {
            guard thresholdPercent >= 0 && thresholdPercent <= 100 else {
                throw ProtocolDecodeError.invalidArgument("油门阈值必须在 0 到 100% 之间")
            }
            let maxVal = source.maxRaw
            guard releasedRaw >= 0 && releasedRaw <= maxVal && fullThrottleRaw >= 0 && fullThrottleRaw <= maxVal else {
                throw ProtocolDecodeError.invalidArgument("油门校准端点超出来源范围")
            }
            if enabled && releasedRaw == fullThrottleRaw {
                throw ProtocolDecodeError.invalidArgument("启用前必须完成有效油门端点校准")
            }
            self.enabled = enabled
            self.thresholdPercent = thresholdPercent
            self.source = source
            self.r = r; self.g = g; self.b = b
            self.releasedRaw = releasedRaw
            self.fullThrottleRaw = fullThrottleRaw
        }
    }

    public struct Inputs: Equatable, Sendable {
        public let validMask: Int
        public let mcuHandle: Int
        public let localHandleAd: Int
        public let vcuCanHandleAd: Int
        public let vcu5vAd: Int

        public func valid(for source: Source) -> Bool {
            (validMask & (1 << source.rawValue)) != 0
        }
    }

    public static func defaults() -> Settings {
        try! Settings(enabled: false, thresholdPercent: 50, source: .mcuHandle, r: 255, g: 105, b: 180, releasedRaw: 0, fullThrottleRaw: 0)
    }

    public static func readSettingsRequest() -> Data { frame(index: settingsIndex, payload: Data()) }
    public static func resetSettingsRequest() -> Data { frame(index: settingsIndex, payload: Data(count: 12)) }
    public static func readInputsRequest() -> Data { frame(index: inputsIndex, payload: Data()) }

    public static func setRequest(_ settings: Settings) -> Data {
        frame(index: settingsIndex, payload: Data([
            version,
            settings.enabled ? 1 : 0,
            UInt8(settings.thresholdPercent),
            UInt8(settings.source.rawValue),
            settings.r, settings.g, settings.b,
            UInt8(settings.releasedRaw & 0xFF), UInt8((settings.releasedRaw >> 8) & 0xFF),
            UInt8(settings.fullThrottleRaw & 0xFF), UInt8((settings.fullThrottleRaw >> 8) & 0xFF),
            marker
        ]))
    }

    public static func isSettingsReply(_ data: Data) -> Bool {
        guard validHeader(data, index: settingsIndex, payloadLen: 12),
              data[7] == version, data[8] <= 1, data[9] <= 100,
              let src = Source(rawValue: Int(data[10])),
              data[18] == marker else {
            return false
        }
        let rel = Int(NinebotProtocol.uint16LE(data, at: 14))
        let full = Int(NinebotProtocol.uint16LE(data, at: 16))
        if src == .mcuHandle && (rel > 255 || full > 255) { return false }
        if data[8] != 0 && rel == full { return false }
        return true
    }

    public static func parseSettings(_ data: Data) throws -> Settings {
        guard isSettingsReply(data), let src = Source(rawValue: Int(data[10])) else {
            throw ProtocolDecodeError.invalidReply("F2 油门设置应答格式无效")
        }
        return try Settings(
            enabled: data[8] != 0,
            thresholdPercent: Int(data[9]),
            source: src,
            r: data[11], g: data[12], b: data[13],
            releasedRaw: Int(NinebotProtocol.uint16LE(data, at: 14)),
            fullThrottleRaw: Int(NinebotProtocol.uint16LE(data, at: 16))
        )
    }

    public static func isInputsReply(_ data: Data) -> Bool {
        validHeader(data, index: inputsIndex, payloadLen: 10)
            && data[7] == version && data[8] <= 15 && data[16] == marker
    }

    public static func parseInputs(_ data: Data) throws -> Inputs {
        guard isInputsReply(data) else {
            throw ProtocolDecodeError.invalidReply("F3 油门数据应答格式无效")
        }
        return Inputs(
            validMask: Int(data[8]),
            mcuHandle: Int(data[9]),
            localHandleAd: Int(NinebotProtocol.uint16LE(data, at: 10)),
            vcuCanHandleAd: Int(NinebotProtocol.uint16LE(data, at: 12)),
            vcu5vAd: Int(NinebotProtocol.uint16LE(data, at: 14))
        )
    }

    private static func validHeader(_ data: Data, index: UInt8, payloadLen: Int) -> Bool {
        data.count == 7 + payloadLen
            && data[0] == 0x5A && data[1] == 0xA5 && Int(data[2]) == payloadLen
            && data[3] == 0x01 && data[4] == 0x3E && data[5] == 0x71 && data[6] == index
    }

    private static func frame(index: UInt8, payload: Data) -> Data {
        Data([0x5A, 0xA5, UInt8(payload.count), 0x3E, 0x01, 0x70, index]) + payload
    }
}
