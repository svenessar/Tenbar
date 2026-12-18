import AppKit
import TenbarCore

/// Pin target in the app: the start menu, or the taskbar of one display.
enum PinTarget: Hashable {
    case start(display: String)
    case taskbar(display: String)
}

struct InstalledApp: Identifiable, Hashable {
    let record: AppRecord
    var id: String { record.id }
    var name: String { record.name }
    var url: URL { URL(fileURLWithPath: record.path) }
}

/// Installed apps for the start menu plus the user's pinned apps.
@MainActor
final class AppCatalog: ObservableObject {
    @Published private(set) var apps: [InstalledApp] = []
    /// Template for displays without an own list (the former global taskbar pins).
    @Published private(set) var taskbarPinTemplate: PinList
    @Published private(set) var taskbarPinsByDisplay: [String: PinList] = [:]
    /// Shared start tiles; also the template for displays without an own layout.
    @Published private(set) var startLayout: StartLayout
    @Published private(set) var startLayoutsByDisplay: [String: StartLayout] = [:]
    @Published private(set) var startLayoutPerDisplay: Bool
    @Published var statusMessage = ""
    /// Called with the app key and display when an app is opened from a display, so its new window can go there.
    var onOpen: ((String, CGDirectDisplayID) -> Void)?
    @Published var combineMode: CombineMode {
        didSet { preferences.combineMode = combineMode }
    }
    /// Shortcut of the app search (Spotlight replacement).
    @Published var launcherHotKey: LauncherHotKey {
        didSet { preferences.launcherHotKey = launcherHotKey }
    }
    @Published private var showLabelsByDisplay: [String: Bool]
    @Published private var clockHiddenDisplays: Set<String>
    @Published private var trashHiddenDisplays: Set<String>
    @Published private var miniPlayerHiddenDisplays: Set<String>
    @Published private var hiddenPowerActions: Set<PowerAction>
    @Published private(set) var powerMenuShowsQuit: Bool
    @Published private(set) var powerButtonMode: PowerButtonMode
    /// Order of running, unpinned apps (in memory only, like Windows 10).
    @Published private(set) var unpinnedOrder: [String] = []
    /// Apps opened right after Tenbar starts.
    @Published private(set) var startupApps: [StartupApp]

    private let preferences: Preferences
    private var isScanning = false
    private var iconCache: [String: NSImage] = [:]

    static func preferredPins(_ location: PinLocation) -> [String] {
        switch location {
        case .taskbar:
            ["com.apple.finder", "com.apple.Safari", "com.apple.mail"]
        case .start:
            ["com.apple.mail", "com.apple.iCal", "com.apple.Notes", "com.apple.Photos",
             "com.apple.Music", "com.apple.AppStore", "com.apple.systempreferences"]
        }
    }

    init(preferences: Preferences = Preferences()) {
        self.preferences = preferences
        self.taskbarPinTemplate = preferences.pins(.taskbar) ?? PinList()
        self.startLayoutPerDisplay = preferences.startLayoutPerDisplay
        if let layout = preferences.startLayout {
            self.startLayout = layout
        } else if let pins = preferences.pins(.start) {
            // One-time migration from the flat start pin list.
            let migrated = StartLayout(pins: pins)
            self.startLayout = migrated
            preferences.startLayout = migrated
        } else {
            self.startLayout = StartLayout()
        }
        self.combineMode = preferences.combineMode
        self.launcherHotKey = preferences.launcherHotKey
        self.showLabelsByDisplay = preferences.showLabelsByDisplay
        self.clockHiddenDisplays = preferences.clockHiddenDisplays
        self.trashHiddenDisplays = preferences.trashHiddenDisplays
        self.miniPlayerHiddenDisplays = preferences.miniPlayerHiddenDisplays
        self.startupApps = preferences.startupApps
        self.hiddenPowerActions = preferences.hiddenPowerActions
        self.powerMenuShowsQuit = preferences.powerMenuShowsQuit
        self.powerButtonMode = preferences.powerButtonMode
    }

    func isStartupApp(_ appKey: String) -> Bool {
        startupApps.contains(appKey: appKey)
    }

    func toggleStartupApp(_ appKey: String) {
        updateStartupApps { $0.toggle(appKey) }
    }

    func updateStartupApps(_ change: (inout [StartupApp]) -> Void) {
        var apps = startupApps
        change(&apps)
        guard apps != startupApps else { return }
        startupApps = apps
        preferences.startupApps = apps
    }

    /// Display name of an app key, also for apps the catalog hasn't scanned (yet).
    func name(forAppKey appKey: String) -> String {
        if let app = app(id: appKey) { return app.name }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: appKey) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return appKey
    }

    func icon(forAppKey appKey: String) -> NSImage? {
        if let app = app(id: appKey) { return icon(for: app) }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: appKey).map { NSWorkspace.shared.icon(forFile: $0.path) }
    }

    /// Opens the startup apps one after another, each in the foreground or background as set. Before each app Tenbar waits its delay,
    /// counted from the previous start. Apps that were already running when Tenbar started are skipped
    /// without waiting. Apps that started themselves in the meantime (e.g. Teams' own autostart, which runs
    /// without a window) are still opened at their turn, so they show their window.
    func launchStartupApps() {
        let apps = startupApps.filter { !Self.isRunning($0.appKey) }
        guard !apps.isEmpty else { return }
        Task { @MainActor [weak self] in
            for entry in apps {
                try? await Task.sleep(for: .milliseconds(Int(entry.delay * 1000)))
                guard let self else { return }
                guard let url = self.app(id: entry.appKey)?.url
                        ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: entry.appKey) else {
                    uiLog.notice("startup app not found \(entry.appKey, privacy: .public)")
                    continue
                }
                uiLog.notice("startup launch \(entry.appKey, privacy: .public) after \(entry.delay)s foreground=\(entry.opensInForeground)")
                self.open(url, name: self.name(forAppKey: entry.appKey), activates: entry.opensInForeground)
            }
        }
    }

    private static func isRunning(_ appKey: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: appKey).isEmpty
    }

    func showsLabels(forDisplay key: String) -> Bool {
        showLabelsByDisplay[key] ?? preferences.showLabels
    }

    func setShowsLabels(_ shows: Bool, forDisplay key: String) {
        preferences.setShowsLabels(shows, forDisplay: key)
        showLabelsByDisplay = preferences.showLabelsByDisplay
    }

    func showsClock(forDisplay key: String) -> Bool {
        !clockHiddenDisplays.contains(key)
    }

    func setShowsClock(_ shows: Bool, forDisplay key: String) {
        preferences.setShowsClock(shows, forDisplay: key)
        clockHiddenDisplays = preferences.clockHiddenDisplays
    }

    func showsTrash(forDisplay key: String) -> Bool {
        !trashHiddenDisplays.contains(key)
    }

    func setShowsTrash(_ shows: Bool, forDisplay key: String) {
        preferences.setShowsTrash(shows, forDisplay: key)
        trashHiddenDisplays = preferences.trashHiddenDisplays
    }

    func showsMiniPlayer(forDisplay key: String) -> Bool {
        !miniPlayerHiddenDisplays.contains(key)
    }

    func setShowsMiniPlayer(_ shows: Bool, forDisplay key: String) {
        preferences.setShowsMiniPlayer(shows, forDisplay: key)
        miniPlayerHiddenDisplays = preferences.miniPlayerHiddenDisplays
    }

    func showsPowerAction(_ action: PowerAction) -> Bool {
        !hiddenPowerActions.contains(action)
    }

    /// Changing any single entry switches a direct power button back to the menu.
    func setShowsPowerAction(_ shows: Bool, _ action: PowerAction) {
        preferences.setShowsPowerAction(shows, action)
        hiddenPowerActions = preferences.hiddenPowerActions
        setPowerButtonModeOnly(.menu)
    }

    func setPowerMenuShowsQuit(_ shows: Bool) {
        preferences.powerMenuShowsQuit = shows
        powerMenuShowsQuit = shows
        setPowerButtonModeOnly(.menu)
    }

    /// A direct action turns off every other entry, so only that one stays on.
    func setPowerButtonMode(_ mode: PowerButtonMode) {
        switch mode {
        case .menu:
            break
        case .action(let action):
            preferences.hiddenPowerActions = Set(PowerAction.allCases).subtracting([action])
            preferences.powerMenuShowsQuit = false
        case .quit:
            preferences.hiddenPowerActions = Set(PowerAction.allCases)
            preferences.powerMenuShowsQuit = true
        }
        hiddenPowerActions = preferences.hiddenPowerActions
        powerMenuShowsQuit = preferences.powerMenuShowsQuit
        setPowerButtonModeOnly(mode)
    }

    private func setPowerButtonModeOnly(_ mode: PowerButtonMode) {
        guard mode != powerButtonMode else { return }
        preferences.powerButtonMode = mode
        powerButtonMode = mode
    }

    func startMenuSize(forDisplay key: String) -> StartMenuSize {
        preferences.startMenuSize(forDisplay: key) ?? .standard
    }

    func setStartMenuSize(_ size: StartMenuSize?, forDisplay key: String) {
        preferences.setStartMenuSize(size, forDisplay: key)
    }

    func startMenuScale(forDisplay key: String) -> Double {
        preferences.startMenuScale(forDisplay: key)
    }

    func setStartMenuScale(_ scale: Double?, forDisplay key: String) {
        preferences.setStartMenuScale(scale, forDisplay: key)
    }

    func startShowsAllApps(forDisplay key: String) -> Bool {
        preferences.startShowsAllApps(forDisplay: key)
    }

    func setStartShowsAllApps(_ shows: Bool, forDisplay key: String) {
        preferences.setStartShowsAllApps(shows, forDisplay: key)
    }

    func app(id: String) -> InstalledApp? {
        apps.first { $0.id == id }
    }

    /// Installed apps of a start group (pins of uninstalled apps are hidden).
    func apps(in group: StartGroup) -> [InstalledApp] {
        let byID = Dictionary(apps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return group.apps.compactMap { byID[$0] }
    }

    func rescan() {
        guard !isScanning else { return }
        isScanning = true
        Task {
            let records = await Task.detached(priority: .utility) { AppScanner.scan() }.value
            apps = records.map(InstalledApp.init(record:))
            if preferences.pins(.taskbar) == nil {
                let defaults = PinList.defaults(available: records.map(\.id), preferred: Self.preferredPins(.taskbar))
                taskbarPinTemplate = defaults
                preferences.setPins(defaults, .taskbar)
            }
            if preferences.startLayout == nil {
                let defaults = PinList.defaults(available: records.map(\.id), preferred: Self.preferredPins(.start))
                updateSharedStart { $0 = StartLayout(pins: defaults) }
            }
            isScanning = false
        }
    }

    func icon(for app: InstalledApp) -> NSImage {
        if let cached = iconCache[app.id] { return cached }
        let icon = NSWorkspace.shared.icon(forFile: app.record.path)
        iconCache[app.id] = icon
        return icon
    }

    func taskbarPins(display: String) -> PinList {
        if let pins = taskbarPinsByDisplay[display] { return pins }
        return preferences.taskbarPins(forDisplay: display) ?? taskbarPinTemplate
    }

    func pins(_ target: PinTarget) -> PinList {
        switch target {
        case .start(let display): PinList(startLayout(display: display).allApps)
        case .taskbar(let display): taskbarPins(display: display)
        }
    }

    func isPinned(_ appID: String, to target: PinTarget) -> Bool {
        pins(target).contains(appID)
    }

    func togglePin(_ appID: String, _ target: PinTarget) {
        switch target {
        case .start(let display):
            updateStart(display: display) { $0.contains(appID) ? $0.unpin(appID) : $0.pin(appID) }
        case .taskbar(let display):
            var updated = taskbarPins(display: display)
            updated.toggle(appID)
            setTaskbarPins(updated, display: display)
        }
    }

    private func setTaskbarPins(_ pins: PinList, display: String) {
        taskbarPinsByDisplay[display] = pins
        preferences.setTaskbarPins(pins, forDisplay: display)
    }

    /// Applies a drop on a display's taskbar. `target` nil means "after the last item".
    func dropOnTaskbar(_ source: String, before target: String?, display: String, visibleUnpinned: [String]) {
        guard !source.hasPrefix(StartLayout.groupPayloadPrefix) else { return }
        switch TaskbarDrop.apply(source: source, target: target, pins: taskbarPins(display: display),
                                 visibleUnpinned: visibleUnpinned, unpinnedOrder: unpinnedOrder) {
        case .none: break
        case .pins(let pins): setTaskbarPins(pins, display: display)
        case .unpinnedOrder(let order): unpinnedOrder = order
        }
    }

    // MARK: Start groups

    /// Handles a drop in the start tiles. `source` is an app ID or a group payload.
    /// `group` nil means "below all groups": apps get a new group, groups move to the end.
    func dropOnStart(_ source: String, display: String, group: String?, before target: String? = nil) {
        uiLog.notice("start drop source=\(source, privacy: .public) group=\(group ?? "nil", privacy: .public) before=\(target ?? "nil", privacy: .public)")
        if source.hasPrefix(StartLayout.groupPayloadPrefix) {
            let groupID = String(source.dropFirst(StartLayout.groupPayloadPrefix.count))
            updateStart(display: display) { $0.moveGroup(groupID, before: group) }
        } else if let group {
            updateStart(display: display) { $0.move(source, toGroup: group, before: target) }
        } else {
            updateStart(display: display) { $0.moveToNewGroup(source) }
        }
    }

    func renameStartGroup(_ groupID: String, to name: String, display: String) {
        updateStart(display: display) { $0.rename(groupID, to: name) }
    }

    func removeStartGroup(_ groupID: String, display: String) {
        updateStart(display: display) { $0.removeGroup(groupID) }
    }

    /// Switching to "same everywhere" adopts the tiles of `display` for all displays.
    /// Own layouts stay stored, so switching back restores them.
    func setStartLayoutPerDisplay(_ perDisplay: Bool, from display: String) {
        guard perDisplay != startLayoutPerDisplay else { return }
        if !perDisplay {
            let current = startLayout(display: display)
            updateSharedStart { $0 = current }
        }
        startLayoutPerDisplay = perDisplay
        preferences.startLayoutPerDisplay = perDisplay
    }

    /// The start tiles shown on a display (its own layout, or the shared one).
    func startLayout(display: String) -> StartLayout {
        guard startLayoutPerDisplay else { return startLayout }
        if let layout = startLayoutsByDisplay[display] { return layout }
        return preferences.startLayout(forDisplay: display) ?? startLayout
    }

    /// The first change on a display copies the shared layout, so other displays stay untouched.
    private func updateStart(display: String, _ change: (inout StartLayout) -> Void) {
        guard startLayoutPerDisplay else { return updateSharedStart(change) }
        var layout = startLayout(display: display)
        change(&layout)
        startLayoutsByDisplay[display] = layout
        preferences.setStartLayout(layout, forDisplay: display)
    }

    private func updateSharedStart(_ change: (inout StartLayout) -> Void) {
        var layout = startLayout
        change(&layout)
        guard layout != startLayout || preferences.startLayout == nil else { return }
        startLayout = layout
        preferences.startLayout = layout
    }

    func launch(_ app: InstalledApp, on display: CGDirectDisplayID? = nil) {
        if let display { onOpen?(app.id, display) }
        open(app.url, name: app.name)
    }

    /// Launches by catalog ID or bundle identifier. For running apps this
    /// activates them (or opens a new instance window, depending on the app).
    func launch(appKey: String, fallbackName: String, on display: CGDirectDisplayID? = nil) {
        if let app = app(id: appKey) {
            launch(app, on: display)
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: appKey) {
            if let display { onOpen?(appKey, display) }
            open(url, name: fallbackName)
        }
    }

    /// Opens a scanned app bundle (also ones outside the catalog, e.g. from the app search).
    func launch(_ record: AppRecord, on display: CGDirectDisplayID? = nil) {
        if let display { onOpen?(record.id, display) }
        open(URL(fileURLWithPath: record.path), name: record.name)
    }

    private func open(_ url: URL, name: String, activates: Bool = true) {
        statusMessage = ""
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = activates
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { [weak self] _, error in
            guard let error else { return }
            let message = "„\(name)“ konnte nicht geöffnet werden: \(error.localizedDescription)"
            Task { @MainActor in self?.statusMessage = message }
        }
    }
}
