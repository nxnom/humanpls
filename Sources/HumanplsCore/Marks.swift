import Foundation

/// A note at a moment in a video or audio file ("0:02.4 hand glitch").
public struct Mark: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var time: Double
    public var note: String
    public init(id: UUID = UUID(), time: Double, note: String = "") { self.id = id; self.time = time; self.note = note }

    /// m:ss.t, for example 0:02.4
    public var timeText: String { Mark.format(time) }

    public static func format(_ t: Double) -> String {
        let t = max(0, t)
        let tenths = Int((t * 10).rounded())
        return String(format: "%d:%02d.%d", tenths / 600, (tenths / 10) % 60, tenths % 10)
    }
}

/// A note on a 3D model: at a point on the model (near a bone) or only at a moment, in an Action or the rest pose.
/// In the answer: `Walk f10 at LeftArm (0.12, 1.05, 0.02) rest (0.15, 1.30, 0.02) "torn here"` or `Idle f30 "head tilts"`.
public struct Pin3D: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var uid: String?           // stable id (UUID) of the note: a rename or a duplicate name never loses a landmark
    public var action: String?        // nil = rest pose
    public var frame: Int?
    public var frameEnd: Int?         // a range note: frame ... frameEnd
    public var bone: String?
    public var object: String?        // a note on a prop (a bag, a strap): the object it sits on and moves with (no bone)
    public var point: [Double]?       // model units, x y z, in the pose of that frame
    public var rest: [Double]?        // the same spot in the rest pose (the same for every Action)
    public var size: [Double]?        // an area (a box dragged over the model): its size in the rest pose, x y z
    public var verts: [String: [Int]]? // an area: its vertices, by mesh name (vertex order of the model as loaded), sorted
    public var restG: [Double]?        // the rest spot (point, or area center) in the file's own coordinates (glTF, Y up)
    public var restPts: [String: [[Double]]]? // an area: the rest position of each vertex in `verts`, same order, file coordinates
    public var note: String
    public init(id: String, uid: String? = nil, action: String? = nil, frame: Int? = nil, frameEnd: Int? = nil, bone: String? = nil,
                point: [Double]? = nil, rest: [Double]? = nil, size: [Double]? = nil, verts: [String: [Int]]? = nil, note: String = "") {
        self.id = id; self.uid = uid; self.action = action; self.frame = frame; self.frameEnd = frameEnd; self.bone = bone; self.point = point
        self.rest = rest; self.size = size; self.verts = verts; self.note = note
    }

    /// "Walk f10" or "Walk f10–f25" (a range note); "rest pose" without an Action
    public var when: String {
        guard let a = action else { return "rest pose" }
        return frameEnd.map { "\(a) f\(frame ?? 0)–f\($0)" } ?? "\(a) f\(frame ?? 0)"
    }

    public var text: String {
        var s = when
        if size != nil { s += " area" }
        if let b = bone { s += " at \(b)" } else if let o = object { s += " on \(o)" }
        if let p = point, p.count == 3 { s += String(format: " (%.3f, %.3f, %.3f)", p[0], p[1], p[2]) }
        if let r = rest, r.count == 3, action != nil { s += String(format: " rest (%.3f, %.3f, %.3f)", r[0], r[1], r[2]) }
        if let z = size, z.count == 3 { s += String(format: " size (%.3f, %.3f, %.3f)", z[0], z[1], z[2]) }
        let n = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? s : "\(s) \"\(n)\""
    }
}

/// A joint the person moved or added in the skeleton editor (rest pose, the file's coordinates: glTF, Y up).
public struct JointEdit: Codable, Hashable, Sendable {
    public var name: String
    public var parent: String?
    public var added: Bool?
    public var from: [Double]?        // where it was (nil for an added joint)
    public var to: [Double]
    public init(name: String, parent: String? = nil, added: Bool? = nil, from: [Double]? = nil, to: [Double]) {
        self.name = name; self.parent = parent; self.added = added; self.from = from; self.to = to
    }
    public var text: String {
        let f = { (v: [Double]) in v.count == 3 ? String(format: "(%.3f, %.3f, %.3f)", v[0], v[1], v[2]) : "?" }
        if added == true { return "added joint \(name)\(parent.map { " under \($0)" } ?? "") at \(f(to))" }
        guard let a = from, a.count == 3, to.count == 3 else { return "joint \(name) to \(f(to))" }
        return String(format: "joint %@ moved (%.1f, %.1f, %.1f) cm", name, (to[0] - a[0]) * 100, (to[1] - a[1]) * 100, (to[2] - a[2]) * 100) + " to \(f(to))"
    }
}

/// A prop the person moved or turned with the gizmo: an offset in the prop's own space, kept on every frame.
public struct PropEdit: Codable, Hashable, Sendable {
    public var object: String
    public var move: [Double]         // in the prop's own units and axes
    public var moveMeters: [Double]?  // the same move in meters (file units)
    public var rotate: [Double]       // degrees around the prop's own X, Y, Z
    public init(object: String, move: [Double], moveMeters: [Double]? = nil, rotate: [Double]) {
        self.object = object; self.move = move; self.moveMeters = moveMeters; self.rotate = rotate
    }
    public var text: String {
        let m = moveMeters ?? move
        return String(format: "%@: move (%.3f, %.3f, %.3f) m, rotate (%.1f, %.1f, %.1f)° in its own axes", object,
                      m.count > 0 ? m[0] : 0, m.count > 1 ? m[1] : 0, m.count > 2 ? m[2] : 0,
                      rotate.count > 0 ? rotate[0] : 0, rotate.count > 1 ? rotate[1] : 0, rotate.count > 2 ? rotate[2] : 0)
    }
}

/// A bone the person turned in the Pose tool: at one frame (fading over ± falloff frames) or for the whole clip.
/// axis/angle: the turn in the file's axes (glTF, Y up), measured at `frame`; q: the same turn in the bone's own axes.
public struct PoseEdit: Codable, Hashable, Sendable {
    public var action: String
    public var bone: String
    public var frame: Int
    public var scope: String          // "frame" or "clip"
    public var falloff: Int
    public var axis: [Double]
    public var angle: Double
    public var q: [Double]
    public var mode: String?          // "move": the joint was moved to `target` (bones stretch); nil: turned
    public var target: [Double]?      // move: where the joint went (file coordinates, at `frame`)
    public var dpos: [Double]?        // move: the joint's offset in its parent's space (viewer)
    public var kids: [PoseKid]?       // move: the offsets that keep the next joints in place (viewer)
    public var bones: [String]?              // smooth: the bones smoothed (their corrections so far, over the Action)
    public var sigmas: [String: Double]?     // smooth: strength per bone (Gaussian sigma, frames)
    public var cyclic: Bool?                 // smooth: the Action loops
    public var start: Int?, end: Int?        // smooth: frame range
    public var perFrame: [String: [[Double]]]?   // smooth: the viewer's smoothed correction per frame (viewer-local)
    public var perPos: [String: [[Double]]]?
    public var before: [String: [Double]]?   // joint positions at `frame` before this edit (file coordinates)
    public var after: [String: [Double]]?    // ... and after it
    public init(action: String, bone: String, frame: Int, scope: String, falloff: Int, axis: [Double], angle: Double, q: [Double],
                mode: String? = nil, target: [Double]? = nil, dpos: [Double]? = nil, kids: [PoseKid]? = nil) {
        self.action = action; self.bone = bone; self.frame = frame; self.scope = scope; self.falloff = falloff; self.axis = axis; self.angle = angle; self.q = q
        self.mode = mode; self.target = target; self.dpos = dpos; self.kids = kids
    }
    public var text: String {
        let when = scope == "clip" ? "\(action) all frames (measured f\(frame))" : "\(action) f\(frame)±\(falloff)"
        if mode == "move", let t = target, t.count == 3 {
            return String(format: "%@: joint %@ moved to (%.3f, %.3f, %.3f) (other joints stay, bones stretch)", when, bone, t[0], t[1], t[2])
        }
        let a = axis.count == 3 ? String(format: "(%.2f, %.2f, %.2f)", axis[0], axis[1], axis[2]) : "?"
        return String(format: "%@: %@ turned %.1f° around %@", when, bone, angle, a)
    }
}

public struct PoseKid: Codable, Hashable, Sendable {
    public var bone: String
    public var dpos: [Double]
    public var q: [Double]
    public init(bone: String, dpos: [Double], q: [Double]) { self.bone = bone; self.dpos = dpos; self.q = q }
}

public struct ModelEdits: Codable, Hashable, Sendable {
    public var joints: [JointEdit] = []
    public var props: [PropEdit] = []
    public var poses: [PoseEdit]? = nil
    public init(joints: [JointEdit] = [], props: [PropEdit] = [], poses: [PoseEdit]? = nil) { self.joints = joints; self.props = props; self.poses = poses }
    public var isEmpty: Bool { joints.isEmpty && props.isEmpty && (poses ?? []).isEmpty }
}

/// What the person added while looking at files in `show`: marks, annotated copies, and a message.
public struct ShowState: Codable, Sendable {
    public var landmarksSaved: String?                // "saved 2 to /path (mouth, left_eye)", added to the answer
    public var marks: [String: [Mark]] = [:]          // item key -> marks, in time order
    public var pins: [String: [Pin3D]] = [:]          // item key -> notes on a 3D model, in the order made
    public var edits: [String: ModelEdits]? = nil     // item key -> skeleton edits and prop moves (3D)
    public var poseSaved: [String: String]? = nil     // item key -> where its pose corrections were saved (file path)
    public var annotated: [String: String] = [:]      // item key -> path of the annotated PNG
    public var message: String = ""
    public var files: [String] = []                   // files the person attached to the message
    public init() {}

    public mutating func addMark(_ key: String, time: Double) -> Mark {
        let m = Mark(time: time)
        var list = marks[key] ?? []
        list.append(m)
        list.sort { $0.time < $1.time }
        marks[key] = list
        return m
    }
    public mutating func removeMark(_ key: String, id: UUID) { marks[key]?.removeAll { $0.id == id } }
    public mutating func setNote(_ key: String, id: UUID, note: String) {
        guard let i = marks[key]?.firstIndex(where: { $0.id == id }) else { return }
        marks[key]?[i].note = note
    }
}

public enum ShowAnswer {
    /// [look]
    /// clip.mp4: @0:02.4 "hand glitch"; @0:03.1 "cut here"
    /// face.png: annotated /path/face-annotated.png
    /// message
    public static func make(job: Job, state: ShowState) -> String {
        var lines = ["[\(job.id)]"]
        for it in job.sections.flatMap({ $0.items }) {
            var parts: [String] = []
            for m in state.marks[it.key] ?? [] {
                let n = m.note.trimmingCharacters(in: .whitespacesAndNewlines)
                parts.append(n.isEmpty ? "@\(m.timeText)" : "@\(m.timeText) \"\(n)\"")
            }
            parts += (state.pins[it.key] ?? []).map(\.text)
            if let e = state.edits?[it.key] { parts += e.joints.map(\.text) + e.props.map(\.text) }
            if !parts.isEmpty { lines.append("\(it.fileName ?? it.key): " + parts.joined(separator: "; ")) }
            if let a = state.annotated[it.key] { lines.append("\(it.fileName ?? it.key): annotated \(AnswerText.quoted(a))") }
            if let ps = state.edits?[it.key]?.poses, !ps.isEmpty {
                let n = PoseFile.merge(ps).count
                let saved = state.poseSaved?[it.key].map { "saved to \(AnswerText.quoted($0))" } ?? "not saved"
                lines.append("\(it.fileName ?? it.key): \(ps.count) pose correction\(ps.count == 1 ? "" : "s") (\(n) after merging repeated tweaks), \(saved)")
                lines += PoseFile.summary(ps)
            }
        }
        if let l = state.landmarksSaved { lines.append("landmarks: \(l)") }
        let m = state.message.trimmingCharacters(in: .whitespacesAndNewlines)
        if !m.isEmpty { lines.append(m) }
        if let a = AnswerText.attached(state.files) { lines.append(a) }
        return lines.joined(separator: "\n")
    }
}
