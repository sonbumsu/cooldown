import Foundation

/// 한 번에 바꾸는 그래픽 설정 묶음. iOS 기기 모델은 게임마다 맞는 값이 달라서 건드리지 않는다.
struct Preset: Equatable {
    let id: String
    let name: String
    let resolution: Int
    let width: Int
    let height: Int
    let scaler: Double

    static let cool = Preset(id: "cool", name: "시원하게", resolution: 2, width: 1920, height: 1080, scaler: 1)
    static let balanced = Preset(id: "balanced", name: "균형", resolution: 3, width: 2560, height: 1440, scaler: 1)
    static let sharp = Preset(id: "sharp", name: "선명하게", resolution: 3, width: 2560, height: 1440, scaler: 1.5)

    static let all = [cool, balanced, sharp]

    static func find(_ id: String) -> Preset? { all.first { $0.id == id } }

    /// 메뉴에 보여 줄 설명. 예: "1440p · 배율 1.5"
    var detail: String {
        GraphicsSettings(resolution: resolution, width: width, height: height, scaler: scaler, deviceModel: "").summary
    }

    /// 설정 파일 내용에 이 프리셋을 적용한 결과. 다른 항목(키매핑 등)은 그대로 둔다.
    func applied(to plist: [String: Any]) -> [String: Any] {
        var result = plist
        result["resolution"] = resolution
        result["windowWidth"] = width
        result["windowHeight"] = height
        // 프리셋 크기는 16:9라서, 비율 항목이 있으면 맞춰 준다.
        if result["aspectRatio"] != nil { result["aspectRatio"] = 1 }
        result["customScaler"] = scaler // Double이라 파일에 <real>로 저장된다 (PlayCover가 읽는 형식)
        return result
    }

    func matches(_ settings: GraphicsSettings) -> Bool {
        settings.resolution == resolution && settings.width == width && settings.height == height
            && abs(settings.scaler - scaler) < 0.01
    }
}
