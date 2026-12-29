import Foundation

/// 한 가지 설정으로 게임을 돌리는 동안 잰 값의 합계.
struct UsageStats: Codable, Equatable {
    var samples = 0
    var cpuSum = 0.0
    var peakCPU = 0.0
    var memorySum = 0.0
    var seconds = 0.0
    var lastUsed: Date?

    var averageCPU: Double { samples == 0 ? 0 : cpuSum / Double(samples) }
    var averageMemory: Double { samples == 0 ? 0 : memorySum / Double(samples) }

    mutating func add(cpu: Double, memory: UInt64, interval: Double, at date: Date) {
        samples += 1
        cpuSum += cpu
        peakCPU = max(peakCPU, cpu)
        memorySum += Double(memory)
        seconds += interval
        lastUsed = date
    }
}

/// 게임별·설정별 기록. 설정을 바꾸기 전과 후를 비교하는 데 쓴다.
struct History: Codable, Equatable {
    struct Entry: Codable, Equatable {
        var settings: GraphicsSettings
        var stats: UsageStats
    }

    /// 번들 ID → 설정별 기록
    var games: [String: [Entry]] = [:]

    /// 비교할 때 쓰는 최소 측정 시간. 너무 짧게 잰 값은 로딩 화면 같은 순간에 치우친다.
    static let minimumSeconds = 60.0

    mutating func record(bundleID: String, settings: GraphicsSettings,
                         cpu: Double, memory: UInt64, interval: Double, at date: Date) {
        var list = games[bundleID] ?? []
        if let i = list.firstIndex(where: { $0.settings == settings }) {
            list[i].stats.add(cpu: cpu, memory: memory, interval: interval, at: date)
        } else {
            var stats = UsageStats()
            stats.add(cpu: cpu, memory: memory, interval: interval, at: date)
            list.append(Entry(settings: settings, stats: stats))
        }
        games[bundleID] = list
    }

    /// 최근에 쓴 설정부터
    func entries(for bundleID: String) -> [Entry] {
        (games[bundleID] ?? []).sorted {
            ($0.stats.lastUsed ?? .distantPast) > ($1.stats.lastUsed ?? .distantPast)
        }
    }

    /// 지금 설정을 바로 전에 쓰던 설정과 비교한다. 둘 다 1분 이상 잰 기록이 있어야 한다.
    /// change는 비율 (-0.3이면 CPU를 30% 덜 씀).
    func comparison(bundleID: String, current: GraphicsSettings) -> (previous: Entry, change: Double)? {
        let list = entries(for: bundleID).filter { $0.stats.seconds >= Self.minimumSeconds }
        guard let now = list.first(where: { $0.settings == current }),
              let previous = list.first(where: { $0.settings != current }),
              previous.stats.averageCPU > 0 else { return nil }
        let change = (now.stats.averageCPU - previous.stats.averageCPU) / previous.stats.averageCPU
        return (previous, change)
    }

    mutating func clear(bundleID: String) {
        games[bundleID] = nil
    }
}
