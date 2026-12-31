import AppKit

struct InstalledGame {
    let bundleID: String
    let name: String
    let version: String
    let url: URL
}

enum StoreError: LocalizedError {
    case unreadable(String)
    case noBackup
    case locked(String)

    var errorDescription: String? {
        switch self {
        case .unreadable(let id): "\(id)의 PlayCover 설정 파일을 읽을 수 없어요."
        case .noBackup: "되돌릴 백업이 없어요."
        case .locked(let reason): reason
        }
    }
}

/// PlayCover가 설치한 게임과 게임별 설정 파일을 다룬다.
enum PlayCoverStore {
    static let root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Containers/io.playcover.PlayCover")
    static var appsFolder: URL { root.appendingPathComponent("Applications") }
    static var settingsFolder: URL { root.appendingPathComponent("App Settings") }

    /// 백업은 PlayCover 폴더를 어지럽히지 않도록 쿨다운 폴더에 둔다.
    static let backupFolder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Cooldown/Backups")

    static func installedGames() -> [InstalledGame] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: appsFolder, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "app" }
            .map { url in
                let info = NSDictionary(contentsOf: url.appendingPathComponent("Info.plist")) as? [String: Any]
                let id = info?["CFBundleIdentifier"] as? String ?? url.deletingPathExtension().lastPathComponent
                let name = info?["CFBundleDisplayName"] as? String ?? info?["CFBundleName"] as? String ?? id
                let version = info?["CFBundleShortVersionString"] as? String ?? ""
                return InstalledGame(bundleID: id, name: name, version: version, url: url)
            }
            .sorted { $0.name < $1.name }
    }

    /// 이 경로의 앱이 PlayCover로 설치한 게임인지
    static func isGame(_ url: URL) -> Bool {
        url.standardizedFileURL.path.hasPrefix(appsFolder.standardizedFileURL.path + "/")
    }

    static func settingsURL(_ bundleID: String) -> URL {
        settingsFolder.appendingPathComponent("\(bundleID).plist")
    }

    static func backupURL(_ bundleID: String) -> URL {
        backupFolder.appendingPathComponent("\(bundleID).plist")
    }

    static func hasBackup(_ bundleID: String) -> Bool {
        FileManager.default.fileExists(atPath: backupURL(bundleID).path)
    }

    static func readPlist(_ bundleID: String) throws -> [String: Any] {
        let data = try Data(contentsOf: settingsURL(bundleID))
        guard let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw StoreError.unreadable(bundleID)
        }
        return plist
    }

    static func settings(for bundleID: String) -> GraphicsSettings? {
        (try? readPlist(bundleID)).flatMap(GraphicsSettings.init(plist:))
    }

    /// 지금 설정을 바꾸면 안 되는 이유. 바꿔도 되면 nil.
    /// PlayCover는 게임을 켤 때 자기가 들고 있던 설정을 파일에 다시 써서, 켜져 있으면 우리가 바꾼 값이 사라진다.
    static func lockReason(_ bundleID: String) -> String? {
        if !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty {
            return "게임을 끈 뒤에 바꿀 수 있어요"
        }
        if !NSRunningApplication.runningApplications(withBundleIdentifier: "io.playcover.PlayCover").isEmpty {
            return "PlayCover를 끈 뒤에 바꿀 수 있어요"
        }
        return nil
    }

    /// PlayCover의 "자동" 해상도와 같은 계산 (노치가 있는 화면은 16:10으로 맞춘다)
    static var autoSize: (width: Int, height: Int) {
        guard let screen = NSScreen.main else { return (1920, 1080) }
        let width = Int(screen.frame.width), height = Int(screen.frame.height)
        let ratio = Double(height) / Double(width) * 16
        let hasNotch = NSScreen.screens.contains { $0.safeAreaInsets.top != 0 }
        return hasNotch && ratio > 10.3 && ratio < 10.4 ? (width, Int(Double(width) / 16 * 10)) : (width, height)
    }

    /// 처음 바꿀 때만 원래 파일을 백업해 둔다. 그래야 여러 번 바꿔도 "처음 설정"으로 돌아갈 수 있다.
    static func update(_ bundleID: String, _ change: ([String: Any]) -> [String: Any]) throws {
        if let reason = lockReason(bundleID) { throw StoreError.locked(reason) }
        let plist = try readPlist(bundleID)
        if !hasBackup(bundleID) {
            try FileManager.default.createDirectory(at: backupFolder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: settingsURL(bundleID), to: backupURL(bundleID))
        }
        let data = try PropertyListSerialization.data(fromPropertyList: change(plist), format: .xml, options: 0)
        try data.write(to: settingsURL(bundleID), options: .atomic)
    }

    /// 백업해 둔 처음 설정으로 되돌린다. 백업은 남겨 둔다.
    static func restoreBackup(_ bundleID: String) throws {
        if let reason = lockReason(bundleID) { throw StoreError.locked(reason) }
        guard hasBackup(bundleID) else { throw StoreError.noBackup }
        let data = try Data(contentsOf: backupURL(bundleID))
        try data.write(to: settingsURL(bundleID), options: .atomic)
    }
}
