import Foundation
import CryptoKit
import HumanplsCore

/// .fbx and .blend files are converted to GLB with headless Blender, because the viewer (three.js) reads glTF only.
/// The result goes into the app folder, named after the SHA-256 of the file, so a second show of the same file is
/// instant, and a changed file (same path, new content) is converted again.
@MainActor
enum ModelConverter {
    static let blenderKey = "blenderPath"
    /// Change this when the Blender script changes, so old cached GLBs are not used any more.
    static let scriptVersion = 1

    static var dir: String {
        let d = (Paths.support as NSString).appendingPathComponent("models")
        try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        return d
    }

    struct Failure: Error, CustomStringConvertible { let description: String }

    static func needsBlender(_ path: String) -> Bool { Kinds.needsBlender.contains((path as NSString).pathExtension.lowercased()) }

    /// $BLENDER (of the app, or of the last command that asked), /Applications/Blender.app, ~/Applications, then PATH.
    static func blender() -> String? {
        let fm = FileManager.default
        var tries: [String] = []
        if let e = ProcessInfo.processInfo.environment["BLENDER"], !e.isEmpty { tries.append(e) }
        if let d = UserDefaults.standard.string(forKey: blenderKey), !d.isEmpty { tries.append(d) }
        for root in ["/Applications", (NSHomeDirectory() as NSString).appendingPathComponent("Applications")] {
            tries.append("\(root)/Blender.app/Contents/MacOS/Blender")
            if let apps = try? fm.contentsOfDirectory(atPath: root) {        // Blender 4.2.app, Blender LTS.app ...
                for a in apps.sorted().reversed() where a.hasPrefix("Blender") && a.hasSuffix(".app") {
                    tries.append("\(root)/\(a)/Contents/MacOS/Blender")
                }
            }
        }
        let path = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        for d in path + ["/opt/homebrew/bin", "/usr/local/bin"] { tries.append((d as NSString).appendingPathComponent("blender")) }
        for t in tries {
            // $BLENDER may point at the .app
            let p = t.hasSuffix(".app") ? t + "/Contents/MacOS/Blender" : t
            if fm.isExecutableFile(atPath: p) { return p }
        }
        return nil
    }

    private static var running: [String: Task<String, Error>] = [:]

    /// The GLB to show for `path`: the file itself for .glb / .gltf, else the converted (cached) GLB.
    static func glb(for path: String) async throws -> String {
        guard needsBlender(path) else { return path }
        let hash = try await Task.detached(priority: .userInitiated) { try sha256(path) }.value
        let ext = (path as NSString).pathExtension.lowercased()
        let out = (dir as NSString).appendingPathComponent("\(hash)-\(ext)-v\(scriptVersion).glb")
        if FileManager.default.fileExists(atPath: out) {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: out)   // used: keep it longer
            return out
        }
        if let t = running[out] { return try await t.value }
        guard let blender = blender() else {
            throw Failure(description: "Blender is needed to show .\(ext) files. Install it in /Applications, or set $BLENDER.")
        }
        let script = (dir as NSString).appendingPathComponent("to_glb-v\(scriptVersion).py")
        if (try? String(contentsOfFile: script, encoding: .utf8)) != ModelAssets.blenderScript {
            try ModelAssets.blenderScript.write(toFile: script, atomically: true, encoding: .utf8)
        }
        let task = Task.detached(priority: .userInitiated) { () throws -> String in
            try runBlender(blender, script: script, src: path, out: out)
            return out
        }
        running[out] = task
        defer { running[out] = nil }
        return try await task.value
    }

    nonisolated static func sha256(_ path: String) throws -> String {
        guard let h = FileHandle(forReadingAtPath: path) else { throw Failure(description: "cannot read \(path)") }
        defer { try? h.close() }
        var sha = SHA256()
        while let d = try h.read(upToCount: 4 << 20), !d.isEmpty { sha.update(data: d) }
        return sha.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// blender -b [--factory-startup] [file.blend] --python to_glb.py -- SRC OUT. Writes OUT only when Blender succeeded.
    nonisolated static func runBlender(_ blender: String, script: String, src: String, out: String) throws {
        let tmp = out + ".part.glb"
        let log = out + ".log"
        try? FileManager.default.removeItem(atPath: tmp)
        FileManager.default.createFile(atPath: log, contents: nil)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: blender)
        // factory settings: the user's add-ons and startup file cannot change the result (the glTF exporter is built in)
        var a = ["-b", "--factory-startup"]
        if src.lowercased().hasSuffix(".blend") { a.append(src) }
        a += ["--python-exit-code", "3", "--python", script, "--", src, tmp]
        p.arguments = a
        let logHandle = FileHandle(forWritingAtPath: log)
        p.standardOutput = logHandle; p.standardError = logHandle
        p.standardInput = FileHandle.nullDevice
        try p.run()
        // 10 minutes is a lot for one file; a stuck Blender must not stay forever
        let deadline = Date().addingTimeInterval(600)
        while p.isRunning {
            if Date() > deadline { p.terminate(); break }
            Thread.sleep(forTimeInterval: 0.1)
        }
        p.waitUntilExit()
        try? logHandle?.close()
        if p.terminationStatus == 0, FileManager.default.fileExists(atPath: tmp) {
            try? FileManager.default.removeItem(atPath: out)
            try FileManager.default.moveItem(atPath: tmp, toPath: out)
            try? FileManager.default.removeItem(atPath: log)
            return
        }
        try? FileManager.default.removeItem(atPath: tmp)
        let text = (try? String(contentsOfFile: log, encoding: .utf8)) ?? ""
        let lines = text.split(separator: "\n").map(String.init)
        let errs = lines.filter { $0.contains("Error") || $0.contains("error:") || $0.hasPrefix("humanpls:") }
        let tail = (errs.isEmpty ? Array(lines.suffix(4)) : Array(errs.suffix(4))).joined(separator: "\n")
        throw Failure(description: "Blender could not convert \((src as NSString).lastPathComponent) (exit \(p.terminationStatus)).\n\(tail)\nLog: \(log)")
    }

    /// Delete converted files not used for two weeks.
    static func prune() {
        let cutoff = Date().addingTimeInterval(-14 * 86400)
        for n in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] where !n.hasSuffix(".py") {
            let p = (dir as NSString).appendingPathComponent(n)
            if let d = (try? FileManager.default.attributesOfItem(atPath: p))?[.modificationDate] as? Date, d < cutoff { try? FileManager.default.removeItem(atPath: p) }
        }
    }
}
