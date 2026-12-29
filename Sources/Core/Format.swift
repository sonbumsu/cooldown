import Foundation

/// 메뉴에 보여 줄 글자
enum Format {
    /// 1 → "1", 1.5 → "1.5"
    static func number(_ value: Double) -> String {
        String(format: "%g", value)
    }

    static func percent(_ value: Double) -> String {
        "\(Int(value.rounded()))%"
    }

    static func memory(_ bytes: Double) -> String {
        let gb = bytes / 1_073_741_824
        if gb >= 1 { return String(format: "%.1fGB", gb) }
        return "\(Int((bytes / 1_048_576).rounded()))MB"
    }

    static func duration(_ seconds: Double) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 1 { return "1분 미만" }
        if minutes < 60 { return "\(minutes)분" }
        return minutes % 60 == 0 ? "\(minutes / 60)시간" : "\(minutes / 60)시간 \(minutes % 60)분"
    }

    static func thermal(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: "정상"
        case .fair: "조금 따뜻함"
        case .serious: "뜨거움"
        case .critical: "매우 뜨거움"
        @unknown default: "알 수 없음"
        }
    }

    /// -0.3 → "30% 줄었어요"
    static func change(_ ratio: Double) -> String {
        let percent = Int((abs(ratio) * 100).rounded())
        if percent == 0 { return "거의 같아요" }
        return ratio < 0 ? "\(percent)% 줄었어요" : "\(percent)% 늘었어요"
    }
}
