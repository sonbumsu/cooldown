import Foundation

/// PlayCover가 게임마다 저장하는 설정 중에서 발열과 선명도를 정하는 값.
/// 파일: ~/Library/Containers/io.playcover.PlayCover/App Settings/<번들 ID>.plist
struct GraphicsSettings: Codable, Hashable {
    /// PlayCover의 "해상도" 항목. 0 앱 기본값, 1 자동, 2 1080p, 3 1440p, 4 4K, 5 사용자화, 6 창 크기 조절 (4.0부터)
    var resolution: Int
    var width: Int
    var height: Int
    /// 렌더 배율 (설정 파일의 customScaler). 2면 가로·세로를 2배로 그린다.
    var scaler: Double
    /// PlayCover가 게임에 알려 주는 iOS 기기 (예: iPad8,6)
    var deviceModel: String

    init(resolution: Int, width: Int, height: Int, scaler: Double, deviceModel: String) {
        self.resolution = resolution
        self.width = width
        self.height = height
        self.scaler = scaler
        self.deviceModel = deviceModel
    }

    /// 설정 파일 내용에서 읽는다. 해상도 항목이 없으면 nil.
    init?(plist: [String: Any]) {
        guard let resolution = Self.int(plist["resolution"]),
              let width = Self.int(plist["windowWidth"]),
              let height = Self.int(plist["windowHeight"]) else { return nil }
        self.init(resolution: resolution, width: width, height: height,
                  scaler: Self.double(plist["customScaler"]) ?? 1,
                  deviceModel: plist["iosDeviceModel"] as? String ?? "")
    }

    var resolutionName: String {
        switch resolution {
        case 0: "앱 기본값"
        case 1: "자동"
        case 2: "1080p"
        case 3: "1440p"
        case 4: "4K"
        case 5: "사용자화"
        case 6: "창 크기 조절"
        default: "해상도 \(resolution)"
        }
    }

    /// 메뉴에 보여 줄 한 줄 요약. 예: "1440p (2560×1440) · 배율 1.5"
    var summary: String {
        let size = (2...5).contains(resolution) ? " (\(width)×\(height))" : ""
        return "\(resolutionName)\(size) · 배율 \(Format.number(scaler))"
    }

    /// PlayCover가 "게임이 꺼질 수 있다"고 경고하는 기준과 같다.
    var isTooHeavy: Bool { Double(width * height) * scaler >= 2_621_440 * 2 }

    // 파일에서 읽으면 NSNumber, 테스트에서 직접 만들면 Int나 Double이라 둘 다 받는다.
    private static func int(_ value: Any?) -> Int? {
        if let n = value as? NSNumber { return n.intValue }
        return value as? Int
    }

    private static func double(_ value: Any?) -> Double? {
        if let n = value as? NSNumber { return n.doubleValue }
        if let d = value as? Double { return d }
        return (value as? Int).map(Double.init)
    }
}
