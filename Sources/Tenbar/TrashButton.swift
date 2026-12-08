import AppKit
import SwiftUI

/// Trash next to the clock: drop files/folders to move them to the trash, click to open it,
/// right-click to open or empty it.
struct TrashButton: View {
    let displayID: CGDirectDisplayID
    @ObservedObject private var state = TrashState.shared
    @State private var isDropTarget = false

    var body: some View {
        BarButton(isActive: isDropTarget, help: nil, action: { TrashController.open(on: displayID) }) {
            ZStack(alignment: .topTrailing) {
                Image(nsImage: NSImage(named: state.count > 0 ? NSImage.trashFullName : NSImage.trashEmptyName) ?? NSImage())
                    .resizable()
                    .frame(width: 30, height: 30)
                if state.count > 0 {
                    Text(state.count > 99 ? "99+" : "\(state.count)")
                        .font(.system(size: 8, weight: .bold))
                        .padding(.horizontal, 3).frame(minWidth: 13, minHeight: 13)
                        .background(Color.red, in: Capsule())
                        .offset(x: 7, y: -5)
                }
            }
            .frame(width: 44)
        }
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            TrashController.moveToTrash(files, on: displayID)
            return true
        } isTargeted: { isDropTarget = $0 }
        .contextMenu {
            Button("Papierkorb öffnen") { TrashController.open(on: displayID) }
            Button("Papierkorb entleeren …") { TrashController.empty(on: displayID) }
        }
    }
}

/// Number of items in the trash, shared by the taskbars of all displays.
/// Listing ~/.Trash needs Full Disk Access, but its entry count (getattrlist) and stat of single
/// entries don't, so the state is polled cheaply without Finder or extra permissions.
@MainActor
final class TrashState: ObservableObject {
    static let shared = TrashState()
    @Published private(set) var count = 0
    private var timer: Timer?
    private let path = NSHomeDirectory() + "/.Trash"

    private init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            Task { @MainActor in TrashState.shared.refresh() }
        }
    }

    func refresh() {
        guard let count = entryCount() else { return }
        let hidden = [".DS_Store", ".localized"].filter { exists("\(path)/\($0)") }.count
        let items = max(count - hidden, 0)
        if items != self.count { self.count = items }
    }

    private func entryCount() -> Int? {
        var request = attrlist(
            bitmapcount: u_short(ATTR_BIT_MAP_COUNT), reserved: 0, commonattr: 0, volattr: 0,
            dirattr: attrgroup_t(ATTR_DIR_ENTRYCOUNT), fileattr: 0, forkattr: 0
        )
        // Buffer layout: UInt32 total length, then UInt32 entry count.
        var buffer = [UInt32](repeating: 0, count: 2)
        guard getattrlist(path, &request, &buffer, 8, 0) == 0 else { return nil }
        return Int(buffer[1])
    }

    private func exists(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0
    }
}

@MainActor
enum TrashController {
    static func moveToTrash(_ urls: [URL], on displayID: CGDirectDisplayID) {
        uiLog.notice("trash drop count=\(urls.count)")
        // NSWorkspace (unlike FileManager.trashItem) records the origin, so Finder's "Put Back" works.
        NSWorkspace.shared.recycle(urls) { _, error in
            guard let error else {
                Task { @MainActor in TrashState.shared.refresh() }
                return
            }
            Task { @MainActor in
                showError("Objekte konnten nicht in den Papierkorb gelegt werden.", detail: error.localizedDescription, on: displayID)
            }
        }
    }

    static func open(on displayID: CGDirectDisplayID) {
        // Opening via Finder shows the real "Papierkorb" window, including items from other volumes.
        runFinderScript("activate\nopen trash", failure: "Papierkorb konnte nicht geöffnet werden.", on: displayID)
    }

    static func empty(on displayID: CGDirectDisplayID) {
        let alert = NSAlert()
        alert.messageText = "Papierkorb entleeren?"
        alert.informativeText = "Die Objekte im Papierkorb werden endgültig gelöscht. Dies kann nicht widerrufen werden."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Entleeren")
        alert.addButton(withTitle: "Abbrechen")
        guard run(alert, on: displayID) == .alertFirstButtonReturn else { return }
        runFinderScript("empty trash", failure: "Papierkorb konnte nicht entleert werden.", on: displayID)
    }

    /// Runs off the main thread: emptying a large trash can take a while.
    private static func runFinderScript(_ body: String, failure: String, on displayID: CGDirectDisplayID) {
        let source = "tell application \"Finder\"\n\(body)\nend tell"
        DispatchQueue.global(qos: .userInitiated).async {
            var error: NSDictionary?
            NSAppleScript(source: source)?.executeAndReturnError(&error)
            Task { @MainActor in TrashState.shared.refresh() }
            guard let error else { return }
            let detail = error[NSAppleScript.errorMessage] as? String ?? "Unbekannter Fehler"
            Task { @MainActor in
                showError(failure, detail: "Erlaube Tenbar die Steuerung von „Finder“ unter Datenschutz & Sicherheit → Automation. (\(detail))", on: displayID)
            }
        }
    }

    private static func showError(_ message: String, detail: String, on displayID: CGDirectDisplayID) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.alertStyle = .warning
        run(alert, on: displayID)
    }

    /// Shows the alert with the trash icon, centered on the display of the taskbar it came from
    /// (NSAlert would otherwise pick the main screen).
    @discardableResult
    private static func run(_ alert: NSAlert, on displayID: CGDirectDisplayID) -> NSApplication.ModalResponse {
        alert.icon = NSImage(named: TrashState.shared.count > 0 ? NSImage.trashFullName : NSImage.trashEmptyName)
        alert.layout()
        place(alert.window, on: displayID)
        // runModal may re-center the window on the main screen, so place it again once the modal loop runs.
        let window = alert.window
        RunLoop.main.perform(inModes: [.modalPanel]) { MainActor.assumeIsolated { place(window, on: displayID) } }
        NSApp.activate()
        return alert.runModal()
    }

    private static func place(_ window: NSWindow, on displayID: CGDirectDisplayID) {
        guard let screen = NSScreen.with(displayID: displayID) else { return }
        let area = screen.visibleFrame
        window.setFrameOrigin(NSPoint(
            x: area.midX - window.frame.width / 2,
            y: area.minY + (area.height - window.frame.height) * 0.6
        ))
    }
}
