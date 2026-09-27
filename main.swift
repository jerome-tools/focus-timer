import AppKit
import Combine
import ServiceManagement
import SwiftUI

private let defaults = UserDefaults.standard

// MARK: - Timer logic

enum Mode: String, Codable { case ready, working, sideQuest, paused, done }

final class FocusModel: ObservableObject {
    @Published private(set) var mode: Mode = .ready
    @Published private(set) var now = Date()
    @Published private(set) var tasksDone = 0
    /// True while the current activity is a side quest (running or paused).
    @Published private(set) var onSide = false

    private var breaks = 0
    private var dayStart: Date?
    private var workBanked: TimeInterval = 0   // this task's time before the current run
    private var workStart: Date?
    private var sideBanked: TimeInterval = 0   // this side quest's time before the current run
    private var sideStart: Date?
    private var breakStart: Date?              // running while paused
    private var offStart: Date?                // running after a task is finished
    private var dayWork: TimeInterval = 0
    private var daySide: TimeInterval = 0
    private var dayBreak: TimeInterval = 0
    private var dayOff: TimeInterval = 0

    var work: TimeInterval { workBanked + running(workStart) }
    var side: TimeInterval { sideBanked + running(sideStart) }
    /// The big timer: the current task, or the current side quest.
    var main: TimeInterval { onSide ? side : work }
    var breakTime: TimeInterval { running(breakStart) }
    var offTime: TimeInterval { running(offStart) }
    var totalWork: TimeInterval { dayWork + running(workStart) }
    var totalSide: TimeInterval { daySide + running(sideStart) }
    var totalBreak: TimeInterval { dayBreak + running(breakStart) }
    var totalOff: TimeInterval { dayOff + running(offStart) }
    var inProgress: Bool { mode == .working || mode == .sideQuest || mode == .paused }

    init() { load() }

    private func running(_ start: Date?) -> TimeInterval {
        start.map { max(0, now.timeIntervalSince($0)) } ?? 0
    }

    func tick() { now = Date() }

    /// Start / Pause button. Pausing a task or a side quest counts as a normal break.
    func toggle() {
        switch mode {
        case .working, .sideQuest:
            stopWork()
            stopSide()
            breakStart = now
            breaks += 1
            mode = .paused
        case .paused:
            endBreak()
            onSide ? beginSide() : beginWork()
        case .ready, .done:
            next()
            return
        }
        save()
    }

    /// Finishes the task (counts it) or ends the side quest, then Off Time starts.
    func finish() {
        guard inProgress else { return }
        if !onSide { tasksDone += 1 }
        stopWork()
        stopSide()
        endBreak()
        onSide = false
        offStart = now
        mode = .done
        save()
    }

    func next() {
        if inProgress && !onSide { tasksDone += 1 }
        stopWork()
        stopSide()
        endBreak()
        endOff()
        workBanked = 0
        onSide = false
        beginWork()
        save()
    }

    /// Side Quest button: finishes any task in progress and starts the side quest timer.
    /// Pressing it again during a side quest ends it (like Finish).
    func sideQuest() {
        if onSide && inProgress { return finish() }
        if inProgress { tasksDone += 1 }
        stopWork()
        endBreak()
        endOff()
        workBanked = 0
        sideBanked = 0
        onSide = true
        beginSide()
        save()
    }

    /// Ends the day: sends it to the Google Sheet (if it was a real day) and zeroes everything.
    func reset() {
        stopWork()
        stopSide()
        endBreak()
        endOff()
        if dayWork + daySide >= 60 || tasksDone > 0 {
            SheetSync.shared.log([
                "date": ISO8601DateFormatter().string(from: dayStart ?? now),
                "worked": Int(dayWork),
                "tasks": tasksDone,
                "breaks": breaks,
                "breakTime": Int(dayBreak),
                "sideQuest": Int(daySide),
                "offTime": Int(dayOff),
            ])
        }
        workBanked = 0
        sideBanked = 0
        dayWork = 0
        daySide = 0
        dayBreak = 0
        dayOff = 0
        tasksDone = 0
        breaks = 0
        dayStart = nil
        onSide = false
        mode = .ready
        save()
    }

    /// Called on quit: bank everything so time while the app is closed isn't counted.
    func suspend() {
        if mode == .working || mode == .sideQuest {
            stopWork()
            stopSide()
            breaks += 1
            mode = .paused
        }
        endBreak()
        endOff()
        save()
    }

    private func beginWork() {
        tick()
        if dayStart == nil { dayStart = now }
        workStart = now
        mode = .working
    }

    private func beginSide() {
        tick()
        if dayStart == nil { dayStart = now }
        sideStart = now
        mode = .sideQuest
    }

    private func stopWork() {
        tick()
        let segment = running(workStart)
        workBanked += segment
        dayWork += segment
        workStart = nil
    }

    private func stopSide() {
        tick()
        let segment = running(sideStart)
        sideBanked += segment
        daySide += segment
        sideStart = nil
    }

    private func endBreak() {
        tick()
        dayBreak += running(breakStart)
        breakStart = nil
    }

    private func endOff() {
        tick()
        dayOff += running(offStart)
        offStart = nil
    }

    // MARK: Persistence (survives quitting / restarting the Mac)

    private struct Snapshot: Codable {
        var mode: Mode
        var tasksDone, breaks: Int
        var workBanked, dayWork, dayBreak, dayOff: TimeInterval
        var workStart, breakStart, offStart, dayStart: Date?
        // Added with side quests; optional so older saved days still load.
        var onSide: Bool?
        var sideBanked, daySide: TimeInterval?
        var sideStart: Date?
    }

    private func save() {
        let s = Snapshot(mode: mode, tasksDone: tasksDone, breaks: breaks,
                         workBanked: workBanked, dayWork: dayWork, dayBreak: dayBreak, dayOff: dayOff,
                         workStart: workStart, breakStart: breakStart, offStart: offStart, dayStart: dayStart,
                         onSide: onSide, sideBanked: sideBanked, daySide: daySide, sideStart: sideStart)
        defaults.set(try? JSONEncoder().encode(s), forKey: "state")
    }

    private func load() {
        guard let data = defaults.data(forKey: "state"),
              let s = try? JSONDecoder().decode(Snapshot.self, from: data) else { return }
        mode = s.mode
        tasksDone = s.tasksDone
        breaks = s.breaks
        workBanked = s.workBanked
        dayWork = s.dayWork
        dayBreak = s.dayBreak
        dayOff = s.dayOff
        workStart = s.workStart
        breakStart = s.breakStart
        offStart = s.offStart
        dayStart = s.dayStart
        onSide = s.onSide ?? false
        sideBanked = s.sideBanked ?? 0
        daySide = s.daySide ?? 0
        sideStart = s.sideStart
        // After a normal quit the break/off clock restarts from launch.
        if mode == .paused && breakStart == nil { breakStart = Date() }
        if mode == .done && offStart == nil { offStart = Date() }
        tick()
    }
}

func fmt(_ t: TimeInterval) -> String {
    let s = Int(t)
    return s >= 3600
        ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
        : String(format: "%02d:%02d", s / 60, s % 60)
}

// MARK: - Google Sheet sync

/// Posts finished days to a Google Apps Script web app. Days that fail to send
/// (offline, etc.) are kept and retried later, so nothing is lost.
final class SheetSync {
    static let shared = SheetSync()
    private var sending = false

    var url: URL? { defaults.string(forKey: "sheetURL").flatMap(URL.init(string:)) }
    var sheetLink: URL? { defaults.string(forKey: "sheetLink").flatMap(URL.init(string:)) }

    var pending: [Data] {
        get { defaults.array(forKey: "pendingRows") as? [Data] ?? [] }
        set { defaults.set(newValue, forKey: "pendingRows") }
    }

    func log(_ row: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: row) else { return }
        pending.append(data)
        flush()
    }

    func flush() {
        guard !sending, let url, let next = pending.first else { return }
        sending = true
        post(next, to: url) { [self] json in
            sending = false
            guard json != nil else { return }
            if !pending.isEmpty { pending.removeFirst() }
            flush()
        }
    }

    func connect(_ text: String, done: @escaping (Bool) -> Void) {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https" else { return done(false) }
        post(Data(#"{"ping":true}"#.utf8), to: url) { [self] json in
            guard let json else { return done(false) }
            defaults.set(url.absoluteString, forKey: "sheetURL")
            if let link = json["sheet"] as? String { defaults.set(link, forKey: "sheetLink") }
            done(true)
            flush()
        }
    }

    private func post(_ body: Data, to url: URL, done: @escaping ([String: Any]?) -> Void) {
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        URLSession.shared.dataTask(with: req) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            DispatchQueue.main.async { done(json?["ok"] as? Bool == true ? json : nil) }
        }.resume()
    }
}

// MARK: - Floating bar UI

func modeColor(_ mode: Mode) -> Color {
    switch mode {
    case .ready: return .gray
    case .working: return .green
    case .sideQuest: return .teal
    case .paused: return .orange
    case .done: return .indigo
    }
}

extension FocusModel {
    var isRunning: Bool { mode == .working || mode == .sideQuest }
}

final class BarState: ObservableObject {
    @Published var compact = false
}

struct RootView: View {
    @ObservedObject var model: FocusModel
    @ObservedObject var state: BarState

    var body: some View {
        if state.compact {
            CompactView(model: model)
        } else {
            BarView(model: model)
        }
    }
}

/// Collapsed bar: just the timer. Swipe left (or click) to expand, swipe right to hide.
struct CompactView: View {
    @ObservedObject var model: FocusModel

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "chevron.compact.left")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.tertiary)
            Circle().fill(modeColor(model.mode)).frame(width: 7, height: 7)
            Text(fmt(model.main))
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(model.isRunning ? .primary : .secondary)
                .frame(width: 62, alignment: .leading)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(VisualEffect())
        .help("Swipe left or click to expand. Swipe right to hide.")
    }
}

struct BarView: View {
    @ObservedObject var model: FocusModel

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Circle().fill(modeColor(model.mode)).frame(width: 7, height: 7)

                Text(fmt(model.main))
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(model.isRunning ? .primary : .secondary)

                if model.mode == .paused {
                    chip("cup.and.saucer.fill", model.breakTime, .orange)
                } else if model.mode == .done {
                    chip("moon.fill", model.offTime, .indigo)
                }

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    iconButton("map.fill", model.onSide ? "End side quest" : "Side quest",
                               enabled: true, active: model.onSide, model.sideQuest)
                    iconButton(model.isRunning ? "pause.fill" : "play.fill",
                               model.isRunning ? "Pause" : "Start",
                               enabled: true, model.toggle)
                    iconButton("checkmark", model.onSide ? "End side quest" : "Finish task",
                               enabled: model.inProgress, model.finish)
                    iconButton("forward.end.fill", "Next task",
                               enabled: model.mode != .ready, model.next)
                    iconButton("arrow.counterclockwise", "End the day: save it to Google Sheet and reset",
                               enabled: true, model.reset)
                }
            }

            HStack(spacing: 6) {
                Text("Worked: \(fmt(model.totalWork))")
                Text("Breaks: \(fmt(model.totalBreak))")
                Text("Side: \(fmt(model.totalSide))")
                Text("Off: \(fmt(model.totalOff))")
                Text("Done: \(model.tasksDone)")
            }
            .font(.system(size: 10))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .frame(width: 340)
        .background(VisualEffect())
    }

    private func chip(_ icon: String, _ t: TimeInterval, _ color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
            Text(fmt(t)).monospacedDigit()
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(color)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Capsule().fill(color.opacity(0.15)))
    }

    private func iconButton(_ icon: String, _ help: String, enabled: Bool, active: Bool = false,
                            _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(active ? Color.teal : Color.primary)
                .frame(width: 24, height: 22)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(active ? Color.teal.opacity(0.25) : Color.primary.opacity(0.09)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .help(help)
    }
}

struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.wantsLayer = true
        v.layer?.cornerRadius = 10
        v.layer?.masksToBounds = true
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

enum Gesture { case swipeLeft, swipeRight, click }

/// Reports swipes (mouse drag or two-finger trackpad swipe), clicks and right-clicks.
/// The bar follows the finger when dragged to the right.
final class FloatingPanel: NSPanel {
    var onGesture: ((Gesture) -> Void)?
    var onRightClick: ((NSEvent) -> Void)?
    private var homeX: CGFloat = 0
    private var dragStartX: CGFloat?
    private var swipe: CGFloat = 0

    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            homeX = frame.origin.x
            swipe = 0
            dragStartX = NSEvent.mouseLocation.x
        case .leftMouseDragged:
            if let start = dragStartX {
                swipe = NSEvent.mouseLocation.x - start
                slide()
            }
        case .leftMouseUp:
            if dragStartX != nil { finish(isClick: true) }
            dragStartX = nil
        case .rightMouseDown:
            onRightClick?(event)
            return
        case .scrollWheel where event.momentumPhase.isEmpty && !event.phase.isEmpty:
            if event.phase == .began {
                homeX = frame.origin.x
                swipe = 0
            }
            // Direction the fingers moved, whatever the "natural scrolling" setting.
            swipe += event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
            slide()
            if event.phase == .ended || event.phase == .cancelled { finish(isClick: false) }
        default:
            break
        }
        super.sendEvent(event)
    }

    private func slide() {
        setFrameOrigin(NSPoint(x: homeX + max(0, swipe), y: frame.origin.y))
    }

    private func finish(isClick: Bool) {
        if swipe > 50 {
            onGesture?(.swipeRight)
        } else if swipe < -30 {
            onGesture?(.swipeLeft)
        } else {
            if frame.origin.x != homeX {
                animate(to: NSRect(origin: NSPoint(x: homeX, y: frame.origin.y), size: frame.size))
            }
            if isClick && abs(swipe) < 3 { onGesture?(.click) }
        }
        swipe = 0
    }

    func animate(to target: NSRect, then done: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            animator().setFrame(target, display: true)
        }, completionHandler: done)
    }

    func slideAway() {
        var target = frame
        target.origin.x = (screen?.frame.maxX ?? frame.maxX) + 20
        animate(to: target) { [weak self] in self?.orderOut(nil) }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = FocusModel()
    let barState = BarState()
    var statusItem: NSStatusItem!
    var panel: FloatingPanel!
    var host: NSHostingView<RootView>!
    var timers: [Timer] = []
    var bag = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()

        // New menu bar icons appear on the far left, where a MacBook notch can hide them.
        // Start it next to the clock instead (you can still ⌘-drag it anywhere).
        let positionKey = "NSStatusItem Preferred Position FocusTimer"
        if defaults.object(forKey: positionKey) == nil { defaults.set(260, forKey: positionKey) }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "FocusTimer"
        statusItem.isVisible = true
        if let b = statusItem.button {
            b.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            b.imagePosition = .imageLeading
            b.target = self
            b.action = #selector(statusClicked)
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        buildPanel()

        model.objectWillChange
            .sink { [weak self] in DispatchQueue.main.async { self?.updateStatusItem() } }
            .store(in: &bag)

        // Keep the bar pinned top-right when displays change.
        NotificationCenter.default.addObserver(
            self, selector: #selector(pinTopRight),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        repeatEvery(0.5) { [weak self] in self?.model.tick() }
        repeatEvery(600) { SheetSync.shared.flush() }   // retry unsent days
        model.tick()
        updateStatusItem()
        SheetSync.shared.flush()
    }

    /// Opening the app again (Spotlight, Launchpad, Applications) brings the bar back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showBar()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.suspend()
    }

    private func repeatEvery(_ seconds: TimeInterval, _ block: @escaping () -> Void) {
        let t = Timer(timeInterval: seconds, repeats: true) { _ in block() }
        RunLoop.main.add(t, forMode: .common)
        timers.append(t)
    }

    /// Menu-bar-only apps have no Edit menu, which breaks ⌘V in text fields.
    private func installEditMenu() {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        let main = NSMenu()
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    private func buildPanel() {
        host = NSHostingView(rootView: RootView(model: model, state: barState))
        host.sizingOptions = [.intrinsicContentSize]
        let size = host.fittingSize

        panel = FloatingPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.contentView = host
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.onGesture = { [weak self] in self?.handle($0) }
        panel.onRightClick = { [weak self] event in
            guard let self, let view = self.panel.contentView else { return }
            self.buildMenu().popUp(positioning: nil, at: view.convert(event.locationInWindow, from: nil), in: view)
        }

        pinTopRight()
    }

    /// Full bar → swipe right → timer only → swipe right → hidden (bring back from the menu bar).
    private func handle(_ gesture: Gesture) {
        switch (gesture, barState.compact) {
        case (.swipeRight, false): setCompact(true)
        case (.swipeRight, true): panel.slideAway()
        case (.swipeLeft, true), (.click, true): setCompact(false)
        case (.swipeLeft, false): place(animated: true)
        case (.click, false): break
        }
    }

    private func setCompact(_ compact: Bool) {
        barState.compact = compact
        DispatchQueue.main.async { self.place(animated: true) }
    }

    private func showBar() {
        barState.compact = false
        DispatchQueue.main.async { self.place(animated: false) }
    }

    @objc private func pinTopRight() { place(animated: false) }

    private func place(animated: Bool) {
        guard let screen = NSScreen.main else { return }
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        let f = screen.visibleFrame
        let target = NSRect(x: f.maxX - size.width - 8, y: f.maxY - size.height - 8,
                            width: size.width, height: size.height)
        if animated { panel.animate(to: target) } else { panel.setFrame(target, display: true) }
        panel.orderFrontRegardless()
    }

    private func updateStatusItem() {
        guard let b = statusItem.button else { return }
        let (icon, title): (String, String)
        switch model.mode {
        case .ready: (icon, title) = ("timer", "")
        case .working: (icon, title) = ("timer", " " + fmt(model.work))
        case .sideQuest: (icon, title) = ("map.fill", " " + fmt(model.side))
        case .paused: (icon, title) = ("cup.and.saucer.fill", " " + fmt(model.breakTime))
        case .done: (icon, title) = ("moon.fill", " " + fmt(model.offTime))
        }
        b.image = NSImage(systemSymbolName: icon, accessibilityDescription: "Focus Timer")
        if b.title != title { b.title = title }
    }

    @objc private func statusClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            if let b = statusItem.button {
                buildMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: b.bounds.height + 4), in: b)
            }
        } else {
            togglePanel()
        }
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        add(menu, panel.isVisible ? "Hide Bar" : "Show Bar", #selector(togglePanel))
        menu.addItem(.separator())

        let sync = SheetSync.shared
        if sync.url == nil {
            add(menu, "Connect Google Sheet…", #selector(connectSheet))
        } else {
            if sync.sheetLink != nil { add(menu, "Open Google Sheet", #selector(openSheet)) }
            add(menu, "Change Google Sheet…", #selector(connectSheet))
        }
        let waiting = sync.pending.count
        if waiting > 0 {
            let item = NSMenuItem(title: "\(waiting) day\(waiting == 1 ? "" : "s") waiting to upload", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        menu.addItem(.separator())

        add(menu, "Open at Login", #selector(toggleLogin)).state =
            SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Focus Timer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return item
    }

    @objc private func togglePanel() {
        if panel.isVisible { panel.orderOut(nil) } else { showBar() }
    }

    @objc private func connectSheet() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Connect Google Sheet"
        a.informativeText = "Paste the Web app URL from your Apps Script deployment. It ends in /exec."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 380, height: 24))
        field.placeholderString = "https://script.google.com/macros/s/…/exec"
        field.stringValue = SheetSync.shared.url?.absoluteString ?? ""
        a.accessoryView = field
        a.addButton(withTitle: "Connect")
        a.addButton(withTitle: "Cancel")
        a.window.initialFirstResponder = field
        guard a.runModal() == .alertFirstButtonReturn else { return }

        SheetSync.shared.connect(field.stringValue) { [weak self] ok in
            self?.alert(ok ? "Connected ✓" : "Couldn't connect",
                        ok ? "Each time you press ↺, your day is added as a new row in the sheet."
                           : "Check that the URL ends in /exec and that the deployment's \"Who has access\" is set to Anyone.")
        }
    }

    @objc private func openSheet() {
        if let link = SheetSync.shared.sheetLink { NSWorkspace.shared.open(link) }
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            alert("Couldn't change Open at Login",
                  "Move Focus Timer into your Applications folder and try again, or add it under System Settings → General → Login Items.\n\n\(error.localizedDescription)")
        }
    }

    private func alert(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
