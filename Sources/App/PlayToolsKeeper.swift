import AppKit

/// 측정할 때마다 PlayTools가 원본으로 돌아갔는지 보고, 그랬으면 수정본으로 되돌린다.
final class PlayToolsKeeper {
    private static let offKey = "playToolsRepairOff"

    private let repair = PlayToolsRepair(
        installed: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Frameworks/\(PlayToolsRepair.frameworkName)"),
        store: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Cooldown/PlayTools")
    )
    private var lastFingerprint: String?
    private var lastState = PlayToolsRepair.State.notPrepared
    private(set) var failure: String?

    var isOn: Bool {
        get { !UserDefaults.standard.bool(forKey: Self.offKey) }
        set { UserDefaults.standard.set(!newValue, forKey: Self.offKey); failure = nil }
    }

    /// 메뉴에 보여 줄 때는 새로 확인한다 (수정본을 방금 만들었을 수도 있다).
    func currentState() -> PlayToolsRepair.State {
        lastState = repair.state()
        lastFingerprint = repair.fingerprint
        return lastState
    }

    func tick(gameRunning: Bool) {
        guard isOn, failure == nil else { return }
        let fingerprint = repair.fingerprint
        if fingerprint != lastFingerprint {
            lastFingerprint = fingerprint
            lastState = repair.state()
        }
        let playCover = NSRunningApplication.runningApplications(withBundleIdentifier: "io.playcover.PlayCover").first
        guard lastState == .original,
              PlayToolsRepair.canRepair(gameRunning: gameRunning, playCoverLaunched: playCover?.launchDate,
                                        playCoverRunning: playCover != nil, now: Date()) else { return }
        do {
            try repair.repair()
            _ = currentState()
        } catch {
            failure = error.localizedDescription // 2초마다 다시 실패하지 않게 멈추고 메뉴에 보여 준다
        }
    }
}
