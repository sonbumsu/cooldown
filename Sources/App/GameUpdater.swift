import AppKit

/// 게임의 새 버전을 확인하고, 내려받은 IPA를 PlayCover로 다시 설치한다.
/// PlayCover는 같은 게임의 IPA를 열면 앱만 바꾸고 설정·키매핑·로그인 정보는 그대로 둔다.
@MainActor
final class GameUpdater {
    enum Job {
        /// 다운로드 폴더에 새 IPA가 생기기를 기다린다. 찾았는데 게임이 켜져 있으면 ready에 두고 꺼지기를 기다린다.
        case waiting(InstalledGame, ready: IPAFile?)
        case installing(Installation)
    }

    struct Installation {
        let game: InstalledGame
        let version: String
        /// 설치 전 앱 폴더의 번호. PlayCover가 앱을 바꾸면 달라진다.
        let oldFolder: Int?
        let started: Date
        var replaced: Date?
    }

    private static let playCoverID = "io.playcover.PlayCover"
    static let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]

    private(set) var job: Job?
    private var latest: [String: String] = [:]
    private var nextCheck = Date.distantPast
    private var finder = IPAFinder(folder: downloads)
    private var isScanning = false

    /// 제목과 내용을 알림으로 보여 준다.
    var notify: (String, String) -> Void = { _, _ in }

    var isInstalling: Bool {
        if case .installing = job { return true }
        return false
    }

    /// 설치된 것보다 새로운 App Store 버전
    func newVersion(of game: InstalledGame) -> String? {
        guard let version = latest[game.bundleID], GameVersion.isNewer(version, than: game.version) else { return nil }
        return version
    }

    func tick(gameRunning: Bool) {
        if Date() >= nextCheck {
            nextCheck = Date() + 6 * 3600
            Task { await checkVersions() }
        }
        switch job {
        case .waiting(let game, let ready?):
            guard !gameRunning else { return }
            do { try install(ready, for: game) } catch {
                job = nil
                notify("\(game.name)를 업데이트하지 못했어요", error.localizedDescription)
            }
        case .waiting(let game, nil): scan(for: game, gameRunning: gameRunning)
        case .installing(let installation): follow(installation)
        case nil: break
        }
    }

    // MARK: - 새 버전 확인

    /// 내 지역 스토어에 없는 게임도 있어서, 미국 스토어도 함께 보고 더 새로운 쪽을 쓴다.
    private func checkVersions() async {
        let countries = Set([Locale.current.region?.identifier.lowercased() ?? "us", "us"])
        for game in PlayCoverStore.installedGames() {
            var versions: [String] = []
            for country in countries {
                var request = URLRequest(url: AppStoreLookup.url(bundleID: game.bundleID, country: country, at: Date()))
                request.cachePolicy = .reloadIgnoringLocalCacheData
                do {
                    let (data, _) = try await URLSession.shared.data(for: request)
                    if let version = AppStoreLookup.version(from: data) { versions.append(version) }
                } catch {
                    nextCheck = min(nextCheck, Date() + 30 * 60) // 인터넷이 끊겼던 것일 수 있다
                }
            }
            guard let newest = AppStoreLookup.newest(versions) else { continue }
            latest[game.bundleID] = newest
            // 같은 버전은 앱을 다시 켜도 한 번만 알린다.
            let key = "notifiedVersion.\(game.bundleID)"
            if newVersion(of: game) != nil, UserDefaults.standard.string(forKey: key) != newest {
                UserDefaults.standard.set(newest, forKey: key)
                notify("\(game.name) \(newest)이(가) 나왔어요", "쿨다운 메뉴에서 업데이트할 수 있어요.")
            }
        }
    }

    // MARK: - IPA 찾기

    /// 다운로드 폴더에 이미 있는 새 IPA
    func downloaded(for game: InstalledGame) throws -> IPAFile? {
        try finder.newest(bundleID: game.bundleID, after: game.version)
    }

    func wait(for game: InstalledGame) { job = .waiting(game, ready: nil) }

    func cancelWaiting() {
        if case .waiting = job { job = nil }
    }

    private func scan(for game: InstalledGame, gameRunning: Bool) {
        guard !isScanning else { return }
        isScanning = true
        let start = finder
        Task {
            let (finder, found) = await Task.detached {
                var finder = start
                let found = try? finder.newest(bundleID: game.bundleID, after: game.version)
                return (finder, found)
            }.value
            self.finder = finder
            isScanning = false
            // 찾는 사이에 취소했거나 다른 게임으로 바꿨으면 버린다.
            guard let found, case .waiting(let current, nil) = job, current.bundleID == game.bundleID else { return }
            job = .waiting(game, ready: found)
            if gameRunning { notify("\(game.name) \(found.version)을(를) 찾았어요", "게임을 끄면 설치할게요.") }
        }
    }

    // MARK: - 설치

    func install(_ ipa: IPAFile, for game: InstalledGame) throws {
        if !NSRunningApplication.runningApplications(withBundleIdentifier: game.bundleID).isEmpty {
            throw StoreError.locked("게임을 끈 뒤에 업데이트할 수 있어요")
        }
        guard let playCover = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.playCoverID) else {
            throw StoreError.locked("PlayCover를 찾을 수 없어요.")
        }
        job = .installing(Installation(game: game, version: ipa.version, oldFolder: Self.folderNumber(game), started: Date()))
        NSWorkspace.shared.open([ipa.url], withApplicationAt: playCover, configuration: .init()) { _, error in
            guard let error else { return }
            Task { @MainActor in self.fail(game, error.localizedDescription) }
        }
    }

    /// PlayCover는 결과를 알려 주지 않아서, 설치된 앱이 새 버전으로 바뀌었는지 직접 본다.
    private func follow(_ installation: Installation) {
        let game = installation.game
        if let replaced = installation.replaced {
            // 앱을 바꾼 뒤에 서명하므로 조금 기다렸다가 알린다.
            guard Date().timeIntervalSince(replaced) >= 10 else { return }
            job = nil
            notify("\(game.name) \(installation.version) 설치가 끝났어요", "설정과 키매핑은 그대로예요.")
            return
        }
        let folder = Self.folderNumber(game)
        if folder != nil, folder != installation.oldFolder,
           PlayCoverStore.installedGames().first(where: { $0.bundleID == game.bundleID })?.version == installation.version {
            var next = installation
            next.replaced = Date()
            job = .installing(next)
            return
        }
        let elapsed = Date().timeIntervalSince(installation.started)
        let isOpen = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.playCoverID).isEmpty
        if elapsed > 30, !isOpen {
            fail(game, "설치가 끝나기 전에 PlayCover가 꺼졌어요.")
        } else if elapsed > 15 * 60 {
            fail(game, "PlayCover 창에서 오류가 났는지 확인해 주세요. 암호화된 IPA는 설치할 수 없어요.")
        }
    }

    private func fail(_ game: InstalledGame, _ reason: String) {
        job = nil
        notify("\(game.name)를 업데이트하지 못했어요", reason)
    }

    private static func folderNumber(_ game: InstalledGame) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: game.url.path))?[.systemFileNumber] as? Int
    }
}
