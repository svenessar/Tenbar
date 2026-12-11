import Foundation

/// Extracts the video ID from the usual YouTube link forms (watch, youtu.be, shorts, embed, live,
/// music.youtube.com, with or without scheme) or a bare 11-character ID.
public enum YouTubeLink {
    public static func videoID(from input: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if isVideoID(text) { return text }
        guard let components = URLComponents(string: text.contains("://") ? text : "https://" + text),
              let host = components.host?.lowercased() else { return nil }
        let path = components.path.split(separator: "/").map(String.init)
        let candidate: String?
        if host == "youtu.be" || host == "www.youtu.be" {
            candidate = path.first
        } else if isYouTubeHost(host) {
            if path.first == "watch" {
                candidate = components.queryItems?.first { $0.name == "v" }?.value
            } else if path.count >= 2, ["embed", "shorts", "live", "v"].contains(path[0]) {
                candidate = path[1]
            } else {
                candidate = nil
            }
        } else {
            candidate = nil
        }
        return candidate.flatMap { isVideoID($0) ? $0 : nil }
    }

    public static func isVideoID(_ text: String) -> Bool {
        text.count == 11 && text.unicodeScalars.allSatisfy { scalar in
            scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_")
        }
    }

    private static func isYouTubeHost(_ host: String) -> Bool {
        ["youtube.com", "youtube-nocookie.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    }
}
