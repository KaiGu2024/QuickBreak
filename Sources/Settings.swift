import AppKit

// MARK: - Start at login

/// True when the app runs from the disk image or from macOS's temporary quarantine copy.
func runningFromTemporaryPlace() -> Bool {
    let p = Bundle.main.bundlePath
    return p.hasPrefix("/Volumes/") || p.contains("/AppTranslocation/")
}

/// Start at login through a LaunchAgent, which also restarts the app after a crash.
enum LoginItem {
    private static let label = Bundle.main.bundleIdentifier ?? "quickbreak"
    private static let url = home.appendingPathComponent("Library/LaunchAgents/\(label).plist")
    private static var program: String { return Bundle.main.executablePath ?? "" }

    static var enabled: Bool { return FileManager.default.fileExists(atPath: url.path) }

    static func set(_ on: Bool) throws {
        if !on {
            if enabled { try FileManager.default.removeItem(at: url) }
            return
        }
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [program],
            "RunAtLoad": true,
            "KeepAlive": ["SuccessfulExit": false],   // stays off after Quit
            "ProcessType": "Interactive",
        ]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: url, options: .atomic)
    }

    /// Points the login item at the app's current place, in case it was moved.
    static func refreshPath() {
        if ProcessInfo.processInfo.environment["QUICKBREAK_HOME"] != nil { return }   // a test run
        guard let d = NSDictionary(contentsOf: url), let args = d["ProgramArguments"] as? [String] else { return }
        if args.first != program { try? set(true) }
    }
}

// MARK: - Windows

/// A menu-bar app has no File menu, so Cmd-W is handled here.
final class ClosableWindow: NSWindow {
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if e.modifierFlags.contains(.command) && e.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: e)
    }
}

// MARK: - Language question

/// Asked once, before anything else is shown.
func askLanguage() {
    let a = NSAlert()
    a.messageText = "选择语言 / Choose your language"
    a.informativeText = "以后可以在设置里更改。\nYou can change this later in Settings."
    let order = Config.firstLanguage == "en" ? ["en", "zh"] : ["zh", "en"]
    for code in order { a.addButton(withTitle: code == "en" ? "English" : "中文") }
    NSApp.activate(ignoringOtherApps: true)
    Config.firstLanguage = a.runModal() == .alertFirstButtonReturn ? order[0] : order[1]
    english = Config.firstLanguage == "en"
}

// MARK: - Settings window

/// The common settings; the rest are in config.json. Also serves as the welcome screen on first run.
final class SettingsWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var cfg = Config()
    private var onSave: (() -> Void)?

    private let language = NSPopUpButton()
    private let weight = NSTextField(), stretch = NSTextField(), water = NSTextField(), target = NSTextField()
    private let login = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let track = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let sites = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let problem = NSTextField(labelWithString: "")

    override init() {
        super.init()
        language.addItems(withTitles: ["中文", "English"])
        language.target = self
        language.action = #selector(languageChanged)
        for f in [weight, stretch, water, target] {
            f.alignment = .right
            f.widthAnchor.constraint(equalToConstant: 64).isActive = true
        }
        track.target = self
        track.action = #selector(trackChanged)
        problem.textColor = .systemRed
    }

    func open(_ cfg: Config, onSave: @escaping () -> Void) {
        if let w = window {   // already open: keep what was typed
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
            return
        }
        self.cfg = cfg
        self.onSave = onSave
        language.selectItem(at: cfg.language == "en" ? 1 : 0)
        weight.stringValue = text(cfg.weightKg)
        stretch.stringValue = text(cfg.stretchIntervalMin)
        water.stringValue = text(cfg.waterIntervalMin)
        target.stringValue = text(cfg.dailyTargetHours)
        let firstRun = !FileManager.default.fileExists(atPath: configURL.path)
        login.state = firstRun || LoginItem.enabled ? .on : .off
        track.state = cfg.trackActivity ? .on : .off
        sites.state = cfg.trackSites ? .on : .off
        trackChanged()

        let w = ClosableWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.delegate = self
        window = w
        fill(w)
        w.center()
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    private func text(_ v: Double) -> String { return v == v.rounded() ? String(Int(v)) : String(v) }

    /// Lays the window out in the current language.
    private func fill(_ w: NSWindow) {
        func label(_ s: String) -> NSTextField { return NSTextField(labelWithString: s) }
        w.title = L("QuickBreak 设置", "QuickBreak Settings")
        login.title = L("开机时自动启动", "Start at login")
        track.title = L("记录在用哪个软件，生成工作报告", "Record which app is in use, for the work report")
        sites.title = L("同时记录浏览器当前网站的域名（不记完整网址）", "Also record the browser's current site (domain only, never the full address)")
        problem.stringValue = ""

        let intro = NSTextField(wrappingLabelWithString: L(
            "QuickBreak 在菜单栏运行（🧍 图标），定时提醒你起身活动和喝水，并给每天的工作打分。\n\n摄像头只在休息页打开时使用，用来确认你做了动作；画面不保存。所有记录只存在这台电脑上。",
            "QuickBreak lives in the menu bar (the 🧍 icon). It reminds you to move and drink water, and scores each work day.\n\nThe camera is used only while a break screen is open, to check that you did the moves. No images are saved, and all records stay on this Mac."))
        intro.preferredMaxLayoutWidth = 480
        intro.widthAnchor.constraint(equalToConstant: 480).isActive = true

        let rows: [(String, NSTextField, String)] = [
            (L("体重", "Body weight"), weight, L("公斤（用来算喝水目标）", "kg (sets your water goal; 1 kg = 2.2 lb)")),
            (L("每工作多久起身一次", "Take a break every"), stretch, L("分钟", "minutes of work")),
            (L("每工作多久喝一杯水", "Drink a cup of water every"), water, L("分钟", "minutes of work")),
            (L("每日有效工作目标", "Daily goal"), target, L("小时", "hours of effective work")),
        ]
        for r in rows { r.1.setAccessibilityLabel(r.0) }
        let grid = NSGridView(views: rows.map { [label($0.0), $0.1, label($0.2)] })
        grid.rowSpacing = 10
        grid.columnSpacing = 8
        grid.rowAlignment = .firstBaseline
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).width = 64
        grid.setContentHuggingPriority(.required, for: .horizontal)

        let languageRow = NSStackView(views: [label("语言 / Language"), language])
        let save = NSButton(title: L("保存", "Save"), target: self, action: #selector(saveClicked))
        save.keyEquivalent = "\r"

        let stack = NSStackView(views: [languageRow, intro, grid, login, track, sites, problem, save])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.setCustomSpacing(20, after: intro)
        stack.setCustomSpacing(20, after: grid)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
        ])
        w.contentView = content
        w.setContentSize(content.fittingSize)
    }

    /// Shows the new language at once; it is kept only on save.
    @objc private func languageChanged() {
        english = language.indexOfSelectedItem == 1
        if let w = window { fill(w) }
    }

    @objc private func trackChanged() { sites.isEnabled = track.state == .on }

    @objc private func saveClicked() {
        func read(_ f: NSTextField, _ name: String, _ range: ClosedRange<Double>) -> Double? {
            if let v = Double(f.stringValue.trimmingCharacters(in: .whitespaces)), range.contains(v) { return v }
            problem.stringValue = L("\(name)要填 \(Int(range.lowerBound)) 到 \(Int(range.upperBound)) 之间的数字",
                                    "\(name) must be a number from \(Int(range.lowerBound)) to \(Int(range.upperBound))")
            window?.makeFirstResponder(f)
            return nil
        }
        guard let kg = read(weight, L("体重", "Body weight"), 30...250),
              let st = read(stretch, L("起身间隔", "Break interval"), 10...240),
              let wa = read(water, L("喝水间隔", "Water interval"), 10...240),
              let ta = read(target, L("每日目标", "Daily goal"), 1...16) else { return }
        let firstRun = !FileManager.default.fileExists(atPath: configURL.path)
        if firstRun || kg != cfg.weightKg { cfg.dailyWaterTargetML = Config.waterTarget(weightKg: kg) }
        cfg.language = language.indexOfSelectedItem == 1 ? "en" : "zh"
        cfg.weightKg = kg
        cfg.stretchIntervalMin = st
        cfg.waterIntervalMin = wa
        cfg.dailyTargetHours = ta
        cfg.trackActivity = track.state == .on
        cfg.trackSites = sites.state == .on
        do {
            try cfg.save()
            try LoginItem.set(login.state == .on)
        } catch {
            problem.stringValue = L("没能保存：\(error.localizedDescription)", "Could not save: \(error.localizedDescription)")
            return
        }
        window?.close()
        onSave?()
    }

    func windowWillClose(_ n: Notification) {
        window = nil
        english = cfg.language == "en"   // undo an unsaved language change
    }
}
