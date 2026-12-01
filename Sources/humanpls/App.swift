import SwiftUI
import AppKit
import HumanplsCore
import ApplicationServices

// MARK: one popup window

/// The first click on an inactive popup must also act (select, press a button), not only focus the window.
final class FirstMouseHostingView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Popups share one window as tabs. AppKit offers a key shortcut (Command-Return = Send, Shift-Command-C = Copy) to the
/// windows of the tabs in the background too, so without this the shortcut could send the answer of a popup you do not see.
final class TabWindow: NSWindow {
    var isFrontTab: Bool { tabGroup.map { $0.selectedWindow === self } ?? true }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        isFrontTab ? super.performKeyEquivalent(with: event) : false
    }
}

@MainActor
final class PopupWindow: NSObject, NSWindowDelegate {
    let window: NSWindow
    let job: Job
    var finished = false
    var shown = false                               // false in test mode, where no window opens
    var onDone: (FinishAction, String, Picks?) -> Void
    var autoFinish: ((FinishAction) -> Void)?       // test mode: finish like a person pressing the button
    var stopWaiting: (() -> Void)?                  // the command that waited for the answer is gone

    init<V: View>(job: Job, title: String, autosave: String, size: NSSize, content: V,
                  onDone: @escaping (FinishAction, String, Picks?) -> Void) {
        self.job = job; self.onDone = onDone
        self.sizeKey = "size." + autosave
        window = TabWindow(contentRect: NSRect(origin: .zero, size: size),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        window.title = title
        window.tab.title = job.heading          // the tab shows the short name; the window title says "humanpls · name"
        window.level = .floating
        // Visible on every desktop (Space), also over a full-screen terminal, so it follows you while you decide.
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = FirstMouseHostingView(rootView: content)
        // Remember the size only. The position is always the screen where the mouse is now (you may use several displays).
        var s = size
        if let saved = UserDefaults.standard.string(forKey: sizeKey) {
            let r = NSSizeFromString(saved)
            if r.width >= 480, r.height >= 360 { s = r }
        }
        placeOnMouseScreen(s)
    }

    let sizeKey: String

    func placeOnMouseScreen(_ size: NSSize) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let f = screen?.visibleFrame {
            let w = min(size.width, f.width - 40), h = min(size.height, f.height - 40)
            window.setFrame(NSRect(x: f.midX - w / 2, y: f.midY - h / 2, width: w, height: h), display: false)
        } else { window.center() }
    }

    func windowDidEndLiveResize(_ n: Notification) {
        UserDefaults.standard.set(NSStringFromSize(window.frame.size), forKey: sizeKey)
    }

    /// One window for all popups. When another popup is already on screen, this one is added to it as the last tab
    /// and stays in the background: the person finishes the popup in front first. When a tab is answered or closed,
    /// macOS shows the next tab; the window goes away with its last tab.
    func show(after host: PopupWindow? = nil) {
        if let h = host?.window, h.isVisible || h.isMiniaturized {
            (h.tabGroup?.windows.last ?? h).addTabbedWindow(window, ordered: .above)
            if h.tabGroup?.windows.contains(window) == true { NSApp.requestUserAttention(.informationalRequest); return }
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func finish(_ a: FinishAction, _ text: String, _ picks: Picks?) {
        guard !finished else { return }
        finished = true
        onDone(a, text, picks)
        window.close()
    }

    func windowWillClose(_ n: Notification) {
        if !finished { finished = true; onDone(.cancel, "", nil) }
    }
}

// MARK: controller

@MainActor
final class Controller {
    let history = HistoryStore()
    var open: [String: PopupWindow] = [:]
    static func files(_ job: Job) -> Set<String> { Set(job.sections.flatMap { $0.items }.compactMap { $0.path }) }

    /// Test mode (set by the CLI per request): answer at once with the default picks and open no window.
    static func autoAction(_ env: ClientEnv) -> FinishAction? {
        switch env.autoAnswer {
        case "send", "deliver": return .send
        case "copy": return .copy
        case "cancel": return .cancel
        default: return nil
        }
    }

    func open(job: Job, picks: Picks? = nil, show: ShowState? = nil, env: ClientEnv, wait: Bool, reply: @escaping (Response) -> Void) {
        open[job.id]?.finish(.cancel, "", nil)           // same id again: replace the old popup
        if let b = env.blender, !b.isEmpty { UserDefaults.standard.set(b, forKey: ModelConverter.blenderKey) }   // $BLENDER of the caller
        history.save(HistoryEntry(job: job, picks: picks))
        let files = Controller.files(job)
        files.forEach(Cache.refresh)             // a file may be new at the same path
        FileWatch.shared.add(files)              // and may be written again while the popup is open
        reply(Response(type: "accepted", message: job.id))

        let popup: PopupWindow
        var showModel: ShowModel?
        let finishNow: (FinishAction, String, Picks?) -> Void = { [weak self] action, text, p in
            self?.finished(job: job, action: action, text: text, picks: p, show: showModel?.state, env: env, wait: wait, reply: reply)
        }
        switch job.mode {
        case .pick:
            let model = PickModel(job: job, picks: picks, waiting: wait)
            popup = PopupWindow(job: job, title: "humanpls · \(job.heading)", autosave: "humanpls.pick",
                                size: job.sections.count > 1 ? NSSize(width: 1120, height: 780) : NSSize(width: 1020, height: 740),
                                content: PickRoot(model: model).onExitCommand { model.finish(.cancel) }, onDone: finishNow)
            model.onFinish = { [weak popup] a, t, p in popup?.finish(a, t, p) }
            popup.autoFinish = { model.finish($0, force: true) }
            popup.stopWaiting = { model.waiting = false }
        case .show:
            let model = ShowModel(job: job, waiting: wait, state: show)
            showModel = model
            popup = PopupWindow(job: job, title: "humanpls · \(job.heading)", autosave: "humanpls.show",
                                size: NSSize(width: 1100, height: 760),
                                content: ShowRoot(model: model).onExitCommand { model.finish(.cancel) }, onDone: finishNow)
            model.onFinish = { [weak popup] a, t in popup?.finish(a, t, nil) }
            popup.autoFinish = { model.finish($0) }
            popup.stopWaiting = { model.waiting = false }
        }
        // the popup that has been waiting the longest still on screen: new popups become tabs of its window
        let host = open.values.filter { !$0.finished && $0.shown }.min { $0.job.createdAt < $1.job.createdAt }
        if let dir = env.cwd, !dir.isEmpty { popup.window.tab.toolTip = dir }     // which project asked
        open[job.id] = popup
        if let auto = Controller.autoAction(env) {
            DispatchQueue.main.asyncAfter(deadline: .now() + (env.autoDelay ?? 0)) { popup.autoFinish?(auto) }
        } else {
            popup.shown = true
            popup.show(after: host)
        }
    }

    /// The command that waited for this popup's answer ended (it timed out, or the agent's shell stopped it).
    /// The popup then behaves like one opened without --wait: Send pastes the answer into the chat.
    func clientGone(_ id: String) {
        guard open[id]?.finished == false else { return }
        gone.insert(id)
        open[id]?.stopWaiting?()
    }
    var gone: Set<String> = []

    func finished(job: Job, action: FinishAction, text: String, picks: Picks?, show: ShowState? = nil, env: ClientEnv, wait waited: Bool, reply: @escaping (Response) -> Void) {
        FileWatch.shared.remove(Controller.files(job))
        let wait = waited && !gone.contains(job.id)
        gone.remove(job.id)
        if open[job.id]?.finished == true { open[job.id] = nil }
        Cache.stopAll()
        let status: String
        switch action {
        case .cancel: status = "cancelled"
        case .copy: status = "copied"
        case .send: status = "sent"
        }
        var kept = show
        kept?.landmarksSaved = nil; kept?.files = []                 // what the person made; not the last save message
        history.save(HistoryEntry(job: job, picks: picks, answer: action == .cancel ? nil : text, status: status, show: kept))
        switch action {
        case .cancel:
            if wait { reply(Response(type: "answer", status: "cancelled")) }
        case .copy:
            Sender.copy(text)
            if wait { reply(Response(type: "answer", answer: text, status: "copied")) }
        case .send:
            if wait { reply(Response(type: "answer", answer: text, status: "sent")) }
            else if !text.isEmpty, Controller.autoAction(env) == nil || env.autoAnswer == "deliver" { Sender.deliver(text, env: env) { _ in } }
        }
    }

    func reopen(ref: String?, env: ClientEnv) -> Response {
        guard let e = history.find(ref) else { return Response(type: "error", message: "nothing to reopen") }
        let job = e.job          // keep createdAt: the history file name uses it, a new date would save a duplicate entry
        if let p = open[job.id], !p.finished {      // already on screen: show it, do not open a second one
            p.window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return Response(type: "accepted", message: "already open \(job.id)")
        }
        open(job: job, picks: e.picks, show: e.show, env: env, wait: false) { _ in }
        return Response(type: "accepted", message: "reopened \(job.id)")
    }

    func reopenLast() { _ = reopen(ref: nil, env: ClientEnv()) }
}

// MARK: unix socket server

final class Server {
    let fd: Int32
    let controller: Controller

    init(controller: Controller) throws {
        self.controller = controller
        fd = try UnixSocket.listen()
    }

    func start() {
        let f = fd
        Thread.detachNewThread { [weak self] in
            while let c = UnixSocket.accept(f) {
                DispatchQueue.global().async { self?.handle(c) }
            }
        }
    }

    func handle(_ c: Int32) {
        let reader = LineReader(fd: c)
        guard let line = reader.readLine(), let req = try? Coding.decoder().decode(Request.self, from: line) else { close(c); return }
        let ctl = controller
        switch req.cmd {
        case "ping":
            _ = send(c, Response(type: "pong")); close(c)
        case "list":
            _ = send(c, Response(type: "jobs", jobs: HistoryStore().summaries())); close(c)
        case "status":
            Task { @MainActor in
                _ = send(c, Response(type: "status", message: AXIsProcessTrusted() ? "granted" : "not granted"))
                close(c)
            }
        case "quit":
            _ = send(c, Response(type: "accepted")); close(c)
            DispatchQueue.main.async { NSApp.terminate(nil) }
        case "reopen":
            Task { @MainActor in
                let r = ctl.reopen(ref: req.ref, env: req.env ?? ClientEnv())
                _ = send(c, r); close(c)
            }
        case "pick", "show":
            guard let job = req.job else { _ = send(c, Response(type: "error", message: "no job")); close(c); return }
            let wait = req.wait
            Task { @MainActor in
                ctl.open(job: job, env: req.env ?? ClientEnv(), wait: wait) { resp in
                    _ = send(c, resp)
                    // without --wait the connection ends right after "accepted"; with --wait the thread below owns it
                    if !wait && resp.type == "accepted" || resp.type == "error" && !wait { close(c) }
                }
            }
            if wait {
                // The client sends nothing more and leaves after it got the answer. This read ends when it disconnects:
                // after the answer (normal), or earlier (timeout, a killed shell, a closed terminal).
                // Only this thread closes the connection, so the number cannot be reused while it reads.
                DispatchQueue.global().async {
                    _ = LineReader(fd: c).readLine()
                    close(c)
                    Task { @MainActor in ctl.clientGone(job.id) }
                }
            }
        default:
            _ = send(c, Response(type: "error", message: "unknown command \(req.cmd)")); close(c)
        }
    }
}

// MARK: menu bar + app

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let controller = Controller()
    var server: Server?
    var status: NSStatusItem!

    func applicationDidFinishLaunching(_ n: Notification) {
        if UnixSocket.connect() != nil { exit(0) }        // already running
        AnnotationStore.prune(); CellExporter.prune(); Attachments.prune(); ModelConverter.prune()
        do { server = try Server(controller: controller); server?.start() }
        catch { FileHandle.standardError.write(Data("humanpls: \(error)\n".utf8)); exit(1) }

        NSApp.mainMenu = Self.buildMainMenu()

        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let b = status.button {
            b.image = Self.menuBarImage()
            b.toolTip = "humanpls"
        }
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu
    }

    /// The logo as a menu bar icon: black with transparency, so macOS tints it for light and dark bars.
    static func menuBarImage() -> NSImage? {
        guard let data = Data(base64Encoded: Assets.menuBarPNG), let img = NSImage(data: data) else {
            return NSImage(systemSymbolName: "person.crop.circle.badge.questionmark", accessibilityDescription: "humanpls")
        }
        img.size = NSSize(width: 18 * Assets.menuBarAspect, height: 18)
        img.isTemplate = true
        img.accessibilityDescription = "humanpls"
        return img
    }

    /// The app has no Dock icon and no visible menu bar, but macOS only runs the standard text shortcuts
    /// (select all, copy, paste, undo) from a main menu. This menu is never shown, it only makes the shortcuts work.
    static func buildMainMenu() -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem(); main.addItem(appItem)
        let app = NSMenu(); appItem.submenu = app
        app.addItem(withTitle: "Quit humanpls", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: "Edit"); editItem.submenu = edit
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let winItem = NSMenuItem(); main.addItem(winItem)
        let win = NSMenu(title: "Window"); winItem.submenu = win
        win.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        // several popups are tabs of one window: Control-Tab and Shift-Command-] [ move between them, like in Safari
        let tab = "\t"
        let next = win.addItem(withTitle: "Show Next Tab", action: #selector(NSWindow.selectNextTab(_:)), keyEquivalent: tab)
        next.keyEquivalentModifierMask = [.control]
        let prev = win.addItem(withTitle: "Show Previous Tab", action: #selector(NSWindow.selectPreviousTab(_:)), keyEquivalent: tab)
        prev.keyEquivalentModifierMask = [.control, .shift]
        let next2 = win.addItem(withTitle: "Show Next Tab", action: #selector(NSWindow.selectNextTab(_:)), keyEquivalent: "}")
        next2.keyEquivalentModifierMask = [.command]
        let prev2 = win.addItem(withTitle: "Show Previous Tab", action: #selector(NSWindow.selectPreviousTab(_:)), keyEquivalent: "{")
        prev2.keyEquivalentModifierMask = [.command]
        NSApplication.shared.windowsMenu = win
        return main
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let head = NSMenuItem(title: "humanpls", action: nil, keyEquivalent: "")
        head.isEnabled = false
        menu.addItem(head)
        menu.addItem(.separator())
        let recent = controller.history.all().prefix(12)
        if recent.isEmpty {
            let none = NSMenuItem(title: "No popups yet", action: nil, keyEquivalent: ""); none.isEnabled = false; menu.addItem(none)
        }
        let f = RelativeDateTimeFormatter(); f.unitsStyle = .abbreviated
        for e in recent {
            let mark = e.status == "sent" || e.status == "copied" ? "✓ " : (e.status == "cancelled" ? "✕ " : "")
            let it = NSMenuItem(title: "\(mark)\(e.job.menuLabel)  ·  \(f.localizedString(for: e.job.createdAt, relativeTo: Date()))",
                                action: #selector(reopenItem(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = e.job.id
            menu.addItem(it)
        }
        menu.addItem(.separator())
        let clear = NSMenuItem(title: "Clear history", action: #selector(clearHistory), keyEquivalent: ""); clear.target = self
        menu.addItem(clear)
        if let l = CommandLineTool.installedLink() {
            let done = NSMenuItem(title: "✓ Command installed (\(l))", action: nil, keyEquivalent: ""); done.isEnabled = false
            menu.addItem(done)
        } else {
            let inst = NSMenuItem(title: "Install 'humanpls' command…", action: #selector(installCommand), keyEquivalent: ""); inst.target = self
            menu.addItem(inst)
        }
        let quit = NSMenuItem(title: "Quit humanpls", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    @objc func reopenItem(_ s: NSMenuItem) {
        _ = controller.reopen(ref: s.representedObject as? String, env: ClientEnv())
    }
    @objc func clearHistory() { controller.history.clear() }

    @objc func installCommand() {
        NSApp.activate()
        let r = CommandLineTool.installInteractively()
        let alert = NSAlert()
        if r.path.isEmpty {
            alert.messageText = "The command was not installed"
            alert.informativeText = r.note ?? ""
        } else {
            alert.messageText = "The humanpls command is installed"
            alert.informativeText = "\(r.path)\n\nOpen a new terminal window and run:  humanpls --help" + (r.note.map { "\n\n" + $0 } ?? "")
        }
        alert.runModal()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ n: Notification) { unlink(Paths.socket) }
}

@MainActor var appDelegate: AppDelegate?

@MainActor
enum AppMain {
    static func run() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        appDelegate = AppDelegate()
        app.delegate = appDelegate
        app.run()
    }
}
