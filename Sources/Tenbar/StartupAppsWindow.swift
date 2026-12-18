import AppKit
import SwiftUI
import TenbarCore
import UniformTypeIdentifiers

/// Window for managing the apps Tenbar opens after it starts: order, delay, add and remove.
@MainActor
final class StartupAppsWindow {
    static let shared = StartupAppsWindow()
    private var window: NSWindow?

    func show(catalog: AppCatalog, on displayID: CGDirectDisplayID) {
        let window = self.window ?? makeWindow(catalog: catalog)
        self.window = window
        if let screen = NSScreen.with(displayID: displayID) {
            let visible = screen.visibleFrame
            let size = window.frame.size
            window.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2))
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow(catalog: AppCatalog) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 380),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Startprogramme"
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.contentView = NSHostingView(rootView: StartupAppsView(catalog: catalog))
        return window
    }
}

struct StartupAppsView: View {
    @ObservedObject var catalog: AppCatalog

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Tenbar öffnet diese Apps nach dem eigenen Start nacheinander, jeweils im Vordergrund (mit Fenster) oder im Hintergrund. Manche Apps, z. B. Teams, zeigen im Hintergrund kein Fenster. Die Wartezeit zählt ab dem Start der vorherigen App, bei der ersten ab dem Start von Tenbar. Apps, die beim Start von Tenbar schon laufen, werden übersprungen.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if catalog.startupApps.isEmpty {
                Text("Keine Startprogramme. Hinzufügen mit „App hinzufügen …“ oder per Rechtsklick auf eine App → „Mit Tenbar starten“.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(Array(catalog.startupApps.enumerated()), id: \.element.appKey) { index, entry in
                        row(entry, index: index)
                    }
                    .onMove { from, to in catalog.updateStartupApps { $0.move(fromOffsets: from, toOffset: to) } }
                }
            }
            HStack {
                Button("App hinzufügen …", action: addApps)
                Spacer()
                if !catalog.startupApps.isEmpty {
                    Text("Letzte App nach \(Self.seconds(catalog.startupApps.map(\.delay).reduce(0, +)))")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding()
        .frame(minWidth: 640, minHeight: 300)
    }

    private func row(_ entry: StartupApp, index: Int) -> some View {
        let count = catalog.startupApps.count
        return HStack(spacing: 8) {
            Text("\(index + 1).").monospacedDigit().foregroundStyle(.secondary).frame(width: 22, alignment: .trailing)
            if let icon = catalog.icon(forAppKey: entry.appKey) {
                Image(nsImage: icon).resizable().frame(width: 24, height: 24)
            }
            Text(catalog.name(forAppKey: entry.appKey)).lineLimit(1)
            Spacer()
            Text(index == 0 ? "nach Tenbar-Start" : "nach vorheriger App").font(.caption).foregroundStyle(.secondary)
            TextField("", value: delayBinding(entry.appKey), format: .number.precision(.fractionLength(0...1)))
                .multilineTextAlignment(.trailing)
                .frame(width: 48)
            Stepper("", value: delayBinding(entry.appKey), in: StartupApp.delayRange, step: 1).labelsHidden()
            Text("s").foregroundStyle(.secondary)
            Picker("", selection: foregroundBinding(entry.appKey)) {
                Text("Vordergrund").tag(true)
                Text("Hintergrund").tag(false)
            }
            .labelsHidden()
            .fixedSize()
            .help("Im Vordergrund öffnen, damit das Fenster erscheint, oder im Hintergrund")
            Button { catalog.updateStartupApps { $0.move(entry.appKey, by: -1) } } label: { Image(systemName: "chevron.up") }
                .disabled(index == 0).help("Nach oben")
            Button { catalog.updateStartupApps { $0.move(entry.appKey, by: 1) } } label: { Image(systemName: "chevron.down") }
                .disabled(index == count - 1).help("Nach unten")
            Button { catalog.toggleStartupApp(entry.appKey) } label: { Image(systemName: "trash") }
                .help("Entfernen")
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 2)
    }

    private func delayBinding(_ appKey: String) -> Binding<Double> {
        Binding(
            get: { catalog.startupApps.first { $0.appKey == appKey }?.delay ?? 0 },
            set: { value in
                catalog.updateStartupApps { apps in
                    guard let index = apps.firstIndex(where: { $0.appKey == appKey }) else { return }
                    apps[index].delay = StartupApp.clamped(value)
                }
            }
        )
    }

    private func foregroundBinding(_ appKey: String) -> Binding<Bool> {
        Binding(
            get: { catalog.startupApps.first { $0.appKey == appKey }?.opensInForeground ?? true },
            set: { value in
                catalog.updateStartupApps { apps in
                    guard let index = apps.firstIndex(where: { $0.appKey == appKey }) else { return }
                    apps[index].opensInForeground = value
                }
            }
        )
    }

    private func addApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Hinzufügen"
        guard panel.runModal() == .OK else { return }
        let keys = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
        catalog.updateStartupApps { apps in
            for key in keys where !apps.contains(appKey: key) { apps.append(StartupApp(appKey: key)) }
        }
    }

    private static func seconds(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0...1)))) s"
    }
}
