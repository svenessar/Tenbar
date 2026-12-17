import AppKit
import Carbon.HIToolbox

/// One system-wide shortcut via Carbon's RegisterEventHotKey (works without Accessibility access).
@MainActor
final class GlobalHotKey {
    static let shared = GlobalHotKey()
    var onPress: (() -> Void)?
    private var hotKey: EventHotKeyRef?
    private var handlerInstalled = false

    /// Replaces the current shortcut. Returns false if macOS refused it (e.g. taken by another app).
    @discardableResult
    func register(keyCode: UInt32?, modifiers: UInt32) -> Bool {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        guard let keyCode else { return true }
        installHandler()
        let id = EventHotKeyID(signature: OSType(0x5442_4152), id: 1) // "TBAR"
        let status = RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &hotKey)
        if status != noErr { uiLog.error("hotkey registration failed \(status)") }
        return status == noErr
    }

    private func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { GlobalHotKey.shared.onPress?() }
            return noErr
        }, 1, &spec, nil, nil)
    }

    /// Whether macOS' own Spotlight shortcut (⌘Space, symbolic hot key 64) is still on; it then wins over ours.
    static var spotlightShortcutEnabled: Bool {
        guard let keys = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys"),
              let spotlight = keys["64"] as? [String: Any] else { return true }
        return (spotlight["enabled"] as? Bool) ?? true
    }

    /// Turns macOS' ⌘Space for Spotlight on or off (like the switch in Keyboard Shortcuts → Spotlight)
    /// and applies it immediately.
    @discardableResult
    static func setSpotlightShortcutEnabled(_ enabled: Bool) -> Bool {
        let entry = "<dict><key>enabled</key><\(enabled)/><key>value</key><dict><key>parameters</key>"
            + "<array><integer>32</integer><integer>49</integer><integer>1048576</integer></array>"
            + "<key>type</key><string>standard</string></dict></dict>"
        let wrote = run("/usr/bin/defaults", ["write", "com.apple.symbolichotkeys", "AppleSymbolicHotKeys", "-dict-add", "64", entry])
        run("/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings", ["-u"])
        uiLog.notice("spotlight shortcut set=\(enabled) wrote=\(wrote) enabledNow=\(spotlightShortcutEnabled)")
        return wrote && spotlightShortcutEnabled == enabled
    }

    @discardableResult
    private static func run(_ path: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            uiLog.error("\(path, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
