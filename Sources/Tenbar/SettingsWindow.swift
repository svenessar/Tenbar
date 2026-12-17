import AppKit
import SwiftUI
import TenbarCore

/// Window for settings shared by all displays.
@MainActor
final class SettingsWindow {
    static let shared = SettingsWindow()
    private var window: NSWindow?
    private var displayID: CGDirectDisplayID = CGMainDisplayID()

    func show(catalog: AppCatalog, tracker: WindowTracker, startMenu: StartMenuController, on displayID: CGDirectDisplayID) {
        self.displayID = displayID
        let window = self.window ?? makeWindow(catalog: catalog, tracker: tracker, startMenu: startMenu)
        self.window = window
        if let screen = NSScreen.with(displayID: displayID) {
            let visible = screen.visibleFrame
            let size = window.frame.size
            window.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2))
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow(catalog: AppCatalog, tracker: WindowTracker, startMenu: StartMenuController) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 300),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Tenbar-Einstellungen"
        window.isReleasedWhenClosed = false
        window.level = .floating
        let view = SettingsView(catalog: catalog, tracker: tracker, startMenu: startMenu) { [weak self] in
            self?.displayID ?? CGMainDisplayID()
        }
        window.contentView = NSHostingView(rootView: view)
        return window
    }
}

struct SettingsView: View {
    @ObservedObject var catalog: AppCatalog
    @ObservedObject var tracker: WindowTracker
    @ObservedObject var startMenu: StartMenuController
    /// Display the window was last opened from (for placing the startup apps window).
    let currentDisplay: () -> CGDirectDisplayID
    /// "All apps" is stored per display and not published; bump to re-read it.
    @State private var allAppsRevision = 0
    @State private var spotlightShortcutEnabled = false

    var body: some View {
        Form {
            Section("Taskleiste") {
                Picker("Taskleisten-Schaltflächen", selection: $catalog.combineMode) {
                    ForEach(CombineMode.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Fenster über der Taskleiste halten", isOn: $tracker.keepWindowsAboveBar)
            }
            Section("Startmenü") {
                Picker("Startmenü-Kacheln", selection: Binding(
                    get: { catalog.startLayoutPerDisplay },
                    set: { catalog.setStartLayoutPerDisplay($0, from: stableDisplayKey(currentDisplay())) }
                )) {
                    Text("Pro Bildschirm eigene").tag(true)
                    Text("Auf allen Bildschirmen gleich").tag(false)
                }
                Toggle("„Alle Apps“ im Startmenü anzeigen", isOn: allAppsBinding)
            }
            Section {
                Picker("Tastenkürzel", selection: $catalog.launcherHotKey) {
                    ForEach(LauncherHotKey.allCases) { Text($0.title).tag($0) }
                }
                Toggle("macOS-Spotlight mit ⌘ Leertaste öffnen", isOn: Binding(
                    get: { spotlightShortcutEnabled },
                    set: { enabled in
                        GlobalHotKey.setSpotlightShortcutEnabled(enabled)
                        spotlightShortcutEnabled = GlobalHotKey.spotlightShortcutEnabled
                    }
                ))
                if catalog.launcherHotKey == .commandSpace, spotlightShortcutEnabled {
                    Label("⌘ Leertaste öffnet sonst beide Suchen.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            } header: {
                Text("App-Suche")
            } footer: {
                Text("Sucht wie Spotlight, aber nur nach Apps. Der Spotlight-Schalter entspricht Systemeinstellungen → Tastatur → Tastaturkurzbefehle … → Spotlight → „Spotlight-Suche einblenden“.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .onAppear { spotlightShortcutEnabled = GlobalHotKey.spotlightShortcutEnabled }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
                spotlightShortcutEnabled = GlobalHotKey.spotlightShortcutEnabled
            }
            Section {
                Picker("Ein/Aus-Knopf", selection: Binding(
                    get: { catalog.powerButtonMode },
                    set: { catalog.setPowerButtonMode($0) }
                )) {
                    ForEach(PowerButtonMode.allCases, id: \.self) { mode in
                        Text(mode.settingsTitle).tag(mode)
                    }
                }
                ForEach(PowerAction.allCases) { action in
                    Toggle(isOn: Binding(
                        get: { catalog.showsPowerAction(action) },
                        set: { catalog.setShowsPowerAction($0, action) }
                    )) {
                        Label(action.title, systemImage: action.symbol)
                    }
                }
                Toggle(isOn: Binding(
                    get: { catalog.powerMenuShowsQuit },
                    set: { catalog.setPowerMenuShowsQuit($0) }
                )) {
                    Label("Tenbar beenden", systemImage: "xmark.circle")
                }
            } header: {
                Text("Ein/Aus-Menü")
            } footer: {
                Text("Mit einer Direktaktion führt der Ein/Aus-Knopf nur diese Aktion aus, ohne Menü. Wird ein Eintrag wieder eingeschaltet, zeigt der Knopf wieder das Menü.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Mit Tenbar starten") {
                HStack {
                    Text(catalog.startupApps.isEmpty ? "Keine Startprogramme" : "\(catalog.startupApps.count) Startprogramm(e)")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Startprogramme verwalten …") {
                        StartupAppsWindow.shared.show(catalog: catalog, on: currentDisplay())
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// On when every connected display shows "All apps"; setting it applies to all displays.
    private var allAppsBinding: Binding<Bool> {
        Binding(
            get: {
                _ = allAppsRevision
                return NSScreen.screens.allSatisfy { catalog.startShowsAllApps(forDisplay: stableDisplayKey($0.displayID)) }
            },
            set: { shows in
                for screen in NSScreen.screens { startMenu.setShowsAllApps(shows, forDisplay: screen.displayID) }
                allAppsRevision += 1
            }
        )
    }
}

private extension PowerButtonMode {
    var settingsTitle: String {
        switch self {
        case .menu: "Menü anzeigen"
        case .action(let action): "Direkt: \(action.title)"
        case .quit: "Direkt: Tenbar beenden"
        }
    }
}
