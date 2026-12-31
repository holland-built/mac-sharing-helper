import Foundation

/// When to nudge and when to speak up. Kept apart from the app so both can be tested without Bluetooth.
public struct Rules: Sendable {
    public static let nudgeEvery: TimeInterval = 8
    public static let nudgeLasts: TimeInterval = 0.5
    /// Sleeping always drops the link, so drops this soon after waking are logged but not announced.
    static let quietAfterWake: TimeInterval = 60

    public var paused = false
    /// The owner's "Keep This Mac Awake" switch. Off until turned on.
    public var keepAwake = false
    public private(set) var asleep = false
    private var wokeAt: Date?

    public init() {}

    public var shouldNudge: Bool { !paused && !asleep }

    /// Never on battery, so a forgotten switch cannot drain a Mac.
    public func shouldStayAwake(pluggedIn: Bool) -> Bool { keepAwake && pluggedIn && shouldNudge }

    public mutating func sleep() { asleep = true }

    public mutating func wake(at time: Date = .now) {
        asleep = false
        wokeAt = time
    }

    public func shouldAlert(_ drop: Drop) -> Bool {
        guard shouldNudge else { return false }
        return wokeAt.map { drop.time.timeIntervalSince($0) > Self.quietAfterWake } ?? true
    }
}
