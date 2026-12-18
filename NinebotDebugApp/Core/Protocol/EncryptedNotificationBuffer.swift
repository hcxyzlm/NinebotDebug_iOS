import Foundation

/// Reassembles fragmented or coalesced Ninebot Encryption2 BLE notification streams into complete wire frames.
/// Wire frame layout: [0x5A, 0xA5, payloadLen, encBody(4 + payloadLen), mac(4), counter(2)] => total = payloadLen + 13.
public final class EncryptedNotificationBuffer {
    private var buffer = Data()

    public init() {}

    public func reset() {
        buffer.removeAll(keepingCapacity: false)
    }

    public func append(_ chunk: Data) -> [Data] {
        guard !chunk.isEmpty else { return [] }
        buffer.append(chunk)

        var frames: [Data] = []
        var offset = 0
        let total = buffer.count

        while total - offset >= 3 {
            if buffer[offset] != 0x5A || buffer[offset + 1] != 0xA5 {
                offset += 1
                continue
            }
            let wireLength = Int(buffer[offset + 2]) + 13
            if total - offset < wireLength {
                break
            }
            frames.append(Data(buffer[offset..<(offset + wireLength)]))
            offset += wireLength
        }

        if offset > 0 {
            if offset < total {
                buffer = Data(buffer[offset..<total])
            } else {
                buffer.removeAll(keepingCapacity: true)
            }
        }
        return frames
    }
}
