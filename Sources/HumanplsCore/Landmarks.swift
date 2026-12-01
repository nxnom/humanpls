import Foundation
import CryptoKit

/// Landmarks: named regions of a 3D model (eyes, mouth, a belt buckle...) that the person marked once with area notes
/// in `show --landmarks FILE` (every area note there is a landmark, named by its text). Saved next to the character so later tools can use them without asking again.
///
/// {"version": 1, "model": "/abs/hero.glb", "model_sha256": "...", "landmarks": {"mouth": {"bone": "mixamorig:Head",
///   "rest_center": [x, y, z], "rest_size": [w, h, d], "vertices": {"mesh": [12, 13]}, "noted_at": "Idle f30",
///   "updated": "2026-12-01T10:00:00Z"}}}
public enum Landmarks {
    /// The landmark name of an area note: its text as a key ("Belt buckle" -> belt_buckle, "left eye" -> left_eye).
    /// Nothing is guessed: write "left eye" when the side matters. Empty -> nil.
    public static func name(for note: String) -> String? {
        var t = note.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if t.hasPrefix("#") { t.removeFirst() }
        let n = t.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: "_")
        return n.isEmpty ? nil : n
    }

    /// The landmark names these notes are saved under.
    public static func names(_ pins: [Pin3D]) -> Set<String> {
        Set(pins.compactMap { p in p.size == nil ? nil : name(for: p.note) })
    }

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
        let areas = pins.compactMap { p -> (String, Pin3D)? in
            guard p.size != nil, let n = name(for: p.note) else { return nil }
            return (n, p)
        }
        guard !areas.isEmpty || !removing.isEmpty else { return [] }
        let sha = sha256(model) ?? ""
        var root: [String: Any] = [:]
        if let d = FileManager.default.contents(atPath: file), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           (j["model_sha256"] as? String) == sha {
            root = j
        }
        var marks = root["landmarks"] as? [String: Any] ?? [:]
        for n in removing where !areas.contains(where: { $0.0 == n }) { marks.removeValue(forKey: n) }
        let stamp = ISO8601DateFormatter().string(from: now)
        for (n, p) in areas {
            var m: [String: Any] = ["rest_center": p.rest ?? p.point ?? [], "rest_size": p.size ?? [], "updated": stamp,
                                    "noted_at": p.action.map { "\($0) f\(p.frame ?? 0)" } ?? "rest pose"]
            if let b = p.bone { m["bone"] = b }
            if let v = p.verts { m["vertices"] = v.mapValues { $0.sorted() } }
            marks[n] = m
        }
        root["version"] = 1; root["model"] = model; root["model_sha256"] = sha; root["landmarks"] = marks
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try FileManager.default.createDirectory(atPath: (file as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try data.write(to: URL(fileURLWithPath: file), options: .atomic)
        return areas.map(\.0)
    }
}
