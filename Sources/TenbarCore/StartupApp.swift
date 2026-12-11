import Foundation

/// An app Tenbar opens after it starts. `delay` is the wait in seconds before this app starts,
/// counted from the start of the previous app in the list (the first one: from Tenbar's start).
public struct StartupApp: Codable, Equatable, Hashable, Sendable {
    public static let defaultDelay: Double = 3
    public static let delayRange: ClosedRange<Double> = 0...300

    public var appKey: String
    public var delay: Double

    public init(appKey: String, delay: Double = StartupApp.defaultDelay) {
        self.appKey = appKey
        self.delay = Self.clamped(delay)
    }

    public static func clamped(_ delay: Double) -> Double {
        min(max(delay, delayRange.lowerBound), delayRange.upperBound)
    }
}

extension Array where Element == StartupApp {
    public func contains(appKey: String) -> Bool {
        contains { $0.appKey == appKey }
    }

    /// Adds the app at the end or removes it.
    public mutating func toggle(_ appKey: String) {
        if contains(appKey: appKey) {
            removeAll { $0.appKey == appKey }
        } else {
            append(StartupApp(appKey: appKey))
        }
    }

    /// Moves one entry up (-1) or down (+1); out-of-range moves are ignored.
    public mutating func move(_ appKey: String, by offset: Int) {
        guard let index = firstIndex(where: { $0.appKey == appKey }), indices.contains(index + offset) else { return }
        swapAt(index, index + offset)
    }
}
