import AppKit

// MARK: - Water panel

final class ClosureTarget: NSObject {
    let f: () -> Void
    init(_ f: @escaping () -> Void) { self.f = f }
    @objc func fire() { f() }
}

final class WaterPanel {
    private var panel: NSPanel?
    private var targets: [ClosureTarget] = []
    var isShown: Bool { return panel != nil }

    func show(text: String, snoozeMin: Int, onDrink: @escaping () -> Void, onSnooze: @escaping () -> Void) {
        hide()
        let size = NSSize(width: 320, height: 112)
        guard let screen = NSScreen.main else { return }
        let vf = screen.visibleFrame
        let rect = NSRect(x: vf.maxX - size.width - 16, y: vf.maxY - size.height - 12,
                          width: size.width, height: size.height)
        let p = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isReleasedWhenClosed = false
        p.backgroundColor = .clear
        p.hasShadow = true
        let v = NSView(frame: NSRect(origin: .zero, size: size))
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor(calibratedRed: 0.12, green: 0.2, blue: 0.3, alpha: 0.97).cgColor
        v.layer?.cornerRadius = 14
        let label = makeLabel(text, 15, .medium)
        label.maximumNumberOfLines = 2
        let drink = ClosureTarget(onDrink), snooze = ClosureTarget(onSnooze)
        targets = [drink, snooze]
        let b1 = NSButton(title: L("喝了 ✓", "Done ✓"), target: drink, action: #selector(ClosureTarget.fire))
        let b2 = NSButton(title: L("\(snoozeMin) 分钟后", "In \(snoozeMin) min"), target: snooze, action: #selector(ClosureTarget.fire))
        b1.bezelStyle = .rounded
        b2.bezelStyle = .rounded
        b1.keyEquivalent = ""
        let buttons = NSStackView(views: [b1, b2])
        buttons.spacing = 12
        let stack = NSStackView(views: [label, buttons])
        stack.orientation = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(stack)
        stack.centerXAnchor.constraint(equalTo: v.centerXAnchor).isActive = true
        stack.centerYAnchor.constraint(equalTo: v.centerYAnchor).isActive = true
        p.contentView = v
        p.orderFrontRegardless()
        panel = p
    }

    func hide() {
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        targets = []
    }
}
