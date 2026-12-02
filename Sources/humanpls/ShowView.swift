import SwiftUI
import AppKit
import AVFoundation
import HumanplsCore

@MainActor
final class ShowModel: ObservableObject {
    let job: Job
    @Published var waiting: Bool
    var items: [Item] { job.sections.first?.items ?? [] }
    @Published var selected: Set<String> = []
    @Published var compareMode = 0          // 0 side by side, 1 flip
    @Published var showB = false
    @Published var state = ShowState() {
        didSet {
            if oldValue.pins != state.pins { saveLandmarks() }    // --landmarks: save at once, Send is not needed
            if oldValue.edits != state.edits { savePoses() }      // pose corrections: <model>.pose.json at once
        }
    }
    let store = AnnotationStore()
    var onFinish: (FinishAction, String) -> Void = { _, _ in }

    init(job: Job, waiting: Bool, state: ShowState? = nil) {
        self.job = job; self.waiting = waiting
        if let state {                                   // reopened from the history: the notes and marks are back
            self.state = state
            if let m = job.sections.first?.items.first(where: { $0.kind == .model }) { savedHere = Landmarks.names(state.pins[m.key] ?? []) }
        }
        let all = job.sections.first?.items ?? []
        if job.compare == true, all.contains(where: { $0.kind == .model }) {
            selected = Set(JobBuilder.compareGroup(all).map { $0.key })
        } else if job.compare == true {
            selected = Set(all.filter { $0.kind == .image }.prefix(2).map { $0.key })
        } else if let k = job.sections.first?.items.first?.key { selected = [k] }
    }

    /// Two images picked with Command-click: compare them.
    var comparePair: (Item, Item)? {
        let picked = items.filter { selected.contains($0.key) }
        guard picked.count == 2, picked.allSatisfy({ $0.kind == .image && fileExists($0.path) }) else { return nil }
        return (picked[0], picked[1])
    }

    /// Several items picked with Command-click, one of them a 3D model: one grid, one control bar.
    var modelGroup: [Item]? {
        let picked = items.filter { selected.contains($0.key) }
        guard picked.count >= 2, picked.contains(where: { $0.kind == .model }),
              picked.allSatisfy({ ($0.kind == .model || $0.kind == .image || $0.kind == .video) && fileExists($0.path) }) else { return nil }
        return JobBuilder.compareGroup(picked)
    }

    @Published var focusMark: UUID?

    /// The current play position of a video or audio item, in seconds.
    func currentTime(_ it: Item) -> Double {
        if it.kind == .url, let raw = it.url, let url = URL(string: raw), let kind = Kinds.remoteKind(of: raw) {
            if kind == .video || kind == .audio { return max(0, Cache.player(url).currentTime().seconds) }
            return 0
        }
        guard let p = it.path else { return 0 }
        if it.kind == .video { return max(0, Cache.player(p).currentTime().seconds) }
        return Cache.audioModel(p).player?.currentTime ?? 0
    }
    func addMark(_ it: Item, time: Double? = nil) {
        let m = state.addMark(it.key, time: time ?? currentTime(it))
        focusMark = m.id
    }
    func seek(_ it: Item, to t: Double) {
        if it.kind == .url, let raw = it.url, let url = URL(string: raw), let kind = Kinds.remoteKind(of: raw), kind == .video || kind == .audio {
            let p = Cache.player(url); p.pause(); p.seek(to: CMTime(seconds: t, preferredTimescale: 600)); return
        }
        guard let p = it.path else { return }
        if it.kind == .video {
            let pl = Cache.player(p)
            pl.pause()
            pl.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        } else if let a = Cache.audioModel(p).player {
            a.currentTime = t
            Cache.audioModel(p).progress = a.duration > 0 ? t / a.duration : 0
        }
    }

    var current: Item? { items.first { selected.contains($0.key) } ?? items.first }
    var index: Int { items.firstIndex { $0.key == current?.key } ?? 0 }
    func move(_ d: Int) { guard !items.isEmpty else { return }; selected = [items[min(items.count - 1, max(0, index + d))].key] }

    var text: String { ShowAnswer.make(job: job, state: state) }

    /// Pose corrections of each 3D model: written next to the model right away (also when the window is closed without Send).
    func savePoses() {
        var saved = state.poseSaved ?? [:]
        for it in items where it.kind == .model {
            guard let path = it.path, let ps = state.edits?[it.key]?.poses, !ps.isEmpty else { continue }
            if let r = try? PoseFile.save(model: path, edits: ps) { saved[it.key] = r.file }
        }
        if saved != (state.poseSaved ?? [:]) { state.poseSaved = saved }
    }

    /// show --landmarks: write the named area notes to the file right away (also when the window is closed without
    /// Send). A landmark note deleted or renamed here is taken out of the file again.
    private var savedHere: Set<String> = []
    func saveLandmarks() {
        guard let file = job.landmarks, let m = items.first(where: { $0.kind == .model }), let path = m.path else { return }
        let pins = state.pins[m.key] ?? []
        let now = Landmarks.names(pins)
        do {
            try Landmarks.save(to: file, model: path, pins: pins, removing: savedHere.subtracting(now))
            savedHere = now
            state.landmarksSaved = now.isEmpty ? "none in this window (Note tool: click a spot, or Paint tool: paint an area, and name it: eye, mouth, thumb tip...)"
                : "saved \(now.sorted().joined(separator: ", ")) to \(AnswerText.quoted(file))"
        } catch { state.landmarksSaved = "could not save \(AnswerText.quoted(file)): \(error.localizedDescription)" }
    }

    func quickLook() { QuickLook.shared.show(items.compactMap { $0.path }, index: index) }

    func finish(_ a: FinishAction) {
        QuickLook.shared.close()
        if a != .cancel {
            for it in items where it.kind == .image {
                if let p = it.path, store.has(p), let out = store.export(p) { state.annotated[it.key] = out }
            }
            saveLandmarks()
        }
        onFinish(a, text)
    }
}

struct Thumb: View {
    let item: Item
    @State var img: NSImage? = nil
    @ObservedObject var watch = FileWatch.shared
    var body: some View {
        Color.black.opacity(0.25)
            .overlay {
                ZStack {
                    if let img { Image(nsImage: img).resizable().scaledToFit() }
                    else if item.kind == .url, let raw = item.url, Kinds.remoteKind(of: raw) == .image, let url = URL(string: raw) {
                        AsyncImage(url: url) { phase in
                            if case .success(let image) = phase { image.resizable().scaledToFit() }
                        }
                    }
                    switch item.kind {
                    case .video: Image(systemName: "play.fill").foregroundStyle(.white.opacity(0.9)).shadow(radius: 2)
                    case .audio: Image(systemName: "waveform").font(.title3).foregroundStyle(.secondary)
                    case .markdown, .text, .code, .html: Image(systemName: "doc.text").font(.title3).foregroundStyle(.secondary)
                    case .url:
                        if let raw = item.url, Kinds.remoteKind(of: raw) == .image { EmptyView() }
                        else { Image(systemName: "link").font(.title3).foregroundStyle(.secondary) }
                    case .file: Image(systemName: "doc").font(.title3).foregroundStyle(.secondary)
                    case .pdf: Image(systemName: "doc.richtext").font(.title3).foregroundStyle(.secondary)
                    case .model: Image(systemName: "cube.transparent").font(.title3).foregroundStyle(.secondary)
                    default: EmptyView()
                    }
                }
            }
            .clipped()
            .task(id: "\(item.key) \(watch.version(item.path)) \(item.url ?? "")") {
                if item.kind == .url, let raw = item.url, Kinds.remoteKind(of: raw) == .image { return }
                guard let p = item.path else { return }
                if let c = item.crop { img = await Cache.cell(p, c, maxPixel: 300) }
                else if item.kind == .image { img = await Cache.thumb(p, maxPixel: 300) }
                else if item.kind == .video { img = await Cache.poster(p) }
            }
    }
}

enum Info {
    @MainActor static var cache: [String: String] = [:]
    @MainActor static func make(_ it: Item) async -> String {
        guard let path = it.path else { return "" }
        if let c = cache[path] { return c }
        var parts: [String] = []
        if let sz = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.fileSizeKey]).fileSize {
            parts.append(ByteCountFormatter.string(fromByteCount: Int64(sz), countStyle: .file))
        }
        if it.kind == .image, let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
           let pr = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let w = pr[kCGImagePropertyPixelWidth] as? Int, let h = pr[kCGImagePropertyPixelHeight] as? Int {
            parts.append("\(w) × \(h)")
        }
        if it.kind == .video || it.kind == .audio,
           let d = try? await AVURLAsset(url: URL(fileURLWithPath: path)).load(.duration).seconds, d.isFinite {
            parts.append(fmtTime(d))
        }
        let t = parts.joined(separator: " · ")
        cache[path] = t
        return t
    }
}

struct InfoText: View {
    let item: Item
    @State var text = ""
    @ObservedObject var watch = FileWatch.shared
    var body: some View {
        Text(text).font(.caption).foregroundStyle(.secondary).task(id: "\(item.key) \(watch.version(item.path))") { text = await Info.make(item) }
    }
}

struct AudioViewer: View {
    let path: String
    @ObservedObject var m: AudioModel
    init(path: String) { self.path = path; _m = ObservedObject(wrappedValue: Cache.audioModel(path)) }
    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            GeometryReader { g in
                Wave(bars: m.bars, progress: m.progress).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onEnded { v in m.seek(min(1, max(0, v.location.x / g.size.width))) })
            }.frame(height: 140).padding(.horizontal, 40)
            HStack(spacing: 16) {
                Button { m.toggle() } label: { Image(systemName: m.playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 54)) }
                    .buttonStyle(.plain).foregroundStyle(Color.accentColor)
                Text("\(fmtTime(m.progress * m.duration)) / \(fmtTime(m.duration))").font(.title3.monospacedDigit()).foregroundStyle(.secondary)
            }
            Spacer()
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await m.loadBars() }
        .onDisappear { m.stop() }
    }
}

/// Notes at moments in a video or audio file. They go into the answer as `@0:02.4 "note"`.
struct MarksPanel: View {
    @ObservedObject var model: ShowModel
    let item: Item
    @FocusState var focus: UUID?

    var marks: [Mark] { model.state.marks[item.key] ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Marks").font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                Text("press M at the moment you want to note").font(.caption).foregroundStyle(.tertiary)
                Spacer()
                Button { model.addMark(item) } label: { Label("Add mark here", systemImage: "flag") }.controlSize(.small)
            }
            if !marks.isEmpty {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(marks) { m in
                            HStack(spacing: 8) {
                                Button(m.timeText) { model.seek(item, to: m.time) }
                                    .font(.system(.callout, design: .monospaced)).buttonStyle(.link).help("Jump to this time")
                                TextField("What is wrong or good here?", text: Binding(
                                    get: { m.note }, set: { model.state.setNote(item.key, id: m.id, note: $0) }))
                                    .textFieldStyle(.roundedBorder).focused($focus, equals: m.id)
                                Button { model.state.removeMark(item.key, id: m.id) } label: { Image(systemName: "trash") }
                                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Remove")
                            }
                        }
                    }
                }.frame(maxHeight: 130)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8).background(.bar)
        .onChange(of: model.focusMark) { _, id in
            if let id, marks.contains(where: { $0.id == id }) { focus = id; model.focusMark = nil }
        }
    }
}

/// Two images next to each other (zoom and position stay in sync), or one place where F flips between them.
struct CompareView: View {
    @ObservedObject var model: ShowModel
    let a: Item
    let b: Item
    @State var hub = SyncHub()

    func tag(_ letter: String, _ it: Item) -> some View {
        Text("\(letter)  \(it.fileName ?? "")").font(.caption.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 3).background(Color.black.opacity(0.55), in: Capsule())
            .padding(8).allowsHitTesting(false)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $model.compareMode) { Text("Side by side").tag(0); Text("Flip").tag(1) }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 200)
                if model.compareMode == 1 {
                    Button { model.showB.toggle() } label: { Label("Flip", systemImage: "arrow.left.arrow.right") }.controlSize(.small)
                    Text("showing \(model.showB ? "B" : "A")").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }.padding(.horizontal, 10).padding(.vertical, 6).background(.bar)
            if model.compareMode == 0 {
                HStack(spacing: 1) {
                    Fresh(path: a.path) { ZoomImage(path: a.path ?? "", hub: hub) }.overlay(alignment: .topLeading) { tag("A", a) }
                    Fresh(path: b.path) { ZoomImage(path: b.path ?? "", hub: hub) }.overlay(alignment: .topLeading) { tag("B", b) }
                }.background(Color.black)
            } else {
                Fresh(path: (model.showB ? b : a).path) { ZoomImage(path: (model.showB ? b : a).path ?? "") }
                    .overlay(alignment: .topLeading) { tag(model.showB ? "B" : "A", model.showB ? b : a) }
            }
        }
        .id("\(a.key)\(b.key)\(model.compareMode)")
    }
}

struct ShowRoot: View {
    @ObservedObject var model: ShowModel

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                List(model.items, selection: $model.selected) { it in
                    HStack(spacing: 10) {
                        Thumb(item: it).frame(width: 52, height: 36).clipShape(RoundedRectangle(cornerRadius: 5))
                        Text(it.fileName ?? it.key).lineLimit(1).font(.callout)
                    }.tag(it.key).padding(.vertical, 2).modifier(CopyMenu(item: it))
                }.listStyle(.sidebar).frame(minWidth: 190, idealWidth: 220, maxWidth: 260)
                VStack(spacing: 0) {
                    if let pair = model.comparePair {
                        CompareView(model: model, a: pair.0, b: pair.1)
                        Text("F flips A and B  ·  ⌘-click another image to change the pair, or click one image to go back")
                            .font(.caption).foregroundStyle(.secondary).padding(6).frame(maxWidth: .infinity).background(.bar)
                    } else if let group = model.modelGroup {
                        ModelStage(items: group, pins: $model.state.pins, edits: $model.state.edits, landmarks: model.job.landmarks != nil).id(group.map(\.key).joined())
                        Text("One control bar for all: same Action, time and camera  ·  ⌘-click to add or remove items  ·  click one item to go back")
                            .font(.caption).foregroundStyle(.secondary).padding(6).frame(maxWidth: .infinity).background(.bar)
                    } else if let it = model.current {
                        ItemViewer(item: it, store: model.store, onMark: { t in model.addMark(it, time: t) }, pins: $model.state.pins, edits: $model.state.edits, landmarks: model.job.landmarks != nil).id(it.key)
                        if it.kind == .video || it.kind == .audio || (it.kind == .url && (Kinds.remoteKind(of: it.url ?? "") == .video || Kinds.remoteKind(of: it.url ?? "") == .audio)) { MarksPanel(model: model, item: it) }
                        Text(hint(it)).font(.caption).foregroundStyle(.secondary).padding(6).frame(maxWidth: .infinity).background(.bar)
                    }
                }.frame(minWidth: 520)
            }
            Divider()
            HStack(spacing: 10) {
                if let it = model.current {
                    Text(it.fileName ?? "").font(.callout.weight(.medium)).lineLimit(1)
                    InfoText(item: it)
                }
                Spacer()
                Button { model.quickLook() } label: { Label("Quick Look", systemImage: "eye") }
                    .keyboardShortcut("y", modifiers: .command).controlSize(.small)
                if let it = model.current, it.kind == .image, let p = it.path { InfoButton(path: p) }
                if let it = model.current, let p = it.path {
                    Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)]) }.fixedSize()
                    Menu {
                        Button("Copy file path") { Sender.copy(p) }
                    } label: { Label("Copy file", systemImage: "doc.on.clipboard") } primaryAction: { Sender.copyItem(it) }
                        .menuStyle(.button).fixedSize()
                        .help("Copy the file, like ⌘C in Finder: paste it in Finder, Slack, Mail and so on (⌘C). The arrow has Copy file path.")
                }
                NoteField(placeholder: "Message for the agent (optional)", text: $model.state.message, minLines: 1, maxLines: 4, files: $model.state.files).frame(minWidth: 160, maxWidth: 360)
                Button { model.finish(.copy) } label: {
                    Label("Copy answer", systemImage: "doc.on.doc")
                }.keyboardShortcut("c", modifiers: [.command, .shift]).help("Copy the answer text and close this popup (⇧⌘C)").fixedSize()
                Button(model.waiting ? "Send answer" : "Send") { model.finish(.send) }
                    .keyboardShortcut(.return, modifiers: .command).buttonStyle(.borderedProminent)
            }.padding(10)
        }
        .focusable().focusEffectDisabled()
        .onCopyCommand { model.current.map(copyProviders) ?? [] }
        .onKeyPress(phases: .down) { k in
            if isTypingInTextField() { return .ignored }
            if k.characters.lowercased() == "m", let it = model.current, it.kind == .audio { model.addMark(it); return .handled }
            if k.characters.lowercased() == "f", model.comparePair != nil { model.showB.toggle(); return .handled }
            if k.characters == " ", let it = model.current, it.kind != .video, it.kind != .audio, it.kind != .model { model.quickLook(); return .handled }
            return .ignored
        }
    }

    /// Command-C (when no text field has the focus) copies the file of the option on screen.
    func copyProviders(_ it: Item) -> [NSItemProvider] {
        let path = it.crop != nil ? (it.path.flatMap { CellExporter.export(path: $0, crop: it.crop!, row: it.cellRow, col: it.cellCol) }) : it.path
        guard let path, let p = NSItemProvider(contentsOf: URL(fileURLWithPath: path)) else { return [] }
        return [p]
    }

    func hint(_ it: Item) -> String {
        switch it.kind {
        case .model: return "Drag, ⌘+drag or two fingers to orbit  ·  scroll or pinch to zoom  ·  right-drag, Shift+scroll or the hand to pan  ·  Space play  ·  ← → one frame  ·  ⌘Z undo  ·  ⌘-click more models, an image or a video to compare"
        case .image: return "Pinch or scroll to zoom  ·  pick the hand to move  ·  double-click: fit / 100%  ·  ⌘-click a second image to compare"
        case .video: return "J ◀◀   K pause   L ▶▶   (press again for faster)   ·   ← → one frame   ·   Space play   ·   M mark"
        case .audio: return "Click the waveform to seek   ·   M mark"
        case .url where Kinds.remoteKind(of: it.url ?? "") == .video: return "J ◀◀   K pause   L ▶▶   ·   ← → one frame   ·   Space play   ·   M mark"
        case .url where Kinds.remoteKind(of: it.url ?? "") == .audio: return "Use the player controls   ·   M mark"
        default: return ""
        }
    }
}
