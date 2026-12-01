import Foundation
import CryptoKit

/// Landmarks: named regions of a 3D model (eyes, mouth...) that the person marked once with area notes in `show
/// --landmarks FILE`. Saved next to the character so later tools can use them without asking again.
///
/// {"version": 1, "model": "/abs/hero.glb", "model_sha256": "...", "landmarks": {"mouth": {"bone": "mixamorig:Head",
///   "rest_center": [x, y, z], "rest_size": [w, h, d], "vertices": {"mesh": [12, 13]}, "noted_at": "Idle f30",
///   "updated": "2026-12-01T10:00:00Z"}}}
public enum Landmarks {
    /// Names that are landmarks when written as the note. Any other name works with a leading "#" ("#belt_buckle").
    public static let known: Set<String> = [
        "left_eye", "right_eye", "eyes", "left_eyebrow", "right_eyebrow", "mouth", "nose", "chin", "forehead",
        "left_ear", "right_ear", "left_cheek", "right_cheek", "head", "hair", "neck", "chest", "belly", "back",
        "left_hand", "right_hand", "left_foot", "right_foot",
    ]

    /// "left eye" -> left_eye; "#Belt buckle" -> belt_buckle; "torn here" -> nil (a normal note)
    public static func name(for note: String) -> String? {
        var t = note.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let tagged = t.hasPrefix("#")
        if tagged { t.removeFirst() }
        let n = t.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: "_")
        guard !n.isEmpty else { return nil }
        return tagged || known.contains(n) ? n : nil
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
    public static func save(to file: String, model: String, pins: [Pin3D], now: Date = Date()) throws -> [String] {
        let areas = pins.compactMap { p -> (String, Pin3D)? in
            guard p.size != nil, let n = name(for: p.note) else { return nil }
            return (n, p)
        }
        guard !areas.isEmpty else { return [] }
        let sha = sha256(model) ?? ""
        var root: [String: Any] = [:]
        if let d = FileManager.default.contents(atPath: file), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           (j["model_sha256"] as? String) == sha {
            root = j
        }
        var marks = root["landmarks"] as? [String: Any] ?? [:]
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
