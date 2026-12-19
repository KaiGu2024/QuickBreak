// Tracker: samples what is on screen every 10 s for the work-time report.
// Only the site's host name is kept, never the full address.

import AppKit
import IOKit
import IOKit.pwr_mgt

let activityDir = dataDir.appendingPathComponent("activity")

final class ActivityTracker {
    private let browserScripts: [String: String] = [
        "com.microsoft.edgemac": "tell application id \"com.microsoft.edgemac\" to return URL of active tab of front window",
        "com.google.Chrome": "tell application id \"com.google.Chrome\" to return URL of active tab of front window",
        "com.apple.Safari": "tell application id \"com.apple.Safari\" to return URL of front document",
    ]
    private var compiled: [String: NSAppleScript] = [:]
    private var scriptBlockedUntil: [String: Date] = [:]

    // Processes whose assertions never count as media.
    private let ignoredProcs: Set<String> = [
        "coreaudiod", "powerd", "WindowServer", "QuickBreak", "caffeinate", "sharingd",
        "backupd", "backupd-helper", "mds_stores", "WeType",
    ]
    // Apps where a display-sleep assertion means a video is playing.
    private let videoCapable: Set<String> = [
        "Microsoft Edge", "Google Chrome", "Safari", "Firefox", "Arc", "IINA", "VLC",
        "QuickTime Player", "TV", "bilibili", "哔哩哔哩", "Netflix", "YouTube", "Infuse",
    ]

    private let isoFmt: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.timeZone = TimeZone.current
        return f
    }()
    private var handle: FileHandle?
    private var handleDay = ""

    init() {
        try? FileManager.default.createDirectory(at: activityDir, withIntermediateDirectories: true)
    }

    deinit { handle?.closeFile() }

    /// Call every 10 s on the main thread.
    func sample(sites: Bool) {
        if screenLockedOrAsleep() { return }
        let now = Date()
        var rec: [String: Any] = ["ts": isoFmt.string(from: now)]
        let front = NSWorkspace.shared.frontmostApplication
        if let f = front {
            if let n = f.localizedName { rec["app"] = n }
            if let b = f.bundleIdentifier {
                rec["bid"] = b
                if sites, browserScripts[b] != nil, let h = activeHost(bundleID: b) { rec["host"] = h }
            }
        }
        rec["idle"] = Int(idleSeconds().rounded())
        let m = mediaState()
        if let kind = m.kind {
            rec["media"] = kind
            if let a = m.app { rec["mapp"] = a }
        }
        if cameraInUse() { rec["cam"] = true }
        if micInUse() { rec["mic"] = true }
        write(rec, day: dayString(now))
    }

    // MARK: - Output

    private func write(_ rec: [String: Any], day: String) {
        guard var data = try? JSONSerialization.data(withJSONObject: rec, options: [.sortedKeys]) else { return }
        data.append(10)
        if handle == nil || day != handleDay {
            handle?.closeFile()
            handle = nil
            let url = activityDir.appendingPathComponent(day + ".jsonl")
            try? FileManager.default.createDirectory(at: activityDir, withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: url.path) {
                FileManager.default.createFile(atPath: url.path, contents: nil)
            }
            handle = try? FileHandle(forWritingTo: url)
            handleDay = day
        }
        guard let h = handle else { return }
        h.seekToEndOfFile()
        h.write(data)
    }

    // MARK: - Screen state

    private func screenLockedOrAsleep() -> Bool {
        if CGDisplayIsAsleep(CGMainDisplayID()) != 0 { return true }
        guard let d = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        if let locked = d["CGSSessionScreenIsLocked"] as? Bool, locked { return true }
        if let onConsole = d[kCGSessionOnConsoleKey as String] as? Bool, !onConsole { return true }
        return false
    }

    // MARK: - Browser host

    private func activeHost(bundleID: String) -> String? {
        let now = Date()
        if let until = scriptBlockedUntil[bundleID], now < until { return nil }
        var script = compiled[bundleID]
        if script == nil {
            guard let src = browserScripts[bundleID], let s = NSAppleScript(source: src) else { return nil }
            var err: NSDictionary?
            s.compileAndReturnError(&err)
            compiled[bundleID] = s
            script = s
        }
        guard let s = script else { return nil }
        var err: NSDictionary?
        let out = s.executeAndReturnError(&err)
        if err != nil {
            scriptBlockedUntil[bundleID] = now.addingTimeInterval(60)
            return nil
        }
        guard let str = out.stringValue, let comps = URLComponents(string: str),
              let host = comps.host, !host.isEmpty else { return nil }
        return host.lowercased()
    }

    // MARK: - Background media (power assertions)

    private func mediaState() -> (kind: String?, app: String?) {
        var unmanaged: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&unmanaged) == kIOReturnSuccess,
              let dict = unmanaged?.takeRetainedValue() as NSDictionary? else { return (nil, nil) }
        let myPid = ProcessInfo.processInfo.processIdentifier
        var videoApp: String? = nil
        var audioApp: String? = nil
        for (k, v) in dict {
            guard let pidNum = k as? NSNumber, let list = v as? [[String: Any]] else { continue }
            let pid = pid_t(pidNum.int32Value)
            if pid == myPid { continue }
            var proc = ""
            if let first = list.first, let p = first["Process Name"] as? String { proc = p }
            if ignoredProcs.contains(proc) { continue }
            for a in list {
                let name = ((a[kIOPMAssertionNameKey as String] as? String) ?? "").lowercased()
                let type = (a[kIOPMAssertionTypeKey as String] as? String) ?? ""
                if videoApp == nil {
                    var isVideo = name.contains("video")
                    if !isVideo && type == "PreventUserIdleDisplaySleep" {
                        let app = appName(pid: pid, fallback: proc)
                        isVideo = videoCapable.contains(app)
                    }
                    if isVideo { videoApp = appName(pid: pid, fallback: proc) }
                }
                if audioApp == nil && name.contains("audio") {
                    audioApp = appName(pid: pid, fallback: proc)
                }
            }
        }
        if let v = videoApp { return ("video", v) }
        if let a = audioApp { return ("audio", a) }
        return (nil, nil)
    }

    /// Maps a pid (possibly a helper process) to the user-facing app name.
    private var nameCache: [pid_t: String] = [:]

    private func appName(pid: pid_t, fallback: String) -> String {
        if let c = nameCache[pid] { return c }
        let n = resolveAppName(pid: pid, fallback: fallback)
        if nameCache.count > 200 { nameCache.removeAll() }
        nameCache[pid] = n
        return n
    }

    private func resolveAppName(pid: pid_t, fallback: String) -> String {
        guard let ra = NSRunningApplication(processIdentifier: pid) else { return fallback }
        let url = ra.bundleURL ?? ra.executableURL
        if let path = url?.path {
            if path.contains("WebKit.framework") { return "Safari" }
            // Outermost .app in the path, so helpers map to their parent browser.
            if let r = path.range(of: ".app/") ?? path.range(of: ".app", options: .backwards),
               path.hasPrefix("/") {
                let appPath = String(path[path.startIndex..<r.upperBound]).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let full = "/" + appPath
                if let b = Bundle(path: full) {
                    if let n = b.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String { return n }
                    if let n = b.object(forInfoDictionaryKey: "CFBundleName") as? String { return n }
                }
                return ((full as NSString).lastPathComponent as NSString).deletingPathExtension
            }
        }
        return ra.localizedName ?? fallback
    }
}
