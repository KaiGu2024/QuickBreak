import AppKit
import Vision

// MARK: - Exercises

/// Pose points in pixel space (origin bottom-left, y up).
struct Body {
    let r: PoseReading
    func p(_ j: Joint) -> CGPoint? {
        guard let q = r.points[j] else { return nil }
        return CGPoint(x: q.x * CGFloat(r.imgW), y: q.y * CGFloat(r.imgH))
    }
    func mid(_ a: Joint, _ b: Joint) -> CGPoint? {
        let pa = p(a), pb = p(b)
        if let x = pa, let y = pb { return CGPoint(x: (x.x + y.x) / 2, y: (x.y + y.y) / 2) }
        return pa ?? pb
    }
    var neck: CGPoint? { return p(.neck) ?? mid(.leftShoulder, .rightShoulder) }
    var hip: CGPoint? { return p(.root) ?? mid(.leftHip, .rightHip) }
    var knee: CGPoint? { return mid(.leftKnee, .rightKnee) }
    var shoulderW: Double? {
        guard let a = p(.leftShoulder), let b = p(.rightShoulder) else { return nil }
        let dx = Double(a.x - b.x), dy = Double(a.y - b.y)
        let w = (dx * dx + dy * dy).squareRoot()
        return w > 15 ? w : nil
    }
    var torso: Double? {
        guard let n = neck, let h = hip else { return nil }
        let t = Double(n.y - h.y)
        return t > 20 ? t : nil
    }
    /// Head height: nose, else a bit above the neck.
    var headY: Double? {
        if let n = p(.nose) { return Double(n.y) }
        if let n = neck, let sw = shoulderW { return Double(n.y) + 0.6 * sw }
        return nil
    }
}

enum Goal {
    case reps(Int)          // reach the pose, come back: one rep
    case sides(Int)         // reach one side and the other: one rep
    case hold(Double)       // keep the pose this many seconds
    case holdSides(Double)  // keep it on one side, then the other
}

final class Exercise {
    let name: String
    let region: String
    let how: String
    let needs: String               // shown when the needed body parts are not visible
    let goal: Goal
    let metric: (Body) -> Double?   // >= 1 (or <= -1 for the other side) means the pose is reached

    private(set) var reps = 0
    private var armed = false
    private var hit = [false, false]
    private var holdStart: Date? = nil
    private var lastGood: Date? = nil
    private var held = 0.0
    private var side = 0
    private var firstSign = 0.0

    init(_ name: String, _ region: String, _ how: String, needs: String, goal: Goal,
         metric: @escaping (Body) -> Double?) {
        self.name = name; self.region = region; self.how = how
        self.needs = needs; self.goal = goal; self.metric = metric
    }

    /// Feeds one reading. Returns progress text, how close to the pose (0...1), whether a rep or side was just
    /// completed, and whether the exercise is done.
    func step(_ b: Body, now: Date) -> (text: String, meter: Double?, ding: Bool, done: Bool) {
        let m = metric(b)
        var ding = false
        switch goal {
        case .reps(let n):
            if let v = m {
                if !armed && v >= 1 { armed = true }
                else if armed && v <= 0.3 { armed = false; reps += 1; ding = true }
            }
            let t = L("\(min(reps, n)) / \(n) 次", "\(min(reps, n)) / \(n)") + (armed ? L("   ✓ 回到原位", "   ✓ now come back up") : "")
            return (t, m.map { max(0, min(1, $0)) }, ding, reps >= n)
        case .sides(let n):
            if let v = m {
                if !armed {
                    if v >= 1 { hit[0] = true; armed = true }
                    else if v <= -1 { hit[1] = true; armed = true }
                } else if abs(v) <= 0.3 {
                    armed = false
                    if hit[0] && hit[1] { reps += 1; hit = [false, false]; ding = true }
                }
            }
            var t = L("左右各一下算一次：\(min(reps, n)) / \(n)", "Left + right = one: \(min(reps, n)) / \(n)")
            if hit[0] != hit[1] { t += armed ? L("   ✓ 回正", "   ✓ back to center") : L("   → 换另一边", "   → other side") }
            return (t, m.map { max(0, min(1, abs($0))) }, ding, reps >= n)
        case .hold(let sec):
            let v = m ?? 0
            updateHold(v >= 1, now)
            let t = String(format: L("保持 %.1f / %.0f 秒", "Hold %.1f / %.0f s"), min(held, sec), sec)
            return (t, m.map { max(0, min(1, $0)) }, false, held >= sec)
        case .holdSides(let sec):
            var v = m ?? 0
            if side == 0 && firstSign == 0 && abs(v) >= 1 { firstSign = v > 0 ? 1 : -1 }
            let target = side == 0 ? (firstSign == 0 ? (v >= 0 ? 1.0 : -1.0) : firstSign) : -firstSign
            v *= target
            updateHold(v >= 1, now)
            var done = false
            if held >= sec {
                if side == 0 { side = 1; holdStart = nil; held = 0; ding = true }
                else { done = true }
            }
            let t = (side == 0 ? L("第一边", "First side") : L("换另一边", "Other side")) + String(format: L("：保持 %.1f / %.0f 秒", ": hold %.1f / %.0f s"), min(held, sec), sec)
            return (t, m == nil ? nil : max(0, min(1, v)), ding, done)
        }
    }

    private func updateHold(_ good: Bool, _ now: Date) {
        if good {
            if holdStart == nil { holdStart = now }
            lastGood = now
        } else if let lg = lastGood, now.timeIntervalSince(lg) < 0.6 {
            // brief detection dropout: keep counting
        } else {
            holdStart = nil
            held = 0
            return
        }
        if let s = holdStart { held = now.timeIntervalSince(s) }
    }
}

final class SquatState { var smooth: Double? = nil; var neckTop: Double? = nil }

func degrees(_ dy: Double, _ dx: Double) -> Double { return atan2(dy, dx) * 180 / Double.pi }

/// The exercise library, grouped by body part. Each break takes one from each group, rotating.
func exerciseLibrary(_ cfg: Config) -> [[() -> Exercise]] {
    let hold = cfg.armsUpHoldSec
    let neckHold = cfg.neckHoldSec

    let neck: [() -> Exercise] = [
        { Exercise(L("歪头拉伸", "Side neck stretch"), L("颈部", "Neck"), L("耳朵慢慢靠向肩膀，肩膀放松别耸起，左右各保持 \(Int(neckHold)) 秒", "Slowly bring your ear toward your shoulder, shoulders relaxed. Hold \(Int(neckHold)) s on each side"),
                   needs: L("看不清脸：往前走近一点", "Can't see your face: step a little closer"), goal: .holdSides(neckHold)) { b in
            let l = b.p(.leftEar) ?? b.p(.leftEye), r = b.p(.rightEar) ?? b.p(.rightEye)
            guard let a = l, let c = r else { return nil }
            return degrees(Double(a.y - c.y), Double(a.x - c.x)) / 15
        } },
        { Exercise(L("左右转头", "Head turns"), L("颈部", "Neck"), L("下巴保持水平，慢慢把头转向一侧看肩膀后方，左右各保持 \(Int(neckHold)) 秒", "Chin level, slowly turn to look over your shoulder. Hold \(Int(neckHold)) s on each side"),
                   needs: L("看不清脸和肩膀：调整一下位置", "Can't see your face and shoulders: adjust your position"), goal: .holdSides(neckHold)) { b in
            guard let nose = b.p(.nose), let n = b.neck, let sw = b.shoulderW else { return nil }
            return Double(nose.x - n.x) / sw / 0.15
        } },
    ]

    let shoulder: [() -> Exercise] = [
        { Exercise(L("双手上举", "Overhead reach"), L("肩部", "Shoulders"), L("十指交叉举过头顶，向上够，感觉肩膀和腰两侧被拉长，保持 \(Int(hold)) 秒", "Lace your fingers and reach up, lengthening your shoulders and sides. Hold \(Int(hold)) s"),
                   needs: L("看不到双手和头：后退一点", "Can't see your hands and head: step back a little"), goal: .hold(hold)) { b in
            guard let h = b.headY, let sh = b.neck, let lw = b.p(.leftWrist), let rw = b.p(.rightWrist) else { return nil }
            let span = h + 15 - Double(sh.y)
            guard span > 5 else { return nil }
            return min(Double(lw.y - sh.y), Double(rw.y - sh.y)) / span
        } },
        { Exercise(L("T 字扩胸", "T chest opener"), L("肩部", "Shoulders"), L("双臂向两侧平举成 T 字，肩胛骨往后夹，胸口打开，保持 \(Int(hold)) 秒", "Arms straight out in a T, squeeze your shoulder blades and open your chest. Hold \(Int(hold)) s"),
                   needs: L("看不到双臂：后退一点", "Can't see your arms: step back a little"), goal: .hold(hold)) { b in
            guard let sw = b.shoulderW, let ls = b.p(.leftShoulder), let rs = b.p(.rightShoulder),
                  let lw = b.p(.leftWrist), let rw = b.p(.rightWrist) else { return nil }
            let spread = Double(abs(lw.x - rw.x)) / (2.6 * sw)
            let level = max(abs(Double(lw.y - ls.y)), abs(Double(rw.y - rs.y))) <= 0.6 * sw
            return level ? spread : min(spread, 0.6)
        } },
        { Exercise(L("交替上够", "Alternating reach"), L("肩部", "Shoulders"), L("一只手尽量往上够，放下再换另一只，左右各一下算一次，做 5 次", "Reach up high with one hand, lower it, then the other. Left + right = one; do 5"),
                   needs: L("看不到双手和头：后退一点", "Can't see your hands and head: step back a little"), goal: .sides(5)) { b in
            guard let h = b.headY, let sh = b.neck else { return nil }
            let span = h + 15 - Double(sh.y)
            guard span > 5 else { return nil }
            let l = b.p(.leftWrist).map { Double($0.y - sh.y) / span } ?? 0
            let r = b.p(.rightWrist).map { Double($0.y - sh.y) / span } ?? 0
            if l >= 1 && r >= 1 { return 0.5 }   // both up: not alternating
            return l >= r ? l : -r
        } },
    ]

    let waist: [() -> Exercise] = [
        { Exercise(L("站姿侧弯", "Standing side bend"), L("腰部", "Lower back"), L("双手举过头顶，上身慢慢向一侧弯，回正再弯另一侧，左右各一下算一次，做 3 次", "Arms overhead, bend slowly to one side, come back, then the other. Left + right = one; do 3"),
                   needs: L("看不到上身和髋部：后退一点", "Can't see your upper body and hips: step back a little"), goal: .sides(3)) { b in
            guard let n = b.neck, let h = b.hip, b.torso != nil else { return nil }
            return degrees(Double(n.x - h.x), Double(n.y - h.y)) / 12
        } },
        { Exercise(L("体前屈", "Forward fold"), L("腰部 · 腿后侧", "Lower back · hamstrings"), L("膝盖微弯，上身慢慢向前弯，双手往下够到膝盖以下，保持 \(Int(hold)) 秒。腰不舒服就别勉强", "Knees soft, fold forward slowly and reach below your knees. Hold \(Int(hold)) s. Skip it if your back hurts"),
                   needs: L("看不到髋部和膝盖：后退一点，侧身对着摄像头更好认", "Can't see your hips and knees: step back; turning side-on helps"), goal: .hold(hold)) { b in
            guard let h = b.hip, let k = b.knee, let wr = b.mid(.leftWrist, .rightWrist) else { return nil }
            let span = Double(h.y - k.y)
            guard span > 15 else { return nil }
            return Double(h.y - wr.y) / span
        } },
    ]

    let legs: [() -> Exercise] = [
        { let st = SquatState()
          return Exercise(L("深蹲", "Squats"), L("腿部", "Legs"), L("双脚与肩同宽，屁股往后坐，蹲到大腿接近水平再站起来，做 \(cfg.squatsRequired) 个", "Feet shoulder-width, sit back until your thighs are nearly level, then stand. Do \(cfg.squatsRequired)"),
                   needs: L("看不到你：站到摄像头前", "Can't see you: stand in front of the camera"), goal: .reps(cfg.squatsRequired)) { b in
            if let h = b.hip, let k = b.knee, let t = b.torso {
                let ratio = Double(h.y - k.y) / t
                let s = st.smooth.map { 0.5 * $0 + 0.5 * ratio } ?? ratio
                st.smooth = s
                return (0.75 - s) / 0.25
            }
            guard let n = b.neck, let sw = b.shoulderW else { return nil }
            let y = Double(n.y)
            st.neckTop = max(y, (st.neckTop ?? y) - 1)   // standing height, slowly forgets
            return ((st.neckTop ?? y) - y) / (0.9 * sw)
        } },
        { Exercise(L("高抬腿", "High knees"), L("腿部 · 髋部", "Legs · hips"), L("原地交替抬膝，抬到大腿接近水平，左右各一下算一次，做 6 次", "On the spot, lift one knee until the thigh is nearly level, then the other. Left + right = one; do 6"),
                   needs: L("看不到髋部和膝盖：后退一点", "Can't see your hips and knees: step back a little"), goal: .sides(6)) { b in
            guard let t = b.torso else { return nil }
            func lift(_ hj: Joint, _ kj: Joint) -> Double? {
                guard let hp = b.p(hj), let kp = b.p(kj) else { return nil }
                return (0.8 * t - Double(hp.y - kp.y)) / (0.45 * t)
            }
            let l = lift(.leftHip, .leftKnee), r = lift(.rightHip, .rightKnee)
            if l == nil && r == nil { return nil }
            let lv = l ?? 0, rv = r ?? 0
            return lv >= rv ? lv : -rv
        } },
    ]
    return [neck, shoulder, waist, legs]
}

func nextRoutine(_ cfg: Config) -> [Exercise] {
    let d = UserDefaults.standard
    let k = d.integer(forKey: "routineIndex")
    d.set(k + 1, forKey: "routineIndex")
    return exerciseLibrary(cfg).map { group in group[k % group.count]() }
}
