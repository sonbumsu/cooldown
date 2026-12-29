import Foundation

/// 게임 중에 맥이 뜨거워지면 알릴지 정한다.
/// 뜨거워지는 순간에만 알리고, 식었다가 다시 뜨거워져도 10분 안에는 다시 알리지 않는다.
struct HeatAlertPolicy {
    var cooldown: TimeInterval = 600
    private(set) var lastAlert: Date?
    private var wasHot = false

    mutating func shouldAlert(state: ProcessInfo.ThermalState, gameRunning: Bool, now: Date) -> Bool {
        let hot = gameRunning && state.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        defer { wasHot = hot }
        guard hot, !wasHot else { return false }
        if let last = lastAlert, now.timeIntervalSince(last) < cooldown { return false }
        lastAlert = now
        return true
    }
}
