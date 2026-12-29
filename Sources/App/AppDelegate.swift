import AppKit
import ServiceManagement
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let monitor = GameMonitor()
    private var history = HistoryStore.load()
    private var heatAlert = HeatAlertPolicy()
    private var timer: Timer?
    private var unsavedSamples = 0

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
        let content = UNMutableNotificationContent()
        content.title = "\(gameName) 때문에 맥이 뜨거워요"
        content.body = "게임 안에서 프레임을 30으로 낮추거나, 게임을 끄고 쿨다운 메뉴에서 '시원하게' 프리셋을 써 보세요."
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: - 메뉴

    // 메뉴를 열 때마다 최신 상태로 다시 그린다.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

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
            let item = NSMenuItem(title: game.name, action: nil, keyEquivalent: "")
            item.submenu = gameMenu(game)
            menu.addItem(item)
        }

        menu.addItem(.separator())
        let login = NSMenuItem(title: "로그인할 때 열기", action: #selector(toggleLoginItem), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(NSMenuItem(title: "쿨다운 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func gameMenu(_ game: InstalledGame) -> NSMenu {
        let menu = NSMenu()
        let running = monitor.game?.bundleID == game.bundleID
        let settings = PlayCoverStore.settings(for: game.bundleID)

        menu.addItem(info(settings.map { "지금 설정: \($0.summary)" } ?? "설정 파일을 읽을 수 없어요"))
        if let model = settings?.deviceModel, !model.isEmpty {
            menu.addItem(info("iOS 기기: \(model)"))
        }

        menu.addItem(.separator())
        menu.addItem(info(running ? "프리셋 (게임을 끈 뒤에 바꿀 수 있어요)" : "프리셋", bold: true))
        for preset in Preset.all {
            let item = NSMenuItem(title: "\(preset.name)  —  \(preset.detail)",
                                  action: running ? nil : #selector(applyPreset(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = [game.bundleID, preset.id]
            item.state = settings.map(preset.matches) == true ? .on : .off
            menu.addItem(item)
        }
        if PlayCoverStore.hasBackup(game.bundleID) {
            let restore = NSMenuItem(title: "처음 설정으로 되돌리기",
                                     action: running ? nil : #selector(restoreBackup(_:)), keyEquivalent: "")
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

    @objc private func applyPreset(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String], pair.count == 2,
              let preset = Preset.find(pair[1]) else { return }
        do {
            try PlayCoverStore.apply(preset, to: pair[0])
        } catch {
            showError("프리셋을 적용하지 못했어요", error)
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
