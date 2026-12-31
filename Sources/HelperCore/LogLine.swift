import Foundation

/// One line of Universal Control's own log that says something about the link to another device.
public struct LogLine: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        case found
        case lost
        case connected
        case disconnected
        /// The other Mac's list of who it is connected to. False when it lists only itself.
        case otherMacList(hasUs: Bool)
    }

    public let time: Date
    public let device: String
    public let event: Event

    /// Which lines `log stream` should send. The full log is over 100,000 lines in three hours.
    public static let predicate = """
        subsystem == "com.apple.universalcontrol" AND eventMessage BEGINSWITH "IDS " AND \
        ((category == "LINK" AND (eventMessage CONTAINS ": Device Found SF <BLE" OR eventMessage CONTAINS ": Device Lost SF <BLE")) \
        OR (category == "CONN" AND (eventMessage ENDSWITH ": Connected" OR eventMessage CONTAINS ": Disconnected (")) \
        OR (category == "SYNC" AND eventMessage CONTAINS ": Remote Connected Devices: "))
        """

    /// Reads one line in `log --style compact` form. Nil for anything else, which is most lines.
    public init?(_ text: String) {
        let pattern = /^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d{3}) .*?\[com\.apple\.universalcontrol:(LINK|CONN|SYNC)\] IDS ([0-9A-F]+): (.*)$/
        guard let match = text.firstMatch(of: pattern), let time = Self.clock("yyyy-MM-dd HH:mm:ss.SSS").date(from: String(match.1)) else { return nil }
        let message = match.4
        // Found and Lost come for Wi-Fi too; only the Bluetooth ones start the 45 seconds.
        switch match.2 {
        case "LINK" where message.hasPrefix("Device Found SF <BLE"): event = .found
        case "LINK" where message.hasPrefix("Device Lost SF <BLE"): event = .lost
        case "CONN" where message == "Connected": event = .connected
        case "CONN" where message.hasPrefix("Disconnected ("): event = .disconnected
        case "SYNC":
            // "Remote Connected Devices: [[[A,B]: [A: 1, B: 2]]]": the first group is who is connected.
            guard let list = message.firstMatch(of: /^Remote Connected Devices: \[\[\[([0-9A-F, ]*)\]/) else { return nil }
            event = .otherMacList(hasUs: list.1.split(separator: ",").count > 1)
        default: return nil
        }
        self.time = time
        device = String(match.3)
    }

    /// This Mac's own time, the way both the system log and the drop log write it.
    static func clock(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }
}
