import Foundation

/// Identity and switches read from Info.plist, so the bundle ID is set in exactly one place (Config/App.xcconfig).
enum AppConfig {
    static let appGroup = Bundle.main.object(forInfoDictionaryKey: "DLDAppGroup") as? String ?? "group.com.example.donelikedinner"
    static let cloudKitContainer = Bundle.main.object(forInfoDictionaryKey: "DLDCloudKitContainer") as? String ?? "iCloud.com.example.donelikedinner"

    /// Sample data for screenshots and the UI tests; nothing is read from or written to disk or iCloud.
    static let isDemo = ProcessInfo.processInfo.arguments.contains("-demo")

    /// CloudKit needs a signed build with the iCloud entitlement; unsigned simulator builds turn it off.
    static var cloudKitEnabled: Bool {
        guard !isDemo else { return false }
        let value = Bundle.main.object(forInfoDictionaryKey: "DLDCloudKitEnabled") as? String ?? "NO"
        return value.uppercased() == "YES"
    }

    /// The App Group folder shared with the widget, or the app's own Application Support if the group isn't set up.
    static var sharedFolder: URL {
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) { return url }
        let fallback = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: fallback, withIntermediateDirectories: true)
        return fallback
    }

    static let urlScheme = "donelikedinner"
}

/// Links into the app, used by the widget, Siri and notifications.
enum DeepLink: Equatable {
    case event(String)
    case newEvent
    case guest(String)
    case recipe(String)

    var url: URL {
        switch self {
        case .event(let id): return URL(string: "\(AppConfig.urlScheme)://event/\(id)")!
        case .newEvent: return URL(string: "\(AppConfig.urlScheme)://event/new")!
        case .guest(let id): return URL(string: "\(AppConfig.urlScheme)://guest/\(id)")!
        case .recipe(let id): return URL(string: "\(AppConfig.urlScheme)://recipe/\(id)")!
        }
    }

    init?(url: URL) {
        guard url.scheme == AppConfig.urlScheme, let host = url.host else { return nil }
        let id = url.pathComponents.dropFirst().first ?? ""
        switch (host, id) {
        case ("event", "new"): self = .newEvent
        case ("event", let id) where !id.isEmpty: self = .event(id)
        case ("guest", let id) where !id.isEmpty: self = .guest(id)
        case ("recipe", let id) where !id.isEmpty: self = .recipe(id)
        default: return nil
        }
    }
}
