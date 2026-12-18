import CommonCrypto
import CryptoKit
import Foundation
import Security

/// Exact Swift implementation of Ninebot Encryption2 (Initial XOR + AES-128 CTR / 4-byte CBC-MAC).
public final class NinebotEncryption2 {
    public struct DecryptedFrame: Equatable, Sendable {
        public let counter: Int
        public let valid: Bool
        public let plain: Data

        public init(counter: Int, valid: Bool, plain: Data) {
            self.counter = counter
            self.valid = valid
            self.plain = plain
        }
    }

    public enum CryptoError: LocalizedError, Equatable {
        case invalidPlainFrame
        case frameTooShort
        case sessionNotEstablished
        case invalidLength(label: String, expected: Int)
        case counterOutOfRange
        case aesOperationFailed(status: Int32)

        public var errorDescription: String? {
            switch self {
            case .invalidPlainFrame: return "Invalid Ninebot plain frame (missing 5A A5 header)"
            case .frameTooShort: return "Encryption2 frame is too short"
            case .sessionNotEstablished: return "Encryption2 session has not been established"
            case .invalidLength(let label, let expected): return "\(label) must be \(expected) bytes"
            case .counterOutOfRange: return "Encryption2 counter out of range (1...65535)"
            case .aesOperationFailed(let status): return "AES-ECB operation failed (CCCrypt status=\(status))"
            }
        }
    }

    private static let apkConstant = Data([
        0x97, 0xCF, 0xB8, 0x02, 0x84, 0x41, 0x43, 0xDE,
        0x56, 0x00, 0x2B, 0x3B, 0x34, 0x78, 0x0A, 0x5D
    ])

    private let first16: Data
    private let fallbackPassword: Data
    private let initialMask: Data
    private var sessionKey: Data?
    private var authParameter: Data?

    public init(bluetoothName: String) throws {
        let ascii = Self.asciiBytes(bluetoothName)
        var paddedFirst = Data(count: 16)
        let copyLen = min(16, ascii.count)
        if copyLen > 0 {
            paddedFirst.replaceSubrange(0..<copyLen, with: ascii.prefix(copyLen))
        }
        self.first16 = paddedFirst
        if ascii.count > 16 {
            self.fallbackPassword = Data(ascii.suffix(16))
        } else {
            self.fallbackPassword = paddedFirst
        }
        let initKey = Self.keyFromDigest(Self.sha1(paddedFirst + Self.apkConstant))
        self.initialMask = try Self.aesBlock(key: initKey, block: Self.apkConstant)
    }

    public func establish(password16: Data, auth16: Data) throws {
        guard password16.count == 16 else {
            throw CryptoError.invalidLength(label: "password", expected: 16)
        }
        guard auth16.count == 16 else {
            throw CryptoError.invalidLength(label: "auth", expected: 16)
        }
        self.sessionKey = Self.keyFromDigest(Self.sha1(password16 + auth16))
        self.authParameter = auth16
    }

    public func establishPairing(auth16: Data) throws {
        try establish(password16: fallbackPassword, auth16: auth16)
    }

    public func encryptInitial(_ plainFrame: Data) throws -> Data {
        try Self.requirePlainFrame(plainFrame)
        var encryptedBody = Data(count: plainFrame.count - 3)
        var sum: Int = 0
        for index in 3..<plainFrame.count {
            let value = Int(plainFrame[index])
            encryptedBody[index - 3] = UInt8(value) ^ initialMask[(index - 3) & 15]
            sum = (sum + value) & 0xFFFF
        }
        let complemented = (~sum) & 0xFFFF
        var output = Data(capacity: plainFrame.count + 6)
        output.append(plainFrame.prefix(3))
        output.append(encryptedBody)
        output.append(contentsOf: [
            0, 0,
            UInt8(complemented & 0xFF),
            UInt8((complemented >> 8) & 0xFF),
            0, 0
        ])
        return output
    }

    public func decryptInitial(_ encryptedFrame: Data) throws -> Data {
        guard encryptedFrame.count >= 9 else {
            throw CryptoError.frameTooShort
        }
        var plain = Data(encryptedFrame.prefix(encryptedFrame.count - 6))
        for index in 3..<plain.count {
            plain[index] ^= initialMask[(index - 3) & 15]
        }
        return plain
    }

    public func encryptFrame(counter: Int, plainFrame: Data) throws -> Data {
        guard let key = sessionKey, let auth = authParameter else {
            throw CryptoError.sessionNotEstablished
        }
        try Self.requirePlainFrame(plainFrame)
        guard counter >= 1 && counter <= 0xFFFF else {
            throw CryptoError.counterOutOfRange
        }
        let body = Data(plainFrame.dropFirst(3))
        let encryptedBody = try Self.counterXor(key: key, auth: auth, counter: counter, body: body)
        let tag = try Self.computeMac(key: key, auth: auth, counter: counter, plainFrame: plainFrame)
        var output = Data(capacity: plainFrame.count + 6)
        output.append(plainFrame.prefix(3))
        output.append(encryptedBody)
        output.append(tag)
        output.append(UInt8((counter >> 8) & 0xFF))
        output.append(UInt8(counter & 0xFF))
        return output
    }

    public func decryptFrame(_ encryptedFrame: Data) throws -> DecryptedFrame {
        guard let key = sessionKey, let auth = authParameter else {
            throw CryptoError.sessionNotEstablished
        }
        guard encryptedFrame.count >= 9 else {
            throw CryptoError.frameTooShort
        }
        let n = encryptedFrame.count
        let counter = (Int(encryptedFrame[n - 2]) << 8) | Int(encryptedFrame[n - 1])
        let encBody = Data(encryptedFrame[3..<(n - 6)])
        let body = try Self.counterXor(key: key, auth: auth, counter: counter, body: encBody)
        var plain = Data(capacity: 3 + body.count)
        plain.append(encryptedFrame.prefix(3))
        plain.append(body)

        let expectedMac = try Self.computeMac(key: key, auth: auth, counter: counter, plainFrame: plain)
        var valid = true
        for index in 0..<4 {
            if expectedMac[index] != encryptedFrame[n - 6 + index] {
                valid = false
            }
        }
        return DecryptedFrame(counter: counter, valid: valid, plain: plain)
    }

    public static func randomBytes(_ count: Int) -> Data {
        var bytes = Data(count: count)
        let status = bytes.withUnsafeMutableBytes { buf in
            SecRandomCopyBytes(kSecRandomDefault, count, buf.baseAddress!)
        }
        if status != errSecSuccess {
            for i in 0..<count {
                bytes[i] = UInt8.random(in: 0...255)
            }
        }
        return bytes
    }

    // MARK: - Internal Primitives

    private static func counterXor(key: Data, auth: Data, counter: Int, body: Data) throws -> Data {
        let nonce = makeNonce(counter: counter, auth: auth)
        var result = Data(count: body.count)
        var blockIndex = 1
        var offset = 0
        while offset < body.count {
            var block = Data(count: 16)
            block[0] = 1
            block.replaceSubrange(1..<14, with: nonce)
            block[15] = UInt8(truncatingIfNeeded: blockIndex)
            let mask = try aesBlock(key: key, block: block)
            let count = min(16, body.count - offset)
            for i in 0..<count {
                result[offset + i] = body[offset + i] ^ mask[i]
            }
            offset += 16
            blockIndex += 1
        }
        return result
    }

    private static func computeMac(key: Data, auth: Data, counter: Int, plainFrame: Data) throws -> Data {
        let nonce = makeNonce(counter: counter, auth: auth)
        var block = Data(count: 16)
        block[0] = 0x59
        block.replaceSubrange(1..<14, with: nonce)
        block[15] = UInt8(truncatingIfNeeded: plainFrame.count - 3)
        var state = try aesBlock(key: key, block: block)

        var paddedHeader = Data(count: 16)
        paddedHeader.replaceSubrange(0..<3, with: plainFrame.prefix(3))
        state = try aesBlock(key: key, block: xor16(state, paddedHeader))

        var offset = 3
        while offset < plainFrame.count {
            let length = min(16, plainFrame.count - offset)
            var bodyBlock = Data(count: 16)
            bodyBlock.replaceSubrange(0..<length, with: plainFrame[offset..<(offset + length)])
            state = try aesBlock(key: key, block: xor16(state, bodyBlock))
            offset += 16
        }

        block[0] = 1
        block[15] = 0
        let mask = try aesBlock(key: key, block: block)
        var tag = Data(count: 4)
        for i in 0..<4 {
            tag[i] = state[i] ^ mask[i]
        }
        return tag
    }

    private static func makeNonce(counter: Int, auth: Data) -> Data {
        var nonce = Data(count: 13)
        nonce[2] = UInt8((counter >> 8) & 0xFF)
        nonce[3] = UInt8(counter & 0xFF)
        nonce.replaceSubrange(4..<12, with: auth.prefix(8))
        return nonce
    }

    private static func requirePlainFrame(_ frame: Data) throws {
        guard frame.count >= 3, frame[0] == 0x5A, frame[1] == 0xA5 else {
            throw CryptoError.invalidPlainFrame
        }
    }

    private static func asciiBytes(_ value: String) -> Data {
        var out = Data()
        out.reserveCapacity(value.unicodeScalars.count)
        for scalar in value.unicodeScalars {
            out.append(scalar.value <= 0x7F ? UInt8(scalar.value) : UInt8(ascii: "?"))
        }
        return out
    }

    private static func sha1(_ data: Data) -> Data {
        Data(Insecure.SHA1.hash(data: data))
    }

    private static func keyFromDigest(_ digest: Data) -> Data {
        Data(digest.prefix(16))
    }

    private static func xor16(_ left: Data, _ right: Data) -> Data {
        var out = Data(count: 16)
        for i in 0..<16 {
            out[i] = left[i] ^ right[i]
        }
        return out
    }

    private static func aesBlock(key: Data, block: Data) throws -> Data {
        var output = Data(count: 16)
        var outLength: size_t = 0
        let status = output.withUnsafeMutableBytes { outBytes in
            block.withUnsafeBytes { inBytes in
                key.withUnsafeBytes { keyBytes in
                    CCCrypt(
                        CCOperation(kCCEncrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionECBMode),
                        keyBytes.baseAddress,
                        kCCKeySizeAES128,
                        nil,
                        inBytes.baseAddress,
                        16,
                        outBytes.baseAddress,
                        16,
                        &outLength
                    )
                }
            }
        }
        guard status == kCCSuccess, outLength == 16 else {
            throw CryptoError.aesOperationFailed(status: status)
        }
        return output
    }
}
