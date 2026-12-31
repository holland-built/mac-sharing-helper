import Foundation

/// The list of drops, kept in a file that opens in Numbers.
public struct DropLog {
    public let file: URL
    public private(set) var drops: [Drop] = []

    public init(file: URL) throws {
        self.file = file
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        let clock = Self.clock
        drops = try String(contentsOf: file, encoding: .utf8).split(whereSeparator: \.isNewline).compactMap { row in
            let cells = row.split(separator: ",", maxSplits: 1)
            guard cells.count == 2, let time = clock.date(from: String(cells[0])),
                  let kind = Drop.Kind(rawValue: String(cells[1])) else { return nil }
            return Drop(time: time, kind: kind)
        }
    }

    public mutating func add(_ drop: Drop) throws {
        if !FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("Time,What happened\n".utf8).write(to: file)
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("\(Self.clock.string(from: drop.time)),\(drop.kind.rawValue)\n".utf8))
        drops.append(drop)
    }

    public func today(_ now: Date = .now) -> [Drop] {
        drops.filter { Calendar.current.isDate($0.time, inSameDayAs: now) }
    }

    private static var clock: DateFormatter { LogLine.clock("yyyy-MM-dd HH:mm:ss") }
}
