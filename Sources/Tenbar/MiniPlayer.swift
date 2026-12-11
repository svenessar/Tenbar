import AppKit
import SwiftUI
import TenbarCore
import WebKit

/// Floating panel for the mini player. It can become key (for the link field) without activating Tenbar.
final class MiniPlayerPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        animationBehavior = .utilityWindow
    }

    override var canBecomeKey: Bool { true }
}

/// YouTube mini player, shared by the taskbars of all displays. Plays through the official embedded
/// YouTube player. Its sound goes to the system output, or via AirPlay only this video goes to a
/// chosen device (e.g. HomePods). Closing the panel only hides it; playback continues.
@MainActor
final class MiniPlayer: NSObject, ObservableObject, WKScriptMessageHandler, WKNavigationDelegate {
    static let shared = MiniPlayer()

    enum Status: Equatable {
        case idle, loading, playing, paused, ended
        case failed(String)
    }

    @Published private(set) var openDisplayID: CGDirectDisplayID?
    @Published private(set) var status = Status.idle
    @Published private(set) var title = ""
    @Published private(set) var videoID: String?
    @Published var link = ""
    /// Shown below the link field, e.g. for an unrecognized link.
    @Published var hint: String?
    /// The video plays on an AirPlay device instead of the Mac.
    @Published private(set) var isAirPlayActive = false
    @Published private(set) var savedVideos: [SavedVideo]

    let webView: WKWebView
    private let panel = MiniPlayerPanel()
    private var hasContent = false
    /// The page with the YouTube player is loaded; further videos are switched via JavaScript.
    private var isReady = false
    private let preferences = Preferences()
    /// Origin of the local player page. YouTube needs a referrer for embedded players.
    private static let origin = "https://tenbar.local"

    var isPlaying: Bool { status == .playing || status == .loading }
    var isCurrentSaved: Bool { videoID.map(savedVideos.contains(videoID:)) ?? false }

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.allowsAirPlayForMediaPlayback = true
        configuration.userContentController.addUserScript(WKUserScript(
            source: Self.disableMediaSourceScript, injectionTime: .atDocumentStart, forMainFrameOnly: false
        ))
        configuration.userContentController.addUserScript(WKUserScript(
            source: Self.airPlayBarScript, injectionTime: .atDocumentEnd, forMainFrameOnly: false
        ))
        webView = WKWebView(frame: .zero, configuration: configuration)
        savedVideos = Preferences().savedVideos
        super.init()
        configuration.userContentController.add(self, name: "tenbar")
        webView.navigationDelegate = self
    }

    // MARK: Panel

    func toggle(on displayID: CGDirectDisplayID) {
        if openDisplayID == displayID { close() } else { open(on: displayID) }
    }

    func open(on displayID: CGDirectDisplayID) {
        guard let screen = NSScreen.with(displayID: displayID) else { return }
        if !hasContent {
            let host = NSHostingView(rootView: MiniPlayerView(player: self))
            panel.contentView = host
            hasContent = true
        }
        if videoID == nil, link.isEmpty, let clipboard = Self.clipboardLink() { link = clipboard }
        let size = panel.contentView?.fittingSize ?? NSSize(width: 376, height: 280)
        panel.setFrame(NSRect(x: screen.frame.maxX - size.width - 8, y: screen.frame.minY + Theme.barHeight + 8,
                              width: size.width, height: size.height), display: true)
        panel.makeKeyAndOrderFront(nil)
        openDisplayID = displayID
        uiLog.notice("mini player open display=\(displayID)")
    }

    /// Hides the panel; the video keeps playing (also on AirPlay).
    func close() {
        guard openDisplayID != nil else { return }
        TooltipController.shared.hide()
        panel.orderOut(nil)
        openDisplayID = nil
    }

    // MARK: Playback

    func play(link: String) {
        guard let id = YouTubeLink.videoID(from: link) else {
            hint = "Kein gültiger YouTube-Link."
            return
        }
        hint = nil
        self.link = ""
        load(id)
    }

    /// Opens the panel on the display and plays the YouTube link from the clipboard.
    func playFromClipboard(on displayID: CGDirectDisplayID) {
        if openDisplayID != displayID { open(on: displayID) }
        guard let clipboard = Self.clipboardLink() else {
            hint = "Die Zwischenablage enthält keinen YouTube-Link."
            return
        }
        play(link: clipboard)
    }

    /// Opens the panel on the display (if it's hidden) and plays a saved video.
    func play(_ video: SavedVideo, on displayID: CGDirectDisplayID) {
        if openDisplayID == nil { open(on: displayID) }
        hint = nil
        load(video.id)
    }

    /// Plays the next saved video (after the last one the first again).
    func playNext() {
        guard let next = savedVideos.next(after: videoID) else { return }
        hint = nil
        load(next.id)
    }

    // MARK: Saved videos

    func toggleSaveCurrent() {
        guard let videoID else { return }
        if isCurrentSaved {
            updateSaved { $0.remove(videoID: videoID) }
        } else {
            updateSaved { $0.save(SavedVideo(id: videoID, title: title.isEmpty ? "YouTube-Video \(videoID)" : title)) }
        }
    }

    func removeSaved(_ video: SavedVideo) {
        updateSaved { $0.remove(videoID: video.id) }
    }

    private func updateSaved(_ change: (inout [SavedVideo]) -> Void) {
        var videos = savedVideos
        change(&videos)
        guard videos != savedVideos else { return }
        savedVideos = videos
        preferences.savedVideos = videos
    }

    // MARK: Playback control

    func togglePlayback() {
        if isPlaying { pause() } else { resume() }
    }

    func pause() {
        guard isReady, isPlaying else { return }
        webView.evaluateJavaScript("player.pauseVideo()")
        status = .paused
    }

    func resume() {
        guard isReady, videoID != nil else { return }
        webView.evaluateJavaScript("player.playVideo()")
    }

    private func load(_ id: String) {
        videoID = id
        title = ""
        status = .loading
        uiLog.notice("mini player load \(id, privacy: .public)")
        // The ID only contains [A-Za-z0-9_-], so it's safe to put into the script.
        if isReady {
            webView.evaluateJavaScript("player.loadVideoById('\(id)')")
        } else {
            webView.loadHTMLString(Self.page(videoID: id), baseURL: URL(string: Self.origin + "/"))
        }
    }

    // MARK: Links

    func openOnYouTube() {
        guard let videoID, let url = URL(string: "https://www.youtube.com/watch?v=\(videoID)") else { return }
        pause()
        NSWorkspace.shared.open(url)
    }

    private static func clipboardLink() -> String? {
        guard let text = NSPasteboard.general.string(forType: .string), YouTubeLink.videoID(from: text) != nil else { return nil }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Web view

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let event = body["event"] as? String else { return }
        if let title = body["title"] as? String, !title.isEmpty {
            self.title = title
            // Saved while the title was still loading, or renamed on YouTube.
            if let videoID, isCurrentSaved { updateSaved { $0.save(SavedVideo(id: videoID, title: title)) } }
        }
        switch event {
        case "ready":
            isReady = true
        case "state":
            // YT.PlayerState: -1 unstarted, 0 ended, 1 playing, 2 paused, 3 buffering, 5 cued.
            switch body["state"] as? Int {
            case 0:
                status = .ended
                playNext()
            case 1: status = .playing
            case 2, 5: status = .paused
            default: if status != .paused { status = .loading }
            }
        case "airplay":
            isAirPlayActive = body["active"] as? Bool ?? false
        case "error":
            let code = body["code"] as? Int ?? 0
            uiLog.notice("mini player error \(code)")
            status = .failed(Self.message(forError: code))
        default:
            break
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failLoading(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failLoading(error)
    }

    /// Links inside the player (YouTube logo, title) open in the browser instead of replacing the player.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard action.navigationType == .linkActivated || action.targetFrame == nil, let url = action.request.url else { return .allow }
        pause()
        NSWorkspace.shared.open(url)
        return .cancel
    }

    private func failLoading(_ error: Error) {
        uiLog.notice("mini player load failed \(error.localizedDescription, privacy: .public)")
        isReady = false
        status = .failed("YouTube ist nicht erreichbar. Prüfe die Internetverbindung.")
    }

    private static func message(forError code: Int) -> String {
        switch code {
        case 2: "Ungültige Video-ID."
        case 100: "Das Video wurde nicht gefunden oder ist privat."
        case 101, 150: "Der Kanal erlaubt keine Wiedergabe außerhalb von YouTube."
        default: "Das Video kann nicht abgespielt werden (Fehler \(code))."
        }
    }

    /// WebKit can't send Media Source Extensions playback via AirPlay, the sound stays on the Mac.
    /// Without MSE, YouTube falls back to a progressive stream (360p), which AirPlay can route.
    private static let disableMediaSourceScript = """
    if (/(^|\\.)youtube\\.com$/.test(location.hostname)) {
      ['MediaSource', 'ManagedMediaSource', 'WebKitMediaSource', 'SourceBuffer', 'ManagedSourceBuffer'].forEach(function (key) {
        try { delete window[key]; } catch (e) {}
        try { Object.defineProperty(window, key, { value: undefined, configurable: true }); } catch (e) {}
      });
    }
    """

    /// Runs inside the YouTube player frame and adds an AirPlay bar below the video. WebKit only opens
    /// the AirPlay picker for a click inside that frame, so the button can't be a native control.
    /// The picker routes only this video, the Mac's sound output stays unchanged.
    private static let airPlayBarScript = """
    (function () {
      if (!/(^|\\.)youtube\\.com$/.test(location.hostname) || location.pathname.indexOf('/embed/') !== 0) return;
      function post(m) { window.webkit.messageHandlers.tenbar.postMessage(m); }
      var style = document.createElement('style');
      style.textContent =
        'html,body{height:calc(100% - 34px)!important;min-height:0!important;overflow:hidden!important}' +
        '#tenbar-bar{position:fixed;left:0;right:0;bottom:0;height:34px;z-index:2147483647;display:flex;align-items:center;' +
        'gap:8px;padding:0 8px;box-sizing:border-box;background:#121316;color:#ccc;font:12px -apple-system,sans-serif}' +
        '#tenbar-airplay{display:flex;align-items:center;gap:6px;flex:none;background:rgba(255,255,255,.12);color:#fff;border:0;' +
        'border-radius:5px;padding:5px 10px;font:inherit;cursor:pointer}' +
        '#tenbar-airplay:hover{background:rgba(255,255,255,.2)}#tenbar-airplay:disabled{opacity:.4;cursor:default}' +
        '#tenbar-airplay.active{background:#0a84ff}' +
        '#tenbar-status{white-space:nowrap;overflow:hidden;text-overflow:ellipsis}';
      document.documentElement.appendChild(style);
      var bar = document.createElement('div');
      bar.id = 'tenbar-bar';
      var button = document.createElement('button');
      button.id = 'tenbar-airplay';
      button.disabled = true;
      // YouTube enforces Trusted Types, so build the icon with DOM calls instead of innerHTML.
      var ns = 'http://www.w3.org/2000/svg';
      var icon = document.createElementNS(ns, 'svg');
      icon.setAttribute('width', '15');
      icon.setAttribute('height', '15');
      icon.setAttribute('viewBox', '0 0 24 24');
      [['M6 17H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2h-2', 'none'], ['M12 14l6 7H6z', 'currentColor']]
        .forEach(function (d) {
          var path = document.createElementNS(ns, 'path');
          path.setAttribute('d', d[0]);
          path.setAttribute('fill', d[1]);
          if (d[1] === 'none') { path.setAttribute('stroke', 'currentColor'); path.setAttribute('stroke-width', '2'); }
          icon.appendChild(path);
        });
      var label = document.createElement('span');
      label.textContent = 'AirPlay';
      button.appendChild(icon);
      button.appendChild(label);
      var status = document.createElement('span');
      status.id = 'tenbar-status';
      status.textContent = 'Suche AirPlay-Geräte …';
      bar.appendChild(button);
      bar.appendChild(status);
      document.documentElement.appendChild(bar);
      var video = null;
      function update() {
        var wireless = !!(video && video.webkitCurrentPlaybackTargetIsWireless);
        button.classList.toggle('active', wireless);
        status.textContent = wireless ? 'Läuft über AirPlay' :
          (button.disabled ? 'Keine AirPlay-Geräte gefunden' : 'HomePod oder anderes AirPlay-Gerät wählen');
        post({ event: 'airplay', active: wireless });
      }
      button.addEventListener('click', function () { if (video) video.webkitShowPlaybackTargetPicker(); });
      // YouTube may replace the video element.
      setInterval(function () {
        var v = document.querySelector('video');
        if (!v || v === video) return;
        video = v;
        v.addEventListener('webkitplaybacktargetavailabilitychanged', function (e) {
          button.disabled = e.availability !== 'available';
          update();
        });
        v.addEventListener('webkitcurrentplaybacktargetiswirelesschanged', update);
        update();
      }, 500);
    })();
    """

    private static func page(videoID: String) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8">
        <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}#player{width:100%;height:100%}</style>
        </head><body><div id="player"></div>
        <script src="https://www.youtube.com/iframe_api"></script>
        <script>
        var player;
        function post(m) { window.webkit.messageHandlers.tenbar.postMessage(m); }
        function title() { var d = player && player.getVideoData ? player.getVideoData() : null; return d && d.title ? d.title : ''; }
        function onYouTubeIframeAPIReady() {
          player = new YT.Player('player', {
            width: '100%', height: '100%', videoId: '\(videoID)',
            playerVars: { autoplay: 1, playsinline: 1, rel: 0, origin: '\(origin)' },
            events: {
              onReady: function (e) { e.target.playVideo(); post({ event: 'ready', title: title() }); },
              onStateChange: function (e) { post({ event: 'state', state: e.data, title: title() }); },
              onError: function (e) { post({ event: 'error', code: e.data }); }
            }
          });
        }
        </script></body></html>
        """
    }
}

// MARK: - Views

struct MiniPlayerView: View {
    @ObservedObject var player: MiniPlayer

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "play.rectangle.fill").foregroundStyle(.red)
                Text(player.title.isEmpty ? "YouTube-Miniplayer" : player.title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 4)
                if player.isAirPlayActive {
                    Image(systemName: "airplayaudio").foregroundStyle(Color.accentColor).hoverTooltip("Läuft über AirPlay")
                }
                iconButton(player.isCurrentSaved ? "star.fill" : "star",
                           tooltip: player.isCurrentSaved ? "Nicht mehr merken" : "Video merken", action: player.toggleSaveCurrent)
                    .foregroundStyle(player.isCurrentSaved ? Color.yellow : Color.white)
                    .disabled(player.videoID == nil)
                iconButton("xmark", tooltip: "Ausblenden (Wiedergabe läuft weiter)", action: player.close)
            }
            // 200 pt video plus the 34 pt AirPlay bar inside the player frame.
            video.frame(width: 356, height: 234).clipShape(RoundedRectangle(cornerRadius: 6))
            HStack(spacing: 6) {
                iconButton(player.isPlaying ? "pause.fill" : "play.fill", tooltip: player.isPlaying ? "Pause" : "Wiedergabe",
                           action: player.togglePlayback)
                    .disabled(player.videoID == nil)
                iconButton("forward.end.fill", tooltip: "Nächstes gemerktes Video", action: player.playNext)
                    .disabled(player.savedVideos.isEmpty)
                TextField("YouTube-Link einfügen", text: $player.link)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { player.play(link: player.link) }
                Button("Abspielen") { player.play(link: player.link) }
                    .disabled(player.link.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let hint = player.hint {
                Text(hint).font(.system(size: 11)).foregroundStyle(.orange)
            }
            if !player.savedVideos.isEmpty { savedList }
        }
        .padding(10)
        .frame(width: 376)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(.white)
        .background(Theme.startMenuBackground, in: RoundedRectangle(cornerRadius: 8))
        .environment(\.colorScheme, .dark)
        .onChange(of: player.hint == nil) { resizePanel() }
        .onChange(of: min(player.savedVideos.count, Self.visibleSavedRows)) { resizePanel() }
    }

    private static let visibleSavedRows = 6
    private static let savedRowHeight: CGFloat = 26

    private var savedList: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Gemerkt").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(player.savedVideos) { video in
                        SavedVideoRow(video: video, isCurrent: video.id == player.videoID, isPlaying: player.isPlaying,
                                      play: { if let display = player.openDisplayID { player.play(video, on: display) } },
                                      remove: { player.removeSaved(video) })
                            .frame(height: Self.savedRowHeight)
                    }
                }
            }
            .frame(height: CGFloat(min(player.savedVideos.count, Self.visibleSavedRows)) * Self.savedRowHeight)
        }
    }

    @ViewBuilder
    private var video: some View {
        switch player.status {
        case .idle:
            placeholder(text: "Füge einen YouTube-Link ein und drücke Enter.\nÜber „AirPlay“ unter dem Video spielst du den Ton direkt auf deinen HomePods ab.")
        case .failed(let message):
            VStack(spacing: 10) {
                placeholder(text: message)
                if player.videoID != nil {
                    Button("Auf YouTube öffnen", action: player.openOnYouTube)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
        default:
            WebViewHost(webView: player.webView)
        }
    }

    private func placeholder(text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
    }

    private func iconButton(_ symbol: String, tooltip: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 22, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .hoverTooltip(tooltip)
    }

    /// Keeps the bottom edge in place when the hint line or saved list changes height.
    private func resizePanel() {
        DispatchQueue.main.async {
            guard let window = NSApp.windows.first(where: { $0 is MiniPlayerPanel }), let size = window.contentView?.fittingSize else { return }
            var frame = window.frame
            frame.size.height = size.height
            window.setFrame(frame, display: true)
        }
    }
}

/// One saved video: click plays it, the x on hover removes it.
private struct SavedVideoRow: View {
    let video: SavedVideo
    let isCurrent: Bool
    let isPlaying: Bool
    let play: () -> Void
    let remove: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: isCurrent && isPlaying ? "speaker.wave.2.fill" : "play.fill")
                .font(.system(size: 10))
                .foregroundStyle(isCurrent ? Color.accentColor : .secondary)
                .frame(width: 16)
            Text(video.title)
                .font(.system(size: 12))
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if hovering {
                Button(action: remove) {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).frame(width: 18, height: 18).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .hoverTooltip("Nicht mehr merken")
            }
        }
        .padding(.horizontal, 6)
        .frame(maxHeight: .infinity)
        .background(hovering ? Theme.hover : .clear, in: RoundedRectangle(cornerRadius: 4))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: play)
    }
}

private struct WebViewHost: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

/// Taskbar button: click shows or hides the mini player above the taskbar.
struct MiniPlayerButton: View {
    let displayID: CGDirectDisplayID
    @ObservedObject private var player = MiniPlayer.shared
    @EnvironmentObject private var catalog: AppCatalog

    var body: some View {
        BarButton(isActive: player.openDisplayID == displayID, indicator: player.isPlaying ? .running : .none,
                  help: player.title.isEmpty ? "YouTube-Miniplayer" : player.title) {
            player.toggle(on: displayID)
        } label: {
            Image(systemName: player.isAirPlayActive && player.isPlaying ? "airplayaudio"
                  : player.isPlaying ? "play.rectangle.fill" : "play.rectangle")
                .font(.system(size: 17))
                .frame(width: 40)
        }
        .contextMenu {
            Button(player.isPlaying ? "Pause" : "Wiedergabe") {
                if player.openDisplayID == nil { player.open(on: displayID) }
                player.togglePlayback()
            }
            .disabled(player.videoID == nil)
            Button("YouTube-Link aus Zwischenablage abspielen") { player.playFromClipboard(on: displayID) }
            if !player.savedVideos.isEmpty {
                Menu("Gemerkte Videos") {
                    ForEach(player.savedVideos) { video in
                        Button(video.title) { player.play(video, on: displayID) }
                    }
                }
            }
            if !player.savedVideos.isEmpty {
                Button("Nächstes gemerktes Video") {
                    if player.openDisplayID == nil { player.open(on: displayID) }
                    player.playNext()
                }
            }
            if player.videoID != nil {
                Button(player.isCurrentSaved ? "Nicht mehr merken" : "Video merken") { player.toggleSaveCurrent() }
            }
            if player.videoID != nil {
                Button("Auf YouTube öffnen") { player.openOnYouTube() }
            }
            Divider()
            Button("Miniplayer auf diesem Bildschirm ausblenden") {
                if player.openDisplayID == displayID { player.close() }
                catalog.setShowsMiniPlayer(false, forDisplay: stableDisplayKey(displayID))
            }
        }
    }
}
