import Foundation
import ZIPFoundation

/// Verifies built-in and custom firmware packages using SHA-256, Ninebot TEA decryption,
/// RAW/TFT header inspection, and `weichsel/ZIPFoundation` archive integrity checks.
public enum FirmwareVerifier {
    public struct InspectionReport: Equatable, Sendable {
        public let byteCount: Int
        public let sha256: String
        public let containerMagic: String?
        public let teaChecksumValid: Bool
        public let zipEntryCount: Int?
        public let recommendedLabel: String?
    }

    public enum VerifyError: LocalizedError, Equatable {
        case emptyFile
        case blacklistedTftFirmware
        case sizeMismatch(expected: Int, actual: Int)
        case sha256Mismatch(expected: String, actual: String)
        case invalidZipPayload(String)

        public var errorDescription: String? {
            switch self {
            case .emptyFile:
                return "固件文件为空"
            case .blacklistedTftFirmware:
                return "该开机动画固件已被禁用，存在导致 TFT 无法启动的风险"
            case .sizeMismatch(let expected, let actual):
                return "内置固件大小不正确（期望 \(expected) B，实际 \(actual) B）"
            case .sha256Mismatch(let expected, let actual):
                return "内置固件 SHA-256 不匹配（期望 \(expected.prefix(12))…，实际 \(actual.prefix(12))…）"
            case .invalidZipPayload(let detail):
                return "TFT 内层 ZIP 校验失败：\(detail)"
            }
        }
    }

    public static func verifyBuiltIn(_ data: Data, against descriptor: FirmwareAssetDescriptor) throws -> InspectionReport {
        guard !data.isEmpty else { throw VerifyError.emptyFile }
        guard data.count == descriptor.expectedSize else {
            throw VerifyError.sizeMismatch(expected: descriptor.expectedSize, actual: data.count)
        }
        let sha = NinebotProtocol.sha256Hex(data)
        guard sha == descriptor.expectedSha256.lowercased() else {
            throw VerifyError.sha256Mismatch(expected: descriptor.expectedSha256, actual: sha)
        }
        return inspect(data: data, board: descriptor.targetBoard)
    }

    public static func verifyCustom(_ data: Data, board: FirmwareTargetBoard) throws -> InspectionReport {
        guard !data.isEmpty else { throw VerifyError.emptyFile }
        let sha = NinebotProtocol.sha256Hex(data)
        if board == .tft && FirmwareCatalog.isRemovedTftFirmware(sha256: sha) {
            throw VerifyError.blacklistedTftFirmware
        }
        return inspect(data: data, board: board)
    }

    /// Best-effort offline structural inspection (TEA checksum + RAW/D2X5 magic + ZIPFoundation entry validation).
    public static func inspect(data: Data, board: FirmwareTargetBoard) -> InspectionReport {
        let sha = NinebotProtocol.sha256Hex(data)
        let label = FirmwareCatalog.recommendedLabel(sha256: sha, board: board)
        guard let plain = try? NinebotTea().decrypt(data), plain.count >= 16 else {
            return InspectionReport(
                byteCount: data.count,
                sha256: sha,
                containerMagic: nil,
                teaChecksumValid: false,
                zipEntryCount: nil,
                recommendedLabel: label
            )
        }

        let headerSlice = plain.prefix(16)
        let magic = String(
            bytes: headerSlice.prefix(while: { $0 >= 0x20 && $0 <= 0x7E }),
            encoding: .ascii
        )?.trimmingCharacters(in: .whitespaces)

        var zipCount: Int?
        // TFT v607/D2X5 images embed a standard PK\x03\x04 ZIP archive after the header.
        if let zipOffset = findZipHeaderOffset(in: plain) {
            let zipData = Data(plain[zipOffset...])
            do {
                let archive: Archive = try Archive(data: zipData, accessMode: .read)
                var count = 0
                for _ in archive { count += 1 }
                zipCount = count
            } catch {
                zipCount = nil
            }
        }

        return InspectionReport(
            byteCount: data.count,
            sha256: sha,
            containerMagic: magic?.isEmpty == false ? magic : nil,
            teaChecksumValid: true,
            zipEntryCount: zipCount,
            recommendedLabel: label
        )
    }

    private static func findZipHeaderOffset(in data: Data) -> Int? {
        let signature = Data([0x50, 0x4B, 0x03, 0x04])
        guard let range = data.range(of: signature, in: 0..<min(data.count, 4096)) else {
            return nil
        }
        return range.lowerBound
    }
}
