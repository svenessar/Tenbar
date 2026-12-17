import AppKit
import Combine
import SwiftUI
import TenbarCore

/// Borderless key panel for the app search; like the start menu it never activates Tenbar.
final class LauncherPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
}

/// Spotlight replacement that only finds apps. Opens with a global shortcut on the display under the mouse.
@MainActor
final class LauncherController: ObservableObject {
    enum Layout {
        static let width: CGFloat = 680
        static let barHeight: CGFloat = 60
        static let rowHeight: CGFloat = 52
        static let maxRows = 8
        static let recentsHeight: CGFloat = 52
        static let emptyHeight: CGFloat = 44
        static let cornerRadius: CGFloat = 22
    }

    @Published var query = "" {
        didSet { if query != oldValue { updateResults() } }
    }
    @Published private(set) var results: [AppRecord] = []
    @Published var selection = 0
    /// Apps launched most often from the search, shown while the query is empty.
    @Published private(set) var recents: [AppRecord] = []
    /// Incremented on every open, so the view can focus the search field.
    @Published private(set) var openCount = 0

    private let catalog: AppCatalog
    private let preferences = Preferences()
    private var history: LauncherHistory
    private var apps: [AppRecord] = []
    private var candidates: [LauncherSearch.Candidate] = []
    private var isScanning = false
    private var iconCache: [String: NSImage] = [:]
    private let panel = LauncherPanel()
    private var hasContent = false
    private var displayID: CGDirectDisplayID?
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var hotKeyToken: AnyCancellable?

    init(catalog: AppCatalog) {
        self.catalog = catalog
        self.history = preferences.launcherHistory
    }

    func start() {
        GlobalHotKey.shared.onPress = { [weak self] in self?.toggle() }
        hotKeyToken = catalog.$launcherHotKey.sink { hotKey in
            MainActor.assumeIsolated {
                GlobalHotKey.shared.register(keyCode: hotKey.keyCode, modifiers: hotKey.carbonModifiers)
            }
        }
        rescan()
    }

    var isOpen: Bool { displayID != nil }

    func toggle() {
        isOpen ? close() : open()
    }

    func open() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else { return }
        displayID = screen.displayID
        query = ""
        selection = 0
        recents = history.recent(limit: 8).compactMap(record(id:))
        rescan()
        if !hasContent {
            let effect = NSVisualEffectView()
            effect.material = .popover
            effect.blendingMode = .behindWindow
            effect.state = .active
            effect.wantsLayer = true
            effect.layer?.cornerRadius = Layout.cornerRadius
            effect.layer?.cornerCurve = .continuous
            effect.layer?.masksToBounds = true
            let host = NSHostingView(rootView: LauncherView().environmentObject(self))
            host.sizingOptions = []
            host.autoresizingMask = [.width, .height]
            effect.addSubview(host)
            panel.contentView = effect
            hasContent = true
        }
        applyFrame()
        panel.makeKeyAndOrderFront(nil)
        openCount += 1
        installMonitors()
    }

    func close() {
        guard isOpen else { return }
        removeMonitors()
        panel.orderOut(nil)
        displayID = nil
    }

    // MARK: Actions

    var selectedApp: AppRecord? {
        results.indices.contains(selection) ? results[selection] : nil
    }

    func launch(_ record: AppRecord) {
        history.record(appID: record.id, query: query)
        preferences.launcherHistory = history
        let display = displayID
        close()
        catalog.launch(record, on: display)
    }

    func revealInFinder(_ record: AppRecord) {
        close()
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: record.path)])
    }

    func moveSelection(by delta: Int) {
        guard !results.isEmpty else { return }
        selection = min(max(selection + delta, 0), results.count - 1)
    }

    /// Greyed-out text behind the query: the rest of the top hit's name plus "— Öffnen",
    /// or "— Name" when the name doesn't start with the query.
    var completionHint: String? {
        guard let app = selectedApp, !query.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        if selection == 0, let rest = LauncherSearch.completion(for: query, name: app.name) {
            return "\(rest) — Öffnen"
        }
        return " — \(app.name)"
    }

    /// Tab takes over the completed name of the top hit.
    func acceptCompletion() {
        guard let app = selectedApp, LauncherSearch.completion(for: query, name: app.name) != nil else { return }
        query = app.name
    }

    func icon(for record: AppRecord) -> NSImage {
        if let cached = iconCache[record.path] { return cached }
        let icon = NSWorkspace.shared.icon(forFile: record.path)
        iconCache[record.path] = icon
        return icon
    }

    // MARK: Search

    private func record(id: String) -> AppRecord? {
        apps.first { $0.id == id }
    }

    private func updateResults() {
        let ids = LauncherSearch.rank(candidates, query: query, history: history)
        let byID = Dictionary(apps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        results = ids.prefix(50).compactMap { byID[$0] }
        selection = 0
        applyFrame()
    }

    private func rescan() {
        guard !isScanning else { return }
        isScanning = true
        Task {
            let records = await Task.detached(priority: .userInitiated) {
                AppScanner.scan(roots: AppScanner.launcherRoots)
            }.value
            isScanning = false
            guard records != apps else { return }
            apps = records
            candidates = records.map { record in
                let fileName = ((record.path as NSString).lastPathComponent as NSString).deletingPathExtension
                return LauncherSearch.Candidate(id: record.id, name: record.name, aliases: fileName == record.name ? [] : [fileName])
            }
            if isOpen {
                if query.isEmpty { recents = history.recent(limit: 8).compactMap(record(id:)) }
                let selected = selectedApp?.id
                updateResults()
                if let selected, let index = results.firstIndex(where: { $0.id == selected }) { selection = index }
            }
        }
    }

    // MARK: Frame

    private var contentHeight: CGFloat {
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            return recents.isEmpty ? 0 : Layout.recentsHeight + 1
        }
        if results.isEmpty { return Layout.emptyHeight + 1 }
        return CGFloat(min(results.count, Layout.maxRows)) * Layout.rowHeight + 13
    }

    /// The search bar stays at the same place, results grow downwards.
    private func applyFrame() {
        guard let displayID, let screen = NSScreen.with(displayID: displayID) else { return }
        let visible = screen.visibleFrame
        let height = Layout.barHeight + contentHeight
        let top = visible.maxY - visible.height * 0.22
        let frame = NSRect(x: visible.midX - Layout.width / 2, y: top - height, width: Layout.width, height: height)
        panel.setFrame(frame, display: true, animate: false)
    }

    // MARK: Closing and keys

    private func installMonitors() {
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown], handler: { [weak self] event in
            let isKey = event.type == .keyDown
            let windowNumber = event.window?.windowNumber
            let keyCode = event.keyCode
            let command = event.modifierFlags.contains(.command)
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self else { return false }
                let inPanel = windowNumber == self.panel.windowNumber
                if !isKey {
                    if !inPanel { self.close() }
                    return false
                }
                return inPanel && self.handleKey(keyCode, command: command)
            }
            return handled ? nil : event
        }) { monitors.append(local) }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            })
        }
    }

    /// Returns true when the key was used.
    private func handleKey(_ keyCode: UInt16, command: Bool) -> Bool {
        switch Int(keyCode) {
        case 53: // Escape: clear first, then close
            if query.isEmpty { close() } else { query = "" }
        case 125: moveSelection(by: 1)
        case 126: moveSelection(by: -1)
        case 36, 76: // Return / Enter, with ⌘ show in Finder
            if let app = selectedApp {
                command ? revealInFinder(app) : launch(app)
            }
        case 48: acceptCompletion()
        case 15 where command: // ⌘R
            if let app = selectedApp { revealInFinder(app) }
        default:
            return false
        }
        return true
    }

    private func removeMonitors() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers.removeAll()
    }
}

struct LauncherView: View {
    @EnvironmentObject private var launcher: LauncherController
    @FocusState private var focused: Bool
    private typealias Layout = LauncherController.Layout

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            if launcher.query.trimmingCharacters(in: .whitespaces).isEmpty {
                if !launcher.recents.isEmpty {
                    Divider()
                    recents
                }
            } else if launcher.results.isEmpty {
                Divider()
                Text("Keine Apps gefunden")
                    .font(.system(size: 14)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).frame(height: Layout.emptyHeight)
            } else {
                Divider()
                resultList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: launcher.openCount) { _, _ in focus() }
        .onAppear { focus() }
    }

    private var searchBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 20, weight: .medium)).foregroundStyle(.secondary)
            ZStack(alignment: .leading) {
                if let hint = launcher.completionHint {
                    HStack(spacing: 0) {
                        Text(launcher.query).hidden()
                        Text(hint)
                            .foregroundStyle(.secondary)
                            .padding(.trailing, 4)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .lineLimit(1)
                    .allowsHitTesting(false)
                }
                TextField("Apps durchsuchen", text: $launcher.query)
                    .textFieldStyle(.plain)
                    .focused($focused)
            }
            .font(.system(size: 24))
            if let app = launcher.selectedApp, !launcher.query.isEmpty {
                Image(nsImage: launcher.icon(for: app)).resizable().frame(width: 32, height: 32)
            }
        }
        .padding(.horizontal, 18)
        .frame(height: Layout.barHeight)
    }

    private var resultList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(launcher.results.enumerated()), id: \.element.id) { index, app in
                        row(app, selected: index == launcher.selection).id(app.id)
                    }
                }
                .padding(6)
            }
            .scrollIndicators(.automatic)
            .onChange(of: launcher.selection) { _, index in
                if launcher.results.indices.contains(index) { proxy.scrollTo(launcher.results[index].id) }
            }
        }
    }

    private func row(_ app: AppRecord, selected: Bool) -> some View {
        Button { launcher.launch(app) } label: {
            HStack(spacing: 12) {
                Image(nsImage: launcher.icon(for: app)).resizable().frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.name).font(.system(size: 15)).lineLimit(1)
                    Text(subtitle(app)).font(.system(size: 12))
                        .foregroundStyle(selected ? Color.white.opacity(0.8) : .secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(selected ? Color.white : .primary)
            .padding(.horizontal, 10)
            .frame(height: Layout.rowHeight)
            .contentShape(Rectangle())
            .background(selected ? Color(nsColor: .controlAccentColor) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Öffnen") { launcher.launch(app) }
            Button("Im Finder zeigen") { launcher.revealInFinder(app) }
        }
    }

    private func subtitle(_ app: AppRecord) -> String {
        let folder = FileManager.default.displayName(atPath: (app.path as NSString).deletingLastPathComponent)
        return "Programm · \(folder)"
    }

    private var recents: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(launcher.recents) { app in
                    Button { launcher.launch(app) } label: {
                        HStack(spacing: 6) {
                            Image(nsImage: launcher.icon(for: app)).resizable().frame(width: 20, height: 20)
                            Text(app.name).font(.system(size: 13)).lineLimit(1)
                        }
                        .padding(.horizontal, 10).frame(height: 30)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
        }
        .frame(height: Layout.recentsHeight)
    }

    private func focus() {
        // Wait until the panel is key, otherwise the focus request is dropped.
        DispatchQueue.main.async { focused = true }
    }
}
