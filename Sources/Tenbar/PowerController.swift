import AppKit
import TenbarCore

@MainActor
enum PowerController {
    /// Runs the action after optional confirmation. Returns an error message on failure.
    static func perform(_ action: PowerAction) async -> String? {
        if action.needsConfirmation && !confirm(action) { return nil }
        if action.endsSession {
            // Apps still running when the session ends are relaunched by loginwindow after the next
            // login, no matter what the prefs say. Quitting them first leaves nothing to restore.
            let remaining = await quitRunningApps()
            if !remaining.isEmpty {
                let names = remaining.map { $0.localizedName ?? $0.bundleIdentifier ?? "?" }.joined(separator: ", ")
                return "„\(action.title)“ abgebrochen: \(names) wurde nicht beendet (evtl. ungesicherte Änderungen)."
            }
            disableReopenAtLogin()
        }
        var error: NSDictionary?
        NSAppleScript(source: action.appleScript)?.executeAndReturnError(&error)
        guard let error else { return nil }
        let detail = error[NSAppleScript.errorMessage] as? String ?? "Unbekannter Fehler"
        return "„\(action.title)“ fehlgeschlagen. Erlaube Tenbar die Steuerung von „System Events“ unter Datenschutz & Sicherheit → Automation. (\(detail))"
    }

    /// Asks every regular app (except Tenbar and Finder) to quit, waiting for save dialogs.
    /// Returns the apps that are still running afterwards, e.g. because the user cancelled.
    private static func quitRunningApps(timeout: Duration = .seconds(30)) async -> [NSRunningApplication] {
        let me = NSRunningApplication.current.processIdentifier
        var apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != me && $0.bundleIdentifier != "com.apple.finder"
        }
        apps.forEach { $0.terminate() }
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            apps.removeAll(where: \.isTerminated)
            if apps.isEmpty { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return apps
    }

    /// Unticks "Reopen windows when logging back in". loginwindow reads this host-specific setting
    /// when the session ends and otherwise relaunches every open app after the next start.
    private static func disableReopenAtLogin() {
        let domain = "com.apple.loginwindow" as CFString
        for key in ["TALLogoutSavesState", "LoginwindowLaunchesRelaunchApps"] {
            CFPreferencesSetValue(key as CFString, kCFBooleanFalse, domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        }
        CFPreferencesSetValue("TALAppsToRelaunchAtLogin" as CFString, nil, domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
    }

    private static func confirm(_ action: PowerAction) -> Bool {
        let alert = NSAlert()
        alert.messageText = "\(action.title)?"
        alert.informativeText = "Alle geöffneten Apps werden vorher beendet und beim nächsten Anmelden nicht wieder geöffnet."
        alert.alertStyle = .warning
        alert.addButton(withTitle: action.title)
        alert.addButton(withTitle: "Abbrechen")
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }
}
