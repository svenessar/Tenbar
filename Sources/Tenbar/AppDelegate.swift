import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let tracker = WindowTracker()
    private let catalog = AppCatalog()
    private let menus = AppMenus()
    private lazy var launcher = LauncherController(catalog: catalog)
    private lazy var taskbars = TaskbarController(tracker: tracker, catalog: catalog, menus: menus)

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        installEditMenu()
        catalog.onOpen = { [tracker] appKey, display in tracker.expectNewWindow(appKey: appKey, on: display) }
        catalog.rescan()
        tracker.start()
        taskbars.start()
        launcher.start()
        catalog.launchStartupApps()
    }

    /// Tenbar shows no menu bar, but text fields only get ⌘X/⌘C/⌘V/⌘A/⌘Z through the main menu.
    private func installEditMenu() {
        let edit = NSMenu(title: "Bearbeiten")
        edit.addItem(withTitle: "Widerrufen", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Ausschneiden", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Kopieren", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Einsetzen", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Alles auswählen", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let main = NSMenu()
        main.addItem(NSMenuItem(title: "Tenbar", action: nil, keyEquivalent: ""))
        let editItem = NSMenuItem(title: "Bearbeiten", action: nil, keyEquivalent: "")
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }
}
