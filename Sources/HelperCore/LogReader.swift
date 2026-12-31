import Foundation

/// Follows Universal Control's lines in the Mac's own log, read only, and starts again if that stops.
@MainActor
public final class LogReader {
    private let tool: URL
    private let retry: Duration
    private let onLine: (LogLine, _ isNew: Bool) -> Void
    private let onProblem: (Bool) -> Void
    private let started: Date
    private var newest = Date.distantPast
    private var process: Process?
    private var stopped = false

    /// `isNew` is false for lines from before the app opened, which only say whether the Macs are connected now.
    public init(tool: URL = URL(filePath: "/usr/bin/log"), retry: Duration = .seconds(30), started: Date = .now,
                onLine: @escaping (LogLine, _ isNew: Bool) -> Void, onProblem: @escaping (Bool) -> Void) {
        self.tool = tool
        self.retry = retry
        self.started = started
        self.onLine = onLine
        self.onProblem = onProblem
        Task { await follow() }
    }

    public func stop() {
        stopped = true
        if let process, process.isRunning { process.terminate() }
    }

    private func follow() async {
        while !stopped {
            do {
                // The recent past first: the state at launch, and anything missed while the stream was down.
                // shortcut: a line in the moment between the two commands is missed until the next restart.
                try await run(["show", "--last", "30m"])
                if stopped { return }
                try await run(["stream"])
            } catch {}
            if stopped { return }
            onProblem(true)
            try? await Task.sleep(for: retry)
        }
    }

    private func run(_ arguments: [String]) async throws {
        let process = Process()
        let output = Pipe()
        process.executableURL = tool
        process.arguments = arguments + ["--style", "compact", "--predicate", LogLine.predicate]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let alreadyRead = newest
        try process.run()
        self.process = process
        defer { if process.isRunning { process.terminate() } }
        // The first line is a heading, so any line at all means the log can be read.
        for try await text in output.fileHandleForReading.bytes.lines {
            onProblem(false)
            guard let line = LogLine(text), line.time > alreadyRead else { continue }
            newest = line.time
            onLine(line, line.time > started)
        }
    }
}
