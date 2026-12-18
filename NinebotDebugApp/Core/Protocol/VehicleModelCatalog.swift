import Foundation

/// Vehicle model catalog mapped by the first 4 characters of BLE advertised SN,
/// mirroring `VehicleModelCatalog.java` and `selectFirmwareForVehicle()` in Android.
public enum VehicleModelCatalog {
    public struct Match: Equatable, Sendable {
        public let code: String
        public let displayName: String

        public init(code: String, displayName: String) {
            self.code = code
            self.displayName = displayName
        }
    }

    private static let entries: [(code: String, name: String)] = [
        ("2PDE", "MzMIX 2025"),
        ("2PDA", "MzMAX 2025"),
        ("0WDA", "MzMIX 2024"),
        ("2PDD", "Mz110"),
        ("2VDA", "MMAX110 Mk2"),
        ("2PDA", "MMAX2 110P"),
        ("1RDA", "MMAX2 110P"),
        ("1RDF", "MMAX2 110P EVA"),
        ("N4DE", "Dz110P"),
        ("N4DI", "Dz110P Mk2"),
        ("1PDB", "Kz110"),
        ("0KDK", "F2z110 MAX"),
        ("0MDA", "Cz90"),
        ("26DA", "Fz1 60"),
        ("36DC", "FZ330"),
        ("36DB", "Fz3 110"),
        ("3QDB", "Fz5 110"),
        ("4LDA", "Mz3 30"),
        ("4LDB", "Mz3 30闪骑"),
        ("2HDC", "N3 70c")
    ]

    private static let grouped: [String: [String]] = {
        var map: [String: [String]] = [:]
        for item in entries {
            var list = map[item.code, default: []]
            if !list.contains(item.name) {
                list.append(item.name)
            }
            map[item.code] = list
        }
        return map
    }()

    public static func find(_ advertisedSerial: String?) -> Match? {
        let serial = normalize(advertisedSerial)
        guard serial.count >= 4 else { return nil }
        let code = String(serial.prefix(4))
        guard let names = grouped[code], !names.isEmpty else { return nil }
        return Match(code: code, displayName: names.joined(separator: " / "))
    }

    public static func displayName(_ advertisedSerial: String?) -> String? {
        find(advertisedSerial)?.displayName
    }

    public static func scanLabel(_ advertisedSerial: String?) -> String? {
        guard let match = find(advertisedSerial) else { return nil }
        return "\(match.displayName) (\(match.code))"
    }

    public static func isKnownSerial(_ advertisedSerial: String?) -> Bool {
        let serial = normalize(advertisedSerial)
        guard serial.count == 14 || serial.count == 15,
              serial.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }) else {
            return false
        }
        return grouped[String(serial.prefix(4))] != nil
    }

    public static func isVehicleCandidate(_ advertisedName: String?) -> Bool {
        guard let name = advertisedName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else {
            return false
        }
        if name.hasPrefix("NBNavi") {
            return false
        }
        if isKnownSerial(name) {
            return true
        }
        let upper = name.uppercased()
        return upper.count == 14
            && upper.hasPrefix("0W")
            && upper.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) })
    }

    /// Maps an unambiguous vehicle SN prefix to its firmware profile.
    /// Note: `2PDA` intentionally returns `nil` because it maps to both MZMAX2025 and Mmax2 110P.
    public static func autoSelectProfile(for serial: String?) -> FirmwareProfile? {
        let normalized = normalize(serial)
        guard normalized.count >= 4 else { return nil }
        switch String(normalized.prefix(4)) {
        case "0WDA": return .mzmix2024
        case "4LDA", "4LDB": return .mz330
        case "36DC": return .fz330
        case "36DB": return .fz3110
        case "2PDE", "2PDD": return .mzmix25
        case "1RDA", "1RDF": return .mmax2110P
        case "2VDA": return .mmax110Mk2
        case "0KDK": return .f2z110Max
        case "0MDA": return .cz90
        default: return nil
        }
    }

    private static func normalize(_ value: String?) -> String {
        (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }
}
