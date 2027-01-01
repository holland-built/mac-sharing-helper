import Foundation

/// When to nudge and when to speak up. Kept apart from the app so both can be tested without Bluetooth.
public struct Rules: Sendable {
    public static let nudgeEvery: TimeInterval = 8
    public static let nudgeLasts: TimeInterval = 0.5
    /// Sleeping always drops the link, so drops this soon after waking are logged but not announced.
    static let quietAfterWake: TimeInterval = 60

    public var paused = false {
        didSet { if paused { pendingSignal = nil } }
    }
    public var lightScreen = false
    public var screenDark = false
    private var pendingSignal: Date?
    private var litAt: Date?
    /// The owner's "Keep This Mac Awake" switch. Off until turned on.
    public var keepAwake = false
    public private(set) var asleep = false
    private var wokeAt: Date?

    public init() {}

    public var shouldNudge: Bool { !paused && !asleep }

    public var shouldListen: Bool { lightScreen && shouldNudge && screenDark }

    public func shouldLight(stillDark: Bool) -> Bool { shouldListen && stillDark }

    public mutating func litScreen(at time: Date = .now) {
        // Ignore repeat sightings while macOS turns the screen on.
        screenDark = false
        litAt = time
    }

    public mutating func screenWoke(at time: Date = .now) {
        screenDark = false
        pendingSignal = nil
        guard !paused else { return }
        if let litAt, time.timeIntervalSince(litAt) < 10 { return }
        // This can arrive before the Mac itself reports waking.
        pendingSignal = time
    }

    public mutating func takeSignal(ready: Bool, at time: Date = .now) -> Bool {
        guard let requested = pendingSignal else { return false }
        if time.timeIntervalSince(requested) > 15 { pendingSignal = nil }
        guard pendingSignal != nil, shouldNudge, ready else { return false }
        pendingSignal = nil
        return true
    }

    /// Never on battery, so a forgotten switch cannot drain a Mac.
    public func shouldStayAwake(pluggedIn: Bool) -> Bool { keepAwake && pluggedIn && shouldNudge }

    public mutating func sleep() {
        asleep = true
        pendingSignal = nil
    }

    public mutating func wake(at time: Date = .now) {
        asleep = false
        wokeAt = time
    }

    public func shouldAlert(_ drop: Drop) -> Bool {
        guard shouldNudge else { return false }
        return wokeAt.map { drop.time.timeIntervalSince($0) > Self.quietAfterWake } ?? true
    }
}
