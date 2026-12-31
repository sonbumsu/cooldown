import Foundation
import SQLite3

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

// MARK: - 직접 설정

let auto = (width: 1470, height: 918)

test("설정 하나만 바꾸고 나머지는 그대로 둠") {
    let original = try parse(playCoverXML)
    let changed = SettingEditor.set("keymapping", to: .bool(false), in: original, autoSize: auto)
    check(SettingValue.bool(false).matches(changed["keymapping"]), "키매핑 꺼짐")
    let rest = original.filter { $0.key != "keymapping" } as NSDictionary
    check(rest.isEqual(to: changed.filter { $0.key != "keymapping" }), "다른 항목은 그대로")
}

test("해상도와 비율을 바꾸면 창 크기도 PlayCover처럼 계산") {
    func size(_ r: Int, _ a: Int) -> [Int]? { SettingEditor.size(resolution: r, aspect: a, autoSize: auto).map { [$0.width, $0.height] } }
    check(size(2, 1) == [1920, 1080] && size(3, 1) == [2560, 1440] && size(4, 1) == [3840, 2160], "16:9")
    check(size(2, 0) == [1440, 1080] && size(2, 2) == [1728, 1080], "4:3과 16:10")
    check(size(0, 1) == [1920, 1080] && size(1, 1) == [1470, 918], "앱 기본값과 자동")
    check(size(5, 1) == nil, "사용자화는 계산하지 않음")

    var plist = try parse(playCoverXML)
    plist["aspectRatio"] = 1
    plist = SettingEditor.set("resolution", to: .int(3), in: plist, autoSize: auto)
    plist = SettingEditor.set("aspectRatio", to: .int(2), in: plist, autoSize: auto)
    check(plist["windowWidth"] as? Int == 2304 && plist["windowHeight"] as? Int == 1440, "1440p 16:10")
    let preset = GraphicsSettings(plist: Preset.cool.applied(to: plist))
    check(preset?.width == 1920 && SettingValue.int(1).matches(Preset.cool.applied(to: plist)["aspectRatio"]), "프리셋은 16:9로 되돌림")
}

test("해상도 직접 입력") {
    let custom = SettingEditor.setCustomSize(width: 1600, height: 900, in: try parse(playCoverXML))
    let s = GraphicsSettings(plist: custom)
    check(s?.resolution == 5 && s?.width == 1600 && s?.height == 900, "사용자화로 저장")
    check(GameSetting.pickers[0].currentTitle(in: custom) == "1600×900", "메뉴에 크기 표시")
    check(SettingEditor.parseSize(width: " 1600", height: "900 ")?.width == 1600, "공백은 무시")
    check(SettingEditor.parseSize(width: "", height: "900") == nil && SettingEditor.parseSize(width: "abc", height: "900") == nil, "숫자가 아님")
    check(SettingEditor.parseSize(width: "0", height: "900") == nil && SettingEditor.parseSize(width: "99999", height: "900") == nil, "범위 밖")
}

test("바꾼 값의 저장 형식 유지") {
    var plist = SettingEditor.set("customScaler", to: .double(1), in: try parse(playCoverXML), autoSize: auto)
    plist = SettingEditor.set("resolution", to: .int(2), in: plist, autoSize: auto)
    plist = SettingEditor.set("keymapping", to: .bool(false), in: plist, autoSize: auto)
    let xml = String(decoding: try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0), as: UTF8.self)
    check(xml.contains("<key>customScaler</key>\n\t<real>1</real>"), "배율 <real>")
    check(xml.contains("<key>resolution</key>\n\t<integer>2</integer>"), "해상도 <integer>")
    check(xml.contains("<key>keymapping</key>\n\t<false/>"), "키매핑 <false/>")
}

test("파일에 있는 항목만 보여 줌") {
    var plist = try parse(playCoverXML)
    let hide = GameSetting.toggles.first { $0.key == "hideTitleBar" }!
    let aspect = GameSetting.pickers.first { $0.key == "aspectRatio" }!
    let scaler = GameSetting.pickers.first { $0.key == "customScaler" }!
    check(!hide.isAvailable(in: plist), "옛 버전에는 없는 항목")
    plist["aspectRatio"] = 1
    check(!aspect.isAvailable(in: plist), "자동 해상도에서는 비율 숨김")
    plist["resolution"] = 2
    check(aspect.isAvailable(in: plist), "1080p에서는 비율 보임")
    plist["customScaler"] = 1.7
    check(scaler.currentTitle(in: plist) == "1.7", "목록에 없는 배율도 표시")
}

test("너무 무거운 설정 경고") {
    check(GraphicsSettings(resolution: 4, width: 3840, height: 2160, scaler: 1, deviceModel: "").isTooHeavy, "4K")
    check(!GraphicsSettings(resolution: 3, width: 2560, height: 1440, scaler: 1, deviceModel: "").isTooHeavy, "1440p 배율 1")
}

// MARK: - 로그인 유지

/// PlayTools가 만드는 것과 같은 표에서 SQL을 돌리고 첫 칸들을 돌려준다.
@discardableResult
func sql(_ url: URL, _ query: String) -> [String] {
    var db: OpaquePointer?, statement: OpaquePointer?, rows: [String] = []
    sqlite3_open(url.path, &db)
    defer { sqlite3_close(db) }
    guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK else { return ["오류"] }
    defer { sqlite3_finalize(statement) }
    while sqlite3_step(statement) == SQLITE_ROW { rows.append(sqlite3_column_text(statement, 0).map { String(cString: $0) } ?? "") }
    return rows
}

func withLoginFile(_ body: (URL) throws -> Void) throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("cooldown-\(UUID().uuidString).db")
    defer { try? FileManager.default.removeItem(at: url) }
    sql(url, "CREATE TABLE genp (agrp TEXT, acct TEXT, svce TEXT, v_Data TEXT, PRIMARY KEY (agrp, acct, svce))")
    sql(url, "CREATE TABLE inet (agrp TEXT, acct TEXT, atyp TEXT, path TEXT, port TEXT, ptcl TEXT, sdmn TEXT, srvr TEXT, v_Data TEXT)")
    for i in 1...3 { saveLogin(url, "token\(i)") }
    sql(url, "INSERT INTO genp VALUES (NULL, 'b', 'firebase', 'other')")
    try body(url)
}

func saveLogin(_ url: URL, _ token: String) { sql(url, "INSERT INTO genp VALUES (NULL, 'a', 'firebase', '\(token)')") }
func readLogin(_ url: URL) -> [String] { sql(url, "SELECT v_Data FROM genp WHERE acct = 'a' AND svce = 'firebase'") }

test("로그인 정보는 최신 것만 남기고, 새로 저장하면 옛것을 지움") {
    try withLoginFile { url in
        check(readLogin(url).first == "token1", "정리하기 전에는 옛것이 먼저 읽힘")
        check(!LoginDatabase.isEnabled(at: url), "처음에는 꺼짐")
        check(try LoginDatabase.enable(at: url) == 2, "중복 2개 지움")
        check(LoginDatabase.isEnabled(at: url), "켜짐")
        check(readLogin(url) == ["token3"], "최신 것만 남음")
        saveLogin(url, "token4")
        saveLogin(url, "token5")
        check(readLogin(url) == ["token5"], "새로 저장한 것만 남음")
        check(sql(url, "SELECT v_Data FROM genp WHERE acct = 'b'") == ["other"], "다른 계정은 그대로")
        check(try LoginDatabase.enable(at: url) == 0, "다시 켜도 그대로")
        try LoginDatabase.disable(at: url)
        check(!LoginDatabase.isEnabled(at: url) && readLogin(url) == ["token5"], "꺼도 로그인 정보는 남음")
    }
}

test("로그인 파일이 없거나 형식이 다르면 건드리지 않음") {
    let missing = FileManager.default.temporaryDirectory.appendingPathComponent("cooldown-\(UUID().uuidString).db")
    check((try? LoginDatabase.enable(at: missing)) == nil, "없는 파일은 실패")
    check(!FileManager.default.fileExists(atPath: missing.path), "빈 파일을 만들지 않음")
    try withLoginFile { url in
        sql(url, "DROP TABLE inet")
        check((try? LoginDatabase.enable(at: url)) == nil, "표가 없으면 실패")
        check(readLogin(url).count == 3 && !LoginDatabase.isEnabled(at: url), "실패하면 되돌림")
    }
}

// MARK: - PlayTools 자동 복구

/// 임시 폴더에 가짜 PlayTools를 만든다.
func withPlayTools(_ body: (PlayToolsRepair, (URL, String) throws -> Void) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("cooldown-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let repair = PlayToolsRepair(installed: root.appendingPathComponent("Frameworks/PlayTools.framework"),
                                 store: root.appendingPathComponent("store"))
    func write(_ framework: URL, _ content: String) throws {
        let folder = framework.appendingPathComponent("Versions/A")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(content.utf8).write(to: folder.appendingPathComponent("PlayTools"))
    }
    try write(repair.installed, "original")
    try body(repair, write)
}

test("원본으로 돌아간 PlayTools만 수정본으로 되돌림") {
    try withPlayTools { repair, write in
        let prepared = repair.store.appendingPathComponent("PlayTools.framework")
        check(repair.state() == .notPrepared, "수정본이 없으면 아무것도 안 함")
        try write(prepared, "patched")
        let manifest = PlayToolsRepair.Manifest(original: PlayToolsRepair.hash(repair.installed)!, patched: PlayToolsRepair.hash(prepared)!)
        try JSONEncoder().encode(manifest).write(to: repair.store.appendingPathComponent("manifest.json"))

        check(repair.state() == .original, "원본")
        let before = repair.fingerprint
        try repair.repair()
        check(repair.state() == .patched, "수정본으로 바뀜")
        check(repair.fingerprint != before, "바뀐 걸 알아챔")
        let left = try FileManager.default.contentsOfDirectory(atPath: repair.installed.deletingLastPathComponent().path)
        check(left == ["PlayTools.framework"], "임시 파일이 남지 않음: \(left)")

        try write(repair.installed, "PlayCover 새 버전")
        check(repair.state() == .unknown && (try? repair.repair()) == nil, "처음 보는 버전은 바꾸지 않음")
        try write(repair.installed, "original")
        try write(prepared, "손상")
        check((try? repair.repair()) == nil && repair.state() == .original, "손상된 수정본은 설치하지 않음")
    }
}

test("게임이나 막 켜진 PlayCover를 피해서 되돌림") {
    func can(_ game: Bool, _ running: Bool, _ launched: Date?) -> Bool {
        PlayToolsRepair.canRepair(gameRunning: game, playCoverLaunched: launched, playCoverRunning: running, now: t1)
    }
    let t1 = Date(timeIntervalSince1970: 1_800_000_000)
    check(can(false, false, nil), "둘 다 꺼짐")
    check(!can(true, false, nil), "게임 중")
    check(!can(false, true, t1 - 3) && can(false, true, t1 - 10), "PlayCover를 켜고 10초 기다림")
    check(!can(false, true, nil), "언제 켰는지 모르면 기다림")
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

// MARK: - 게임 업데이트

test("게임 버전 비교") {
    check(GameVersion.isNewer("1.122.1", than: "1.122.0"), "뒷자리")
    check(GameVersion.isNewer("1.10", than: "1.9"), "글자가 아니라 숫자로 비교")
    check(!GameVersion.isNewer("1.2.0", than: "1.2") && !GameVersion.isNewer("1.2", than: "1.2.0"), "1.2와 1.2.0은 같음")
    check(!GameVersion.isNewer("1.121.9", than: "1.122.0"), "옛 버전")
}

test("App Store 조회") {
    let data = Data(#"{"resultCount":1,"results":[{"version":"1.122.1","trackName":"Limbus Company"}]}"#.utf8)
    check(AppStoreLookup.version(from: data) == "1.122.1", "버전 읽기")
    check(AppStoreLookup.version(from: Data(#"{"resultCount":0,"results":[]}"#.utf8)) == nil, "스토어에 없는 게임")
    check(AppStoreLookup.newest(["1.122.0", "1.122.1"]) == "1.122.1", "더 새로운 쪽")
    check(AppStoreLookup.newest([]) == nil, "조회 실패")
    check(AppStoreLookup.url(bundleID: "a.b", country: "kr", at: Date(timeIntervalSince1970: 7)).absoluteString
          == "https://itunes.apple.com/lookup?bundleId=a.b&country=kr&t=7", "주소")
}

test("IPA에서 게임과 버전 읽고 가장 새로운 것 고르기") {
    let files = FileManager.default
    let folder = files.temporaryDirectory.appendingPathComponent("cooldown-ipa-\(UUID().uuidString)")
    defer { try? files.removeItem(at: folder) }

    func makeIPA(_ name: String, id: String, version: String) throws {
        let work = folder.appendingPathComponent("work-\(name)")
        let app = work.appendingPathComponent("Payload/My [Game].app")
        // 앱 안의 확장에도 Info.plist가 있다. 이걸 게임으로 읽으면 안 된다.
        let plugin = app.appendingPathComponent("Aaa.appex")
        try files.createDirectory(at: plugin, withIntermediateDirectories: true)
        for (target, bundleID) in [(app, id), (plugin, id + ".plugin")] {
            let info = ["CFBundleIdentifier": bundleID, "CFBundleShortVersionString": version]
            try PropertyListSerialization.data(fromPropertyList: info, format: .binary, options: 0)
                .write(to: target.appendingPathComponent("Info.plist"))
        }
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.arguments = ["-qr", folder.appendingPathComponent("\(name).ipa").path, "Payload"]
        zip.currentDirectoryURL = work
        try zip.run()
        zip.waitUntilExit()
    }
    try makeIPA("old", id: "com.game", version: "1.9")
    try makeIPA("new", id: "com.game", version: "1.10")
    try makeIPA("other", id: "com.other", version: "9.0")

    let new = folder.appendingPathComponent("new.ipa")
    let ipa = IPAFile(url: new)
    check(ipa?.bundleID == "com.game" && ipa?.version == "1.10", "\(String(describing: ipa))")

    let partial = folder.appendingPathComponent("partial.ipa")
    let whole = try Data(contentsOf: new)
    try whole.prefix(whole.count / 2).write(to: partial)
    check(IPAFile(url: partial) == nil, "덜 받은 파일")

    var finder = IPAFinder(folder: folder)
    check(try finder.newest(bundleID: "com.game", after: "1.8")?.version == "1.10", "가장 새로운 것")
    check(try finder.newest(bundleID: "com.game", after: "1.10") == nil, "이미 최신")
    try files.removeItem(at: new)
    try whole.write(to: partial)
    check(try finder.newest(bundleID: "com.game", after: "1.9")?.url.lastPathComponent == "partial.ipa", "마저 받으면 찾음")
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
