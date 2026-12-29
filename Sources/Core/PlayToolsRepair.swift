import CryptoKit
import Foundation

/// PlayCover는 켤 때마다 자기 안에 든 PlayTools를 ~/Library/Frameworks에 덮어쓴다.
/// 로그인 버그를 고친 PlayTools(Tools/build-playtools.sh로 만든 것)를 쓰고 있었다면 그때마다 되돌려 놓는다.
struct PlayToolsRepair {
    enum State: Equatable {
        /// 수정본을 만들어 두지 않았다.
        case notPrepared
        /// 수정본이 설치돼 있다.
        case patched
        /// 수정본의 바탕이 된 원본이 설치돼 있다. 되돌려도 된다.
        case original
        /// 처음 보는 버전이다. PlayCover가 업데이트된 것일 수 있어서 건드리지 않는다.
        case unknown
    }

    /// 수정본을 만들 때 적어 둔 실행 파일의 SHA-256
    struct Manifest: Codable {
        let original: String
        let patched: String
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static let frameworkName = "PlayTools.framework"

    /// 설치된 PlayTools (~/Library/Frameworks/PlayTools.framework)
    let installed: URL
    /// 수정본과 manifest.json이 있는 폴더
    let store: URL

    private var prepared: URL { store.appendingPathComponent(Self.frameworkName) }

    private func manifest() -> Manifest? {
        guard let data = try? Data(contentsOf: store.appendingPathComponent("manifest.json")) else { return nil }
        return try? JSONDecoder().decode(Manifest.self, from: data)
    }

    private static func binary(_ framework: URL) -> URL { framework.appendingPathComponent("Versions/A/PlayTools") }

    static func hash(_ framework: URL) -> String? {
        guard let data = try? Data(contentsOf: binary(framework)) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// 파일이 바뀌었는지 싸게 알아보는 값. 2초마다 해시를 계산하지 않으려고 쓴다.
    var fingerprint: String {
        let info = try? FileManager.default.attributesOfItem(atPath: Self.binary(installed).path)
        let date = (info?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return "\(info?[.systemFileNumber] ?? 0)-\(info?[.size] ?? 0)-\(date)"
    }

    func state() -> State {
        guard let manifest = manifest() else { return .notPrepared }
        switch Self.hash(installed) {
        case manifest.patched: return .patched
        case manifest.original: return .original
        default: return .unknown
        }
    }

    /// 원본을 수정본으로 바꾼다. 바꾸는 순간이 한 번의 이름 교환이라, 중간에 멈춰도 반쯤 복사된 파일이 남지 않는다.
    func repair() throws {
        guard state() == .original, let manifest = manifest() else {
            throw Failure(message: "바꿀 수 있는 PlayTools 버전이 아니에요.")
        }
        guard Self.hash(prepared) == manifest.patched else {
            throw Failure(message: "만들어 둔 수정본이 손상됐어요. Tools/build-playtools.sh로 다시 만들어 주세요.")
        }
        let files = FileManager.default
        let staged = installed.deletingLastPathComponent().appendingPathComponent(".PlayTools-cooldown-\(UUID().uuidString)")
        defer { try? files.removeItem(at: staged) }
        try files.copyItem(at: prepared, to: staged)
        guard renamex_np(staged.path, installed.path, UInt32(RENAME_SWAP)) == 0 else {
            throw Failure(message: "PlayTools를 바꾸지 못했어요 (\(String(cString: strerror(errno)))).")
        }
    }

    /// 지금 바꿔도 되는지. 게임이 쓰고 있을 때와, PlayCover가 막 켜져서 아직 복사 중일 때는 기다린다.
    static func canRepair(gameRunning: Bool, playCoverLaunched: Date?, playCoverRunning: Bool, now: Date) -> Bool {
        if gameRunning { return false }
        guard playCoverRunning else { return true }
        guard let launched = playCoverLaunched else { return false }
        return now.timeIntervalSince(launched) >= 10
    }
}
