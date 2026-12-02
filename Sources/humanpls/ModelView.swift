import SwiftUI
import AppKit
import WebKit
import UniformTypeIdentifiers
import HumanplsCore

// MARK: what the page gets

/// One panel of the 3D page: a model, or an image or video next to the models.
struct ModelPanel: Encodable, Equatable {
    var key: String
    var kind: String                  // model, image, video
    var label: String
    var url: String                   // relative to the page: f/<absolute path>
    var size: Int?                    // the file the person gave
    var convertedSize: Int?           // the GLB Blender made from it
    var sha256: String?               // a model's version (landmarks belong to this exact file)
    var error: String?
    var pins: [Pin3D]?                // notes made before (the page shows them again after a reload)
    var edits: ModelEdits?            // skeleton edits and prop moves made before
}

struct ModelPageConfig: Encodable, Equatable {
    var panels: [ModelPanel]
    var action: String?
    var notes = false                 // Note / Note frame buttons: only where the notes go into an answer (show)
    var landmarks = false             // show --landmarks: named area notes are saved as landmarks on Send
}

/// The 3D page and its files come from this URL scheme: the page, three.js, config.json, and /f/<absolute path>
/// for the files of the panels (only inside their folders and the app's converted-model folder).
/// Range requests are answered, so a video can seek.
@MainActor
final class ModelScheme: NSObject, WKURLSchemeHandler {
    static let scheme = "humanpls3d"
    static let page = URL(string: "\(scheme)://app/index.html")!
    var config = Data("{}".utf8)
    var roots: [String] = []
    private var stopped = Set<ObjectIdentifier>()

    static func fileURL(_ path: String) -> String {
        "f" + (path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path)
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        let path = url.path
        switch path {
        case "/", "/index.html": reply(task, url, Data(ModelAssets.page.utf8), "text/html")
        case "/three.js": reply(task, url, Data(ModelAssets.three.utf8), "text/javascript")
        case "/config.json": reply(task, url, config, "application/json")
        default:
            guard path.hasPrefix("/f/") else { return notFound(task, url) }
            let file = (String(path.dropFirst(2)) as NSString).standardizingPath
            // both sides the same form: standardizingPath turns /private/tmp into /tmp, and removes "..".
            guard roots.contains(where: { let r = ($0 as NSString).standardizingPath; return file.hasPrefix(r.hasSuffix("/") ? r : r + "/") }),
                  let data = try? Data(contentsOf: URL(fileURLWithPath: file), options: .mappedIfSafe) else { return notFound(task, url) }
            let type = UTType(filenameExtension: (file as NSString).pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            if let range = task.request.value(forHTTPHeaderField: "Range"), let r = Self.parse(range, count: data.count) {
                let body = data.subdata(in: r)
                let resp = HTTPURLResponse(url: url, statusCode: 206, httpVersion: "HTTP/1.1", headerFields: [
                    "Content-Type": type, "Content-Length": "\(body.count)", "Accept-Ranges": "bytes",
                    "Content-Range": "bytes \(r.lowerBound)-\(r.upperBound - 1)/\(data.count)"])!
                task.didReceive(resp); task.didReceive(body); task.didFinish()
            } else {
                reply(task, url, data, type)
            }
        }
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) { stopped.insert(ObjectIdentifier(task)) }

    private func reply(_ task: any WKURLSchemeTask, _ url: URL, _ data: Data, _ type: String) {
        guard !stopped.contains(ObjectIdentifier(task)) else { return }
        let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
            "Content-Type": type, "Content-Length": "\(data.count)", "Accept-Ranges": "bytes", "Cache-Control": "no-store"])!
        task.didReceive(resp); task.didReceive(data); task.didFinish()
    }

    private func notFound(_ task: any WKURLSchemeTask, _ url: URL) {
        guard !stopped.contains(ObjectIdentifier(task)) else { return }
        task.didReceive(HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: [:])!)
        task.didFinish()
    }

    /// "bytes=100-199", "bytes=100-", "bytes=-500" -> the byte range, clamped to the file.
    nonisolated static func parse(_ header: String, count: Int) -> Range<Int>? {
        guard count > 0, header.hasPrefix("bytes=") else { return nil }
        let spec = header.dropFirst(6).split(separator: ",").first.map(String.init) ?? ""
        let parts = spec.split(separator: "-", omittingEmptySubsequences: false).map { String($0).trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2 else { return nil }
        if parts[0].isEmpty, let n = Int(parts[1]) { return max(0, count - n)..<count }
        guard let a = Int(parts[0]), a < count else { return nil }
        let b = Int(parts[1]).map { min($0, count - 1) } ?? count - 1
        return b >= a ? a..<(b + 1) : nil
    }
}

/// The web view with the 3D page. JavaScript is on: the page is our own, and it can only load from our scheme.
struct ModelWeb: NSViewRepresentable {
    let config: ModelPageConfig
    let roots: [String]
    var onReady: ((WKWebView) -> Void)? = nil
    var onPins: (([String: [Pin3D]]) -> Void)? = nil
    var onEdits: (([String: ModelEdits]) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        let scheme = context.coordinator.scheme
        cfg.setURLSchemeHandler(scheme, forURLScheme: ModelScheme.scheme)
        cfg.userContentController.add(context.coordinator, name: "hp")
        cfg.mediaTypesRequiringUserActionForPlayback = []
        let w = WKWebView(frame: .zero, configuration: cfg)
        w.setValue(false, forKey: "drawsBackground")
        w.isInspectable = true
        w.navigationDelegate = context.coordinator
        context.coordinator.onReady = onReady
        context.coordinator.onPins = onPins
        context.coordinator.onEdits = onEdits
        load(w, context.coordinator)
        return w
    }

    func updateNSView(_ w: WKWebView, context: Context) {
        context.coordinator.onReady = onReady
        context.coordinator.onPins = onPins
        context.coordinator.onEdits = onEdits
        if context.coordinator.loaded != config { load(w, context.coordinator) }
    }

    private func load(_ w: WKWebView, _ c: Coordinator) {
        c.loaded = config
        c.scheme.config = (try? JSONEncoder().encode(config)) ?? Data("{}".utf8)
        c.scheme.roots = roots
        w.load(URLRequest(url: ModelScheme.page))
    }

    static func dismantleNSView(_ w: WKWebView, coordinator: Coordinator) {
        w.configuration.userContentController.removeScriptMessageHandler(forName: "hp")
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let scheme = ModelScheme()
        var loaded: ModelPageConfig?
        var onReady: ((WKWebView) -> Void)?
        var onPins: (([String: [Pin3D]]) -> Void)?
        var onEdits: (([String: ModelEdits]) -> Void)?

        func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) {
            guard let d = m.body as? [String: Any] else { return }
            if d["type"] as? String == "error" {
                FileHandle.standardError.write(Data("humanpls 3d: \(d["message"] ?? "")\n".utf8))
            }
            if d["type"] as? String == "ready", let w = m.webView { onReady?(w) }
            if d["type"] as? String == "pins", let raw = d["pins"],
               let data = try? JSONSerialization.data(withJSONObject: raw),
               let pins = try? JSONDecoder().decode([String: [Pin3D]].self, from: data) { onPins?(pins) }
            if d["type"] as? String == "edits", let raw = d["edits"],
               let data = try? JSONSerialization.data(withJSONObject: raw),
               let e = try? JSONDecoder().decode([String: ModelEdits].self, from: data) { onEdits?(e) }
        }

        func webView(_ w: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            // only our own page; a link (there are none) would open in the browser
            if action.request.url?.scheme == ModelScheme.scheme { decisionHandler(.allow); return }
            if let u = action.request.url, u.scheme == "http" || u.scheme == "https" { NSWorkspace.shared.open(u) }
            decisionHandler(.cancel)
        }
    }
}

// MARK: SwiftUI

/// Turns items into page panels: converts .fbx / .blend with Blender (cached), then shows the page.
@MainActor
final class ModelLoad: ObservableObject {
    struct Step: Identifiable { let id: String; let name: String; var state: String; var failed = false }
    @Published var steps: [Step] = []
    @Published var config: ModelPageConfig?
    @Published var roots: [String] = []

    func prepare(_ items: [Item], pins: [String: [Pin3D]] = [:], edits: [String: ModelEdits] = [:], notes: Bool = false, landmarks: Bool = false) async {
        config = nil
        steps = items.filter { $0.kind == .model && ModelConverter.needsBlender($0.path ?? "") }
            .map { Step(id: $0.key, name: $0.fileName ?? $0.key, state: "waiting") }
        var panels: [ModelPanel] = []
        var roots = Set<String>()
        for it in items {
            guard let path = it.path else { continue }
            let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int
            roots.insert((path as NSString).deletingLastPathComponent)
            var panel = ModelPanel(key: it.key, kind: "model", label: it.answerName ?? it.fileName ?? it.key, url: ModelScheme.fileURL(path), size: size)
            panel.pins = pins[it.key]
            panel.edits = edits[it.key]
            switch it.kind {
            case .image: panel.kind = "image"
            case .video: panel.kind = "video"
            case .model:
                if landmarks { panel.sha256 = Landmarks.sha256(path) }
                if ModelConverter.needsBlender(path) {
                    set(it.key, "converting with Blender…")
                    do {
                        let glb = try await ModelConverter.glb(for: path)
                        if Task.isCancelled { return }
                        panel.url = ModelScheme.fileURL(glb)
                        panel.convertedSize = (try? FileManager.default.attributesOfItem(atPath: glb))?[.size] as? Int
                        roots.insert((glb as NSString).deletingLastPathComponent)
                        set(it.key, "done")
                    } catch {
                        panel.error = "\(error)"
                        set(it.key, "\(error)", failed: true)
                    }
                }
            default: continue
            }
            panels.append(panel)
        }
        if Task.isCancelled { return }
        self.roots = Array(roots)
        config = ModelPageConfig(panels: panels, notes: notes, landmarks: landmarks)
    }

    private func set(_ key: String, _ state: String, failed: Bool = false) {
        if let i = steps.firstIndex(where: { $0.id == key }) { steps[i].state = state; steps[i].failed = failed }
    }
}

/// One 3D model, or several models (and images, videos) in a grid with one shared control bar.
struct ModelStage: View {
    let items: [Item]
    /// show: notes the person pins on the models go here (and into the answer). nil: no Note buttons (pick).
    var pins: Binding<[String: [Pin3D]]>? = nil
    var edits: Binding<[String: ModelEdits]?>? = nil
    var landmarks = false
    @StateObject private var load = ModelLoad()
    @ObservedObject private var watch = FileWatch.shared

    var body: some View {
        ZStack {
            if let config = load.config {
                ModelWeb(config: config, roots: load.roots, onPins: pins.map { b in { new in
                    var all = b.wrappedValue
                    for it in items { all[it.key] = new[it.key] }   // only the items of this page
                    b.wrappedValue = all.filter { !$0.value.isEmpty }
                } }, onEdits: edits.map { b in { new in
                    var all = b.wrappedValue ?? [:]
                    for it in items { all[it.key] = new[it.key] }
                    let kept = all.filter { !$0.value.isEmpty }
                    b.wrappedValue = kept.isEmpty ? nil : kept
                } })
            } else {
                VStack(spacing: 10) {
                    ProgressView()
                    ForEach(load.steps) { s in
                        HStack(spacing: 6) {
                            Text(s.name).font(.callout.weight(.medium))
                            Text(s.state).font(.callout).foregroundStyle(s.failed ? .red : .secondary).lineLimit(3)
                        }
                    }
                    if !load.steps.isEmpty {
                        Text("The first time takes a few seconds. The result is kept, so the next time is instant.")
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                }.padding(30)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        // a file written again (same path) is loaded again
        .task(id: items.map { "\($0.key)\($0.path ?? "")\(watch.version($0.path))" }.joined(separator: "|")) {
            await load.prepare(items, pins: pins?.wrappedValue ?? [:], edits: edits?.wrappedValue ?? [:], notes: pins != nil, landmarks: landmarks)
        }
    }
}

/// A 3D option in `pick`: a sheet with the full viewer.
struct ModelSheet: View {
    let item: Item
    let title: String
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(spacing: 0) {
            HStack { Text(title).font(.headline); Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.escape, modifiers: []) }.padding(10)
            Divider()
            ModelStage(items: [item])
        }.frame(minWidth: 900, minHeight: 640)
    }
}

// MARK: developer check

/// `humanpls snapshot3d OUT.png [--js CODE] FILE...`: opens the 3D viewer in a window for a moment (no app, no socket),
/// waits until the models are loaded, runs CODE in the page, saves a picture and prints what is loaded. For tests.
@MainActor
enum Snapshot3D {
    static var window: NSWindow?

    static func run(_ argv: [String]) -> Never {
        var files: [String] = [], js: String?, out: String?, notes = false, landmarks = false
        var i = 0
        while i < argv.count {
            if argv[i] == "--js", i + 1 < argv.count { js = argv[i + 1]; i += 2; continue }
            if argv[i] == "--notes" { notes = true; i += 1; continue }               // Note / Paint tools on (as in show)
            if argv[i] == "--landmarks" { notes = true; landmarks = true; i += 1; continue }
            if out == nil { out = argv[i] } else { files.append(argv[i]) }
            i += 1
        }
        guard let out, !files.isEmpty, let job = try? JobBuilder().show(id: "snapshot", title: "snapshot", paths: files) else {
            FileHandle.standardError.write(Data("usage: humanpls snapshot3d OUT.png [--js CODE] [--notes] [--landmarks] FILE...\n".utf8)); exit(2)
        }
        let items = job.sections[0].items
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let load = ModelLoad()
        Task { @MainActor in
            await load.prepare(items, notes: notes, landmarks: landmarks)
            for s in load.steps where s.failed { print("convert \(s.name): \(s.state)") }
            guard let config = load.config else { exit(1) }
            let w = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 1200, height: 760), styleMask: [.titled], backing: .buffered, defer: false)
            let view = ModelWeb(config: config, roots: load.roots) { web in
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1))
                    if let js { _ = try? await web.evaluateJavaScript(js); try? await Task.sleep(for: .seconds(1)) }
                    if let d = try? await web.evaluateJavaScript("HP_DEBUG()") as? String { print(d) }
                    let img = try? await web.takeSnapshot(configuration: nil)
                    if let img, let tiff = img.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                        try? png.write(to: URL(fileURLWithPath: out)); print("wrote \(out)")
                    } else { print("no snapshot") }
                    exit(0)
                }
            }
            w.contentView = NSHostingView(rootView: view.frame(width: 1200, height: 760))
            w.orderFrontRegardless()
            window = w
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 120) { print("timeout"); exit(3) }
        app.run()
        exit(0)
    }
}
