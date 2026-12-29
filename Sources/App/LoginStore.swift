import Foundation

/// "로그인 유지"를 켜고 끈다. 바꾸기 전에 로그인 정보 파일을 백업한다.
enum LoginStore {
    enum Failure: LocalizedError {
        case noLogin
        case encrypted

        var errorDescription: String? {
            switch self {
            case .noLogin: "저장된 로그인 정보가 없어요. 게임에 한 번 로그인하고 끈 뒤에 다시 켜 주세요."
            case .encrypted: "로그인 정보가 KeyCover로 잠겨 있어요. PlayCover 설정에서 KeyCover를 끄고, 게임에 한 번 로그인한 뒤에 다시 켜 주세요."
            }
        }
    }

    private static var folder: URL { PlayCoverStore.root.appendingPathComponent("PlayChain") }
    private static func database(_ bundleID: String) -> URL { folder.appendingPathComponent("\(bundleID).db") }
    private static func encrypted(_ bundleID: String) -> URL { folder.appendingPathComponent("\(bundleID).keyCover") }

    static func isEnabled(_ bundleID: String) -> Bool { LoginDatabase.isEnabled(at: database(bundleID)) }

    /// PlayCover의 KeyCover가 켜져 있으면, PlayCover에서 게임을 켜고 끌 때 로그인 파일을 잠그고 옮긴다.
    static var isKeyCoverOn: Bool {
        let value = CFPreferencesCopyAppValue("keyCoverEnabled" as CFString, "io.playcover.PlayCover" as CFString) as? String
        return value != nil && value != "disabled"
    }

    static func enable(_ bundleID: String) throws {
        if let reason = PlayCoverStore.lockReason(bundleID) { throw StoreError.locked(reason) }
        let files = FileManager.default
        let db = database(bundleID), old = encrypted(bundleID)
        let hasEncrypted = files.fileExists(atPath: old.path)
        guard files.fileExists(atPath: db.path) else { throw hasEncrypted ? Failure.encrypted : Failure.noLogin }
        // 잠긴 파일이 더 새것이면 그쪽이 진짜 최신 로그인 정보라 함부로 치우지 않는다.
        if hasEncrypted, try modified(old) >= modified(db) { throw Failure.encrypted }

        let backup = try makeBackupFolder(bundleID)
        try copyPrivately(db, to: backup)
        try LoginDatabase.enable(at: db)
        // 옛 잠긴 파일이 남아 있으면 PlayCover가 다음에 켤 때 최신 로그인 정보를 덮어쓴다.
        if hasEncrypted {
            try copyPrivately(old, to: backup)
            try files.removeItem(at: old)
        }
    }

    static func disable(_ bundleID: String) throws {
        if let reason = PlayCoverStore.lockReason(bundleID) { throw StoreError.locked(reason) }
        try LoginDatabase.disable(at: database(bundleID))
    }

    private static func modified(_ url: URL) throws -> Date {
        try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date ?? .distantPast
    }

    /// 로그인 정보라서 나만 읽을 수 있게 만든다.
    private static func makeBackupFolder(_ bundleID: String) throws -> URL {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let url = PlayCoverStore.backupFolder.appendingPathComponent("Login/\(bundleID)/\(format.string(from: Date()))")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        return url
    }

    private static func copyPrivately(_ source: URL, to folder: URL) throws {
        let target = folder.appendingPathComponent(source.lastPathComponent)
        try FileManager.default.copyItem(at: source, to: target)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
    }
}
