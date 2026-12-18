import Foundation

/// Server-controlled startup notice, independent of whether an app update exists.
/// Mirrors `StartupNotice.java` and `VersionChecker.java`.
public struct StartupNotice: Equatable, Sendable {
    public static let lockDurationSeconds: TimeInterval = 5.0
    public static let none = StartupNotice(enabled: false, title: "", content: "", contact: "")

    public let enabled: Bool
    public let title: String
    public let content: String
    public let contact: String

    public init(enabled: Bool, title: String?, content: String?, contact: String?) {
        let cleanedTitle = Self.clean(title, maxLength: 160)
        let cleanedContent = Self.clean(content, maxLength: 6000)
        let cleanedContact = Self.clean(contact, maxLength: 300)
        self.title = cleanedTitle
        self.content = cleanedContent
        self.contact = cleanedContact
        self.enabled = enabled && !cleanedContent.isEmpty
    }

    public var identity: String {
        "\(title)\n\(content)\n\(contact)"
    }

    public static func secondsRemaining(deadline: TimeInterval, now: TimeInterval) -> Int {
        let remaining = max(0.0, deadline - now)
        return Int(ceil(remaining))
    }

    private static func clean(_ value: String?, maxLength: Int) -> String {
        let trimmed = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count > maxLength {
            return String(trimmed.prefix(maxLength))
        }
        return trimmed
    }
}

public struct ContributorInfo: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let role: String

    public static let all: [ContributorInfo] = [
        .init(id: "1", name: "恒归雨", role: "固件测试"),
        .init(id: "2", name: "荧", role: "固件测试"),
        .init(id: "3", name: "兵尐", role: "固件提供（FZ330）"),
        .init(id: "4", name: "bit-tiger-RX", role: "CZ90、Mz110 车型适配"),
        .init(id: "5", name: "LINGSHINs", role: "固件提供（CZ90）"),
        .init(id: "6", name: "gggssepgf（iceywater）", role: "蓝牙扫描与认证修复"),
        .init(id: "7", name: "拾贰", role: "固件提供（MZMAX2025）"),
        .init(id: "8", name: "ErikaAlk", role: "FZ330 TFT v2.5.15 原厂固件"),
        .init(id: "9", name: "Zeus", role: "NZMIX DIS V1.3.14 displayv4（Zeus 上传）"),
        .init(id: "10", name: "YuTong-dev", role: "Fz3 110 车型适配与 DIS v14.1.11 固件"),
        .init(id: "11", name: "老杨不喝汤", role: "MZMIX2024 灯效固件 v14（新增设置功能）")
    ]
}

public enum VersionChecker {
    public static let versionURL = URL(string: "https://gitee.com/EVWD1337/NinebotDebug/raw/master/version.json")!
    public static let maxJsonBytes = 64 * 1024
    public static let cacheMaxAgeSeconds: TimeInterval = 7 * 24 * 60 * 60

    private static let cacheJsonKey = "startup_remote_config.json"
    private static let cacheTimeKey = "startup_remote_config.saved_at"

    public struct UpdateInfo: Equatable, Sendable {
        public let updateAvailable: Bool
        public let force: Bool
        public let remoteVersionCode: Int
        public let remoteVersionName: String
        public let releaseNotes: String
        public let downloadUrl: String
        public let startupNotice: StartupNotice

        public init(
            updateAvailable: Bool,
            force: Bool,
            remoteVersionCode: Int,
            remoteVersionName: String,
            releaseNotes: String,
            downloadUrl: String,
            startupNotice: StartupNotice
        ) {
            self.updateAvailable = updateAvailable
            self.force = force
            self.remoteVersionCode = remoteVersionCode
            self.remoteVersionName = remoteVersionName
            self.releaseNotes = releaseNotes
            self.downloadUrl = downloadUrl
            self.startupNotice = startupNotice
        }
    }

    /// Parses Gitee `version.json` strictly matching Android's `VersionChecker.parse`.
    /// Requires a literal JSON boolean `true` for `fd`; strings like `"true"` never enable the notice.
    public static func parse(document: String, currentVersionCode: Int) throws -> UpdateInfo {
        guard let data = document.data(using: .utf8),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "VersionChecker", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Invalid version.json format"
            ])
        }
        let remoteCode = (json["versionCode"] as? NSNumber)?.intValue ?? 0
        let minimumCode = (json["minSupportedVersionCode"] as? NSNumber)?.intValue ?? 0
        let newer = remoteCode > currentVersionCode
        let force = minimumCode > currentVersionCode
        var notes = (json["releaseNotes"] as? String) ?? "发现新版本。"
        if notes.count > 2000 {
            notes = String(notes.prefix(2000))
        }

        // Strict literal JSON boolean check (CFBooleanGetTypeID distinguishes JSON true/false from Int 1/0)
        let fdEnabled: Bool
        if let num = json["fd"] as? NSNumber, CFGetTypeID(num) == CFBooleanGetTypeID() {
            fdEnabled = num.boolValue
        } else {
            fdEnabled = false
        }

        let notice = StartupNotice(
            enabled: fdEnabled,
            title: (json["fdTitle"] as? String) ?? "洪山区寻犬启事",
            content: (json["fdContent"] as? String) ?? "",
            contact: (json["fdContact"] as? String) ?? ""
        )
        let versionName = (json["versionName"] as? String) ?? String(remoteCode)
        let downloadUrl = normalizeDownloadUrl(json["downloadUrl"] as? String)
        return UpdateInfo(
            updateAvailable: newer || force,
            force: force,
            remoteVersionCode: remoteCode,
            remoteVersionName: versionName,
            releaseNotes: notes,
            downloadUrl: downloadUrl,
            startupNotice: notice
        )
    }

    public static func normalizeDownloadUrl(_ value: String?) -> String {
        guard let raw = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty, raw.count <= 2048,
              let components = URLComponents(string: raw),
              let scheme = components.scheme, scheme.caseInsensitiveCompare("https") == .orderedSame,
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              let colonIdx = raw.firstIndex(of: ":") else {
            return ""
        }
        return "https" + raw[colonIdx...]
    }

    public static func fetch(
        currentVersionCode: Int,
        defaults: UserDefaults = .standard,
        session: URLSession? = nil
    ) async -> UpdateInfo? {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2.5
        config.timeoutIntervalForResource = 4.0
        let activeSession = session ?? URLSession(configuration: config)
        var request = URLRequest(url: versionURL)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("NinebotDebug-iOS-VersionCheck", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await activeSession.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  data.count <= maxJsonBytes,
                  let document = String(data: data, encoding: .utf8) else {
                return cachedInfo(currentVersionCode: currentVersionCode, defaults: defaults)
            }
            let parsed = try parse(document: document, currentVersionCode: currentVersionCode)
            defaults.set(document, forKey: cacheJsonKey)
            defaults.set(Date().timeIntervalSince1970, forKey: cacheTimeKey)
            return parsed
        } catch {
            return cachedInfo(currentVersionCode: currentVersionCode, defaults: defaults)
        }
    }

    public static func cachedInfo(
        currentVersionCode: Int,
        defaults: UserDefaults = .standard,
        now: TimeInterval = Date().timeIntervalSince1970
    ) -> UpdateInfo? {
        let savedAt = defaults.double(forKey: cacheTimeKey)
        let age = now - savedAt
        guard savedAt > 0, age >= 0, age <= cacheMaxAgeSeconds,
              let document = defaults.string(forKey: cacheJsonKey), !document.isEmpty else {
            return nil
        }
        return try? parse(document: document, currentVersionCode: currentVersionCode)
    }
}
