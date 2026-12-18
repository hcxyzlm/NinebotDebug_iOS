import Foundation
import SwiftyBeaver

/// Structured in-memory log store + SwiftyBeaver destination (`SwiftyBeaver/SwiftyBeaver` via CocoaPods),
/// streaming real-time BLE / OTA diagnostics into both Xcode console and SwiftUI Log Viewer.
public final class DiagnosticLogStore: @unchecked Sendable {
    public enum Level: String, Sendable {
        case debug = "DEBUG"
        case info = "INFO"
        case warning = "WARN"
        case error = "ERROR"
    }

    public struct Entry: Identifiable, Sendable {
        public let id = UUID()
        public let timestamp: Date
        public let level: Level
        public let label: String
        public let message: String

        public var formattedLine: String {
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm:ss.SSS"
            return "[\(formatter.string(from: timestamp))] [\(level.rawValue)] [\(label)] \(message)"
        }
    }

    private let lock = NSLock()
    private var entries: [Entry] = []
    private let maxEntries: Int
    private var observers: [UUID: @Sendable (Entry) -> Void] = [:]
    private let consoleConfigured: Bool

    public init(maxEntries: Int = 1000) {
        self.maxEntries = maxEntries
        if SwiftyBeaver.destinations.isEmpty {
            let console = ConsoleDestination()
            console.format = "$DHH:mm:ss.SSS$d [$L] $M"
            SwiftyBeaver.addDestination(console)
        }
        self.consoleConfigured = true
    }

    public func append(level: Level, label: String, message: String) {
        let entry = Entry(timestamp: Date(), level: level, label: label, message: message)
        let currentObservers: [@Sendable (Entry) -> Void]
        lock.lock()
        entries.append(entry)
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
        currentObservers = Array(observers.values)
        lock.unlock()

        switch level {
        case .debug: SwiftyBeaver.debug("[\(label)] \(message)")
        case .info: SwiftyBeaver.info("[\(label)] \(message)")
        case .warning: SwiftyBeaver.warning("[\(label)] \(message)")
        case .error: SwiftyBeaver.error("[\(label)] \(message)")
        }

        for observer in currentObservers {
            observer(entry)
        }
    }

    public func snapshot() -> [Entry] {
        lock.lock()
        defer { lock.unlock() }
        return entries
    }

    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll()
    }

    @discardableResult
    public func addObserver(_ callback: @escaping @Sendable (Entry) -> Void) -> UUID {
        let id = UUID()
        lock.lock()
        observers[id] = callback
        lock.unlock()
        return id
    }

    public func removeObserver(_ id: UUID) {
        lock.lock()
        observers.removeValue(forKey: id)
        lock.unlock()
    }

    public func makeLogger(label: String) -> NinebotLogger {
        NinebotLogger(label: label, store: self)
    }
}

public struct NinebotLogger: Sendable {
    public let label: String
    private let store: DiagnosticLogStore

    init(label: String, store: DiagnosticLogStore) {
        self.label = label
        self.store = store
    }

    public func debug(_ message: String) {
        store.append(level: .debug, label: label, message: message)
    }

    public func info(_ message: String) {
        store.append(level: .info, label: label, message: message)
    }

    public func warning(_ message: String) {
        store.append(level: .warning, label: label, message: message)
    }

    public func error(_ message: String) {
        store.append(level: .error, label: label, message: message)
    }
}
