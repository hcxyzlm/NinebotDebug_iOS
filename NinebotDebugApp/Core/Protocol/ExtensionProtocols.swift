import Foundation

// MARK: - 0xF0 P-Gear Breathing Light

public enum PBreathProtocol {
    public static let boardId: UInt8 = 0x01
    public static let btId: UInt8 = 0x3E
    public static let command: UInt8 = 0x70
    public static let ackCommand: UInt8 = 0x71
    public static let index: UInt8 = 0xF0
    public static let marker: UInt8 = 0xA5
    public static let defaultRGB: (r: UInt8, g: UInt8, b: UInt8) = (0xFF, 0x69, 0xB4)

    public static func readRequest() -> Data { frame(Data()) }
    public static func resetRequest() -> Data { frame(Data([0, 0, 0, 0])) }
    public static func setRequest(r: UInt8, g: UInt8, b: UInt8) -> Data {
        frame(Data([r, g, b, marker]))
    }

    public static func isReply(_ frame: Data) -> Bool {
        frame.count == 11
            && frame[0] == 0x5A && frame[1] == 0xA5 && frame[2] == 4
            && frame[3] == boardId && frame[4] == btId
            && frame[5] == ackCommand && frame[6] == index
            && frame[10] == marker
    }

    public static func readColor(_ frame: Data) throws -> (r: UInt8, g: UInt8, b: UInt8) {
        guard isReply(frame) else {
            throw ProtocolDecodeError.invalidReply("P 档呼吸灯应答格式无效")
        }
        return (frame[7], frame[8], frame[9])
    }

    private static func frame(_ payload: Data) -> Data {
        Data([0x5A, 0xA5, UInt8(payload.count), btId, boardId, command, index]) + payload
    }
}

// MARK: - 0xF1 Independent Parking / Running Lighting (v4)

public enum LightingProtocol {
    public static let command: UInt8 = 0x70
    public static let ackCommand: UInt8 = 0x71
    public static let index: UInt8 = 0xF1
    public static let marker: UInt8 = 0xA5
    public static let version: UInt8 = 4
    public static let minStrobeHz = 1
    public static let maxStrobeHz = 10
    public static let defaultStrobeHz = 4

    public enum Zone: Int, CaseIterable, Sendable {
        case parking = 0
        case running = 1

        public var title: String { self == .parking ? "P 档灯" : "行车灯" }
    }

    public enum Mode: Int, CaseIterable, Identifiable, Sendable {
        case solid = 0
        case strobe = 1
        case breathing = 2
        case alternating = 3
        case rainbow = 4

        public var id: Int { rawValue }
        public var title: String {
            switch self {
            case .solid: return "常亮"
            case .strobe: return "爆闪"
            case .breathing: return "呼吸"
            case .alternating: return "双色交替"
            case .rainbow: return "彩虹"
            }
        }
    }

    public struct State: Equatable, Sendable {
        public let zone: Zone
        public let mode: Mode
        public let r: UInt8, g: UInt8, b: UInt8
        public let secondR: UInt8, secondG: UInt8, secondB: UInt8
        public let strobeHz: Int

        public init(
            zone: Zone,
            mode: Mode,
            r: UInt8, g: UInt8, b: UInt8,
            secondR: UInt8? = nil, secondG: UInt8? = nil, secondB: UInt8? = nil,
            strobeHz: Int = defaultStrobeHz
        ) throws {
            guard strobeHz >= minStrobeHz && strobeHz <= maxStrobeHz else {
                throw ProtocolDecodeError.invalidArgument("爆闪频率须为 1 到 10 Hz")
            }
            self.zone = zone
            self.mode = mode
            self.r = r; self.g = g; self.b = b
            self.secondR = secondR ?? r
            self.secondG = secondG ?? g
            self.secondB = secondB ?? b
            self.strobeHz = strobeHz
        }
    }

    public struct Settings: Equatable, Sendable {
        public let parking: State
        public let running: State

        public init(parking: State, running: State) {
            self.parking = parking
            self.running = running
        }

        public func replacing(_ state: State) -> Settings {
            state.zone == .parking
                ? Settings(parking: state, running: running)
                : Settings(parking: parking, running: state)
        }
    }

    public static func defaultState(for zone: Zone) -> State {
        if zone == .parking {
            return try! State(zone: .parking, mode: .breathing, r: 255, g: 105, b: 180, secondR: 0, secondG: 215, secondB: 255)
        } else {
            return try! State(zone: .running, mode: .solid, r: 135, g: 206, b: 250, secondR: 255, secondG: 79, secondB: 216)
        }
    }

    public static func defaults() -> Settings {
        Settings(parking: defaultState(for: .parking), running: defaultState(for: .running))
    }

    public static func distinctSecondColor(zone: Zone, r: UInt8, g: UInt8, b: UInt8) -> (r: UInt8, g: UInt8, b: UInt8) {
        let suggested: (UInt8, UInt8, UInt8) = zone == .parking ? (0x00, 0xD7, 0xFF) : (0xFF, 0x4F, 0xD8)
        if suggested.0 != r || suggested.1 != g || suggested.2 != b {
            return suggested
        }
        return (r ^ 0xFF, g ^ 0xFF, b ^ 0xFF)
    }

    public static func packMode(_ mode: Mode, strobeHz: Int) -> UInt8 {
        UInt8(mode.rawValue | ((strobeHz - minStrobeHz) << 3))
    }

    public static func unpackMode(_ packed: UInt8) -> Mode? {
        Mode(rawValue: Int(packed & 7))
    }

    public static func unpackStrobeHz(_ packed: UInt8) -> Int {
        Int((packed >> 3) & 15) + minStrobeHz
    }

    public static func isPackedModeValid(_ packed: UInt8) -> Bool {
        (packed & 0x80) == 0 && unpackMode(packed) != nil && unpackStrobeHz(packed) <= maxStrobeHz
    }

    public static func readRequest() -> Data { frame(Data()) }
    public static func resetRequest() -> Data { frame(Data(count: 16)) }

    public static func setRequest(_ settings: Settings) -> Data {
        let p = settings.parking
        let r = settings.running
        return frame(Data([
            version,
            packMode(p.mode, strobeHz: p.strobeHz), p.r, p.g, p.b, p.secondR, p.secondG, p.secondB,
            packMode(r.mode, strobeHz: r.strobeHz), r.r, r.g, r.b, r.secondR, r.secondG, r.secondB,
            marker
        ]))
    }

    public static func isReply(_ data: Data) -> Bool {
        data.count == 23
            && data[0] == 0x5A && data[1] == 0xA5 && data[2] == 16
            && data[3] == NinebotProtocol.disBoardId && data[4] == NinebotProtocol.appBtId
            && data[5] == ackCommand && data[6] == index
            && data[7] == version
            && isPackedModeValid(data[8]) && isPackedModeValid(data[15])
            && data[22] == marker
    }

    public static func parseReply(_ data: Data) throws -> Settings {
        guard isReply(data),
              let pMode = unpackMode(data[8]),
              let rMode = unpackMode(data[15]) else {
            throw ProtocolDecodeError.invalidReply("灯效应答格式或版本无效")
        }
        let parking = try State(
            zone: .parking, mode: pMode,
            r: data[9], g: data[10], b: data[11],
            secondR: data[12], secondG: data[13], secondB: data[14],
            strobeHz: unpackStrobeHz(data[8])
        )
        let running = try State(
            zone: .running, mode: rMode,
            r: data[16], g: data[17], b: data[18],
            secondR: data[19], secondG: data[20], secondB: data[21],
            strobeHz: unpackStrobeHz(data[15])
        )
        return Settings(parking: parking, running: running)
    }

    private static func frame(_ payload: Data) -> Data {
        Data([0x5A, 0xA5, UInt8(payload.count), NinebotProtocol.appBtId, NinebotProtocol.disBoardId, command, index]) + payload
    }
}

// MARK: - 0xF4 Power Diagnostic Snapshot

public enum PowerDiagnosticProtocol {
    public static let index: UInt8 = 0xF4
    public static let normalizedValid = 1
    public static let rawValid = 2
    public static let divisorValid = 4

    public struct Sample: Equatable, Sendable {
        public let status: Int
        public let normalized: Int
        public let raw: Int
        public let divisor: Int
        public let tick: UInt32

        public var isNormalizedValid: Bool { (status & normalizedValid) != 0 }
        public var isRawValid: Bool { (status & rawValid) != 0 }
        public var isDivisorValid: Bool { (status & divisorValid) != 0 }
        public var normalizedText: String { isNormalizedValid ? "\(normalized)" : "无效" }
        public var rawText: String { isRawValid ? "\(raw)" : "无效" }
        public var divisorText: String { isDivisorValid ? "\(divisor)" : "无效" }
    }

    public static func readRequest() -> Data {
        Data([0x5A, 0xA5, 0, 0x3E, 0x01, 0x70, index])
    }

    public static func isReply(_ frame: Data) -> Bool {
        guard frame.count == 20,
              frame[0] == 0x5A, frame[1] == 0xA5, frame[2] == 13,
              frame[3] == 0x01, frame[4] == 0x3E, frame[5] == 0x71, frame[6] == index,
              frame[7] == 1, frame[19] == 0xA5 else {
            return false
        }
        let flags = Int(frame[8])
        if (flags & ~7) != 0 { return false }
        if (flags & normalizedValid) != 0 {
            guard (flags & (rawValid | divisorValid)) == (rawValid | divisorValid),
                  NinebotProtocol.int16LE(frame, at: 13) > 0 else {
                return false
            }
        }
        return true
    }

    public static func parseReply(_ frame: Data) throws -> Sample {
        guard isReply(frame) else {
            throw ProtocolDecodeError.invalidReply("F4 功率应答格式无效")
        }
        return Sample(
            status: Int(frame[8]),
            normalized: Int(NinebotProtocol.int16LE(frame, at: 9)),
            raw: Int(NinebotProtocol.int16LE(frame, at: 11)),
            divisor: Int(NinebotProtocol.int16LE(frame, at: 13)),
            tick: NinebotProtocol.uint32LE(frame, at: 15)
        )
    }
}

// MARK: - 0xF5 Power Peak Strobe

public enum PowerPeakProtocol {
    public static let index: UInt8 = 0xF5
    public static let version: UInt8 = 3
    public static let rawValid = 1, peakValid = 2, thresholdMet = 4, sampled = 8

    public struct Settings: Equatable, Sendable {
        public let enabled: Bool
        public let thresholdPercent: Int
        public let mode: LightingProtocol.Mode
        public let r: UInt8, g: UInt8, b: UInt8
        public let secondR: UInt8, secondG: UInt8, secondB: UInt8
        public let strobeHz: Int

        public init(
            enabled: Bool,
            thresholdPercent: Int,
            mode: LightingProtocol.Mode = .strobe,
            r: UInt8, g: UInt8, b: UInt8,
            secondR: UInt8? = nil, secondG: UInt8? = nil, secondB: UInt8? = nil,
            strobeHz: Int = LightingProtocol.defaultStrobeHz
        ) throws {
            guard thresholdPercent >= 0 && thresholdPercent <= 100 else {
                throw ProtocolDecodeError.invalidArgument("阈值须为 0 到 100 的整数百分比")
            }
            guard strobeHz >= LightingProtocol.minStrobeHz && strobeHz <= LightingProtocol.maxStrobeHz else {
                throw ProtocolDecodeError.invalidArgument("爆闪频率须为 1 到 10 Hz")
            }
            self.enabled = enabled
            self.thresholdPercent = thresholdPercent
            self.mode = mode
            self.r = r; self.g = g; self.b = b
            self.secondR = secondR ?? r
            self.secondG = secondG ?? g
            self.secondB = secondB ?? b
            self.strobeHz = strobeHz
        }
    }

    public struct Snapshot: Equatable, Sendable {
        public let settings: Settings
        public let flags: Int
        public let raw: Int
        public let peak: Int
        public let percent: Int
        public let tick: UInt32

        public var isRawValid: Bool { (flags & PowerPeakProtocol.rawValid) != 0 }
        public var isPeakValid: Bool { (flags & PowerPeakProtocol.peakValid) != 0 }
        public var isSampled: Bool { (flags & PowerPeakProtocol.sampled) != 0 }
        public var isThresholdMet: Bool { (flags & PowerPeakProtocol.thresholdMet) != 0 }
        public var isPercentValid: Bool { isRawValid && isPeakValid && raw >= 0 }
        public var rawText: String { isRawValid ? "\(raw)" : "不可用" }
        public var peakText: String { isPeakValid ? "\(peak)" : "尚未学到正值" }
        public var percentText: String { isPercentValid ? "\(percent)%" : "—" }
        public var statusText: String {
            if !isSampled { return "等待取样" }
            if isThresholdMet { return "已触发" }
            if isPercentValid { return "未触发" }
            if isRawValid && raw < 0 { return "负 raw" }
            return "暂无有效数值"
        }
    }

    public static func defaults() -> Settings {
        try! Settings(
            enabled: false,
            thresholdPercent: 50,
            mode: .strobe,
            r: 255, g: 105, b: 180,
            secondR: 0, secondG: 215, secondB: 255,
            strobeHz: LightingProtocol.defaultStrobeHz
        )
    }

    public static func emptySnapshot() -> Snapshot {
        Snapshot(settings: defaults(), flags: 0, raw: 0, peak: 0, percent: 0, tick: 0)
    }

    public static func readRequest() -> Data { frame(Data()) }
    public static func clearPeakRequest() -> Data { frame(Data(count: 8)) }
    public static func setRequest(_ value: Settings) -> Data {
        frame(Data([
            version,
            value.enabled ? 1 : 0,
            UInt8(value.thresholdPercent),
            LightingProtocol.packMode(value.mode, strobeHz: value.strobeHz),
            value.r, value.g, value.b,
            value.secondR, value.secondG, value.secondB,
            0xA5
        ]))
    }

    public static func isReply(_ frame: Data) -> Bool {
        guard frame.count == 28,
              frame[0] == 0x5A, frame[1] == 0xA5, frame[2] == 21,
              frame[3] == 0x01, frame[4] == 0x3E, frame[5] == 0x71, frame[6] == index,
              frame[7] == version, frame[8] <= 1, frame[9] <= 100,
              LightingProtocol.isPackedModeValid(frame[10]),
              (frame[17] & ~15) == 0, frame[22] <= 100, frame[27] == 0xA5 else {
            return false
        }
        let flags = Int(frame[17])
        let raw = Int(NinebotProtocol.int16LE(frame, at: 18))
        let peak = Int(NinebotProtocol.uint16LE(frame, at: 20))
        let percent = Int(frame[22])
        if ((flags & peakValid) != 0) != (peak > 0) || peak > 32_767 { return false }
        if (flags & sampled) == 0 && (flags != 0 || raw != 0 || peak != 0 || percent != 0 || NinebotProtocol.uint32LE(frame, at: 23) != 0) {
            return false
        }
        if (flags & rawValid) == 0 && raw != 0 { return false }
        if (flags & rawValid) != 0 && raw > peak { return false }
        let expected = ((flags & rawValid) != 0 && raw > 0 && peak > 0) ? (raw * 100 / peak) : 0
        if percent != expected { return false }
        let met = frame[8] == 1 && (flags & rawValid) != 0 && raw > 0 && peak > 0 && raw * 100 > Int(frame[9]) * peak
        return ((flags & thresholdMet) != 0) == met
    }

    public static func parseReply(_ frame: Data) throws -> Snapshot {
        guard isReply(frame), let mode = LightingProtocol.unpackMode(frame[10]) else {
            throw ProtocolDecodeError.invalidReply("F5 功率峰值回执格式无效")
        }
        let settings = try Settings(
            enabled: frame[8] == 1,
            thresholdPercent: Int(frame[9]),
            mode: mode,
            r: frame[11], g: frame[12], b: frame[13],
            secondR: frame[14], secondG: frame[15], secondB: frame[16],
            strobeHz: LightingProtocol.unpackStrobeHz(frame[10])
        )
        return Snapshot(
            settings: settings,
            flags: Int(frame[17]),
            raw: Int(NinebotProtocol.int16LE(frame, at: 18)),
            peak: Int(NinebotProtocol.uint16LE(frame, at: 20)),
            percent: Int(frame[22]),
            tick: NinebotProtocol.uint32LE(frame, at: 23)
        )
    }

    private static func frame(_ payload: Data) -> Data {
        Data([0x5A, 0xA5, UInt8(payload.count), 0x3E, 0x01, 0x70, index]) + payload
    }
}

// MARK: - 0xF7 v2 Display Cap (25 km/h RAM Toggle)

public enum DisplayCapProtocol {
    public static let index: UInt8 = 0xF7
    public static let version: UInt8 = 2
    public static let limitKmh: UInt8 = 25

    public static func readRequest() -> Data { frame(Data()) }
    public static func setRequest(enabled: Bool) -> Data {
        frame(Data([version, enabled ? 1 : 0, 0xA5]))
    }

    public static func isReply(_ frame: Data) -> Bool {
        frame.count == 10
            && frame[0] == 0x5A && frame[1] == 0xA5
            && frame[2] == 3 && frame[3] == 1 && frame[4] == 0x3E
            && frame[5] == 0x71 && frame[6] == index
            && frame[7] == version && frame[8] <= 1
            && frame[9] == limitKmh
    }

    public static func readEnabled(_ frame: Data) throws -> Bool {
        guard isReply(frame) else {
            throw ProtocolDecodeError.invalidReply("仪表显示修复回执无效")
        }
        return frame[8] == 1
    }

    private static func frame(_ payload: Data) -> Data {
        Data([0x5A, 0xA5, UInt8(payload.count), 0x3E, 0x01, 0x70, index]) + payload
    }
}

public enum ProtocolDecodeError: LocalizedError, Equatable {
    case invalidReply(String)
    case invalidArgument(String)

    public var errorDescription: String? {
        switch self {
        case .invalidReply(let msg), .invalidArgument(let msg): return msg
        }
    }
}
