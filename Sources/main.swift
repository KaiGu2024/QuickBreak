import AppKit
import AVFoundation

// DeskGuard: stand-up breaks, water reminders and a work-time score, in the menu bar.
// The camera and pose model run only while a break screen is up.

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    var cfg = Config.load()
    let tick = 20.0
    var status: NSStatusItem!
    var tickTimer: Timer?
    var activeSec = 0.0
    var waterSec = 0.0
    var postponeUntil = Date.distantPast
    var dndUntil: Date? = nil          // nil = off; distantFuture = until turned off
    var micPostpones = 0
    var cups = 0
    var breaks = 0
    var today = dayString(Date())
    var breakCtl: BreakController?
    let water = WaterPanel()
    let tracker = ActivityTracker()
    let report = ReportWindow()
    let settings = SettingsWindow()
    var sampleTimer: Timer?

    func applicationDidFinishLaunching(_ n: Notification) {
        let c = countToday()
        cups = c.cups
        breaks = c.breaks
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        refresh()
        tickTimer = Timer.scheduledTimer(withTimeInterval: tick, repeats: true) { [weak self] _ in self?.onTick() }
        tickTimer?.tolerance = 5
        logEvent("app_start")
        sampleTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in self?.sample() }
        sampleTimer?.tolerance = 2
        LoginItem.refreshPath()
        if firstRun { openSettings() } else { askForCamera() }
        let args = CommandLine.arguments
        if args.contains("--break-now") { startBreak() }
        if args.contains("--water-now") { showWater() }
        if args.contains("--report-now") { openReport() }
    }

    /// Asked early, so the prompt never hides behind a break screen.
    func askForCamera() {
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { _ in }
        }
    }

    func sample() {
        if cfg.trackActivity { tracker.sample(sites: cfg.trackSites) }
    }

    /// Opening the app again while it runs shows the settings (the menu-bar item may be hidden by the notch).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    var dndActive: Bool {
        if let u = dndUntil {
            if Date() < u { return true }
            dndUntil = nil
            logEvent("dnd_end")
        }
        return false
    }

    func onTick() {
        let now = Date()
        let d = dayString(now)
        if d != today { today = d; cups = 0; breaks = 0 }
        let paused = dndActive || systemFocusOn()
        let idle = idleSeconds()
        if idle >= cfg.naturalBreakMin * 60 {
            activeSec = 0
        } else if idle < 90 && !paused && breakCtl == nil {
            activeSec += tick
            waterSec += tick
        }
        refresh()
        if paused || breakCtl != nil || idle >= 90 { return }
        if activeSec >= cfg.stretchIntervalMin * 60 && now >= postponeUntil {
            tryBreak()
        } else if waterSec >= cfg.waterIntervalMin * 60 && !water.isShown {
            showWater()
        }
    }

    func tryBreak() {
        if cameraInUse() { postpone("camera"); return }
        if cfg.postponeWhenMicInUse && micInUse() && micPostpones < cfg.maxMicPostpones {
            micPostpones += 1
            postpone("mic")
            return
        }
        micPostpones = 0
        startBreak()
    }

    func postpone(_ why: String) {
        postponeUntil = Date().addingTimeInterval(cfg.postponeMin * 60)
        logEvent("break_postponed", ["reason": why])
    }

    func startBreak() {
        if breakCtl != nil { return }
        water.hide()
        let b = BreakController(cfg: cfg)
        b.onFinish = { [weak self] done in
            guard let self = self else { return }
            logEvent(done ? "break_active" : "break_timeout")
            self.breaks += 1
            self.activeSec = 0
            self.breakCtl = nil
            self.refresh()
            if self.waterSec >= self.cfg.waterIntervalMin * 30 { self.showWater() }
        }
        breakCtl = b
        logEvent("break_start")
        b.begin()
    }

    func showWater() {
        let text = "喝一杯水（\(cfg.cupML) ml）\n今天 \(cups) / \(cfg.cupsTarget) 杯"
        water.show(text: text, snoozeMin: Int(cfg.waterSnoozeMin), onDrink: { [weak self] in self?.drink() },
                   onSnooze: { [weak self] in self?.snoozeWater() })
    }

    func drink() {
        cups += 1
        waterSec = 0
        water.hide()
        logEvent("water_drunk", ["ml": cfg.cupML])
        refresh()
    }

    func snoozeWater() {
        waterSec = max(0, (cfg.waterIntervalMin - cfg.waterSnoozeMin) * 60)
        water.hide()
        logEvent("water_snooze")
    }

    // MARK: menu

    func refresh() {
        let toBreak = max(0, Int((cfg.stretchIntervalMin * 60 - activeSec) / 60))
        let paused = dndActive || systemFocusOn()
        status.button?.title = paused ? "🔕 💧\(cups)/\(cfg.cupsTarget)"
                                      : "🧍\(toBreak)′ 💧\(cups)/\(cfg.cupsTarget)"
        let m = NSMenu()
        let info = NSMenuItem(title: "今天：休息 \(breaks) 次 · 喝水 \(cups)/\(cfg.cupsTarget) 杯", action: nil, keyEquivalent: "")
        info.isEnabled = false
        m.addItem(info)
        if let u = dndUntil, dndActive {
            let t = u == Date.distantFuture ? "免打扰中（直到关闭）" : "免打扰到 " + timeString(u)
            let i = NSMenuItem(title: t, action: nil, keyEquivalent: "")
            i.isEnabled = false
            m.addItem(i)
        } else if systemFocusOn() {
            let i = NSMenuItem(title: "系统专注模式开启中，提醒已暂停", action: nil, keyEquivalent: "")
            i.isEnabled = false
            m.addItem(i)
        }
        m.addItem(.separator())
        add(m, "现在休息一下", #selector(menuBreak))
        add(m, "记录喝了一杯水", #selector(menuDrink))
        m.addItem(.separator())
        if dndActive {
            add(m, "结束免打扰", #selector(dndOff))
        } else {
            add(m, "免打扰 1 小时", #selector(dnd1))
            add(m, "免打扰 2 小时", #selector(dnd2))
            add(m, "免打扰，直到我关闭", #selector(dndForever))
        }
        m.addItem(.separator())
        add(m, "工作报告与历史", #selector(openReport))
        add(m, "设置…", #selector(openSettings))
        add(m, "重新载入设置文件", #selector(reload))
        add(m, "打开数据文件夹", #selector(openFolder))
        add(m, "退出", #selector(quit))
        status.menu = m
    }

    func add(_ m: NSMenu, _ title: String, _ sel: Selector) {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        i.target = self
        m.addItem(i)
    }

    func timeString(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: d)
    }

    func setDND(_ until: Date) {
        dndUntil = until
        water.hide()
        logEvent("dnd_start", ["until": until == Date.distantFuture ? "manual" : timeString(until)])
        refresh()
    }

    @objc func dnd1() { setDND(Date().addingTimeInterval(3600)) }
    @objc func dnd2() { setDND(Date().addingTimeInterval(7200)) }
    @objc func dndForever() { setDND(Date.distantFuture) }
    @objc func dndOff() { dndUntil = nil; logEvent("dnd_end"); refresh() }
    @objc func menuBreak() { startBreak() }
    @objc func menuDrink() { drink() }
    @objc func reload() { cfg = Config.load(); refresh() }
    @objc func openFolder() { NSWorkspace.shared.open(baseDir) }
    @objc func openReport() { report.open(cfg) }
    @objc func openSettings() {
        settings.open(cfg) { [weak self] in
            self?.reload()
            self?.askForCamera()
        }
    }
    @objc func quit() { logEvent("app_quit"); NSApp.terminate(nil) }
}

// `DeskGuard --report-html` prints the report page and exits.
if CommandLine.arguments.contains("--report-html") {
    prepareFiles()
    print((try? Report(Config.load()).page()) ?? "report failed")
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
if runningFromTemporaryPlace() {
    let a = NSAlert()
    a.messageText = "请先把 DeskGuard 拖进「应用程序」文件夹"
    a.informativeText = "直接从安装盘里打开的话，开机自启和权限都会失效。拖过去以后，从「应用程序」里再打开一次。"
    app.activate(ignoringOtherApps: true)
    a.runModal()
    exit(0)
}
let firstRun = !FileManager.default.fileExists(atPath: configURL.path)
prepareFiles()
let delegate = AppDelegate()
app.delegate = delegate
app.run()
