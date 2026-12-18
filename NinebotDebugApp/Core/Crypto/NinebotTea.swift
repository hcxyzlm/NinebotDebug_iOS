import Foundation

/// Exact Swift implementation of Ninebot's 32-round rolling-key TEA-CBC OTA firmware container codec.
public struct NinebotTea: Sendable {
    public enum TeaError: LocalizedError, Equatable {
        case invalidSize
        case checksumMismatch(expected: UInt32, actual: UInt32)

        public var errorDescription: String? {
            switch self {
            case .invalidSize:
                return "Encrypted firmware size must be a non-empty multiple of 8 bytes"
            case .checksumMismatch(let expected, let actual):
                return String(format: "Ninebot TEA checksum mismatch (expected=0x%08X actual=0x%08X)", expected, actual)
            }
        }
    }

    private static let defaultKeyBytes: [UInt8] = [
        0xFE, 0x80, 0x1C, 0xB2,
        0xD1, 0xEF, 0x41, 0xA6,
        0xA4, 0x17, 0x31, 0xF5,
        0xA0, 0x68, 0x24, 0xF0
    ]
    private static let delta: UInt32 = 0x9E37_79B9
    private static let rounds: Int = 32

    public init() {}

    public func encrypt(_ input: Data) -> Data {
        let padded = Self.putChecksumAndPad(input)
        var output = Data(count: padded.count)
        var key = Self.initialKey()
        var prevY: UInt32 = 0
        var prevZ: UInt32 = 0
        var processed = 0

        padded.withUnsafeBytes { inBuf in
            output.withUnsafeMutableBytes { outBuf in
                let inPtr = inBuf.bindMemory(to: UInt8.self)
                let outPtr = outBuf.bindMemory(to: UInt8.self)
                var offset = 0
                while offset < padded.count {
                    if processed == 1024 {
                        key = Self.updateKey(key)
                        processed = 0
                    }
                    var y = Self.readUInt32LE(inPtr, offset: offset) ^ prevY
                    var z = Self.readUInt32LE(inPtr, offset: offset + 4) ^ prevZ
                    var sum: UInt32 = 0
                    for _ in 0..<Self.rounds {
                        sum = sum &+ Self.delta
                        y = y &+ (((z << 4) &+ key[0]) ^ (z &+ sum) ^ ((z >> 5) &+ key[1]))
                        z = z &+ (((y << 4) &+ key[2]) ^ (y &+ sum) ^ ((y >> 5) &+ key[3]))
                    }
                    Self.writeUInt32LE(outPtr, offset: offset, value: y)
                    Self.writeUInt32LE(outPtr, offset: offset + 4, value: z)
                    prevY = y
                    prevZ = z
                    processed += 8
                    offset += 8
                }
            }
        }
        return output
    }

    public func decrypt(_ input: Data) throws -> Data {
        guard !input.isEmpty, input.count % 8 == 0 else {
            throw TeaError.invalidSize
        }
        var plainPadded = Data(count: input.count)
        var key = Self.initialKey()
        var prevY: UInt32 = 0
        var prevZ: UInt32 = 0
        var processed = 0

        input.withUnsafeBytes { inBuf in
            plainPadded.withUnsafeMutableBytes { outBuf in
                let inPtr = inBuf.bindMemory(to: UInt8.self)
                let outPtr = outBuf.bindMemory(to: UInt8.self)
                var offset = 0
                while offset < input.count {
                    if processed == 1024 {
                        key = Self.updateKey(key)
                        processed = 0
                    }
                    let origY = Self.readUInt32LE(inPtr, offset: offset)
                    let origZ = Self.readUInt32LE(inPtr, offset: offset + 4)
                    var y = origY
                    var z = origZ
                    var sum: UInt32 = Self.delta &* UInt32(Self.rounds)
                    for _ in 0..<Self.rounds {
                        z = z &- (((y << 4) &+ key[2]) ^ (y &+ sum) ^ ((y >> 5) &+ key[3]))
                        y = y &- (((z << 4) &+ key[0]) ^ (z &+ sum) ^ ((z >> 5) &+ key[1]))
                        sum = sum &- Self.delta
                    }
                    Self.writeUInt32LE(outPtr, offset: offset, value: y ^ prevY)
                    Self.writeUInt32LE(outPtr, offset: offset + 4, value: z ^ prevZ)
                    prevY = origY
                    prevZ = origZ
                    processed += 8
                    offset += 8
                }
            }
        }

        let payloadLen = plainPadded.count - 4
        let expected = plainPadded.withUnsafeBytes { buf in
            Self.readUInt32LE(buf.bindMemory(to: UInt8.self), offset: payloadLen)
        }
        let actual = Self.checksum(plainPadded, length: payloadLen)
        guard expected == actual else {
            throw TeaError.checksumMismatch(expected: expected, actual: actual)
        }
        return Data(plainPadded.prefix(payloadLen))
    }

    private static func putChecksumAndPad(_ input: Data) -> Data {
        var alignedLength = (input.count + 3) & ~3
        if (alignedLength & 7) == 0 {
            alignedLength += 4
        }
        var data = Data(count: alignedLength + 4)
        data.replaceSubrange(0..<input.count, with: input)
        let csum = checksum(data, length: alignedLength)
        data.withUnsafeMutableBytes { buf in
            writeUInt32LE(buf.bindMemory(to: UInt8.self), offset: alignedLength, value: csum)
        }
        return data
    }

    private static func checksum(_ data: Data, length: Int) -> UInt32 {
        var sum: UInt32 = 0
        data.withUnsafeBytes { buf in
            let ptr = buf.bindMemory(to: UInt8.self)
            var offset = 0
            while offset < length {
                sum = sum &+ readUInt32LE(ptr, offset: offset)
                offset += 4
            }
        }
        let folded = ((sum >> 16) & 0xFFFF) | ((sum & 0xFFFF) << 16)
        return ~folded
    }

    private static func initialKey() -> [UInt32] {
        var key = [UInt32](repeating: 0, count: 4)
        defaultKeyBytes.withUnsafeBufferPointer { ptr in
            for i in 0..<4 {
                key[i] = readUInt32LE(ptr, offset: i * 4)
            }
        }
        return key
    }

    private static func updateKey(_ key: [UInt32]) -> [UInt32] {
        var result = [UInt32](repeating: 0, count: 4)
        for index in 0..<4 {
            let value = key[index]
            var updated: UInt32 = 0
            for byteIndex in 0..<4 {
                let source = (value >> (byteIndex * 8)) & 0xFF
                let transformed = (source &+ UInt32(index * 4 + byteIndex)) & 0xFF
                updated |= transformed << (byteIndex * 8)
            }
            result[index] = updated
        }
        return result
    }

    @inline(__always)
    private static func readUInt32LE(_ ptr: UnsafeBufferPointer<UInt8>, offset: Int) -> UInt32 {
        UInt32(ptr[offset])
            | (UInt32(ptr[offset + 1]) << 8)
            | (UInt32(ptr[offset + 2]) << 16)
            | (UInt32(ptr[offset + 3]) << 24)
    }

    @inline(__always)
    private static func writeUInt32LE(_ ptr: UnsafeMutableBufferPointer<UInt8>, offset: Int, value: UInt32) {
        ptr[offset] = UInt8(value & 0xFF)
        ptr[offset + 1] = UInt8((value >> 8) & 0xFF)
        ptr[offset + 2] = UInt8((value >> 16) & 0xFF)
        ptr[offset + 3] = UInt8((value >> 24) & 0xFF)
    }
}
