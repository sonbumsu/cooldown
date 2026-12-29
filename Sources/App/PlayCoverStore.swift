import Foundation

struct InstalledGame {
    let bundleID: String
    let name: String
}

enum StoreError: LocalizedError {
    case unreadable(String)
    case noBackup

    var errorDescription: String? {
        switch self {
        case .unreadable(let id): "\(id)의 PlayCover 설정 파일을 읽을 수 없어요."
        case .noBackup: "되돌릴 백업이 없어요."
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
                return InstalledGame(bundleID: id, name: name)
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

    /// 처음 바꿀 때만 원래 파일을 백업해 둔다. 그래야 여러 번 바꿔도 "처음 설정"으로 돌아갈 수 있다.
    static func apply(_ preset: Preset, to bundleID: String) throws {
        let plist = try readPlist(bundleID)
        if !hasBackup(bundleID) {
            try FileManager.default.createDirectory(at: backupFolder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: settingsURL(bundleID), to: backupURL(bundleID))
        }
        let data = try PropertyListSerialization.data(fromPropertyList: preset.applied(to: plist), format: .xml, options: 0)
        try data.write(to: settingsURL(bundleID), options: .atomic)
    }

    /// 백업해 둔 처음 설정으로 되돌린다. 백업은 남겨 둔다.
    static func restoreBackup(_ bundleID: String) throws {
        guard hasBackup(bundleID) else { throw StoreError.noBackup }
        let data = try Data(contentsOf: backupURL(bundleID))
        try data.write(to: settingsURL(bundleID), options: .atomic)
    }
}
