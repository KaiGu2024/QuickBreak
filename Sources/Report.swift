import AppKit
import WebKit

// MARK: - Classification rules (rules.json)

enum Category: String, CaseIterable {
    case deep, shallow, neutral, distraction

    var name: String {
        switch self {
        case .deep: return L("深度", "Deep")
        case .shallow: return L("事务", "Shallow")
        case .neutral: return L("中性", "Neutral")
        case .distraction: return L("分心", "Distraction")
        }
    }
    var color: String {
        switch self {
        case .deep: return "#2f9e6e"
        case .shallow: return "#3b82c4"
        case .neutral: return "#9aa1a9"
        case .distraction: return "#d9534f"
        }
    }
    var isWork: Bool { return self == .deep || self == .shallow }
}

final class Rules {
    private let settings: [String: Any]
    private let weights: [String: Any]
    private let browsers: Set<String>
    private let pdfApps: Set<String>
    private let companions: [String]
    private var byBundle: [String: Category] = [:]
    private var byApp: [String: Category] = [:]
    private var hosts: [(pattern: String, cat: Category)] = []

    init() throws {
        guard let r = try JSONSerialization.jsonObject(with: Data(contentsOf: rulesURL)) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        settings = r["settings"] as? [String: Any] ?? [:]
        weights = r["weights"] as? [String: Any] ?? [:]
        browsers = Set(r["browsers"] as? [String] ?? [])
        pdfApps = Set(settings["pdfApps"] as? [String] ?? [])
        companions = (settings["companionHosts"] as? [String] ?? []).map { $0.lowercased() }
        let cats = r["categories"] as? [String: [String: [String]]] ?? [:]
        for cat in Category.allCases {
            let spec = cats[cat.rawValue] ?? [:]
            for b in spec["bundleIds"] ?? [] { byBundle[b.lowercased()] = cat }
            for a in spec["apps"] ?? [] { byApp[a.lowercased()] = cat }
            for h in spec["hosts"] ?? [] { hosts.append((h.lowercased(), cat)) }
        }
        hosts.sort { $0.pattern.count > $1.pattern.count }   // most specific first
    }

    func setting(_ key: String, _ fallback: Double) -> Double {
        return (settings[key] as? NSNumber)?.doubleValue ?? fallback
    }

    func weight(_ c: Category) -> Double {
        let fallback: [Category: Double] = [.deep: 1, .shallow: 0.6, .neutral: 0.2, .distraction: 0]
        return (weights[c.rawValue] as? NSNumber)?.doubleValue ?? fallback[c]!
    }

    private func hostCategory(_ host: String) -> Category? {
        return hosts.first { h in
            if h.pattern.contains("*") {
                return fnmatch(h.pattern, host, 0) == 0 || fnmatch("*." + h.pattern, host, 0) == 0
            }
            return host == h.pattern || host.hasSuffix("." + h.pattern)
        }?.cat
    }

    func isBrowser(_ s: Sample) -> Bool { return browsers.contains(s.bundle) }

    func isCompanion(_ s: Sample) -> Bool {
        return companions.contains { s.host == $0 || s.host.hasSuffix("." + $0) }
    }

    func tooIdle(_ s: Sample) -> Bool {
        return s.idle > (pdfApps.contains(s.bundle) ? setting("pdfIdleCutoffSec", 480) : setting("idleCutoffSec", 180))
    }

    func classify(_ s: Sample) -> Category {
        if isBrowser(s) { return (s.host.isEmpty ? nil : hostCategory(s.host)) ?? .neutral }
        return byBundle[s.bundle.lowercased()] ?? byApp[s.app.lowercased()] ?? .neutral
    }
}

// MARK: - Scoring

/// One 10-second sample written by ActivityTracker.
struct Sample {
    let sec: Int   // local time of day
    let app: String, bundle: String, host: String
    let idle: Double
    let video: Bool
    let mediaApp: String
    let meeting: Bool
    var minute: Int { return sec / 60 }

    init?(_ d: [String: Any]) {
        // "2026-01-31T09:30:05+08:00": the local clock time is all the report needs
        guard let ts = d["ts"] as? String, ts.count >= 19 else { return nil }
        let p = ts.dropFirst(11).prefix(8).split(separator: ":").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        sec = p[0] * 3600 + p[1] * 60 + p[2]
        app = d["app"] as? String ?? "?"
        bundle = d["bid"] as? String ?? ""
        host = (d["host"] as? String ?? "").lowercased()
        idle = (d["idle"] as? NSNumber)?.doubleValue ?? 0
        video = d["media"] as? String == "video"
        mediaApp = d["mapp"] as? String ?? ""
        meeting = d["cam"] as? Bool ?? false || d["mic"] as? Bool ?? false
    }
}

struct DayScore {
    static let step = 10.0
    var effective = 0.0, work = 0.0, videoSec = 0.0
    var byCategory: [Category: Double] = [:]
    var items: [String: (sec: Double, cat: Category)] = [:]
    var videoApps: [String: Double] = [:]
    var minutes: [Int: (cats: [Category: Double], video: Bool)] = [:]
    var switchyMinutes = 0
    var blocks: [(from: Int, to: Int)] = []
    var timeScore = 0.0, focusScore = 0.0
    var score: Double { return timeScore + focusScore }

    init(_ unsorted: [Sample], _ rules: Rules, targetHours: Double) {
        let samples = unsorted.sorted { $0.sec < $1.sec }

        var switches: [Int: Int] = [:]
        for (a, b) in zip(samples, samples.dropFirst()) where a.app != b.app || a.host != b.host {
            switches[b.minute, default: 0] += 1
        }

        // Companion video sites (played beside the work): a stint in front counts as the nearest
        // work within companionGapMin, else as the site's own category.
        let workAt = samples.filter { !rules.tooIdle($0) }.map { ($0.sec, rules.classify($0)) }.filter { $0.1.isWork }
        let gap = Int(rules.setting("companionGapMin", 5) * 60)
        func nearbyWork(_ sec: Int) -> Category? {
            var lo = 0, hi = workAt.count
            while lo < hi { let mid = (lo + hi) / 2; if workAt[mid].0 < sec { lo = mid + 1 } else { hi = mid } }
            let near = [lo - 1, lo].filter { workAt.indices.contains($0) }.map { (abs(workAt[$0].0 - sec), workAt[$0].1) }
            guard let best = near.min(by: { $0.0 < $1.0 }), best.0 <= gap else { return nil }
            return best.1
        }

        var switchy = Set<Int>()
        for s in samples where !rules.tooIdle(s) {
            var cat = rules.classify(s)
            let beside = rules.isCompanion(s) ? nearbyWork(s.sec) : nil
            if let b = beside { cat = b }
            if s.meeting && !cat.isWork { cat = .shallow }
            var w = rules.weight(cat)
            let sideVideo = s.video && !s.meeting && w > 0 && !s.mediaApp.isEmpty
                && (s.mediaApp != s.app || (rules.isBrowser(s) && cat.isWork))
            if sideVideo {
                w *= rules.setting("videoPenalty", 0.6)
                videoSec += DayScore.step
                videoApps[s.mediaApp, default: 0] += DayScore.step
            }
            if Double(switches[s.minute] ?? 0) > rules.setting("switchesPerMinute", 4) {
                w *= rules.setting("switchPenalty", 0.8)
                switchy.insert(s.minute)
            }
            effective += DayScore.step * w
            byCategory[cat, default: 0] += DayScore.step
            if cat.isWork { work += DayScore.step }
            let label = (s.host.isEmpty ? s.app : s.host) + (beside == nil ? "" : L("（边工作边放）", " (beside work)"))
            items[label] = ((items[label]?.sec ?? 0) + DayScore.step, cat)
            var m = minutes[s.minute] ?? ([:], false)
            m.cats[cat, default: 0] += DayScore.step
            m.video = m.video || sideVideo
            minutes[s.minute] = m
        }
        switchyMinutes = switchy.count

        // focus blocks: runs of mostly-deep minutes, gaps of up to 2 minutes allowed
        var runs: [(from: Int, to: Int)] = []
        for m in minutes.filter({ ($0.value.cats[.deep] ?? 0) >= 0.5 * $0.value.cats.values.reduce(0, +) }).keys.sorted() {
            if let last = runs.last, m - last.to <= 3 { runs[runs.count - 1].to = m } else { runs.append((m, m)) }
        }
        blocks = runs.filter { Double($0.to - $0.from + 1) >= rules.setting("focusBlockMin", 25) }

        timeScore = min(70, 70 * effective / (targetHours * 3600))
        let counted = min(Double(blocks.count), rules.setting("focusMaxBlocks", 5))
        focusScore = min(30, counted * rules.setting("focusPointsPerBlock", 6))
    }
}

// MARK: - Report page

func escapeHTML(_ s: String) -> String {
    return s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
}

private func hm(_ sec: Double) -> String {
    let m = Int((sec / 60).rounded())
    return String(format: "%d:%02d", m / 60, m % 60)
}
private func clock(_ minute: Int) -> String { return String(format: "%02d:%02d", minute / 60, minute % 60) }
private func mins(_ sec: Double) -> Int { return Int((sec / 60).rounded()) }

/// Builds one page holding every recorded day.
struct Report {
    struct Day: Codable { var key: String, day: String, score: Double, effective: Double, html: String }

    let cfg: Config
    let rules: Rules

    init(_ cfg: Config) throws {
        self.cfg = cfg
        rules = try Rules()
    }

    private func modified(_ u: URL) -> Double {
        let a = try? FileManager.default.attributesOfItem(atPath: u.path)
        return (a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
    }

    /// Finished days are cached until their data, the rules, the target or the app version change.
    private func days() -> [Day] {
        let cacheURL = dataDir.appendingPathComponent("report-cache.json")
        let old = (try? JSONDecoder().decode([String: Day].self, from: Data(contentsOf: cacheURL))) ?? [:]
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let common = "\(modified(rulesURL))|\(cfg.dailyTargetHours)|\(version)|\(cfg.language)"
        let today = dayString(Date())
        let files = (try? FileManager.default.contentsOfDirectory(atPath: activityDir.path)) ?? []
        let names = Set(files.filter { $0.hasSuffix(".jsonl") }.map { String($0.dropLast(6)) } + [today])
        let events = countEvents()
        var out: [Day] = []
        for day in names.sorted() {
            let url = activityDir.appendingPathComponent(day + ".jsonl")
            let key = "\(modified(url))|\(common)"
            if day != today, let d = old[day], d.key == key { out.append(d); continue }
            autoreleasepool {
                let s = DayScore(readJSONLines(url).compactMap { Sample($0) }, rules, targetHours: cfg.dailyTargetHours)
                out.append(Day(key: key, day: day, score: s.score, effective: s.effective,
                               html: dayHTML(day, s, events[day] ?? (0, 0))))
            }
        }
        let finished = Dictionary(uniqueKeysWithValues: out.filter { $0.day != today }.map { ($0.day, $0) })
        try? JSONEncoder().encode(finished).write(to: cacheURL, options: .atomic)
        return out
    }

    private func weekday(_ day: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: day) else { return "" }
        let names = english ? ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"] : ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        return names[Calendar(identifier: .gregorian).component(.weekday, from: d) - 1]
    }

    private func timeline(_ day: String, _ s: DayScore) -> String {
        let w = 960.0, h = 54.0, top = 4.0, sx = w / 1440
        var p = "<svg viewBox=\"0 0 960 72\" class=\"tl\" role=\"img\" aria-label=\"\(L("24 小时时间线", "24-hour timeline"))\">"
            + "<defs><pattern id=\"hatch-\(day)\" width=\"4\" height=\"4\" patternUnits=\"userSpaceOnUse\" patternTransform=\"rotate(45)\">"
            + "<rect width=\"2\" height=\"4\" fill=\"#f2b705\"/></pattern></defs>"
            + "<rect x=\"0\" y=\"\(top)\" width=\"\(w)\" height=\"\(h)\" class=\"tlbg\"/>"
        for (m, v) in s.minutes.sorted(by: { $0.key < $1.key }) {
            guard let cat = Category.allCases.max(by: { (v.cats[$0] ?? 0) < (v.cats[$1] ?? 0) }) else { continue }
            let box = String(format: "x=\"%.2f\" y=\"%.0f\" width=\"%.2f\"", Double(m) * sx, top, sx + 0.3)
            p += "<rect \(box) height=\"\(h)\" fill=\"\(cat.color)\"><title>\(clock(m)) \(cat.name)</title></rect>"
            if v.video { p += "<rect \(box) height=\"18\" fill=\"url(#hatch-\(day))\"><title>\(clock(m)) \(L("后台视频", "background video"))</title></rect>" }
        }
        for hour in stride(from: 0, through: 24, by: 3) {
            let x = min(Double(hour * 60) * sx, w - 1)
            let anchor = hour == 0 ? "start" : (hour == 24 ? "end" : "middle")
            p += "<line x1=\"\(x)\" y1=\"\(top)\" x2=\"\(x)\" y2=\"\(top + h)\" class=\"tick\"/>"
                + "<text x=\"\(x)\" y=\"70\" text-anchor=\"\(anchor)\" class=\"lbl\">\(hour):00</text>"
        }
        return p + "</svg>"
    }

    private func dayHTML(_ day: String, _ s: DayScore, _ ev: (cups: Int, breaks: Int)) -> String {
        func none(_ t: String) -> String { return "<li class=\"mut\">\(t)</li>" }
        func kpi(_ v: String, _ k: String) -> String { return "<div class=\"kpi\"><div class=\"v\">\(v)</div><div class=\"k\">\(k)</div></div>" }
        let rows = s.items.sorted { ($0.value.sec, $1.key) > ($1.value.sec, $0.key) }.prefix(15).map {
            "<tr><td>\(escapeHTML($0.key))</td><td><span class=\"tag\" style=\"background:\($0.value.cat.color)\">\($0.value.cat.name)</span></td>"
                + "<td class=\"n\">\(mins($0.value.sec))</td></tr>"
        }.joined()
        let focusMin = Int(rules.setting("focusBlockMin", 25))
        let blocks = s.blocks.map { "<li>\(clock($0.from)) – \(clock($0.to + 1))\(L("（\($0.to - $0.from + 1) 分钟）", " (\($0.to - $0.from + 1) min)"))</li>" }.joined()
        let videos = s.videoApps.sorted { $0.value > $1.value }.map { "<li>\(escapeHTML($0.key))\(L("：\(mins($0.value)) 分钟", ": \(mins($0.value)) min"))</li>" }.joined()
        let legend = Category.allCases.map { "<span><i class=\"sw\" style=\"background:\($0.color)\"></i>\($0.name)</span>" }.joined()
        let cost = rules.setting("videoPenalty", 0.6) < 1 ? L("打折", "discounted") : L("不扣分", "not penalized")
        let totals = Category.allCases.map { "\($0.name) \(hm(s.byCategory[$0] ?? 0))" }.joined(separator: " · ")
        let efficiency = s.work > 0 ? Int((100 * s.effective / s.work).rounded()) : 0
        let target = cfg.dailyTargetHours
        let targetText = target == target.rounded() ? String(Int(target)) : String(target)
        return """
        <h1>\(day) \(weekday(day))</h1>
        <section class="card hero"><div><div class="big">\(Int(s.score.rounded()))<small> / 100</small></div><div class="mut">\(L("当日得分", "Score for the day"))</div></div>
        <div class="kpis">\(kpi("\(Int(s.timeScore.rounded()))<small class=\"mut\"> / 70</small>", L("有效时长分", "Time points")))\
        \(kpi("\(Int(s.focusScore.rounded()))<small class=\"mut\"> / 30</small>", L("专注段分", "Focus points")))\
        \(kpi(hm(s.effective), L("有效工作时长（目标 \(targetText) 小时）", "Effective hours (goal \(targetText) h)")))\
        \(kpi(hm(s.work), L("工作时间（深度+事务）", "Work time (deep + shallow)")))\(kpi("\(efficiency)%", L("效率（有效 / 工作）", "Efficiency (effective / work)")))</div></section>
        <section class="card"><h2>\(L("24 小时时间线", "24-hour timeline"))</h2>\(timeline(day, s))
        <div class="legend">\(legend)<span><i class="sw hatch"></i>\(L("后台视频（\(cost)）", "Background video (\(cost))"))</span></div>
        <p class="mut">\(totals) · \(L("频繁切换的分钟数", "Minutes with frequent switching:")) \(s.switchyMinutes)</p></section>
        <div class="two"><section class="card"><h2>\(L("应用与网站（前 15，分钟）", "Apps and sites (top 15, minutes)"))</h2>
        <table><tr><th>\(L("名称", "Name"))</th><th>\(L("类别", "Type"))</th><th style="text-align:right">\(L("分钟", "Min"))</th></tr>\
        \(rows.isEmpty ? "<tr><td colspan=\"3\" class=\"mut\">\(L("暂无记录", "Nothing recorded yet"))</td></tr>" : rows)</table></section>
        <div><section class="card"><h2>\(L("专注段（≥ \(focusMin) 分钟深度工作）", "Focus blocks (≥ \(focusMin) min of deep work)"))</h2><ul>\(blocks.isEmpty ? none(L("没有达到 \(focusMin) 分钟的专注段", "No focus block of \(focusMin) min or more")) : blocks)</ul></section>
        <section class="card"><h2>\(L("后台视频：\(mins(s.videoSec)) 分钟", "Background video: \(mins(s.videoSec)) min"))</h2><ul>\(videos.isEmpty ? none(L("无", "None")) : videos)</ul></section>
        <section class="card"><h2>\(L("喝水与休息", "Water and breaks"))</h2><p>\(L("喝水 <b>\(ev.cups)</b> 杯 · 起身休息 <b>\(ev.breaks)</b> 次", "Cups of water: <b>\(ev.cups)</b> · Breaks: <b>\(ev.breaks)</b>"))</p></section></div></div>
        """
    }

    func page() -> String {
        let all = days()
        let recent = all.suffix(30)
        let top = max(20, recent.map { $0.score }.max() ?? 0)
        let bars = recent.map { d in
            "<button class=\"hb\" data-day=\"\(d.day)\" title=\"\(d.day)\(L("：\(Int(d.score.rounded())) 分，有效 \(hm(d.effective))", ": \(Int(d.score.rounded())) points, \(hm(d.effective)) effective"))\">"
                + "<b>\(Int(d.score.rounded()))</b><i style=\"--v:\(max(0.015, d.score / top))\"></i><span>\(d.day.dropFirst(5))</span></button>"
        }.joined()
        let nav = all.reversed().map {
            "<button data-day=\"\($0.day)\"><span>\($0.day.dropFirst(5)) <small>\(weekday($0.day))</small></span><b>\(Int($0.score.rounded()))</b></button>"
        }.joined()
        let body = all.map { "<article data-day=\"\($0.day)\" hidden>\($0.html)</article>" }.joined()
        return """
        <!DOCTYPE html><html lang="\(L("zh-CN", "en"))"><head><meta charset="utf-8"><meta name="color-scheme" content="light dark">
        <meta name="viewport" content="width=device-width,initial-scale=1"><title>\(L("工作报告", "Work report"))</title><style>\(reportCSS)</style></head><body><main>
        <section class="card"><h2>\(L("历史得分（最近 \(recent.count) 天有记录的日子，点击查看）", "Score history (last \(recent.count) recorded days, click to view)"))</h2><div class="hist">\(bars)</div></section>
        <div class="layout"><nav class="card days" aria-label="\(L("日期", "Dates"))">\(nav)</nav><div>\(body)
        <p class="mut">\(L("哪些软件和网站算工作，可以在数据文件夹的 rules.json 里修改。", "You can change which apps and sites count as work in rules.json in the data folder."))</p></div></div></main><script>{
        const show=d=>{document.querySelectorAll('article').forEach(a=>a.hidden=a.dataset.day!==d);
        document.querySelectorAll('button[data-day]').forEach(b=>b.classList.toggle('on',b.dataset.day===d));};
        document.addEventListener('click',e=>{const b=e.target.closest('button[data-day]');if(b)show(b.dataset.day)});
        show('\(all.last?.day ?? "")');const h=document.querySelector('.hist');h.scrollLeft=h.scrollWidth;
        }</script></body></html>
        """
    }
}

// MARK: - Report window

/// Shows the work report and its history. The web view exists only while the window is open.
final class ReportWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var web: WKWebView?
    private var running = false

    /// Opens the window (or brings it forward) and rebuilds the report from the latest data.
    func open(_ cfg: Config) {
        if window == nil {
            let w = ClosableWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 800),
                                   styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 520, height: 400)
            w.delegate = self
            let v = WKWebView(frame: .zero)
            w.contentView = v
            w.center()
            window = w
            web = v
            message(L("正在整理数据…", "Preparing your report…"))
        }
        window?.title = L("工作报告", "Work Report")
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        if running { return }
        running = true
        DispatchQueue.global(qos: .userInitiated).async {
            let html = try? Report(cfg).page()
            DispatchQueue.main.async {
                self.running = false
                if let h = html { self.web?.loadHTMLString(h, baseURL: nil) }
                else { self.message(L("rules.json 读不出来，可能是改的时候格式写错了。<br>可以在菜单里点「打开数据文件夹」检查，或者删掉它再重启 QuickBreak，恢复默认规则。", "rules.json can't be read; there may be a typo in it.<br>Check it with Open Data Folder in the menu, or delete it and restart QuickBreak to get the default rules back.")) }
            }
        }
    }

    private func message(_ html: String) {
        web?.loadHTMLString("<meta name=color-scheme content='light dark'><p style='font:16px/1.6 -apple-system;padding:40px'>\(html)</p>", baseURL: nil)
    }

    func windowWillClose(_ n: Notification) {
        window?.contentView = nil
        web = nil
        window = nil
    }
}
