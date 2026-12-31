import Foundation

public struct Drop: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case signalSilent = "Bluetooth signal went silent"
        case otherMacFirst = "The other Mac let go first"
        case unknown = "Unknown"
    }

    public let time: Date
    public let kind: Kind
}

/// Follows the log lines in order and says when the link dropped, and which kind of drop it was.
public struct LinkWatcher: Sendable {
    public enum Link: Sendable { case notSeenYet, connected, dropped }

    private struct Device {
        var link = Link.notSeenYet
        /// False after a drop, until there is any sign of a new connection, so one drop is not counted twice.
        var canDrop = true
        var lostAt: Date?
        var leftOutAt: Date?
    }

    private var devices: [String: Device] = [:]

    public init() {}

    public var link: Link {
        if devices.values.contains(where: { $0.link == .connected }) { return .connected }
        return devices.values.contains { $0.link == .dropped } ? .dropped : .notSeenYet
    }

    /// Returns a drop when this line is one.
    public mutating func read(_ line: LogLine) -> Drop? {
        var device = devices[line.device] ?? Device()
        defer { devices[line.device] = device }
        switch line.event {
        case .found: device.lostAt = nil
        case .lost: device.lostAt = line.time
        case .connected:
            device.link = .connected
            device.canDrop = true
            device.leftOutAt = nil
        case .otherMacList(let hasUs):
            if hasUs {
                device.canDrop = true
                // At launch this may be the only sign of a connection made long ago.
                if device.link == .notSeenYet { device.link = .connected }
            }
            device.leftOutAt = hasUs ? nil : line.time
        case .disconnected:
            device.link = .dropped
            guard device.canDrop else { return nil }
            device.canDrop = false
            return Drop(time: line.time, kind: kind(at: line.time, device))
        }
        return nil
    }

    private func kind(at time: Date, _ device: Device) -> Drop.Kind {
        // macOS gives up 45 seconds after it last heard the other Mac.
        if let lost = device.lostAt, (44...47).contains(time.timeIntervalSince(lost)) { return .signalSilent }
        if let left = device.leftOutAt, time.timeIntervalSince(left) < 2 { return .otherMacFirst }
        return .unknown
    }
}
