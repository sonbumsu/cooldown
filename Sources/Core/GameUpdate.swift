import Foundation

enum GameVersion {
    /// "1.122.1"이 "1.122.0"보다 새로운지. 숫자끼리 비교해서 1.10이 1.9보다 새롭고, 1.2와 1.2.0은 같다.
    static func isNewer(_ version: String, than other: String) -> Bool {
        let a = parts(version), b = parts(other)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private static func parts(_ version: String) -> [Int] {
        version.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
    }
}

/// App Store에서 게임의 최신 버전을 찾는다 (애플이 공개한 조회 주소).
enum AppStoreLookup {
    /// 애플 서버는 주소별로 답을 하루까지 캐시한다. 새 버전을 바로 알 수 있게 시각을 붙여 매번 다른 주소로 묻는다.
    static func url(bundleID: String, country: String, at now: Date) -> URL {
        var components = URLComponents(string: "https://itunes.apple.com/lookup")!
        components.queryItems = [
            URLQueryItem(name: "bundleId", value: bundleID),
            URLQueryItem(name: "country", value: country),
            URLQueryItem(name: "t", value: "\(Int(now.timeIntervalSince1970))"),
        ]
        return components.url!
    }

    static func version(from data: Data) -> String? {
        struct Response: Decodable {
            struct App: Decodable { let version: String }
            let results: [App]
        }
        return (try? JSONDecoder().decode(Response.self, from: data))?.results.first?.version
    }

    static func newest(_ versions: [String]) -> String? {
        versions.max { GameVersion.isNewer($1, than: $0) }
    }
}

/// 내려받은 IPA 파일. 압축을 풀지 않고 어느 게임의 몇 버전인지만 읽는다.
struct IPAFile: Equatable {
    let url: URL
    let bundleID: String
    let version: String

    /// IPA가 아니거나 아직 다 내려받지 않은 파일이면 nil
    init?(url: URL) {
        guard let list = Self.unzip(["-Z1", url.path]),
              let entry = String(decoding: list, as: UTF8.self).split(separator: "\n").first(where: Self.isAppInfo),
              let data = Self.unzip(["-p", url.path, Self.escaped(String(entry))]),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let bundleID = info["CFBundleIdentifier"] as? String,
              let version = info["CFBundleShortVersionString"] as? String else { return nil }
        self.url = url
        self.bundleID = bundleID
        self.version = version
    }

    /// Payload/게임.app/Info.plist 만. 앱 안에 든 확장이나 프레임워크의 Info.plist는 아니다.
    private static func isAppInfo(_ entry: Substring) -> Bool {
        let path = entry.split(separator: "/")
        return path.count == 3 && path[0] == "Payload" && path[1].hasSuffix(".app") && path[2] == "Info.plist"
    }

    /// unzip은 파일 이름을 와일드카드로 읽어서, 특수 문자를 글자 그대로 찾게 한다.
    private static func escaped(_ name: String) -> String {
        name.map { "\\*?[]".contains($0) ? "\\\($0)" : String($0) }.joined()
    }

    private static func unzip(_ arguments: [String]) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? data : nil
    }
}

/// 폴더에서 게임 IPA를 찾는다. 한 번 읽은 파일은 바뀌기 전까지 다시 읽지 않는다.
struct IPAFinder {
    let folder: URL
    private var seen: [String: IPAFile?] = [:]

    init(folder: URL) { self.folder = folder }

    /// 지금 버전보다 새로운 IPA 중 가장 최신. 폴더를 읽을 수 없으면 오류를 던진다.
    mutating func newest(bundleID: String, after installed: String) throws -> IPAFile? {
        let files = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])
        var current: [String: IPAFile?] = [:]
        for url in files where url.pathExtension == "ipa" {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let key = "\(url.path)|\(values?.fileSize ?? 0)|\(values?.contentModificationDate?.timeIntervalSince1970 ?? 0)"
            current[key] = .some(seen[key] ?? IPAFile(url: url))
        }
        seen = current
        return current.values.compactMap { $0 }
            .filter { $0.bundleID == bundleID && GameVersion.isNewer($0.version, than: installed) }
            .max { GameVersion.isNewer($1.version, than: $0.version) }
    }
}
