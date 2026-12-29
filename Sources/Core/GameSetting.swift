import Foundation

/// 설정 파일에 들어가는 값. 형식(<integer>, <real>, <true/>)이 바뀌면 PlayCover가 못 읽으므로 구분해 둔다.
enum SettingValue: Hashable {
    case int(Int)
    case double(Double)
    case bool(Bool)
    case string(String)

    var plistValue: Any {
        switch self {
        case .int(let v): v
        case .double(let v): v
        case .bool(let v): v
        case .string(let v): v
        }
    }

    /// 파일에서 읽은 값이 이 값과 같은지
    func matches(_ raw: Any?) -> Bool {
        switch self {
        case .int(let v): (raw as? NSNumber)?.intValue == v
        case .double(let v): (raw as? NSNumber).map { abs($0.doubleValue - v) < 0.01 } ?? false
        case .bool(let v): (raw as? NSNumber)?.boolValue == v
        case .string(let v): raw as? String == v
        }
    }
}

/// 메뉴에서 하나씩 바꿀 수 있는 PlayCover 설정.
/// 로그인이나 실행에 영향을 주는 항목(PlayChain, 우회, 디버깅)은 일부러 넣지 않았다.
struct GameSetting {
    struct Choice {
        let title: String
        let value: SettingValue
    }

    let key: String
    let title: String
    /// 비어 있으면 켜고 끄는 항목
    let choices: [Choice]

    var isToggle: Bool { choices.isEmpty }

    /// 고르는 항목 (PlayCover 3.1.0의 선택지와 값)
    static let pickers: [GameSetting] = [
        GameSetting(key: "resolution", title: "해상도", choices: [
            Choice(title: "앱 기본값", value: .int(0)),
            Choice(title: "자동 (디스플레이 기반)", value: .int(1)),
            Choice(title: "1080p", value: .int(2)),
            Choice(title: "1440p", value: .int(3)),
            Choice(title: "4K", value: .int(4)),
        ]),
        GameSetting(key: "aspectRatio", title: "화면 비율", choices: [
            Choice(title: "4:3", value: .int(0)),
            Choice(title: "16:9", value: .int(1)),
            Choice(title: "16:10", value: .int(2)),
        ]),
        GameSetting(key: "customScaler", title: "렌더 배율", choices: [0.5, 0.8, 1, 1.2, 1.5, 2].map {
            Choice(title: Format.number($0), value: .double($0))
        }),
        GameSetting(key: "iosDeviceModel", title: "iOS 기기", choices: [
            Choice(title: "iPad Pro 12.9 1세대 (A9X)", value: .string("iPad6,7")),
            Choice(title: "iPad Pro 12.9 3세대 (A12X)", value: .string("iPad8,6")),
            Choice(title: "iPad Pro 12.9 5세대 (M1)", value: .string("iPad13,8")),
            Choice(title: "iPad Pro 12.9 6세대 (M2)", value: .string("iPad14,5")),
            Choice(title: "iPad Pro 13 7세대 (M4)", value: .string("iPad16,6")),
            Choice(title: "iPhone 13 Pro Max (A15)", value: .string("iPhone14,3")),
            Choice(title: "iPhone 14 Pro Max (A16)", value: .string("iPhone15,3")),
            Choice(title: "iPhone 15 Pro Max (A17 Pro)", value: .string("iPhone16,2")),
        ]),
        GameSetting(key: "sensitivity", title: "마우스 감도", choices: stride(from: 10, through: 100, by: 10).map {
            Choice(title: "\($0)", value: .double(Double($0)))
        }),
    ]

    /// 켜고 끄는 항목
    static let toggles: [GameSetting] = [
        GameSetting(key: "keymapping", title: "키매핑", choices: []),
        GameSetting(key: "noKMOnInput", title: "글자 입력 중에는 키매핑 끄기", choices: []),
        GameSetting(key: "enableScrollWheel", title: "스크롤 휠 사용", choices: []),
        GameSetting(key: "disableTimeout", title: "화면 잠자기 막기", choices: []),
        GameSetting(key: "hideTitleBar", title: "제목 막대 숨기기", choices: []),
        GameSetting(key: "floatingWindow", title: "창을 항상 위에 두기", choices: []),
    ]

    /// 이 설정을 지금 파일에서 바꿀 수 있는지. PlayCover 버전마다 항목이 달라서 파일에 있는 것만 다룬다.
    func isAvailable(in plist: [String: Any]) -> Bool {
        guard plist[key] != nil else { return false }
        // 화면 비율은 1080p·1440p·4K에서만 쓰인다.
        if key == "aspectRatio" {
            return (2...4).contains((plist["resolution"] as? NSNumber)?.intValue ?? -1)
        }
        return true
    }

    /// 메뉴 제목 옆에 보여 줄 현재 값. 목록에 없는 값이면 파일의 값을 그대로 보여 준다.
    func currentTitle(in plist: [String: Any]) -> String {
        let raw = plist[key]
        if let choice = choices.first(where: { $0.value.matches(raw) }) { return choice.title }
        if key == "resolution", let settings = GraphicsSettings(plist: plist) {
            return settings.resolution == 5 ? "\(settings.width)×\(settings.height)" : settings.resolutionName
        }
        if let number = raw as? NSNumber { return Format.number(number.doubleValue) }
        return raw as? String ?? ""
    }
}

/// 설정 하나를 바꾼 파일 내용을 만든다. 나머지 항목은 그대로 둔다.
enum SettingEditor {
    static func set(_ key: String, to value: SettingValue, in plist: [String: Any],
                    autoSize: (width: Int, height: Int)) -> [String: Any] {
        var result = plist
        result[key] = value.plistValue
        // PlayCover처럼 해상도나 비율을 바꾸면 창 크기도 다시 계산한다.
        if key == "resolution" || key == "aspectRatio" {
            let resolution = (result["resolution"] as? NSNumber)?.intValue ?? 1
            let aspect = (result["aspectRatio"] as? NSNumber)?.intValue ?? 1
            if let size = size(resolution: resolution, aspect: aspect, autoSize: autoSize) {
                result["windowWidth"] = size.width
                result["windowHeight"] = size.height
            }
        }
        return result
    }

    static func setCustomSize(width: Int, height: Int, in plist: [String: Any]) -> [String: Any] {
        var result = plist
        result["resolution"] = 5
        result["windowWidth"] = width
        result["windowHeight"] = height
        return result
    }

    /// 직접 입력한 크기를 검사한다. 너무 작거나 크면 nil.
    static func parseSize(width: String, height: String) -> (width: Int, height: Int)? {
        let allowed = 320...7680
        guard let w = Int(width.trimmingCharacters(in: .whitespaces)),
              let h = Int(height.trimmingCharacters(in: .whitespaces)),
              allowed.contains(w), allowed.contains(h) else { return nil }
        return (w, h)
    }

    /// PlayCover의 setResolution과 같은 계산. 사용자화처럼 크기를 정할 수 없으면 nil.
    static func size(resolution: Int, aspect: Int, autoSize: (width: Int, height: Int)) -> (width: Int, height: Int)? {
        let height: Int
        switch resolution {
        case 0: return (1920, 1080)
        case 1: return autoSize
        case 2: height = 1080
        case 3: height = 1440
        case 4: height = 2160
        default: return nil
        }
        let ratio = switch aspect {
        case 0: (width: 4, height: 3)
        case 2: (width: 16, height: 10)
        default: (width: 16, height: 9)
        }
        return (height / ratio.height * ratio.width, height)
    }
}
