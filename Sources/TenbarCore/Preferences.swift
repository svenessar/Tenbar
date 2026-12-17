import Foundation

/// Where an app is pinned. Like Windows 10, taskbar and start menu keep separate lists.
public enum PinLocation: String, CaseIterable, Sendable {
    case taskbar, start
}

/// Typed access to persisted settings.
public struct Preferences {
    private enum Key {
        static let combineMode = "CombineMode"
        static let showLabels = "ShowLabels"
        static let showLabelsByDisplay = "ShowLabelsByDisplay"
        static let keepWindowsAboveBar = "KeepWindowsAboveBar"
        static let startMenuSizes = "StartMenuSizes"
        static let startAllAppsHiddenDisplays = "StartAllAppsHiddenDisplays"
        static let startMenuScales = "StartMenuScales"
        static let taskbarPinsByDisplay = "TaskbarPinsByDisplay"
        static let startLayout = "StartLayout"
        static let startLayoutsByDisplay = "StartLayoutsByDisplay"
        static let startLayoutPerDisplay = "StartLayoutPerDisplay"
        static let clockHiddenDisplays = "ClockHiddenDisplays"
        static let trashHiddenDisplays = "TrashHiddenDisplays"
        static let miniPlayerHiddenDisplays = "MiniPlayerHiddenDisplays"
        static let savedVideos = "SavedVideos"
        static let appDisplayBindings = "AppDisplayBindings"
        static let startupApps = "StartupApps"
        static let hiddenPowerActions = "HiddenPowerActions"
        static let powerMenuShowsQuit = "PowerMenuShowsQuit"
        static let powerButtonMode = "PowerButtonMode"
        static let launcherHotKey = "LauncherHotKey"
        static let launcherHistory = "LauncherHistory"

        static func pinnedAppIDs(_ location: PinLocation) -> String {
            switch location {
            case .taskbar: "PinnedAppIDs"
            case .start: "StartPinnedAppIDs"
            }
        }

        static func pinsInitialized(_ location: PinLocation) -> String {
            switch location {
            case .taskbar: "PinsInitialized"
            case .start: "StartPinsInitialized"
            }
        }
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// nil means the list was never initialized (distinct from an empty list the user cleared).
    public func pins(_ location: PinLocation) -> PinList? {
        guard defaults.bool(forKey: Key.pinsInitialized(location)) else { return nil }
        return PinList(defaults.stringArray(forKey: Key.pinnedAppIDs(location)) ?? [])
    }

    public func setPins(_ pins: PinList?, _ location: PinLocation) {
        if let pins {
            defaults.set(pins.ids, forKey: Key.pinnedAppIDs(location))
            defaults.set(true, forKey: Key.pinsInitialized(location))
        } else {
            defaults.removeObject(forKey: Key.pinnedAppIDs(location))
            defaults.removeObject(forKey: Key.pinsInitialized(location))
        }
    }

    public var combineMode: CombineMode {
        get { defaults.string(forKey: Key.combineMode).flatMap(CombineMode.init(rawValue:)) ?? .always }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Key.combineMode) }
    }

    /// Show names next to icons of running apps. Default for displays without their own setting; defaults to true.
    public var showLabels: Bool {
        get { defaults.object(forKey: Key.showLabels) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Key.showLabels) }
    }

    /// Per-display label setting (display key → shown). Displays without an entry use `showLabels`.
    public var showLabelsByDisplay: [String: Bool] {
        get { defaults.dictionary(forKey: Key.showLabelsByDisplay) as? [String: Bool] ?? [:] }
        nonmutating set { defaults.set(newValue, forKey: Key.showLabelsByDisplay) }
    }

    public func showsLabels(forDisplay key: String) -> Bool {
        showLabelsByDisplay[key] ?? showLabels
    }

    public func setShowsLabels(_ shows: Bool, forDisplay key: String) {
        var all = showLabelsByDisplay
        all[key] = shows
        showLabelsByDisplay = all
    }

    /// Move and shrink windows so they don't reach behind the taskbar. Defaults to true.
    public var keepWindowsAboveBar: Bool {
        get { defaults.object(forKey: Key.keepWindowsAboveBar) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Key.keepWindowsAboveBar) }
    }

    /// Grouped start tiles. nil means never saved (migrate from `pins(.start)`).
    public var startLayout: StartLayout? {
        get { defaults.data(forKey: Key.startLayout).flatMap { try? JSONDecoder().decode(StartLayout.self, from: $0) } }
        nonmutating set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Key.startLayout) }
    }

    /// Each display has its own start tiles (true, default) or all share `startLayout`.
    public var startLayoutPerDisplay: Bool {
        get { defaults.object(forKey: Key.startLayoutPerDisplay) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Key.startLayoutPerDisplay) }
    }

    /// Start tiles of one display. nil means the display has no own layout yet and uses `startLayout`.
    public func startLayout(forDisplay key: String) -> StartLayout? {
        guard let data = (defaults.dictionary(forKey: Key.startLayoutsByDisplay) as? [String: Data])?[key] else { return nil }
        return try? JSONDecoder().decode(StartLayout.self, from: data)
    }

    public func setStartLayout(_ layout: StartLayout?, forDisplay key: String) {
        var all = defaults.dictionary(forKey: Key.startLayoutsByDisplay) as? [String: Data] ?? [:]
        all[key] = layout.flatMap { try? JSONEncoder().encode($0) }
        defaults.set(all, forKey: Key.startLayoutsByDisplay)
    }

    /// Taskbar pins of one display. nil means the display has no own list yet and uses `pins(.taskbar)`.
    public func taskbarPins(forDisplay key: String) -> PinList? {
        (defaults.dictionary(forKey: Key.taskbarPinsByDisplay) as? [String: [String]])?[key].map(PinList.init)
    }

    public func setTaskbarPins(_ pins: PinList?, forDisplay key: String) {
        var all = defaults.dictionary(forKey: Key.taskbarPinsByDisplay) as? [String: [String]] ?? [:]
        all[key] = pins?.ids
        defaults.set(all, forKey: Key.taskbarPinsByDisplay)
    }

    /// Start menu size per display (keyed by a stable display identifier). nil means default size.
    public func startMenuSize(forDisplay key: String) -> StartMenuSize? {
        guard let data = (defaults.dictionary(forKey: Key.startMenuSizes) as? [String: Data])?[key] else { return nil }
        return try? JSONDecoder().decode(StartMenuSize.self, from: data)
    }

    public func setStartMenuSize(_ size: StartMenuSize?, forDisplay key: String) {
        var all = defaults.dictionary(forKey: Key.startMenuSizes) as? [String: Data] ?? [:]
        all[key] = size.flatMap { try? JSONEncoder().encode($0) }
        defaults.set(all, forKey: Key.startMenuSizes)
    }

    /// Text and icon zoom of the start menu on one display. Defaults to `StartMenuScale.standard`.
    public func startMenuScale(forDisplay key: String) -> Double {
        (defaults.dictionary(forKey: Key.startMenuScales) as? [String: Double])?[key].map(StartMenuScale.clamped) ?? StartMenuScale.standard
    }

    public func setStartMenuScale(_ scale: Double?, forDisplay key: String) {
        var all = defaults.dictionary(forKey: Key.startMenuScales) as? [String: Double] ?? [:]
        all[key] = scale.map(StartMenuScale.clamped)
        defaults.set(all, forKey: Key.startMenuScales)
    }

    /// Whether the start menu on one display shows the "All apps" column. Defaults to true.
    public func startShowsAllApps(forDisplay key: String) -> Bool {
        !(defaults.stringArray(forKey: Key.startAllAppsHiddenDisplays) ?? []).contains(key)
    }

    public func setStartShowsAllApps(_ shows: Bool, forDisplay key: String) {
        var hidden = Set(defaults.stringArray(forKey: Key.startAllAppsHiddenDisplays) ?? [])
        if shows { hidden.remove(key) } else { hidden.insert(key) }
        defaults.set(hidden.sorted(), forKey: Key.startAllAppsHiddenDisplays)
    }

    /// Displays whose taskbar hides the clock. The clock is shown by default.
    public var clockHiddenDisplays: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.clockHiddenDisplays) ?? []) }
        nonmutating set { defaults.set(newValue.sorted(), forKey: Key.clockHiddenDisplays) }
    }

    public func showsClock(forDisplay key: String) -> Bool {
        !clockHiddenDisplays.contains(key)
    }

    public func setShowsClock(_ shows: Bool, forDisplay key: String) {
        var hidden = clockHiddenDisplays
        if shows { hidden.remove(key) } else { hidden.insert(key) }
        clockHiddenDisplays = hidden
    }

    /// Displays whose taskbar hides the trash. The trash is shown by default.
    public var trashHiddenDisplays: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.trashHiddenDisplays) ?? []) }
        nonmutating set { defaults.set(newValue.sorted(), forKey: Key.trashHiddenDisplays) }
    }

    public func showsTrash(forDisplay key: String) -> Bool {
        !trashHiddenDisplays.contains(key)
    }

    public func setShowsTrash(_ shows: Bool, forDisplay key: String) {
        var hidden = trashHiddenDisplays
        if shows { hidden.remove(key) } else { hidden.insert(key) }
        trashHiddenDisplays = hidden
    }

    /// Displays whose taskbar hides the YouTube mini player button. The button is shown by default.
    public var miniPlayerHiddenDisplays: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.miniPlayerHiddenDisplays) ?? []) }
        nonmutating set { defaults.set(newValue.sorted(), forKey: Key.miniPlayerHiddenDisplays) }
    }

    public func showsMiniPlayer(forDisplay key: String) -> Bool {
        !miniPlayerHiddenDisplays.contains(key)
    }

    public func setShowsMiniPlayer(_ shows: Bool, forDisplay key: String) {
        var hidden = miniPlayerHiddenDisplays
        if shows { hidden.remove(key) } else { hidden.insert(key) }
        miniPlayerHiddenDisplays = hidden
    }

    /// Entries hidden from the start menu's power menu. All are shown by default.
    public var hiddenPowerActions: Set<PowerAction> {
        get { Set((defaults.stringArray(forKey: Key.hiddenPowerActions) ?? []).compactMap(PowerAction.init(rawValue:))) }
        nonmutating set { defaults.set(newValue.map(\.rawValue).sorted(), forKey: Key.hiddenPowerActions) }
    }

    public func showsPowerAction(_ action: PowerAction) -> Bool {
        !hiddenPowerActions.contains(action)
    }

    public func setShowsPowerAction(_ shows: Bool, _ action: PowerAction) {
        var hidden = hiddenPowerActions
        if shows { hidden.remove(action) } else { hidden.insert(action) }
        hiddenPowerActions = hidden
    }

    /// "Quit Tenbar" in the power menu. Defaults to true; the taskbar context menu always offers it.
    public var powerMenuShowsQuit: Bool {
        get { defaults.object(forKey: Key.powerMenuShowsQuit) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Key.powerMenuShowsQuit) }
    }

    /// Power button shows the menu (default) or runs one entry directly.
    public var powerButtonMode: PowerButtonMode {
        get { defaults.string(forKey: Key.powerButtonMode).map(PowerButtonMode.init(rawValue:)) ?? .menu }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Key.powerButtonMode) }
    }

    /// Videos saved in the mini player, in the order they were saved.
    public var savedVideos: [SavedVideo] {
        get { defaults.data(forKey: Key.savedVideos).flatMap { try? JSONDecoder().decode([SavedVideo].self, from: $0) } ?? [] }
        nonmutating set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.savedVideos) }
    }

    /// App key → display key: new windows of these apps always go to that display.
    public var appDisplayBindings: [String: String] {
        get { defaults.dictionary(forKey: Key.appDisplayBindings) as? [String: String] ?? [:] }
        nonmutating set { defaults.set(newValue, forKey: Key.appDisplayBindings) }
    }

    public func setBoundDisplay(_ display: String?, forApp appKey: String) {
        var all = appDisplayBindings
        all[appKey] = display
        appDisplayBindings = all
    }

    /// Apps Tenbar opens after it starts, in this order. Reads the earlier plain list of app keys
    /// (default delay each) until the list is saved again.
    public var startupApps: [StartupApp] {
        get {
            if let data = defaults.data(forKey: Key.startupApps),
               let apps = try? JSONDecoder().decode([StartupApp].self, from: data) {
                return apps
            }
            return (defaults.stringArray(forKey: Key.startupApps) ?? []).map { StartupApp(appKey: $0) }
        }
        nonmutating set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.startupApps) }
    }

    /// Shortcut for the app search. Defaults to ⌘Space (Spotlight's shortcut must be turned off for it).
    public var launcherHotKey: LauncherHotKey {
        get { defaults.string(forKey: Key.launcherHotKey).flatMap(LauncherHotKey.init(rawValue:)) ?? .commandSpace }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Key.launcherHotKey) }
    }

    public var launcherHistory: LauncherHistory {
        get { defaults.data(forKey: Key.launcherHistory).flatMap { try? JSONDecoder().decode(LauncherHistory.self, from: $0) } ?? LauncherHistory() }
        nonmutating set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.launcherHistory) }
    }
}
