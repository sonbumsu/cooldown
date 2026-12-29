import Foundation

// Xcode 없이 돌리는 자체 테스트. `./build.sh test`로 실행한다.
// 게임이나 PlayCover 없이 확인할 수 있는 Sources/Core 로직만 다룬다.

var passed = 0, failed = 0

func check(_ condition: Bool, _ message: @autoclosure () -> String, line: Int = #line) {
    if condition { passed += 1 } else { failed += 1; print("  ✗ \(message()) (main.swift:\(line))") }
}

func test(_ name: String, _ body: () throws -> Void) {
    print("• \(name)")
    do { try body() } catch { failed += 1; print("  ✗ 예외: \(error)") }
}

/// PlayCover 3.x가 실제로 저장하는 형식 (림버스 컴퍼니 설정 파일에서 필요한 부분만)
let playCoverXML = """
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>bundleIdentifier</key><string>com.ProjectMoon.LimbusCompany</string>
    <key>customScaler</key><real>2</real>
    <key>iosDeviceModel</key><string>iPad13,8</string>
    <key>keymapping</key><true/>
    <key>resolution</key><integer>1</integer>
    <key>sensitivity</key><integer>50</integer>
    <key>windowHeight</key><integer>1080</integer>
    <key>windowWidth</key><integer>1920</integer>
</dict>
</plist>
"""

func parse(_ xml: String) throws -> [String: Any] {
    try PropertyListSerialization.propertyList(from: Data(xml.utf8), format: nil) as! [String: Any]
}

// MARK: - PlayCover 설정 읽기

test("PlayCover 설정 파일에서 그래픽 설정 읽기") {
    let s = try GraphicsSettings(plist: parse(playCoverXML))
    check(s == GraphicsSettings(resolution: 1, width: 1920, height: 1080, scaler: 2, deviceModel: "iPad13,8"), "\(String(describing: s))")
}

test("소수 배율과 Swift 값으로 만든 설정도 읽기") {
    let s = GraphicsSettings(plist: ["resolution": 3, "windowWidth": 2560, "windowHeight": 1440, "customScaler": 1.5])
    check(s?.scaler == 1.5, "배율 1.5")
    check(s?.deviceModel == "", "기기 모델이 없으면 빈 문자열")
    let intScaler = GraphicsSettings(plist: ["resolution": 2, "windowWidth": 1920, "windowHeight": 1080, "customScaler": 2])
    check(intScaler?.scaler == 2, "정수로 저장된 배율도 읽음")
}

test("해상도 항목이 없으면 nil") {
    check(GraphicsSettings(plist: ["customScaler": 1.0]) == nil, "해상도 없음")
    check(GraphicsSettings(plist: [:]) == nil, "빈 파일")
}

test("메뉴 요약") {
    let fixed = GraphicsSettings(resolution: 3, width: 2560, height: 1440, scaler: 1.5, deviceModel: "")
    check(fixed.summary == "1440p (2560×1440) · 배율 1.5", fixed.summary)
    let auto = GraphicsSettings(resolution: 1, width: 1920, height: 1080, scaler: 2, deviceModel: "")
    check(auto.summary == "자동 · 배율 2", "자동일 때는 창 크기를 보여 주지 않음: \(auto.summary)")
}

// MARK: - 프리셋

test("프리셋은 그래픽 값만 바꾸고 나머지는 그대로 둠") {
    let original = try parse(playCoverXML)
    let applied = Preset.sharp.applied(to: original)
    let s = GraphicsSettings(plist: applied)
    check(s?.resolution == 3 && s?.width == 2560 && s?.height == 1440 && s?.scaler == 1.5, "선명하게 값")
    check(s?.deviceModel == "iPad13,8", "기기 모델은 그대로")
    check(applied["keymapping"] as? Bool == true, "키매핑 그대로")
    check(applied["sensitivity"] as? Int == 50, "감도 그대로")
    check(applied.count == original.count, "항목 수 같음")
}

test("프리셋을 적용한 파일을 PlayCover 형식으로 저장") {
    let applied = Preset.sharp.applied(to: try parse(playCoverXML))
    let data = try PropertyListSerialization.data(fromPropertyList: applied, format: .xml, options: 0)
    let xml = String(decoding: data, as: UTF8.self)
    check(xml.contains("<key>customScaler</key>\n\t<real>1.5</real>"), "배율은 <real>로 저장")
    check(xml.contains("<key>windowWidth</key>\n\t<integer>2560</integer>"), "창 너비는 <integer>로 저장")
    check(try GraphicsSettings(plist: parse(xml)) == GraphicsSettings(plist: applied), "다시 읽어도 같음")
}

test("지금 설정과 맞는 프리셋 찾기") {
    let balanced = GraphicsSettings(resolution: 3, width: 2560, height: 1440, scaler: 1, deviceModel: "iPad8,6")
    check(Preset.all.filter { $0.matches(balanced) } == [.balanced], "균형만 맞음")
    let original = try GraphicsSettings(plist: parse(playCoverXML))!
    check(Preset.all.allSatisfy { !$0.matches(original) }, "처음 설정은 어느 프리셋과도 다름")
    check(Preset.find("cool") == .cool && Preset.find("없음") == nil, "id로 찾기")
}

// MARK: - CPU 계산

test("Apple 실리콘의 마하 틱을 나노초로") {
    // M 시리즈의 timebase는 125/3 (24MHz 틱)
    check(CPUMath.nanoseconds(ticks: 24_000_000, numer: 125, denom: 3) == 1_000_000_000, "24M 틱 = 1초")
    check(CPUMath.nanoseconds(ticks: 12345, numer: 1, denom: 1) == 12345, "Intel은 그대로")
    check(CPUMath.nanoseconds(ticks: 7, numer: 1, denom: 0) == 7, "denom 0이면 그대로")
}

test("CPU 사용률은 활성 상태 보기처럼 코어 하나 = 100%") {
    check(abs(CPUMath.percent(cpuDelta: 2_300_000_000, wallDelta: 1_000_000_000) - 230) < 1e-9, "코어 2.3개 = 230%")
    check(CPUMath.percent(cpuDelta: 500, wallDelta: 1000) == 50, "50%")
    check(CPUMath.percent(cpuDelta: 500, wallDelta: 0) == 0, "시간이 안 지났으면 0")
}

// MARK: - 기록

let limbus = "com.ProjectMoon.LimbusCompany"
let sharp = GraphicsSettings(resolution: 1, width: 1920, height: 1080, scaler: 2, deviceModel: "iPad13,8")
let cool = GraphicsSettings(resolution: 2, width: 1920, height: 1080, scaler: 1, deviceModel: "iPad8,6")
let t0 = Date(timeIntervalSince1970: 1_800_000_000)

test("같은 설정은 한 기록에 모으고 평균·최고를 구함") {
    var h = History()
    h.record(bundleID: limbus, settings: sharp, cpu: 200, memory: 1_000, interval: 2, at: t0)
    h.record(bundleID: limbus, settings: sharp, cpu: 260, memory: 3_000, interval: 2, at: t0 + 2)
    let entries = h.entries(for: limbus)
    check(entries.count == 1, "기록 1개")
    check(entries.first?.stats.averageCPU == 230, "평균 230")
    check(entries.first?.stats.peakCPU == 260, "최고 260")
    check(entries.first?.stats.averageMemory == 2_000, "평균 메모리")
    check(entries.first?.stats.seconds == 4, "4초")
}

test("설정이 다르면 따로 기록하고 최근 것부터") {
    var h = History()
    h.record(bundleID: limbus, settings: sharp, cpu: 230, memory: 0, interval: 2, at: t0)
    h.record(bundleID: limbus, settings: cool, cpu: 120, memory: 0, interval: 2, at: t0 + 100)
    h.record(bundleID: "other", settings: cool, cpu: 50, memory: 0, interval: 2, at: t0)
    check(h.entries(for: limbus).map(\.settings) == [cool, sharp], "최근 것부터")
    check(h.entries(for: "other").count == 1, "게임별로 따로")
    check(h.entries(for: "없음").isEmpty, "기록 없는 게임")
}

test("바꾸기 전 설정과 비교 (둘 다 1분 이상 재야 함)") {
    var h = History()
    for i in 0..<30 { h.record(bundleID: limbus, settings: sharp, cpu: 230, memory: 0, interval: 2, at: t0 + Double(i)) }
    for i in 0..<10 { h.record(bundleID: limbus, settings: cool, cpu: 115, memory: 0, interval: 2, at: t0 + 1000 + Double(i)) }
    check(h.comparison(bundleID: limbus, current: cool) == nil, "새 설정을 20초만 쟀으면 비교 안 함")
    for i in 10..<30 { h.record(bundleID: limbus, settings: cool, cpu: 115, memory: 0, interval: 2, at: t0 + 1000 + Double(i)) }
    let result = h.comparison(bundleID: limbus, current: cool)
    check(result?.previous.settings == sharp, "전 설정 = 처음 설정")
    check(result.map { abs($0.change + 0.5) < 0.0001 } == true, "CPU 50% 줄어듦: \(String(describing: result?.change))")
    check(h.comparison(bundleID: limbus, current: GraphicsSettings(resolution: 4, width: 0, height: 0, scaler: 1, deviceModel: "")) == nil, "기록 없는 설정")
}

test("기록 저장·불러오기와 지우기") {
    var h = History()
    h.record(bundleID: limbus, settings: sharp, cpu: 230, memory: 2_000_000_000, interval: 2, at: t0)
    let back = try JSONDecoder().decode(History.self, from: JSONEncoder().encode(h))
    check(back == h, "JSON 왕복 후 같음")
    h.clear(bundleID: limbus)
    check(h.entries(for: limbus).isEmpty, "지운 뒤 비어 있음")
}

// MARK: - 열 알림

test("게임 중에 뜨거워지는 순간에만 알림") {
    var p = HeatAlertPolicy()
    check(!p.shouldAlert(state: .critical, gameRunning: false, now: t0), "게임이 없으면 알리지 않음")
    check(!p.shouldAlert(state: .fair, gameRunning: true, now: t0), "조금 따뜻함은 알리지 않음")
    check(p.shouldAlert(state: .serious, gameRunning: true, now: t0 + 1), "뜨거워지면 알림")
    check(!p.shouldAlert(state: .critical, gameRunning: true, now: t0 + 3), "계속 뜨거우면 다시 알리지 않음")
}

test("식었다가 다시 뜨거워지면 10분이 지나야 다시 알림") {
    var p = HeatAlertPolicy()
    check(p.shouldAlert(state: .serious, gameRunning: true, now: t0), "처음")
    _ = p.shouldAlert(state: .nominal, gameRunning: true, now: t0 + 60)
    check(!p.shouldAlert(state: .serious, gameRunning: true, now: t0 + 120), "2분 뒤에는 알리지 않음")
    _ = p.shouldAlert(state: .nominal, gameRunning: true, now: t0 + 500)
    check(p.shouldAlert(state: .serious, gameRunning: true, now: t0 + 601), "10분 뒤에는 다시 알림")
}

// MARK: - 글자

test("메뉴에 보여 줄 글자") {
    check(Format.number(1) == "1" && Format.number(1.5) == "1.5", "배율")
    check(Format.percent(229.6) == "230%", "퍼센트 반올림")
    check(Format.memory(2_362_232_012) == "2.2GB", "GB: \(Format.memory(2_362_232_012))")
    check(Format.memory(440 * 1_048_576) == "440MB", "MB")
    check(Format.duration(30) == "1분 미만" && Format.duration(720) == "12분", "분")
    check(Format.duration(3600) == "1시간" && Format.duration(3900) == "1시간 5분", "시간")
    check(Format.change(-0.3) == "30% 줄었어요" && Format.change(0.25) == "25% 늘었어요", "변화")
    check(Format.change(0.001) == "거의 같아요", "아주 작은 변화")
    check(Format.thermal(.serious) == "뜨거움", "발열 단계")
}

print("\n\(passed)개 통과, \(failed)개 실패")
exit(failed == 0 ? 0 : 1)
