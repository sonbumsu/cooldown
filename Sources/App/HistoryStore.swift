import Foundation

/// 설정별 기록을 ~/Library/Application Support/Cooldown/history.json 에 저장한다.
enum HistoryStore {
    static let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Cooldown/history.json")

    static func load() -> History {
        guard let data = try? Data(contentsOf: url),
              let history = try? JSONDecoder().decode(History.self, from: data) else { return History() }
        return history
    }

    static func save(_ history: History) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(history) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
