import AppKit

/// Versions before 0.3 were called DeskGuard. Stops the old app and takes over its records, settings and login item.
func migrateFromDeskGuard() {
    if ProcessInfo.processInfo.environment["QUICKBREAK_HOME"] != nil { return }   // a test run
    let fm = FileManager.default
    let oldID = "io.github.poliscinotdatasci.deskguard"
    let oldBase = home.appendingPathComponent("Library/Application Support/DeskGuard")
    let oldLogin = home.appendingPathComponent("Library/LaunchAgents/\(oldID).plist")
    let hasLogin = fm.fileExists(atPath: oldLogin.path)
    let hasData = fm.fileExists(atPath: oldBase.path) && !fm.fileExists(atPath: baseDir.path)
    if !hasLogin && !hasData { return }

    // The old app must be gone first, or it would go on writing to the old folder.
    let stop = Process()
    stop.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    stop.arguments = ["bootout", "gui/\(getuid())/\(oldID)"]
    stop.standardError = FileHandle.nullDevice
    if (try? stop.run()) != nil { stop.waitUntilExit() }
    let running = NSRunningApplication.runningApplications(withBundleIdentifier: oldID)
    running.forEach { $0.terminate() }
    for _ in 0..<30 where running.contains(where: { kill($0.processIdentifier, 0) == 0 }) { usleep(100_000) }
    running.forEach { if kill($0.processIdentifier, 0) == 0 { $0.forceTerminate() } }

    do {
        if hasData { try fm.moveItem(at: oldBase, to: baseDir) }
        if hasLogin {
            try LoginItem.set(true)
            try fm.removeItem(at: oldLogin)
        }
    } catch {
        let a = NSAlert()
        a.messageText = L("没能迁移 DeskGuard 的旧记录", "Could not move your DeskGuard records")
        a.informativeText = error.localizedDescription + "\n" + oldBase.path
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }
}
