import CoreGraphics
import Foundation
import Testing
@testable import TenbarCore

@Suite struct StableOrderTests {
    @Test func appendsNewIDsAndKeepsExistingPositions() {
        var order = StableOrder<Int>()
        #expect(order.update(with: [1, 2, 3]) == [1, 2, 3])
        #expect(order.update(with: [3, 4, 1, 2]) == [1, 2, 3, 4])
    }

    @Test func dropsVanishedIDs() {
        var order = StableOrder([1, 2, 3])
        #expect(order.update(with: [3, 1]) == [1, 3])
    }

    @Test func ignoresDuplicatesInInput() {
        var order = StableOrder<Int>()
        #expect(order.update(with: [1, 1, 2]) == [1, 2])
    }

    @Test func movesBeforeTarget() {
        var order = StableOrder([1, 2, 3, 4])
        order.move(4, before: 2)
        #expect(order.ids == [1, 4, 2, 3])
        order.move(1, before: 3)
        #expect(order.ids == [4, 2, 1, 3])
        order.move(9, before: 1)
        #expect(order.ids == [4, 2, 1, 3])
    }
}

@Suite struct PinListTests {
    @Test func removesDuplicatesOnInit() {
        #expect(PinList(["a", "b", "a"]).ids == ["a", "b"])
    }

    @Test func toggleAddsAndRemoves() {
        var pins = PinList(["a"])
        pins.toggle("b")
        #expect(pins.ids == ["a", "b"])
        pins.toggle("a")
        #expect(pins.ids == ["b"])
        pins.pin("b")
        #expect(pins.ids == ["b"])
    }

    @Test func defaultsPreferInstalledPreferredApps() {
        let pins = PinList.defaults(available: ["x", "safari", "mail"], preferred: ["finder", "safari", "mail"])
        #expect(pins.ids == ["safari", "mail"])
    }

    @Test func defaultsFallBackToFirstApps() {
        let pins = PinList.defaults(available: ["a", "b", "c"], preferred: ["z"], fallbackCount: 2)
        #expect(pins.ids == ["a", "b"])
    }
}

@Suite struct PreferencesTests {
    @Test func startLayoutPerDisplayRoundTrip() throws {
        let suite = "TenbarTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)

        #expect(preferences.startLayoutPerDisplay)
        preferences.startLayoutPerDisplay = false
        #expect(!preferences.startLayoutPerDisplay)

        #expect(preferences.startLayout(forDisplay: "A") == nil)
        let layout = StartLayout(pins: PinList(["x", "y"]))
        preferences.setStartLayout(layout, forDisplay: "A")
        #expect(preferences.startLayout(forDisplay: "A") == layout)
        #expect(preferences.startLayout(forDisplay: "B") == nil)
        preferences.setStartLayout(nil, forDisplay: "A")
        #expect(preferences.startLayout(forDisplay: "A") == nil)
    }

    @Test func pinsRoundTripAndDistinguishUninitialized() throws {
        let suite = "TenbarTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)

        #expect(preferences.pins(.taskbar) == nil)
        preferences.setPins(PinList(), .taskbar)
        #expect(preferences.pins(.taskbar) == PinList())
        preferences.setPins(PinList(["a", "b"]), .taskbar)
        #expect(preferences.pins(.taskbar)?.ids == ["a", "b"])
    }

    @Test func taskbarAndStartPinsAreIndependent() throws {
        let suite = "TenbarTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)

        preferences.setPins(PinList(["finder"]), .taskbar)
        #expect(preferences.pins(.start) == nil)
        preferences.setPins(PinList(["mail", "notes"]), .start)
        #expect(preferences.pins(.taskbar)?.ids == ["finder"])
        #expect(preferences.pins(.start)?.ids == ["mail", "notes"])
    }

    @Test func taskbarPinsArePerDisplay() throws {
        let suite = "TenbarTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)

        preferences.setPins(PinList(["finder"]), .taskbar)
        #expect(preferences.taskbarPins(forDisplay: "A") == nil)
        preferences.setTaskbarPins(PinList(["mail"]), forDisplay: "A")
        preferences.setTaskbarPins(PinList(), forDisplay: "B")
        #expect(preferences.taskbarPins(forDisplay: "A")?.ids == ["mail"])
        #expect(preferences.taskbarPins(forDisplay: "B") == PinList())
        #expect(preferences.pins(.taskbar)?.ids == ["finder"])
        preferences.setTaskbarPins(nil, forDisplay: "A")
        #expect(preferences.taskbarPins(forDisplay: "A") == nil)
    }

    @Test func keepsExistingTaskbarPinsFromEarlierVersion() throws {
        let suite = "TenbarTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["safari"], forKey: "PinnedAppIDs")
        defaults.set(true, forKey: "PinsInitialized")

        let preferences = Preferences(defaults: defaults)
        #expect(preferences.pins(.taskbar)?.ids == ["safari"])
        #expect(preferences.pins(.start) == nil)
    }
}

@Suite struct ScreenGeometryTests {
    let primary = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let right = CGRect(x: 1440, y: 0, width: 1920, height: 1080)

    @Test func convertsAccessibilityToCocoa() {
        let ax = CGRect(x: 100, y: 50, width: 400, height: 300)
        let cocoa = ScreenGeometry.cocoaRect(fromAccessibility: ax, primaryScreenHeight: 900)
        #expect(cocoa == CGRect(x: 100, y: 550, width: 400, height: 300))
    }

    @Test func picksScreenWithLargestOverlap() {
        let mostlyRight = CGRect(x: 1300, y: 100, width: 800, height: 400)
        #expect(ScreenGeometry.bestScreenIndex(for: mostlyRight, screens: [primary, right]) == 1)
        let mostlyLeft = CGRect(x: 1000, y: 100, width: 600, height: 400)
        #expect(ScreenGeometry.bestScreenIndex(for: mostlyLeft, screens: [primary, right]) == 0)
    }

    @Test func returnsNilOffscreen() {
        let offscreen = CGRect(x: -5000, y: -5000, width: 100, height: 100)
        #expect(ScreenGeometry.bestScreenIndex(for: offscreen, screens: [primary, right]) == nil)
    }
}

@Suite struct AppScannerTests {
    @Test func findsAppsSortedAndSkipsNestedBundles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("TenbarScan-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        try fm.createDirectory(at: root.appendingPathComponent("Zeta.app/Contents/Helpers/Inner.app"), withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent("Utilities/alpha.app"), withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent("NotAnApp"), withIntermediateDirectories: true)

        let names = AppScanner.scan(roots: [root], extras: []).map(\.name)
        #expect(names == ["alpha", "Zeta"])
    }

    @Test func findsSafariInCryptex() throws {
        try #require(FileManager.default.fileExists(atPath: "/System/Cryptexes/App/System/Applications/Safari.app"))
        #expect(AppScanner.scan().contains { $0.id == "com.apple.Safari" })
    }
}

@Suite struct TaskbarLayoutTests {
    let windows: [(id: Int, appKey: String)] = [(1, "mail"), (2, "safari"), (3, "mail"), (4, "notes")]

    @Test func alwaysMergesPinnedAppsWithTheirWindows() {
        let items = TaskbarLayout.items(pinnedAppKeys: ["finder", "safari"], windows: windows, mode: .always)
        #expect(items.map(\.appKey) == ["finder", "safari", "mail", "notes"])
        #expect(items.map(\.windowIDs) == [[], [2], [1, 3], [4]])
        #expect(items.map(\.isPinned) == [true, true, false, false])
        #expect(items.allSatisfy { $0.representsApp })
    }

    @Test func neverShowsOneItemPerWindowAtThePinnedPosition() {
        let items = TaskbarLayout.items(pinnedAppKeys: ["finder", "mail"], windows: windows, mode: .never)
        #expect(items.map(\.appKey) == ["finder", "mail", "mail", "safari", "notes"])
        #expect(items.map(\.windowIDs) == [[], [1], [3], [2], [4]])
        #expect(items.map(\.representsApp) == [true, false, false, false, false])
    }

    @Test func closedPinsComeBeforeRunningApps() {
        for mode in CombineMode.allCases {
            let items = TaskbarLayout.items(pinnedAppKeys: ["notes", "finder", "safari", "music"], windows: windows, mode: mode)
            #expect(items.map(\.appKey) == ["finder", "music", "notes", "safari", "mail"].flatMap { key in
                mode == .never && key == "mail" ? [key, key] : [key]
            })
        }
    }

    @Test func itemIDsAreUnique() {
        for mode in CombineMode.allCases {
            let items = TaskbarLayout.items(pinnedAppKeys: ["mail"], windows: windows, mode: mode)
            #expect(Set(items.map(\.id)).count == items.count)
        }
    }

    @Test func combineModePersists() throws {
        let suite = "TenbarTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)
        #expect(preferences.combineMode == .always)
        preferences.combineMode = .never
        #expect(Preferences(defaults: defaults).combineMode == .never)
        #expect(preferences.showLabels)
        preferences.showLabels = false
        #expect(Preferences(defaults: defaults).showLabels == false)
        #expect(!preferences.showsLabels(forDisplay: "A"))
        preferences.setShowsLabels(true, forDisplay: "A")
        #expect(Preferences(defaults: defaults).showsLabels(forDisplay: "A"))
        #expect(!preferences.showsLabels(forDisplay: "B"))
    }
}

@Suite struct TaskbarDropTests {
    let pins = PinList(["finder", "safari", "mail"])

    func drop(_ source: String, on target: String?, visible: [String] = ["notes", "music"], order: [String] = []) -> TaskbarDrop.Result {
        TaskbarDrop.apply(source: source, target: target, pins: pins, visibleUnpinned: visible, unpinnedOrder: order)
    }

    @Test func reordersPinnedApps() {
        #expect(drop("mail", on: "finder") == .pins(PinList(["mail", "finder", "safari"])))
        #expect(drop("finder", on: nil) == .pins(PinList(["safari", "mail", "finder"])))
    }

    @Test func pinnedDroppedOnUnpinnedMovesToEndOfPins() {
        #expect(drop("finder", on: "notes") == .pins(PinList(["safari", "mail", "finder"])))
        #expect(drop("mail", on: "notes") == TaskbarDrop.Result.none)
    }

    @Test func reordersUnpinnedAppsAndKeepsHiddenOnes() {
        #expect(drop("music", on: "notes", order: ["photos"]) == .unpinnedOrder(["music", "notes", "photos"]))
        #expect(drop("notes", on: nil) == .unpinnedOrder(["music", "notes"]))
    }

    @Test func unpinnedCannotMoveIntoPinnedArea() {
        #expect(drop("notes", on: "safari") == TaskbarDrop.Result.none)
    }

    @Test func externalAppGetsPinnedAtDropPosition() {
        #expect(drop("calendar", on: "safari") == .pins(PinList(["finder", "calendar", "safari", "mail"])))
        #expect(drop("calendar", on: nil) == .pins(PinList(["finder", "safari", "mail", "calendar"])))
        #expect(drop("calendar", on: "notes") == .pins(PinList(["finder", "safari", "mail", "calendar"])))
    }

    @Test func droppingOnItselfDoesNothing() {
        #expect(drop("safari", on: "safari") == TaskbarDrop.Result.none)
    }

    @Test func layoutHonorsUnpinnedOrder() {
        let windows: [(id: Int, appKey: String)] = [(1, "notes"), (2, "music"), (3, "photos")]
        let items = TaskbarLayout.items(pinnedAppKeys: [], windows: windows, mode: .always, unpinnedOrder: ["music", "notes"])
        #expect(items.map(\.appKey) == ["music", "notes", "photos"])
    }
}

@Suite struct StartMenuSizeTests {
    let base = StartMenuSize.standard

    @Test func cornerDragChangesPinnedWidthAndHeight() {
        let size = base.resized(width: 100, height: 50, maxTotalWidth: 2000, maxHeight: 1000)
        #expect(size == StartMenuSize(allAppsWidth: 240, pinnedWidth: 360, height: 530))
    }

    @Test func cornerDragIsClampedToScreen() {
        let size = base.resized(width: 5000, height: 5000, maxTotalWidth: 1000, maxHeight: 700)
        #expect(size.totalWidth == 1000)
        #expect(size.height == 700)
        let small = base.resized(width: -5000, height: -5000, maxTotalWidth: 1000, maxHeight: 700)
        #expect(small.pinnedWidth == StartMenuSize.minPinnedWidth)
        #expect(small.height == StartMenuSize.minHeight(scale: StartMenuScale.standard))
    }

    @Test func minHeightGrowsWithScale() {
        let small = StartMenuSize.minHeight(scale: StartMenuScale.range.lowerBound)
        let large = StartMenuSize.minHeight(scale: StartMenuScale.range.upperBound)
        #expect(small >= StartMenuSize.minHeight)
        #expect(large > small)
        let low = StartMenuSize(allAppsWidth: 240, pinnedWidth: 260, height: 100)
        #expect(low.clamped(maxTotalWidth: 2000, maxHeight: 1000, scale: 1.8).height == large)
        #expect(StartMenuSize.minHeight(scale: 1, showsGroupHeader: false) < StartMenuSize.minHeight(scale: 1))
    }

    @Test func splitKeepsTotalWidth() {
        let size = base.splitMoved(by: 60)
        #expect(size.allAppsWidth == 300)
        #expect(size.totalWidth == base.totalWidth)
        #expect(base.splitMoved(by: -500).allAppsWidth == StartMenuSize.allAppsRange.lowerBound)
        #expect(base.splitMoved(by: 500).pinnedWidth == StartMenuSize.minPinnedWidth)
    }

    @Test func sizesArePersistedPerDisplay() {
        let suite = "TenbarTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = Preferences(defaults: defaults)
        let big = StartMenuSize(allAppsWidth: 300, pinnedWidth: 600, height: 800)
        prefs.setStartMenuSize(big, forDisplay: "A")
        #expect(prefs.startMenuSize(forDisplay: "A") == big)
        #expect(prefs.startMenuSize(forDisplay: "B") == nil)
        prefs.setStartMenuSize(nil, forDisplay: "A")
        #expect(prefs.startMenuSize(forDisplay: "A") == nil)
    }

    @Test func hidingAllAppsDropsItsWidth() {
        #expect(base.width(showsAllApps: false) == StartMenuSize.railWidth + base.pinnedWidth)
        #expect(base.totalWidth == StartMenuSize.railWidth + base.allAppsWidth + base.pinnedWidth)
        let wide = StartMenuSize(allAppsWidth: 240, pinnedWidth: 2000, height: 480)
        #expect(wide.clamped(maxTotalWidth: 1000, maxHeight: 1000, showsAllApps: false).pinnedWidth == 1000 - StartMenuSize.railWidth)
    }

    @Test func allAppsVisibilityIsPersistedPerDisplay() {
        let defaults = UserDefaults(suiteName: "TenbarTests-\(UUID())")!
        let prefs = Preferences(defaults: defaults)
        #expect(prefs.startShowsAllApps(forDisplay: "A"))
        prefs.setStartShowsAllApps(false, forDisplay: "A")
        #expect(!prefs.startShowsAllApps(forDisplay: "A"))
        #expect(prefs.startShowsAllApps(forDisplay: "B"))
        prefs.setStartShowsAllApps(true, forDisplay: "A")
        #expect(prefs.startShowsAllApps(forDisplay: "A"))
    }

    @Test func clockVisibilityIsPersistedPerDisplay() {
        let defaults = UserDefaults(suiteName: "TenbarTests-\(UUID())")!
        let prefs = Preferences(defaults: defaults)
        #expect(prefs.showsClock(forDisplay: "A"))
        prefs.setShowsClock(false, forDisplay: "A")
        #expect(!prefs.showsClock(forDisplay: "A"))
        #expect(prefs.showsClock(forDisplay: "B"))
        #expect(!Preferences(defaults: defaults).showsClock(forDisplay: "A"))
        prefs.setShowsClock(true, forDisplay: "A")
        #expect(prefs.showsClock(forDisplay: "A"))
    }

    @Test func trashVisibilityIsPersistedPerDisplay() {
        let defaults = UserDefaults(suiteName: "TenbarTests-\(UUID())")!
        let prefs = Preferences(defaults: defaults)
        #expect(prefs.showsTrash(forDisplay: "A"))
        prefs.setShowsTrash(false, forDisplay: "A")
        #expect(!prefs.showsTrash(forDisplay: "A"))
        #expect(prefs.showsTrash(forDisplay: "B"))
        #expect(prefs.showsClock(forDisplay: "A"))
        #expect(!Preferences(defaults: defaults).showsTrash(forDisplay: "A"))
        prefs.setShowsTrash(true, forDisplay: "A")
        #expect(prefs.showsTrash(forDisplay: "A"))
    }

    @Test func powerActionVisibilityIsPersisted() {
        let defaults = UserDefaults(suiteName: "TenbarTests-\(UUID())")!
        let prefs = Preferences(defaults: defaults)
        #expect(PowerAction.allCases.allSatisfy(prefs.showsPowerAction))
        prefs.setShowsPowerAction(false, .sleep)
        #expect(!prefs.showsPowerAction(.sleep))
        #expect(prefs.showsPowerAction(.lock))
        #expect(Preferences(defaults: defaults).hiddenPowerActions == [.sleep])
        prefs.setShowsPowerAction(true, .sleep)
        #expect(prefs.showsPowerAction(.sleep))
        #expect(prefs.powerMenuShowsQuit)
        prefs.powerMenuShowsQuit = false
        #expect(!Preferences(defaults: defaults).powerMenuShowsQuit)
        #expect(prefs.powerButtonMode == .menu)
        prefs.powerButtonMode = .action(.shutDown)
        #expect(Preferences(defaults: defaults).powerButtonMode == .action(.shutDown))
        prefs.powerButtonMode = .quit
        #expect(Preferences(defaults: defaults).powerButtonMode == .quit)
        #expect(PowerButtonMode.allCases.allSatisfy { PowerButtonMode(rawValue: $0.rawValue) == $0 })
    }

    @Test func miniPlayerVisibilityIsPersistedPerDisplay() {
        let defaults = UserDefaults(suiteName: "TenbarTests-\(UUID())")!
        let prefs = Preferences(defaults: defaults)
        #expect(prefs.showsMiniPlayer(forDisplay: "A"))
        prefs.setShowsMiniPlayer(false, forDisplay: "A")
        #expect(!prefs.showsMiniPlayer(forDisplay: "A"))
        #expect(prefs.showsMiniPlayer(forDisplay: "B"))
        #expect(prefs.showsTrash(forDisplay: "A"))
        #expect(!Preferences(defaults: defaults).showsMiniPlayer(forDisplay: "A"))
        prefs.setShowsMiniPlayer(true, forDisplay: "A")
        #expect(prefs.showsMiniPlayer(forDisplay: "A"))
    }

    @Test func scaleIsPersistedPerDisplayAndClamped() {
        let defaults = UserDefaults(suiteName: "TenbarTests-\(UUID())")!
        let prefs = Preferences(defaults: defaults)
        #expect(prefs.startMenuScale(forDisplay: "A") == StartMenuScale.standard)
        prefs.setStartMenuScale(1.4, forDisplay: "A")
        #expect(prefs.startMenuScale(forDisplay: "A") == 1.4)
        #expect(prefs.startMenuScale(forDisplay: "B") == StartMenuScale.standard)
        prefs.setStartMenuScale(9, forDisplay: "B")
        #expect(prefs.startMenuScale(forDisplay: "B") == StartMenuScale.range.upperBound)
        prefs.setStartMenuScale(nil, forDisplay: "A")
        #expect(prefs.startMenuScale(forDisplay: "A") == StartMenuScale.standard)
    }

    @Test func onlySessionEndingActionsSkipReopen() {
        #expect(PowerAction.allCases.filter(\.endsSession) == [.logOut, .restart, .shutDown])
    }

    @Test func displayBindingsAndStartupAppsPersist() {
        let defaults = UserDefaults(suiteName: "TenbarTests-\(UUID())")!
        let prefs = Preferences(defaults: defaults)
        #expect(prefs.appDisplayBindings.isEmpty)
        #expect(prefs.startupApps.isEmpty)
        prefs.setBoundDisplay("A", forApp: "com.microsoft.teams2")
        prefs.setBoundDisplay("B", forApp: "com.apple.mail")
        prefs.setBoundDisplay(nil, forApp: "com.apple.mail")
        prefs.startupApps = [StartupApp(appKey: "com.microsoft.teams2", delay: 10), StartupApp(appKey: "com.apple.mail", delay: 0, opensInForeground: false)]
        let reloaded = Preferences(defaults: defaults)
        #expect(reloaded.appDisplayBindings == ["com.microsoft.teams2": "A"])
        #expect(reloaded.startupApps == [StartupApp(appKey: "com.microsoft.teams2", delay: 10), StartupApp(appKey: "com.apple.mail", delay: 0, opensInForeground: false)])
    }

    @Test func readsEarlierPlainStartupList() {
        let defaults = UserDefaults(suiteName: "TenbarTests-\(UUID())")!
        defaults.set(["com.microsoft.teams2"], forKey: "StartupApps")
        #expect(Preferences(defaults: defaults).startupApps == [StartupApp(appKey: "com.microsoft.teams2", delay: StartupApp.defaultDelay)])
    }
}

@Suite struct StartupAppTests {
    @Test func toggleMoveAndClamp() {
        var apps: [StartupApp] = []
        apps.toggle("a")
        apps.toggle("b")
        apps.toggle("c")
        apps.move("c", by: -1)
        #expect(apps.map(\.appKey) == ["a", "c", "b"])
        apps.move("a", by: -1)
        apps.move("b", by: 1)
        #expect(apps.map(\.appKey) == ["a", "c", "b"])
        apps.toggle("c")
        #expect(apps.map(\.appKey) == ["a", "b"])
        #expect(StartupApp(appKey: "x", delay: -5).delay == 0)
        #expect(StartupApp(appKey: "x", delay: 9999).delay == StartupApp.delayRange.upperBound)
    }

    @Test func earlierEntriesOpenInForeground() throws {
        let data = Data(#"[{"appKey":"com.microsoft.teams2","delay":5}]"#.utf8)
        let apps = try JSONDecoder().decode([StartupApp].self, from: data)
        #expect(apps == [StartupApp(appKey: "com.microsoft.teams2", delay: 5, opensInForeground: true)])
    }
}

@Suite struct BoundWindowsTests {
    let start = Date(timeIntervalSince1970: 1000)

    @Test func movesNewWindowsOfBoundAppsDuringGrace() {
        var bound = BoundWindows<Int, Int>()
        let bindings = ["teams": 2]
        // Window 1 already exists when the app gets watched for the first time: treated as new.
        #expect(bound.moves(windows: [(1, "teams", 1), (2, "mail", 1)], bindings: bindings, now: start).map(\.id) == [1])
        // App restores its own position shortly after: moved back.
        #expect(bound.moves(windows: [(1, "teams", 1)], bindings: bindings, now: start.addingTimeInterval(2)).map(\.display) == [2])
        // After the grace period the user may move it freely.
        #expect(bound.moves(windows: [(1, "teams", 1)], bindings: bindings, now: start.addingTimeInterval(5)).isEmpty)
        #expect(!bound.isWatching)
    }

    @Test func leavesWindowsOnTheirDisplayAndUnboundApps() {
        var bound = BoundWindows<Int, Int>()
        #expect(bound.moves(windows: [(1, "teams", 2), (2, "mail", 1)], bindings: ["teams": 2], now: start).isEmpty)
        // Binding later doesn't move known windows unless they are watched again.
        #expect(bound.moves(windows: [(2, "mail", 1)], bindings: ["mail": 2], now: start).isEmpty)
        bound.watch([2], now: start)
        #expect(bound.moves(windows: [(2, "mail", 1)], bindings: ["mail": 2], now: start).map(\.id) == [2])
    }
}

@Suite struct AppSearchTests {
    let names = ["App Store", "Mail", "Microsoft Word", "Système", "Photo Booth", "Photos", "Wordle"]

    func search(_ query: String) -> [String] {
        AppSearch.filter(names, query: query, name: { $0 })
    }

    @Test func emptyQueryKeepsEverything() {
        #expect(search("  ") == names)
    }

    @Test func ranksPrefixThenWordThenContains() {
        #expect(search("word") == ["Wordle", "Microsoft Word"])
        #expect(search("photo") == ["Photo Booth", "Photos"])
        #expect(search("ai") == ["Mail"])
    }

    @Test func ignoresCaseAndDiacritics() {
        #expect(search("SYSTEME") == ["Système"])
        #expect(search("mAIL") == ["Mail"])
    }

    @Test func matchesBundleIdentifierLast() {
        let apps = [AppRecord(id: "com.apple.iCal", name: "Calendar", path: ""),
                    AppRecord(id: "x.ical", name: "iCal Tools", path: "")]
        let result = AppSearch.filter(apps, query: "ical", name: \.name, id: \.id)
        #expect(result.map(\.name) == ["iCal Tools", "Calendar"])
    }

    @Test func noMatchReturnsEmpty() {
        #expect(search("zzz").isEmpty)
    }
}

@Suite struct StartLayoutTests {
    func layout() -> StartLayout {
        StartLayout(groups: [
            StartGroup(id: "work", name: "Arbeit", apps: ["mail", "calendar", "notes"]),
            StartGroup(id: "fun", name: "Freizeit", apps: ["music", "photos"]),
        ])
    }

    func apps(_ layout: StartLayout) -> [[String]] { layout.groups.map(\.apps) }

    @Test func migratesFlatPinsIntoOneGroup() {
        let migrated = StartLayout(pins: PinList(["a", "b"]), groupID: "g")
        #expect(migrated.groups == [StartGroup(id: "g", name: "", apps: ["a", "b"])])
        #expect(StartLayout(pins: PinList()).groups.isEmpty)
    }

    @Test func initDropsDuplicatesAndEmptyGroups() {
        let layout = StartLayout(groups: [StartGroup(id: "a", apps: ["x", "y"]), StartGroup(id: "b", apps: ["x"]), StartGroup(id: "c")])
        #expect(apps(layout) == [["x", "y"]])
    }

    @Test func pinAppendsToLastGroupOrCreatesOne() {
        var layout = layout()
        layout.pin("maps")
        layout.pin("mail")
        #expect(apps(layout) == [["mail", "calendar", "notes"], ["music", "photos", "maps"]])
        var empty = StartLayout()
        empty.pin("maps", newGroupID: "n")
        #expect(empty.groups == [StartGroup(id: "n", apps: ["maps"])])
    }

    @Test func unpinRemovesEmptyGroups() {
        var layout = layout()
        layout.unpin("music")
        layout.unpin("photos")
        #expect(layout.groups.map(\.id) == ["work"])
    }

    @Test func movesAppsBetweenGroups() {
        var layout = layout()
        layout.move("notes", toGroup: "fun", before: "photos")
        #expect(apps(layout) == [["mail", "calendar"], ["music", "notes", "photos"]])
        layout.move("mail", toGroup: "work", before: nil)
        #expect(apps(layout) == [["calendar", "mail"], ["music", "notes", "photos"]])
        layout.move("maps", toGroup: "work", before: "calendar")
        #expect(apps(layout) == [["maps", "calendar", "mail"], ["music", "notes", "photos"]])
    }

    @Test func movingLastAppOutRemovesGroup() {
        var layout = StartLayout(groups: [StartGroup(id: "a", apps: ["x"]), StartGroup(id: "b", apps: ["y"])])
        layout.move("x", toGroup: "b")
        #expect(layout.groups.map(\.id) == ["b"])
        layout.moveToNewGroup("y", groupID: "c")
        #expect(layout.groups == [StartGroup(id: "b", apps: ["x"]), StartGroup(id: "c", apps: ["y"])])
        var single = StartLayout(groups: [StartGroup(id: "a", apps: ["x"])])
        single.moveToNewGroup("x", groupID: "z")
        #expect(single.groups == [StartGroup(id: "z", apps: ["x"])])
    }

    @Test func newGroupAtEnd() {
        var layout = layout()
        layout.moveToNewGroup("calendar", groupID: "new")
        #expect(layout.groups.map(\.id) == ["work", "fun", "new"])
        #expect(layout.groupID(of: "calendar") == "new")
    }

    @Test func renamesAndMovesGroups() {
        var layout = layout()
        layout.rename("fun", to: "  Medien ")
        #expect(layout.groups[1].name == "Medien")
        layout.moveGroup("fun", before: "work")
        #expect(layout.groups.map(\.id) == ["fun", "work"])
        layout.moveGroup("fun", before: nil)
        #expect(layout.groups.map(\.id) == ["work", "fun"])
    }

    @Test func removeGroupUnpinsItsApps() {
        var layout = layout()
        layout.removeGroup("work")
        #expect(!layout.contains("mail"))
        #expect(layout.allApps == ["music", "photos"])
    }

    @Test func persistsThroughPreferences() throws {
        let suite = "TenbarTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)
        #expect(preferences.startLayout == nil)
        preferences.startLayout = layout()
        #expect(preferences.startLayout == layout())
    }
}

@Suite struct TileDropTests {
    // Two rows of 72x72 tiles with 6pt spacing below a 30pt header: a b c / d e
    let tiles: [(id: String, frame: CGRect)] = [
        ("a", CGRect(x: 0, y: 30, width: 72, height: 72)),
        ("b", CGRect(x: 78, y: 30, width: 72, height: 72)),
        ("c", CGRect(x: 156, y: 30, width: 72, height: 72)),
        ("d", CGRect(x: 0, y: 108, width: 72, height: 72)),
        ("e", CGRect(x: 78, y: 108, width: 72, height: 72)),
    ]

    func target(_ x: CGFloat, _ y: CGFloat) -> String? {
        TileDrop.target(location: CGPoint(x: x, y: y), tiles: tiles, headerMaxY: 30)
    }

    @Test func headerGoesToFront() { #expect(target(100, 10) == "a") }

    @Test func leftHalfOfTileInsertsBeforeIt() {
        #expect(target(80, 50) == "b")
        #expect(target(10, 120) == "d")
    }

    @Test func rightHalfInsertsAfter() {
        #expect(target(140, 50) == "c")
        #expect(target(220, 50) == "d") // end of first row → before first tile of next row
        #expect(target(140, 120) == nil) // end of last row → append
    }

    @Test func freeSpaceRightOfRowAndBelowAll() {
        #expect(target(300, 120) == nil)
        #expect(target(10, 300) == nil)
        #expect(target(10, 105) == "d") // gap between rows
    }

    @Test func emptyGroupAppends() {
        #expect(TileDrop.target(location: .zero, tiles: [], headerMaxY: 30) == nil)
    }
}

@Suite struct NewCommandsTests {
    @Test func finderFileMenuPutsCommandNFirst() {
        let items = [
            MenuItemInfo(title: "Neuer Ordner", key: "N", modifiers: 1),
            MenuItemInfo(title: "Neues Finder-Fenster", key: "N"),
            MenuItemInfo(title: "Neuer Tab", key: "T"),
            MenuItemInfo(title: "Öffnen", key: "O"),
            MenuItemInfo(title: "Neues Dokument", enabled: false),
        ]
        let commands = NewCommands.select(menuTitle: "Ablage", items: items)
        #expect(commands.map(\.title) == ["Neues Finder-Fenster", "Neuer Ordner", "Neuer Tab"])
        #expect(commands[0].path == ["Ablage", "Neues Finder-Fenster"])
        #expect(commands[1].shortcut == "⇧⌘N")
    }

    @Test func keepsSubmenuItemsAndMatchesCommandNWithoutPrefix() {
        let items = [
            MenuItemInfo(title: "Neues Fenster", children: [
                MenuItemInfo(title: "Basic", key: "N"),
                MenuItemInfo(title: "Pro"),
                MenuItemInfo(title: "", enabled: true),
            ]),
            MenuItemInfo(title: "Project…", key: "N"),
            MenuItemInfo(title: "New", children: [MenuItemInfo(title: "File", enabled: false)]),
        ]
        let commands = NewCommands.select(menuTitle: "File", items: items)
        #expect(commands.map(\.title) == ["Project…", "Neues Fenster"])
        #expect(commands[1].children.map(\.path) == [["File", "Neues Fenster", "Basic"], ["File", "Neues Fenster", "Pro"]])
    }

    @Test func shortcutText() {
        #expect(NewCommands.shortcutText(key: "n", modifiers: 0) == "⌘N")
        #expect(NewCommands.shortcutText(key: "N", modifiers: 3) == "⌥⇧⌘N")
        #expect(NewCommands.shortcutText(key: "N", modifiers: 8) == "N")
        #expect(NewCommands.shortcutText(key: nil, modifiers: 0) == nil)
    }
}

@Suite struct WindowPlacementTests {
    @Test func keepsRelativePosition() {
        let source = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let target = CGRect(x: 2000, y: 100, width: 2000, height: 1000)
        let moved = WindowPlacement.frame(CGRect(x: 250, y: 200, width: 500, height: 400), from: source, to: target)
        #expect(moved == CGRect(x: 2750, y: 400, width: 500, height: 400))
    }

    @Test func shrinksTooLargeWindows() {
        let moved = WindowPlacement.frame(CGRect(x: 0, y: 0, width: 3000, height: 1800),
                                          from: CGRect(x: 0, y: 0, width: 3360, height: 1890),
                                          to: CGRect(x: -1800, y: 0, width: 1800, height: 1100))
        #expect(moved == CGRect(x: -1800, y: 0, width: 1800, height: 1100))
    }

    @Test func usableAreaExcludesTaskbar() {
        let area = WindowPlacement.usableArea(screen: CGRect(x: 0, y: 0, width: 100, height: 100),
                                              visible: CGRect(x: 0, y: 0, width: 100, height: 95), barHeight: 40)
        #expect(area == CGRect(x: 0, y: 40, width: 100, height: 55))
    }

    @Test func fitAboveBarShrinksMaximizedWindow() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let usable = CGRect(x: 0, y: 46, width: 1000, height: 729)
        let fitted = WindowPlacement.fitAboveBar(CGRect(x: 0, y: 0, width: 1000, height: 775), screen: screen, usable: usable)
        #expect(fitted == usable)
    }

    @Test func fitAboveBarLeavesWindowDraggedDown() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let usable = CGRect(x: 0, y: 46, width: 1000, height: 729)
        #expect(WindowPlacement.fitAboveBar(CGRect(x: 100, y: 20, width: 400, height: 300), screen: screen, usable: usable) == nil)
        #expect(WindowPlacement.fitAboveBar(CGRect(x: 0, y: -100, width: 1000, height: 850), screen: screen, usable: usable) == nil)
    }

    @Test func fitAboveBarShrinksFullHeightWindowKeepingWidth() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let usable = CGRect(x: 0, y: 46, width: 1000, height: 729)
        let fitted = WindowPlacement.fitAboveBar(CGRect(x: 200, y: 0, width: 500, height: 775), screen: screen, usable: usable)
        #expect(fitted == CGRect(x: 200, y: 46, width: 500, height: 729))
    }

    @Test func fitAboveBarLeavesFittingAndFullScreenWindows() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let usable = CGRect(x: 0, y: 46, width: 1000, height: 729)
        #expect(WindowPlacement.fitAboveBar(CGRect(x: 0, y: 46, width: 500, height: 500), screen: screen, usable: usable) == nil)
        #expect(WindowPlacement.fitAboveBar(CGRect(x: 0, y: 45.5, width: 500, height: 500), screen: screen, usable: usable) == nil)
        #expect(WindowPlacement.fitAboveBar(screen, screen: screen, usable: usable) == nil)
    }

    @Test func movesOnlyNewWindowsOfTheApp() {
        var requests = PlacementRequests<Int, String>()
        let start = Date()
        requests.expect(appKey: "finder", on: "B", knownWindows: [1], now: start)
        #expect(requests.place(windows: [(1, "finder", "A"), (7, "mail", "A")], now: start).isEmpty)

        let moves = requests.place(windows: [(1, "finder", "A"), (2, "finder", "A")], now: start.addingTimeInterval(3))
        #expect(moves.map(\.id) == [2] && moves.map(\.display) == ["B"])
        // A restored second window shortly after is moved too, but not twice.
        let more = requests.place(windows: [(2, "finder", "A"), (3, "finder", "A")], now: start.addingTimeInterval(4))
        #expect(more.map(\.id) == [3])
        // After the follow-up time, new windows stay where they open.
        #expect(requests.place(windows: [(4, "finder", "A")], now: start.addingTimeInterval(10)).isEmpty)
        #expect(requests.isEmpty)
    }

    @Test func windowAlreadyOnTargetIsNotMovedAndRequestsExpire() {
        var requests = PlacementRequests<Int, String>()
        let start = Date()
        requests.expect(appKey: "x", on: "A", knownWindows: [], now: start)
        #expect(requests.place(windows: [(1, "x", "A")], now: start).isEmpty)
        requests.expect(appKey: "y", on: "A", knownWindows: [], now: start)
        #expect(requests.place(windows: [(5, "y", "B")], now: start.addingTimeInterval(30)).isEmpty)
    }
}

@Suite struct FullScreenDetectionTests {
    let screens = [CGRect(x: 0, y: 0, width: 1920, height: 1080), CGRect(x: 1920, y: 0, width: 2560, height: 1440)]

    @Test func detectsTopWindowCoveringScreen() {
        let windows = [CGRect(x: 1920, y: 0, width: 2560, height: 1440), CGRect(x: 100, y: 100, width: 800, height: 600)]
        #expect(ScreenGeometry.fullScreenIndices(screens: screens, windows: windows) == [1])
    }

    @Test func ignoresCoveringWindowBehindSmallerOne() {
        let windows = [CGRect(x: 100, y: 100, width: 800, height: 600), CGRect(x: 0, y: 0, width: 1920, height: 1080)]
        #expect(ScreenGeometry.fullScreenIndices(screens: screens, windows: windows).isEmpty)
    }

    @Test func maximizedWindowBelowMenuBarIsNotFullScreen() {
        let windows = [CGRect(x: 0, y: 25, width: 1920, height: 1055)]
        #expect(ScreenGeometry.fullScreenIndices(screens: screens, windows: windows).isEmpty)
    }
}

@Suite struct YouTubeLinkTests {
    @Test(arguments: [
        "https://www.youtube.com/watch?v=UPwt7q9ME_U",
        "https://www.youtube.com/watch?list=PL1&v=UPwt7q9ME_U&t=42s",
        "  youtube.com/watch?v=UPwt7q9ME_U\n",
        "https://m.youtube.com/watch?v=UPwt7q9ME_U",
        "https://music.youtube.com/watch?v=UPwt7q9ME_U&si=abc",
        "https://youtu.be/UPwt7q9ME_U?si=xyz",
        "https://www.youtube.com/shorts/UPwt7q9ME_U",
        "https://www.youtube.com/embed/UPwt7q9ME_U",
        "https://www.youtube-nocookie.com/embed/UPwt7q9ME_U",
        "https://www.youtube.com/live/UPwt7q9ME_U?feature=share",
        "UPwt7q9ME_U",
    ])
    func extractsVideoID(_ link: String) {
        #expect(YouTubeLink.videoID(from: link) == "UPwt7q9ME_U")
    }

    @Test(arguments: [
        "",
        "https://www.youtube.com/",
        "https://www.youtube.com/watch?v=short",
        "https://www.youtube.com/watch?v=UPwt7q9ME_U'x",
        "https://example.com/watch?v=UPwt7q9ME_U",
        "https://notyoutube.com/watch?v=UPwt7q9ME_U",
        "https://www.youtube.com/@channel",
        "UPwt7q9ME_",
    ])
    func rejectsOtherInput(_ link: String) {
        #expect(YouTubeLink.videoID(from: link) == nil)
    }
}

@Suite struct SavedVideoTests {
    @Test func savesUpdatesAndRemoves() {
        var videos: [SavedVideo] = []
        videos.save(SavedVideo(id: "AAAAAAAAAAA", title: "A"))
        videos.save(SavedVideo(id: "BBBBBBBBBBB", title: "B"))
        videos.save(SavedVideo(id: "AAAAAAAAAAA", title: "A neu"))
        #expect(videos == [SavedVideo(id: "AAAAAAAAAAA", title: "A neu"), SavedVideo(id: "BBBBBBBBBBB", title: "B")])
        #expect(videos.contains(videoID: "BBBBBBBBBBB"))
        videos.remove(videoID: "AAAAAAAAAAA")
        #expect(videos.map(\.id) == ["BBBBBBBBBBB"])
        #expect(!videos.contains(videoID: "AAAAAAAAAAA"))
    }

    @Test func nextWrapsAroundAndStartsWithFirst() {
        let videos = [SavedVideo(id: "AAAAAAAAAAA", title: "A"), SavedVideo(id: "BBBBBBBBBBB", title: "B")]
        #expect(videos.next(after: "AAAAAAAAAAA")?.id == "BBBBBBBBBBB")
        #expect(videos.next(after: "BBBBBBBBBBB")?.id == "AAAAAAAAAAA")
        #expect(videos.next(after: "CCCCCCCCCCC")?.id == "AAAAAAAAAAA")
        #expect(videos.next(after: nil)?.id == "AAAAAAAAAAA")
        #expect([SavedVideo]().next(after: "AAAAAAAAAAA") == nil)
    }

    @Test func isPersisted() {
        let defaults = UserDefaults(suiteName: "TenbarTests-\(UUID())")!
        let prefs = Preferences(defaults: defaults)
        #expect(prefs.savedVideos.isEmpty)
        prefs.savedVideos = [SavedVideo(id: "UPwt7q9ME_U", title: "Unfold")]
        #expect(Preferences(defaults: defaults).savedVideos == [SavedVideo(id: "UPwt7q9ME_U", title: "Unfold")])
    }
}

@Suite struct LauncherSearchTests {
    private let apps: [LauncherSearch.Candidate] = [
        .init(id: "safari", name: "Safari"),
        .init(id: "shortcuts", name: "Kurzbefehle", aliases: ["Shortcuts"]),
        .init(id: "settings", name: "Systemeinstellungen", aliases: ["System Settings"]),
        .init(id: "vscode", name: "Visual Studio Code"),
        .init(id: "outlook", name: "Microsoft Outlook"),
        .init(id: "facetime", name: "FaceTime"),
        .init(id: "sabine", name: "Sabine"),
    ]

    @Test func emptyQueryFindsNothing() {
        #expect(LauncherSearch.rank(apps, query: "  ").isEmpty)
    }

    @Test func ranksPrefixBeforeWordAndIgnoresMidWord() {
        #expect(LauncherSearch.rank(apps, query: "sa") == ["sabine", "safari"])
        #expect(LauncherSearch.rank(apps, query: "outl") == ["outlook"])
        #expect(LauncherSearch.rank(apps, query: "time") == ["facetime"])
        #expect(LauncherSearch.rank(apps, query: "ari").isEmpty)
    }

    @Test func findsAliasesInitialsAndWordSequences() {
        #expect(LauncherSearch.rank(apps, query: "settings") == ["settings"])
        #expect(LauncherSearch.rank(apps, query: "vsc") == ["vscode"])
        #expect(LauncherSearch.rank(apps, query: "mic out") == ["outlook"])
        #expect(LauncherSearch.rank(apps, query: "SAFÄRI") == ["safari"])
    }

    @Test func learnedChoiceAndLaunchCountWin() {
        var history = LauncherHistory()
        history.record(appID: "safari", query: "saf")
        #expect(LauncherSearch.rank(apps, query: "s", history: history).first == "safari")
        #expect(LauncherSearch.rank(apps, query: "sa", history: history) == ["safari", "sabine"])
        var counts = LauncherHistory()
        counts.record(appID: "safari", query: "")
        #expect(LauncherSearch.rank(apps, query: "sa", history: counts) == ["safari", "sabine"])
        #expect(counts.choices.isEmpty)
    }

    @Test func recentIsSortedByCount() {
        let history = LauncherHistory(launchCounts: ["a": 1, "b": 3, "c": 1])
        #expect(history.recent(limit: 2) == ["b", "a"])
    }

    @Test func completionKeepsTypedCase() {
        #expect(LauncherSearch.completion(for: "sa", name: "Safari") == "fari")
        #expect(LauncherSearch.completion(for: "Safari", name: "Safari") == "")
        #expect(LauncherSearch.completion(for: "fari", name: "Safari") == nil)
        #expect(LauncherSearch.completion(for: "", name: "Safari") == nil)
    }

    @Test func hotKeyAndHistoryPreferences() throws {
        let suite = "TenbarTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)
        #expect(preferences.launcherHotKey == .commandSpace)
        preferences.launcherHotKey = .optionSpace
        #expect(preferences.launcherHotKey == .optionSpace)
        var history = LauncherHistory()
        history.record(appID: "x", query: "Ab")
        preferences.launcherHistory = history
        #expect(preferences.launcherHistory.choices == ["ab": "x"])
    }
}
