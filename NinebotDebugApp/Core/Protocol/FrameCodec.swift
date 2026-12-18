import CryptoKit
import Foundation

/// Shared constants, plain frame builders, DIS chunk planner, and IAP CRC helpers matching Android `VehicleBleClient`.
public enum NinebotProtocol {
    public static let disBoardId: UInt8 = 0x01
    public static let authBoardId: UInt8 = 0x04
    public static let tftBoardId: UInt8 = 0x23
    public static let appBtId: UInt8 = 0x3E

    public static let cmdRead: UInt8 = 0x01
    public static let cmdWrite: UInt8 = 0x02
    public static let cmdWriteNoResponse: UInt8 = 0x03
    public static let cmdReadAck: UInt8 = 0x04
    public static let cmdWriteAck: UInt8 = 0x05
    public static let cmdIapBegin: UInt8 = 0x07
    public static let cmdIapWrite: UInt8 = 0x08
    public static let cmdIapCrc: UInt8 = 0x09
    public static let cmdIapReset: UInt8 = 0x0A
    public static let cmdWifiResponse: UInt8 = 0x0B

    public static let cmdPrecomm: UInt8 = 0x5B
    public static let cmdPair: UInt8 = 0x5C
    public static let cmdAuth: UInt8 = 0x5D

    public static let tftWifiSsidReg: UInt8 = 0xE3
    public static let tftWifiPassReg: UInt8 = 0xEB
    public static let tftWifiIpReg: UInt8 = 0xEF
    public static let mz3SpeedToggleReg: UInt8 = 0xFE
    public static let mz3SpeedUnlockMagic: UInt16 = 0x5A01
    public static let mz3SpeedLockMagic: UInt16 = 0x5A00

    public static let disIapStandardLength = 128
    public static let disIapFastLength = 224
    public static let disFlashSectorSize = 4096
    /// 224B payload + 13B Encryption2 overhead = 237B ATT value (MTU >= 240).
    public static let disFastMinWriteLength = 237
    public static let tftIapLength = 128

    /// Builds a Ninebot plain frame: [5A, A5, len, src=0x3E, dst=boardId, cmd, idx, data...]
    public static func buildBoardPlainFrame(
        boardId: UInt8,
        command: UInt8,
        index: UInt8,
        data: Data = Data()
    ) throws -> Data {
        guard data.count <= 255 else {
            throw NSError(domain: "NinebotProtocol", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "IAP 单包数据超过 255 字节"
            ])
        }
        var frame = Data(capacity: 7 + data.count)
        frame.append(0x5A)
        frame.append(0xA5)
        frame.append(UInt8(data.count))
        frame.append(appBtId)
        frame.append(boardId)
        frame.append(command)
        frame.append(index)
        frame.append(data)
        return frame
    }

    /// 32-bit bitwise-inverted byte sum used by Ninebot IAP CRC (CMD 0x09).
    public static func calculateIapCrc(_ data: Data) -> UInt32 {
        var sum: UInt32 = 0
        for byte in data {
            sum = sum &+ UInt32(byte)
        }
        return ~sum
    }

    /// Plans DIS OTA chunks without crossing 4096-byte Flash sector boundaries.
    public static func planDisChunks(firmwareLength: Int, maxChunkLength: Int) -> [Range<Int>] {
        guard firmwareLength > 0, maxChunkLength > 0 else { return [] }
        var ranges: [Range<Int>] = []
        var offset = 0
        while offset < firmwareLength {
            let remaining = firmwareLength - offset
            let sectorRemaining = disFlashSectorSize - (offset % disFlashSectorSize)
            let length = min(maxChunkLength, min(sectorRemaining, remaining))
            ranges.append(offset..<(offset + length))
            offset += length
        }
        return ranges
    }

    public static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func md5Data(_ data: Data) -> Data {
        Data(Insecure.MD5.hash(data: data))
    }

    public static func uint16LE(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    public static func int16LE(_ data: Data, at offset: Int) -> Int16 {
        Int16(bitPattern: uint16LE(data, at: offset))
    }

    public static func uint32LE(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    public static func int32LE(_ data: Data, at offset: Int) -> Int32 {
        Int32(bitPattern: uint32LE(data, at: offset))
    }

    public static func encodeUInt32LE(_ value: UInt32) -> Data {
        Data([
            UInt8(value & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 24) & 0xFF)
        ])
    }

    public static func encodeUInt16LE(_ value: UInt16) -> Data {
        Data([
            UInt8(value & 0xFF),
            UInt8((value >> 8) & 0xFF)
        ])
    }

    public static func maskSerial(_ serial: String?) -> String {
        guard let serial, serial.count >= 4 else { return "****" }
        return "****" + serial.suffix(4)
    }

    public static func dataFromHex(_ hex: String) -> Data {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        var data = Data(capacity: cleaned.count / 2)
        var idx = cleaned.startIndex
        while idx < cleaned.endIndex {
            let next = cleaned.index(idx, offsetBy: 2)
            if let byte = UInt8(cleaned[idx..<next], radix: 16) {
                data.append(byte)
            }
            idx = next
        }
        return data
    }
}
