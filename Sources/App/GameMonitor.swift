import AppKit

struct RunningGame {
    let pid: pid_t
    let bundleID: String
    let name: String
    /// 게임을 켤 때의 그래픽 설정 (게임 중에는 바뀌지 않는다)
    let settings: GraphicsSettings?
}

struct Reading {
    let cpu: Double
    let memory: UInt64
}

/// 실행 중인 PlayCover 게임을 찾아서 CPU·메모리를 잰다.
final class GameMonitor {
    private(set) var game: RunningGame?
    private(set) var reading: Reading?
    private var previous: ProcessSnapshot?

    /// 주기적으로 부른다. 게임이 바뀌거나 꺼지면 이전 값을 버린다.
    func tick() {
        let found = Self.findRunningGame()
        if found?.pid != game?.pid {
            game = found
            previous = nil
            reading = nil
        }
        guard let game, let now = ProcessReader.snapshot(pid: game.pid) else {
            reading = nil
            return
        }
        if let previous, now.cpuNanoseconds >= previous.cpuNanoseconds, now.uptime > previous.uptime {
            reading = Reading(
                cpu: CPUMath.percent(cpuDelta: now.cpuNanoseconds - previous.cpuNanoseconds,
                                     wallDelta: now.uptime - previous.uptime),
                memory: now.footprint
            )
        }
        previous = now
    }

    private static func findRunningGame() -> RunningGame? {
        for app in NSWorkspace.shared.runningApplications {
            guard let url = app.bundleURL ?? app.executableURL, PlayCoverStore.isGame(url) else { continue }
            let id = app.bundleIdentifier ?? url.deletingPathExtension().lastPathComponent
            return RunningGame(pid: app.processIdentifier, bundleID: id,
                               name: app.localizedName ?? id,
                               settings: PlayCoverStore.settings(for: id))
        }
        return nil
    }
}
