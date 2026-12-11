import Foundation

/// A YouTube video the user saved in the mini player, to play it again with one click.
public struct SavedVideo: Codable, Hashable, Sendable, Identifiable {
    /// YouTube video ID.
    public var id: String
    public var title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

extension Array where Element == SavedVideo {
    public func contains(videoID: String) -> Bool {
        contains { $0.id == videoID }
    }

    /// Appends the video, or updates the title if it's already saved (keeping its position).
    public mutating func save(_ video: SavedVideo) {
        if let index = firstIndex(where: { $0.id == video.id }) {
            self[index].title = video.title
        } else {
            append(video)
        }
    }

    public mutating func remove(videoID: String) {
        removeAll { $0.id == videoID }
    }

    /// The video to play after `videoID`: the following saved one, after the last one the first again.
    /// Starts with the first if `videoID` isn't saved.
    public func next(after videoID: String?) -> SavedVideo? {
        guard let first else { return nil }
        guard let videoID, let index = firstIndex(where: { $0.id == videoID }) else { return first }
        return self[(index + 1) % count]
    }
}
