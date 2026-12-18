import Foundation

/// Dynamic smoothed remaining-time estimator matching Android's 0.82 / 0.18 EMA packet-rate tracker.
public struct EtaEstimator: Sendable {
    private var startedAt: TimeInterval = 0
    private var lastAt: TimeInterval = 0
    private var lastPacket: Int = 0
    private var smoothedSecondsPerPacket: Double = 0

    public init() {}

    public mutating func reset(now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        startedAt = now
        lastAt = 0
        lastPacket = 0
        smoothedSecondsPerPacket = 0
    }

    public mutating func update(
        packetIndex: Int,
        packetCount: Int,
        now: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) -> String {
        if packetCount <= 0 || packetIndex >= packetCount {
            lastAt = now
            lastPacket = packetIndex
            return "预计剩余 00:00"
        }

        if lastAt > 0 && packetIndex > lastPacket {
            let deltaPackets = packetIndex - lastPacket
            let deltaSec = now - lastAt
            if deltaSec > 0 && deltaPackets > 0 {
                let sample = deltaSec / Double(deltaPackets)
                smoothedSecondsPerPacket = smoothedSecondsPerPacket <= 0
                    ? sample
                    : smoothedSecondsPerPacket * 0.82 + sample * 0.18
            }
        }
        lastAt = now
        lastPacket = packetIndex

        var secPerPacket = smoothedSecondsPerPacket
        if secPerPacket <= 0 && packetIndex >= 3 {
            let totalElapsed = now - startedAt
            if totalElapsed > 0 {
                secPerPacket = totalElapsed / Double(packetIndex)
            }
        }
        guard secPerPacket > 0 else { return "预计剩余 计算中" }

        let remainingSec = max(1, Int(ceil(secPerPacket * Double(packetCount - packetIndex))))
        return "预计剩余 \(Self.format(seconds: remainingSec))"
    }

    public static func format(seconds totalSeconds: Int) -> String {
        let clamped = max(0, totalSeconds)
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let seconds = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
