import Foundation

/// Pose corrections the person made in the 3D viewer, saved next to the model as `<model>.pose.json` at once (Send is
/// not needed). Made for tools and agents: exact numbers, tweaks merged, and before/after joint positions to check with.
///
/// {"version": 1, "model": "/abs/hero.blend", "model_sha256": "...", "coordinates": "...", "count_raw": 154, "count": 61,
///  "actions": {"Walk": [{"bone": "mixamorigLeftHand", "frame": 6, "scope": "frame", "falloff": 6, "mode": "turn",
///    "axis": [x,y,z], "angle": 32.0, "q_viewer": [x,y,z,w], "target": [x,y,z],
///    "before": {"mixamorigLeftHand": [x,y,z], ...}, "after": {...}, "merged": 3}, ...]}}
/// Order matters: within an Action, apply the list in order (a turn is measured on the pose made by the ones before it).
public enum PoseFile {
    public static func path(for model: String) -> String { model + ".pose.json" }

    /// Tweaks of the same bone at the same frame (same Action, scope, mode), made one after another, become one.
    public static func merge(_ edits: [PoseEdit]) -> [(PoseEdit, Int)] {
        var out: [(PoseEdit, Int)] = []
        for e in edits {
            if let (last, n) = out.last, last.action == e.action, last.bone == e.bone, last.frame == e.frame,
               last.scope == e.scope, (last.mode ?? "turn") == (e.mode ?? "turn") {
                var m = e
                if (e.mode ?? "turn") == "turn" {
                    // world turns compose: total = new * old (both in the file's axes); viewer-local: old * new
                    let w = qmul(axisAngle(e.axis, e.angle), axisAngle(last.axis, last.angle))
                    (m.axis, m.angle) = toAxisAngle(w)
                    m.q = qmul(last.q, e.q)
                } else { m.target = e.target }                         // a move: the last position counts
                m.before = last.before ?? e.before
                out[out.count - 1] = (m, n + 1)
            } else { out.append((e, 1)) }
        }
        return out
    }

    @discardableResult
    public static func save(model: String, edits: [PoseEdit]) throws -> (raw: Int, merged: Int, file: String) {
        let file = path(for: model)
        let merged = merge(edits)
        var actions: [String: [[String: Any]]] = [:]
        for (e, n) in merged {
            var d: [String: Any] = ["bone": e.bone, "frame": e.frame, "scope": e.scope, "falloff": e.falloff,
                                    "mode": e.mode ?? "turn", "merged": n]
            if e.mode == "smooth" {
                d = ["mode": "smooth", "bones": e.bones ?? [], "sigma": e.sigmas ?? [:], "cyclic": e.cyclic ?? false,
                     "start": e.start ?? e.frame, "end": e.end ?? e.frame]
                actions[e.action, default: []].append(d); continue
            }
            if (e.mode ?? "turn") == "turn" { d["axis"] = e.axis; d["angle"] = (e.angle * 100).rounded() / 100; d["q_viewer"] = e.q }
            if let t = e.target { d["target"] = t }
            if let b = e.before { d["before"] = b }
            if let a = e.after { d["after"] = a }
            actions[e.action, default: []].append(d)
        }
        let root: [String: Any] = [
            "version": 1, "model": model, "model_sha256": Landmarks.sha256(model) ?? "",
            "coordinates": "file coordinates: glTF, Y up, meters (Blender: (x, -z, y)); frame = the frame number in the source (Blender frame N; the viewer shows time x fps, and Blender's glTF export keeps frame numbers: frame N is at N / fps); "
                + "turn: rotate the bone by `angle` degrees around world `axis`, measured at `frame` on the pose made by the entries before it; "
                + "move: put the bone's joint at `target`, its parent and child joints stay; before/after: joint positions at `frame` without/with this entry; "
                + "smooth: for each bone, take its correction so far (pose minus the Action's original pose, per frame), Gaussian-average it over frames (sigma, looping if cyclic) and put it back",
            "count_raw": edits.count, "count": merged.count, "actions": actions,
        ]
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: URL(fileURLWithPath: file), options: .atomic)
        return (edits.count, merged.count, file)
    }

    /// Short lines for the answer: per Action, per bone, how many corrections, which frames, the largest turn.
    public static func summary(_ edits: [PoseEdit]) -> [String] {
        var order: [String] = [], per: [String: [String: [PoseEdit]]] = [:], bones: [String: [String]] = [:]
        var smoothed: [String: [String]] = [:]
        for e in edits {
            if per[e.action] == nil { order.append(e.action); per[e.action] = [:]; bones[e.action] = [] }
            if e.mode == "smooth" {
                smoothed[e.action, default: []] += (e.bones ?? []).map { b in
                    String(format: "%@ (%.1f)", b.replacingOccurrences(of: "mixamorig", with: "").replacingOccurrences(of: ":", with: ""), e.sigmas?[b] ?? 0) }
                continue
            }
            if per[e.action]![e.bone] == nil { bones[e.action]!.append(e.bone) }
            per[e.action]![e.bone, default: []].append(e)
        }
        return order.map { a in
            let parts = bones[a]!.map { b -> String in
                let es = per[a]![b]!, fr = es.map(\.frame), moves = es.filter { $0.mode == "move" }.count
                let turn = es.filter { ($0.mode ?? "turn") == "turn" }.map(\.angle).max() ?? 0
                let short = b.replacingOccurrences(of: "mixamorig", with: "").replacingOccurrences(of: ":", with: "")
                var s = "\(short) ×\(es.count) (f\(fr.min()!)\(fr.max()! > fr.min()! ? "–f\(fr.max()!)" : "")"
                if turn > 0 { s += String(format: ", up to %.0f°", turn) }
                if moves > 0 { s += ", \(moves) joint move\(moves == 1 ? "" : "s")" }
                if es.contains(where: { $0.scope == "clip" }) { s += ", whole clip" }
                return s + ")"
            }
            let sm = smoothed[a].map { " · smoothed: " + $0.joined(separator: ", ") } ?? ""
            return "  \(a): " + parts.joined(separator: ", ") + sm
        }
    }

    // quaternions as [x, y, z, w]
    static func axisAngle(_ ax: [Double], _ deg: Double) -> [Double] {
        let n = (ax.count == 3 ? sqrt(ax[0] * ax[0] + ax[1] * ax[1] + ax[2] * ax[2]) : 0)
        if n < 1e-12 || deg == 0 { return [0, 0, 0, 1] }
        let h = deg * .pi / 360, s = sin(h) / n
        return [ax[0] * s, ax[1] * s, ax[2] * s, cos(h)]
    }
    static func qmul(_ a: [Double], _ b: [Double]) -> [Double] {
        [a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1],
         a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0],
         a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3],
         a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2]]
    }
    static func toAxisAngle(_ q: [Double]) -> ([Double], Double) {
        var q = q; if q[3] < 0 { q = q.map { -$0 } }
        let w = min(1, q[3]), s = sqrt(max(1e-24, 1 - w * w))
        let ang = 2 * acos(w) * 180 / .pi
        if ang < 1e-6 { return ([0, 0, 0], 0) }
        return ([q[0] / s, q[1] / s, q[2] / s].map { ($0 * 100000).rounded() / 100000 }, ang)
    }
}
