import AppKit

// MARK: - Start at login

/// True when the app runs from the disk image or from macOS's temporary quarantine copy.
func runningFromTemporaryPlace() -> Bool {
    let p = Bundle.main.bundlePath
    return p.hasPrefix("/Volumes/") || p.contains("/AppTranslocation/")
}

/// Start at login through a LaunchAgent, which also restarts the app after a crash.
enum LoginItem {
    private static let label = Bundle.main.bundleIdentifier ?? "deskguard"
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
            "KeepAlive": ["SuccessfulExit": false],   // stays off after 退出
            "ProcessType": "Interactive",
        ]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: url, options: .atomic)
    }

    /// Points the login item at the app's current place, in case it was moved.
    static func refreshPath() {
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

// MARK: - Settings window

/// The common settings; the rest are in config.json. Also serves as the welcome screen on first run.
final class SettingsWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var cfg = Config()
    private var onSave: (() -> Void)?

    private let weight = NSTextField(), stretch = NSTextField(), water = NSTextField(), target = NSTextField()
    private let login = NSButton(checkboxWithTitle: "开机时自动启动", target: nil, action: nil)
    private let track = NSButton(checkboxWithTitle: "记录在用哪个软件，生成工作报告", target: nil, action: nil)
    private let sites = NSButton(checkboxWithTitle: "同时记录浏览器当前网站的域名（不记完整网址）", target: nil, action: nil)
    private let problem = NSTextField(labelWithString: "")

    func open(_ cfg: Config, onSave: @escaping () -> Void) {
        self.cfg = cfg
        self.onSave = onSave
        if window == nil { build() }
        weight.stringValue = text(cfg.weightKg)
        stretch.stringValue = text(cfg.stretchIntervalMin)
        water.stringValue = text(cfg.waterIntervalMin)
        target.stringValue = text(cfg.dailyTargetHours)
        let firstRun = !FileManager.default.fileExists(atPath: configURL.path)
        login.state = firstRun || LoginItem.enabled ? .on : .off
        track.state = cfg.trackActivity ? .on : .off
        sites.state = cfg.trackSites ? .on : .off
        problem.stringValue = ""
        trackChanged()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func text(_ v: Double) -> String { return v == v.rounded() ? String(Int(v)) : String(v) }

    private func build() {
        func label(_ s: String) -> NSTextField { return NSTextField(labelWithString: s) }
        let intro = NSTextField(wrappingLabelWithString:
            "DeskGuard 在菜单栏运行（🧍 图标），定时提醒你起身活动和喝水，并给每天的工作打分。\n\n"
            + "摄像头只在休息页打开时使用，用来确认你做了动作；画面不保存。所有记录只存在这台电脑上。")
        intro.preferredMaxLayoutWidth = 420
        intro.widthAnchor.constraint(equalToConstant: 420).isActive = true

        let rows: [(String, NSTextField, String)] = [
            ("体重", weight, "公斤（用来算喝水目标）"),
            ("每工作多久起身一次", stretch, "分钟"),
            ("每工作多久喝一杯水", water, "分钟"),
            ("每日有效工作目标", target, "小时"),
        ]
        for r in rows {
            r.1.alignment = .right
            r.1.widthAnchor.constraint(equalToConstant: 64).isActive = true
            r.1.setAccessibilityLabel(r.0)
        }
        let grid = NSGridView(views: rows.map { [label($0.0), $0.1, label($0.2)] })
        grid.rowSpacing = 10
        grid.columnSpacing = 8
        grid.rowAlignment = .firstBaseline
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).width = 64
        grid.setContentHuggingPriority(.required, for: .horizontal)

        track.target = self
        track.action = #selector(trackChanged)
        problem.textColor = .systemRed
        let save = NSButton(title: "保存", target: self, action: #selector(saveClicked))
        save.keyEquivalent = "\r"

        let stack = NSStackView(views: [intro, grid, login, track, sites, problem, save])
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

        let w = ClosableWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "DeskGuard 设置"
        w.isReleasedWhenClosed = false
        w.contentView = content
        w.setContentSize(content.fittingSize)
        w.center()
        w.delegate = self
        window = w
    }

    @objc private func trackChanged() { sites.isEnabled = track.state == .on }

    @objc private func saveClicked() {
        func read(_ f: NSTextField, _ name: String, _ range: ClosedRange<Double>) -> Double? {
            if let v = Double(f.stringValue.trimmingCharacters(in: .whitespaces)), range.contains(v) { return v }
            problem.stringValue = "\(name)要填 \(Int(range.lowerBound)) 到 \(Int(range.upperBound)) 之间的数字"
            window?.makeFirstResponder(f)
            return nil
        }
        guard let kg = read(weight, "体重", 30...250),
              let st = read(stretch, "起身间隔", 10...240),
              let wa = read(water, "喝水间隔", 10...240),
              let ta = read(target, "每日目标", 1...16) else { return }
        let firstRun = !FileManager.default.fileExists(atPath: configURL.path)
        if firstRun || kg != cfg.weightKg { cfg.dailyWaterTargetML = Config.waterTarget(weightKg: kg) }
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
            problem.stringValue = "没能保存：\(error.localizedDescription)"
            return
        }
        window?.close()
        onSave?()
    }

    func windowWillClose(_ n: Notification) { window = nil }
}
