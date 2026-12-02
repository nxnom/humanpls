import Foundation
import CryptoKit

/// Landmarks: named points and regions of a 3D model (eyes, mouth, a finger joint...) that the person marked once in
/// `show --landmarks FILE`: a clicked point or a painted area with a name is a landmark, named by its text. Saved next to the character so later tools can use them without asking again.
///
/// {"version": 1, "model": "/abs/hero.glb", "model_sha256": "...", "landmarks": {"mouth": {"kind": "area", "id": "<uuid>",
///   "bone": "mixamorig:Head", "rest_center": [x, y, z], "rest_size": [w, h, d], "vertices": {"mesh": [12, 13]}, "noted_at": "Idle f30",
///   "rest_center_gltf": [x, y, z], "rest_points_gltf": {"mesh": [[x, y, z], ...]}, "updated": "2026-12-01T10:00:00Z"}}}
/// rest_center / rest_size: the viewer's model space (feet at y = 0, centered). *_gltf: the file's own coordinates
/// (glTF, Y up; in Blender (x, -z, y)), the bind pose of each vertex: the same whatever frame or view it was marked in,
/// so a tool can also find the vertices by position in another export of the same model (the .blend, an FBX).
public enum Landmarks {
    /// The landmark name of an area note: its text as a key ("Belt buckle" -> belt_buckle, "left eye" -> left_eye).
    /// Nothing is guessed: write "left eye" when the side matters. Empty -> nil.
    public static func name(for note: String) -> String? {
        var t = note.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if t.hasPrefix("#") { t.removeFirst() }
        let n = t.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: "_")
        return n.isEmpty ? nil : n
    }

    /// The notes that are landmarks, with the name each one is saved under: every named note with a spot on the model
    /// (a clicked point or a painted area). A name used again gets _2, _3 in the order the notes were made, so a
    /// duplicate never overwrites another landmark.
    public static func named(_ pins: [Pin3D]) -> [(String, Pin3D)] {
        var seen: [String: Int] = [:]
        return pins.compactMap { p in
            guard p.point != nil || p.size != nil, let n = name(for: p.note) else { return nil }
            seen[n, default: 0] += 1
            let k = seen[n]!
            return (k > 1 ? "\(n)_\(k)" : n, p)
        }
    }

    /// The landmark names these notes are saved under.
    public static func names(_ pins: [Pin3D]) -> Set<String> { Set(named(pins).map(\.0)) }

    public static func sha256(_ path: String) -> String? {
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        while let d = try? h.read(upToCount: 1 << 20), !d.isEmpty { hasher.update(data: d) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Merge the area notes with landmark names into the file (other landmarks in it stay). Returns the saved names.
    /// A file made for another model (different hash) is replaced, because its vertex numbers would be wrong.
    @discardableResult
    /// removing: names to take out of the file (landmark notes that were deleted or renamed in this window).
    public static func save(to file: String, model: String, pins: [Pin3D], removing: Set<String> = [], now: Date = Date()) throws -> [String] {
        let areas = named(pins)
        guard !areas.isEmpty || !removing.isEmpty else { return [] }
        let sha = sha256(model) ?? ""
        var root: [String: Any] = [:]
        if let d = FileManager.default.contents(atPath: file), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           (j["model_sha256"] as? String) == sha {
            root = j
        }
        var marks = root["landmarks"] as? [String: Any] ?? [:]
        for n in removing where !areas.contains(where: { $0.0 == n }) { marks.removeValue(forKey: n) }
        // a note saved before under another name (renamed): the old entry with the same id goes
        let ids = Set(areas.compactMap { $0.1.uid })
        for (k, v) in marks { if let id = (v as? [String: Any])?["id"] as? String, ids.contains(id), !areas.contains(where: { $0.0 == k }) { marks.removeValue(forKey: k) } }
        let stamp = ISO8601DateFormatter().string(from: now)
        for (n, p) in areas {
            var m: [String: Any] = ["rest_center": p.rest ?? p.point ?? [], "kind": p.size == nil ? "point" : "area", "updated": stamp,
                                    "noted_at": p.when]
            if let z = p.size { m["rest_size"] = z }
            if let u = p.uid { m["id"] = u }
            if let b = p.bone { m["bone"] = b }
            if let o = p.object { m["object"] = o }
            if let v = p.verts { m["vertices"] = v.mapValues { $0.sorted() } }
            if let g = p.restG { m["rest_center_gltf"] = g }
            if let r = p.restPts { m["rest_points_gltf"] = r }   // the same order as vertices (sorted in the page)
            marks[n] = m
        }
        root["version"] = 1; root["model"] = model; root["model_sha256"] = sha; root["landmarks"] = marks
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try FileManager.default.createDirectory(atPath: (file as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try data.write(to: URL(fileURLWithPath: file), options: .atomic)
        return areas.map(\.0)
    }
}
