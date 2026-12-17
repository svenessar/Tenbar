import Foundation

/// What the app search learned from earlier launches, like Spotlight's top hits.
public struct LauncherHistory: Codable, Equatable, Sendable {
    /// App ID → number of launches from the search.
    public var launchCounts: [String: Int]
    /// Normalized query → app ID chosen for it last time.
    public var choices: [String: String]

    public init(launchCounts: [String: Int] = [:], choices: [String: String] = [:]) {
        self.launchCounts = launchCounts
        self.choices = choices
    }

    /// Remembers the choice for the query, so typing it (or a beginning of it) next time puts the same app first.
    public mutating func record(appID: String, query: String) {
        launchCounts[appID, default: 0] += 1
        let needle = LauncherSearch.normalize(query)
        guard !needle.isEmpty else { return }
        choices[needle] = appID
        // Keep the store small: at most 500 queries.
        if choices.count > 500, let drop = choices.keys.sorted(by: { $0.count > $1.count }).first {
            choices.removeValue(forKey: drop)
        }
    }

    /// App IDs launched most often first.
    public func recent(limit: Int) -> [String] {
        launchCounts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(limit).map(\.key)
    }
}

/// Spotlight-like ranking for the app-only search.
public enum LauncherSearch {
    public struct Candidate: Sendable {
        public let id: String
        public let name: String
        /// Further names the app is found by, e.g. the English bundle file name ("System Settings").
        public let aliases: [String]

        public init(id: String, name: String, aliases: [String] = []) {
            self.id = id
            self.name = name
            self.aliases = aliases
        }
    }

    /// Matching candidate IDs, best first. Order: the app chosen last time for this query,
    /// then by match quality, then launch count, then shorter and alphabetical names.
    public static func rank(_ candidates: [Candidate], query: String, history: LauncherHistory = LauncherHistory()) -> [String] {
        let needle = normalize(query)
        guard !needle.isEmpty else { return [] }
        let learned = learnedChoice(for: needle, history: history)
        let scored: [(id: String, name: String, score: Int)] = candidates.compactMap { candidate in
            let scores = [matchScore(candidate.name, needle: needle)]
                + candidate.aliases.map { matchScore($0, needle: needle, initials: false) }
            guard let best = scores.compactMap({ $0 }).min() else { return nil }
            return (candidate.id, candidate.name, candidate.id == learned ? -1 : best)
        }
        return scored.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score < rhs.score }
            let lhsCount = history.launchCounts[lhs.id] ?? 0, rhsCount = history.launchCounts[rhs.id] ?? 0
            if lhsCount != rhsCount { return lhsCount > rhsCount }
            if lhs.name.count != rhs.name.count { return lhs.name.count < rhs.name.count }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }.map(\.id)
    }

    /// The rest of `name` after the typed query, shown greyed out behind the text like Spotlight.
    /// nil when the name doesn't start with the query.
    public static func completion(for query: String, name: String) -> String? {
        let trimmed = query.drop { $0.isWhitespace }
        guard !trimmed.isEmpty, trimmed.count <= name.count else { return nil }
        let head = String(name.prefix(trimmed.count))
        guard fold(head) == fold(String(trimmed)) else { return nil }
        return String(name.dropFirst(trimmed.count))
    }

    /// 0 = name starts with query, 1 = a word starts with it, 2 = initials start with it
    /// ("vsc" → Visual Studio Code). Like Spotlight, nothing matches in the middle of a word.
    static func matchScore(_ name: String, needle: String, initials: Bool = true) -> Int? {
        if normalize(name).hasPrefix(needle) { return 0 }
        let words = splitWords(name)
        if words.contains(where: { $0.hasPrefix(needle) }) { return 1 }
        // Queries with spaces: every query word starts a name word, in order ("mic out" → Microsoft Outlook).
        let parts = needle.split(separator: " ").map(String.init)
        if parts.count > 1, matchesInOrder(parts, words: words) { return 1 }
        if initials, words.count > 1, !needle.contains(" "), String(words.compactMap(\.first)).hasPrefix(needle) { return 2 }
        return nil
    }

    private static func matchesInOrder(_ parts: [String], words: [String]) -> Bool {
        var index = 0
        for part in parts {
            guard let found = words[index...].firstIndex(where: { $0.hasPrefix(part) }) else { return false }
            index = found + 1
        }
        return true
    }

    /// Words split at spaces, punctuation and camel case ("FaceTime" → face, time).
    static func splitWords(_ name: String) -> [String] {
        var words: [String] = []
        var current = ""
        var previousLower = false
        for character in name {
            if !character.isLetter && !character.isNumber {
                if !current.isEmpty { words.append(current) }
                current = ""
                previousLower = false
                continue
            }
            if character.isUppercase, previousLower, !current.isEmpty {
                words.append(current)
                current = ""
            }
            current.append(character)
            previousLower = character.isLowercase
        }
        if !current.isEmpty { words.append(current) }
        return words.map(fold)
    }

    /// The learned app for this query, or for a longer query that starts with it.
    private static func learnedChoice(for needle: String, history: LauncherHistory) -> String? {
        if let exact = history.choices[needle] { return exact }
        return history.choices
            .filter { $0.key.hasPrefix(needle) }
            .min { ($0.key.count, $0.key) < ($1.key.count, $1.key) }?.value
    }

    static func normalize(_ text: String) -> String {
        fold(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}

/// Global shortcut that opens the app search.
public enum LauncherHotKey: String, CaseIterable, Identifiable, Sendable {
    case commandSpace, optionSpace, controlSpace, commandOptionSpace, off

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .commandSpace: "⌘ Leertaste"
        case .optionSpace: "⌥ Leertaste"
        case .controlSpace: "⌃ Leertaste"
        case .commandOptionSpace: "⌥⌘ Leertaste"
        case .off: "Aus"
        }
    }

    /// Virtual key code of the space bar.
    public var keyCode: UInt32? { self == .off ? nil : 49 }

    /// Carbon modifier mask (cmdKey = 0x100, optionKey = 0x800, controlKey = 0x1000).
    public var carbonModifiers: UInt32 {
        switch self {
        case .commandSpace: 0x100
        case .optionSpace: 0x800
        case .controlSpace: 0x1000
        case .commandOptionSpace: 0x100 | 0x800
        case .off: 0
        }
    }
}
