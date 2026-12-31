import AppKit
import ServiceManagement
import UniformTypeIdentifiers
import UserNotifications

/// 메뉴 항목에 붙여 두는 "어느 게임의 어떤 설정을 무엇으로"
private final class SettingChange: NSObject {
    let bundleID: String
    let key: String
    let value: SettingValue

    init(bundleID: String, key: String, value: SettingValue) {
        self.bundleID = bundleID
        self.key = key
        self.value = value
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let monitor = GameMonitor()
    private let playTools = PlayToolsKeeper()
    private let updater = GameUpdater()
    private var history = HistoryStore.load()
    private var heatAlert = HeatAlertPolicy()
    private var timer: Timer?
    private var unsavedSamples = 0
    /// 켤 때 조용히 확인해서 찾은 새 버전 (있으면 메뉴 맨 위에 보여 준다)
    private var availableRelease: ReleaseInfo?

    /// 재는 간격. 짧을수록 정확하지만 쿨다운 자신도 CPU를 쓴다.
    private let interval: TimeInterval = 2

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.imagePosition = .imageLeading
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }

        // 등대: 실행 기록·크래시 수집을 시작하고, 새 버전이 있는지 조용히 확인한다.
        Updates.start()
        Task { @MainActor [weak self] in
            self?.availableRelease = try? await Lighthouse.checkForUpdate()
        }

        updater.notify = { [weak self] in self?.notify($0, $1) }
        tick()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.5 // 정확한 시각이 필요 없으니 시스템이 묶어서 깨우게 한다
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func applicationWillTerminate(_ notification: Notification) {
        HistoryStore.save(history)
    }

    // MARK: - 측정

    private func tick() {
        let wasRunning = monitor.game != nil
        monitor.tick()
        updater.tick(gameRunning: monitor.game != nil)
        // PlayCover가 설치하는 동안에는 PlayTools를 바꾸지 않는다.
        playTools.tick(gameRunning: monitor.game != nil || updater.isInstalling)

        if let game = monitor.game, let reading = monitor.reading, let settings = game.settings {
            history.record(bundleID: game.bundleID, settings: settings,
                           cpu: reading.cpu, memory: reading.memory, interval: interval, at: Date())
            unsavedSamples += 1
            if unsavedSamples >= 15 { saveHistory() } // 30초마다
        }
        if wasRunning && monitor.game == nil { saveHistory() }

        let thermal = ProcessInfo.processInfo.thermalState
        if heatAlert.shouldAlert(state: thermal, gameRunning: monitor.game != nil, now: Date()),
           let game = monitor.game {
            notifyHot(game.name)
        }
        updateButton(thermal: thermal)
    }

    private func saveHistory() {
        HistoryStore.save(history)
        unsavedSamples = 0
    }

    private func updateButton(thermal: ProcessInfo.ThermalState) {
        guard let button = statusItem.button else { return }
        let symbol = switch thermal {
        case .nominal: "thermometer.low"
        case .fair: "thermometer.medium"
        default: "thermometer.high"
        }
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "발열 \(Format.thermal(thermal))")
        if let reading = monitor.reading {
            button.title = " " + Format.percent(reading.cpu)
        } else {
            button.title = ""
        }
    }

    private func notifyHot(_ gameName: String) {
        notify("\(gameName) 때문에 맥이 뜨거워요",
               "게임 안에서 프레임을 30으로 낮추거나, 게임을 끄고 쿨다운 메뉴에서 '시원하게' 프리셋을 써 보세요.")
    }

    private func notify(_ title: String, _ body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: - 메뉴

    // 메뉴를 열 때마다 최신 상태로 다시 그린다.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if let release = availableRelease {
            let item = NSMenuItem(title: "⬆️ 새 버전 \(release.version) 내려받기…", action: #selector(showAvailableRelease), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
            menu.addItem(.separator())
        }

        if let game = monitor.game {
            menu.addItem(info("\(game.name) 실행 중", bold: true))
            if let reading = monitor.reading {
                menu.addItem(info("CPU \(Format.percent(reading.cpu)) · 메모리 \(Format.memory(Double(reading.memory)))"))
            } else {
                menu.addItem(info("재는 중…"))
            }
            if let settings = game.settings {
                menu.addItem(info("설정: \(settings.summary)"))
                if let (previous, change) = history.comparison(bundleID: game.bundleID, current: settings) {
                    menu.addItem(info("전 설정(\(previous.settings.summary))보다 CPU \(Format.change(change))"))
                }
            }
        } else {
            menu.addItem(info("실행 중인 PlayCover 게임 없음", bold: true))
        }

        let process = ProcessInfo.processInfo
        menu.addItem(info("발열: \(Format.thermal(process.thermalState)) · 저전력 모드: \(process.isLowPowerModeEnabled ? "켜짐" : "꺼짐")"))

        menu.addItem(.separator())
        let games = PlayCoverStore.installedGames()
        if games.isEmpty {
            menu.addItem(info("PlayCover로 설치한 게임이 없어요"))
        }
        for game in games {
            let badge = updater.newVersion(of: game).map { "  ⬆️ \($0)" } ?? ""
            let item = NSMenuItem(title: game.name + badge, action: nil, keyEquivalent: "")
            item.submenu = gameMenu(game)
            menu.addItem(item)
        }

        menu.addItem(.separator())
        addPlayToolsItems(to: menu)
        let login = NSMenuItem(title: "로그인할 때 열기", action: #selector(toggleLoginItem), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        let update = NSMenuItem(title: "업데이트 확인…", action: #selector(checkForUpdates), keyEquivalent: "")
        update.target = self
        menu.addItem(update)
        let stats = NSMenuItem(title: "익명 사용 통계 보내기", action: #selector(toggleCollection), keyEquivalent: "")
        stats.target = self
        stats.state = Lighthouse.isCollectionEnabled ? .on : .off
        stats.toolTip = "실행 기록과 크래시 정보를 익명으로 보내 쿨다운을 고치는 데 써요. 끄면 쌓인 기록도 지워요."
        menu.addItem(stats)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "쿨다운 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    /// 수정된 PlayTools를 만들어 둔 경우에만 보인다.
    private func addPlayToolsItems(to menu: NSMenu) {
        let state = playTools.currentState()
        guard state != .notPrepared else { return }
        let item = NSMenuItem(title: "PlayTools 자동 복구", action: #selector(togglePlayTools), keyEquivalent: "")
        item.target = self
        item.state = playTools.isOn ? .on : .off
        menu.addItem(item)
        if let failure = playTools.failure {
            menu.addItem(info("⚠️ \(failure)"))
        } else if state == .unknown {
            menu.addItem(info("⚠️ PlayCover가 업데이트돼서 수정본을 새로 만들어야 해요"))
        } else if state == .original {
            menu.addItem(info(playTools.isOn ? "게임이 꺼져 있을 때 되돌려요" : "지금은 원본이라 로그아웃될 수 있어요"))
        }
    }

    private func gameMenu(_ game: InstalledGame) -> NSMenu {
        let menu = NSMenu()
        let lock = PlayCoverStore.lockReason(game.bundleID)
        let plist = try? PlayCoverStore.readPlist(game.bundleID)
        let settings = plist.flatMap(GraphicsSettings.init(plist:))

        addUpdateItems(to: menu, game: game)
        menu.addItem(.separator())
        menu.addItem(info(settings.map { "지금 설정: \($0.summary)" } ?? "설정 파일을 읽을 수 없어요"))
        if settings?.isTooHeavy == true {
            menu.addItem(info("⚠️ 해상도와 배율이 높아서 게임이 꺼질 수 있어요"))
        }
        if let lock { menu.addItem(info("🔒 \(lock)")) }

        menu.addItem(.separator())
        menu.addItem(info("프리셋", bold: true))
        for preset in Preset.all {
            let item = NSMenuItem(title: "\(preset.name)  —  \(preset.detail)",
                                  action: lock != nil ? nil : #selector(applyPreset(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = [game.bundleID, preset.id]
            item.state = settings.map(preset.matches) == true ? .on : .off
            menu.addItem(item)
        }

        if let plist {
            menu.addItem(.separator())
            menu.addItem(info("직접 설정", bold: true))
            addSettings(to: menu, bundleID: game.bundleID, plist: plist, locked: lock != nil)
        }

        menu.addItem(.separator())
        let keepsLogin = LoginStore.isEnabled(game.bundleID)
        let login = NSMenuItem(title: "로그인 유지", action: lock != nil ? nil : #selector(toggleKeepLogin(_:)), keyEquivalent: "")
        login.target = self
        login.representedObject = game.bundleID
        login.state = keepsLogin ? .on : .off
        menu.addItem(login)
        if keepsLogin && LoginStore.isKeyCoverOn {
            menu.addItem(info("⚠️ PlayCover 설정에서 KeyCover를 꺼야 계속 유지돼요"))
        }

        if PlayCoverStore.hasBackup(game.bundleID) {
            menu.addItem(.separator())
            let restore = NSMenuItem(title: "처음 설정으로 되돌리기",
                                     action: lock != nil ? nil : #selector(restoreBackup(_:)), keyEquivalent: "")
            restore.target = self
            restore.representedObject = game.bundleID
            menu.addItem(restore)
        }

        let entries = history.entries(for: game.bundleID)
        menu.addItem(.separator())
        menu.addItem(info("설정별 평균 CPU", bold: true))
        if entries.isEmpty {
            menu.addItem(info("아직 기록이 없어요. 게임을 켜면 쿨다운이 재요."))
        }
        for entry in entries {
            let s = entry.stats
            var line = "\(entry.settings.summary) — 평균 \(Format.percent(s.averageCPU)) · 최고 \(Format.percent(s.peakCPU)) · \(Format.duration(s.seconds))"
            if entry.settings.deviceModel != settings?.deviceModel, !entry.settings.deviceModel.isEmpty {
                line += " · \(entry.settings.deviceModel)"
            }
            menu.addItem(info(line))
        }
        if !entries.isEmpty {
            let clear = NSMenuItem(title: "기록 지우기", action: #selector(clearHistory(_:)), keyEquivalent: "")
            clear.target = self
            clear.representedObject = game.bundleID
            menu.addItem(clear)
        }
        return menu
    }

    /// 게임 버전과 업데이트 진행 상황
    private func addUpdateItems(to menu: NSMenu, game: InstalledGame) {
        switch updater.job {
        case .waiting(let target, let ready) where target.bundleID == game.bundleID:
            menu.addItem(info(ready == nil ? "다운로드 폴더에 새 IPA가 생기면 설치해요" : "게임을 끄면 \(ready!.version)을(를) 설치해요"))
            let cancel = NSMenuItem(title: "업데이트 기다리기 취소", action: #selector(cancelGameUpdate), keyEquivalent: "")
            cancel.target = self
            menu.addItem(cancel)
        case .installing(let installation) where installation.game.bundleID == game.bundleID:
            menu.addItem(info("PlayCover로 \(installation.version) 설치 중…"))
        default:
            let newVersion = updater.newVersion(of: game)
            menu.addItem(info(newVersion.map { "버전 \(game.version) → \($0) 나왔어요" } ?? "버전 \(game.version)"))
            let update = NSMenuItem(title: "게임 업데이트…", action: updater.isInstalling ? nil : #selector(updateGame(_:)), keyEquivalent: "")
            update.target = self
            update.representedObject = game.bundleID
            menu.addItem(update)
        }
    }

    /// PlayCover 설정을 하나씩 바꾸는 항목들. 잠겨 있으면 지금 값만 보여 준다.
    private func addSettings(to menu: NSMenu, bundleID: String, plist: [String: Any], locked: Bool) {
        func changeItem(_ title: String, _ key: String, _ value: SettingValue) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: locked ? nil : #selector(changeSetting(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = SettingChange(bundleID: bundleID, key: key, value: value)
            return item
        }

        for setting in GameSetting.pickers where setting.isAvailable(in: plist) {
            let item = NSMenuItem(title: "\(setting.title): \(setting.currentTitle(in: plist))", action: nil, keyEquivalent: "")
            let choices = NSMenu()
            for choice in setting.choices {
                let option = changeItem(choice.title, setting.key, choice.value)
                option.state = choice.value.matches(plist[setting.key]) ? .on : .off
                choices.addItem(option)
            }
            if setting.key == "resolution" {
                let custom = NSMenuItem(title: "직접 입력…", action: locked ? nil : #selector(enterCustomSize(_:)), keyEquivalent: "")
                custom.target = self
                custom.representedObject = bundleID
                custom.state = SettingValue.int(5).matches(plist[setting.key]) ? .on : .off
                choices.addItem(custom)
            }
            item.submenu = choices
            menu.addItem(item)
        }
        for setting in GameSetting.toggles where setting.isAvailable(in: plist) {
            let isOn = SettingValue.bool(true).matches(plist[setting.key])
            let item = changeItem(setting.title, setting.key, .bool(!isOn))
            item.state = isOn ? .on : .off
            menu.addItem(item)
        }
    }

    /// 누를 수 없는 안내 줄
    private func info(_ text: String, bold: Bool = false) -> NSMenuItem {
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        if bold {
            item.attributedTitle = NSAttributedString(string: text, attributes: [.font: NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)])
        }
        item.isEnabled = false
        return item
    }

    // MARK: - 동작

    /// 다운로드 폴더에 새 IPA가 있으면 바로 설치하고, 없으면 기다리거나 파일을 고르게 한다.
    @objc private func updateGame(_ sender: NSMenuItem) {
        guard let bundleID = sender.representedObject as? String,
              let game = PlayCoverStore.installedGames().first(where: { $0.bundleID == bundleID }) else { return }
        let alert = NSAlert()
        NSApp.activate()
        do {
            var canReadDownloads = true
            var found: IPAFile?
            do { found = try updater.downloaded(for: game) } catch { canReadDownloads = false }
            if let ipa = found {
                alert.messageText = "\(game.name)를 \(ipa.version)(으)로 업데이트할까요?"
                alert.informativeText = "지금 버전: \(game.version)\n파일: \(ipa.url.lastPathComponent)\n\nPlayCover로 다시 설치해요. 설정과 키매핑은 그대로예요."
                alert.addButton(withTitle: "설치")
                alert.addButton(withTitle: "다른 파일 고르기…")
                alert.addButton(withTitle: "취소")
                switch alert.runModal() {
                case .alertFirstButtonReturn: try updater.install(ipa, for: game)
                case .alertSecondButtonReturn: try chooseIPA(for: game)
                default: break
                }
                return
            }
            alert.messageText = "\(game.name)의 새 IPA가 필요해요"
            alert.informativeText = """
                지금 버전: \(game.version)\(updater.newVersion(of: game).map { "\n새 버전: \($0)" } ?? "")

                평소 받던 곳에서 새 IPA를 내려받으세요. \(canReadDownloads
                    ? "기다리기를 누르면 다운로드 폴더에 파일이 생기는 대로 PlayCover로 설치해요."
                    : "다운로드 폴더를 읽을 수 없어서 파일을 직접 골라야 해요. 시스템 설정 → 개인정보 보호 및 보안 → 파일 및 폴더에서 허용할 수 있어요.")
                """
            if canReadDownloads { alert.addButton(withTitle: "기다리기") }
            let choose = alert.addButton(withTitle: "파일 고르기…")
            let cancel = alert.addButton(withTitle: "취소")
            // 버튼 수가 달라져도 같은 뜻이 되도록 번호를 정해 둔다.
            choose.tag = NSApplication.ModalResponse.alertSecondButtonReturn.rawValue
            cancel.tag = NSApplication.ModalResponse.alertThirdButtonReturn.rawValue
            switch alert.runModal() {
            case .alertFirstButtonReturn: updater.wait(for: game)
            case .alertSecondButtonReturn: try chooseIPA(for: game)
            default: break
            }
        } catch {
            showError("\(game.name)를 업데이트하지 못했어요", error)
        }
    }

    private func chooseIPA(for game: InstalledGame) throws {
        let panel = NSOpenPanel()
        panel.message = "\(game.name)의 IPA 파일을 골라 주세요"
        panel.directoryURL = GameUpdater.downloads
        panel.allowedContentTypes = UTType(filenameExtension: "ipa").map { [$0] } ?? []
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let ipa = IPAFile(url: url) else { throw StoreError.locked("IPA 파일을 읽을 수 없어요.") }
        guard ipa.bundleID == game.bundleID else {
            throw StoreError.locked("다른 게임의 IPA예요 (\(ipa.bundleID)).")
        }
        if !GameVersion.isNewer(ipa.version, than: game.version) {
            let alert = NSAlert()
            alert.messageText = "새 버전이 아니에요. 그래도 설치할까요?"
            alert.informativeText = "지금 버전: \(game.version)\n고른 파일: \(ipa.version)"
            alert.addButton(withTitle: "취소")
            alert.addButton(withTitle: "설치")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        try updater.install(ipa, for: game)
    }

    @objc private func cancelGameUpdate() {
        updater.cancelWaiting()
    }

    @objc private func applyPreset(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String], pair.count == 2,
              let preset = Preset.find(pair[1]) else { return }
        do {
            try PlayCoverStore.update(pair[0]) { preset.applied(to: $0) }
        } catch {
            showError("프리셋을 적용하지 못했어요", error)
        }
    }

    @objc private func toggleKeepLogin(_ sender: NSMenuItem) {
        guard let bundleID = sender.representedObject as? String else { return }
        do {
            if LoginStore.isEnabled(bundleID) {
                try LoginStore.disable(bundleID)
            } else {
                try LoginStore.enable(bundleID)
            }
        } catch {
            showError("로그인 유지를 바꾸지 못했어요", error)
        }
    }

    @objc private func changeSetting(_ sender: NSMenuItem) {
        guard let change = sender.representedObject as? SettingChange else { return }
        do {
            try PlayCoverStore.update(change.bundleID) {
                SettingEditor.set(change.key, to: change.value, in: $0, autoSize: PlayCoverStore.autoSize)
            }
        } catch {
            showError("설정을 바꾸지 못했어요", error)
        }
    }

    @objc private func enterCustomSize(_ sender: NSMenuItem) {
        guard let bundleID = sender.representedObject as? String else { return }
        let current = PlayCoverStore.settings(for: bundleID)
        let width = NSTextField(string: "\(current?.width ?? 1920)")
        let height = NSTextField(string: "\(current?.height ?? 1080)")
        let row = NSStackView(views: [width, NSTextField(labelWithString: "×"), height])
        row.frame = NSRect(x: 0, y: 0, width: 220, height: 24)
        width.widthAnchor.constraint(equalTo: height.widthAnchor).isActive = true
        width.nextKeyView = height

        let alert = NSAlert()
        alert.messageText = "해상도 직접 입력"
        alert.informativeText = "가로 × 세로 (320~7680)"
        alert.accessoryView = row
        alert.addButton(withTitle: "적용")
        alert.addButton(withTitle: "취소")
        alert.window.initialFirstResponder = width
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        guard let size = SettingEditor.parseSize(width: width.stringValue, height: height.stringValue) else {
            let error = NSAlert()
            error.messageText = "해상도를 바꾸지 못했어요"
            error.informativeText = "가로와 세로에 320부터 7680 사이의 숫자를 넣어 주세요."
            error.runModal()
            return
        }
        do {
            try PlayCoverStore.update(bundleID) {
                SettingEditor.setCustomSize(width: size.width, height: size.height, in: $0)
            }
        } catch {
            showError("해상도를 바꾸지 못했어요", error)
        }
    }

    @objc private func restoreBackup(_ sender: NSMenuItem) {
        guard let bundleID = sender.representedObject as? String else { return }
        do {
            try PlayCoverStore.restoreBackup(bundleID)
        } catch {
            showError("처음 설정으로 되돌리지 못했어요", error)
        }
    }

    @objc private func clearHistory(_ sender: NSMenuItem) {
        guard let bundleID = sender.representedObject as? String else { return }
        history.clear(bundleID: bundleID)
        saveHistory()
    }

    @objc private func toggleCollection() {
        Lighthouse.isCollectionEnabled.toggle()
    }

    @objc private func showAvailableRelease() {
        if let release = availableRelease { Updates.presentNewVersion(release) }
    }

    @objc private func checkForUpdates() {
        Task { @MainActor [weak self] in
            do {
                self?.availableRelease = try await Lighthouse.checkForUpdate()
                if let release = self?.availableRelease {
                    Updates.presentNewVersion(release)
                } else {
                    Updates.presentUpToDate()
                }
            } catch {
                Updates.presentCheckFailed(error)
            }
        }
    }

    @objc private func togglePlayTools() {
        playTools.isOn.toggle()
    }

    @objc private func toggleLoginItem() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            showError("로그인 항목을 바꾸지 못했어요", error)
        }
    }

    private func showError(_ title: String, _ error: Error) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        NSApp.activate()
        alert.runModal()
    }
}
