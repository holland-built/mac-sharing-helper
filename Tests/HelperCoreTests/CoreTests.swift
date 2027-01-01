import Foundation
import Testing
@testable import HelperCore

private func at(_ clock: String) -> Date {
    LogLine("2026-12-26 \(clock) Df UniversalControl[1:1] [com.apple.universalcontrol:CONN] IDS A: Connected")!.time
}

private func line(_ clock: String, _ category: String, _ message: String, device: String = "A") -> LogLine {
    LogLine("2026-12-26 \(clock) Df UniversalControl[1:1] [com.apple.universalcontrol:\(category)] IDS \(device): \(message)")!
}

@Test func findsTheEightDropsInTheRealLog() throws {
    let url = try #require(Bundle.module.url(forResource: "Fixtures/drops", withExtension: "log"))
    var watcher = LinkWatcher()
    let drops = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        .compactMap { LogLine(String($0)) }.compactMap { watcher.read($0) }
    #expect(drops == [
        Drop(time: at("20:27:36.737"), kind: .otherMacFirst),
        Drop(time: at("20:29:33.444"), kind: .otherMacFirst),
        Drop(time: at("20:34:26.058"), kind: .otherMacFirst),
        Drop(time: at("20:35:50.811"), kind: .signalSilent),
        Drop(time: at("20:47:21.287"), kind: .signalSilent),
        Drop(time: at("20:57:51.204"), kind: .signalSilent),
        Drop(time: at("21:00:51.194"), kind: .signalSilent),
        Drop(time: at("21:23:51.202"), kind: .signalSilent),
    ])
    #expect(watcher.link == .connected)
}

@Test func ignoresOtherLines() {
    #expect(LogLine("Filtering the log data using \"subsystem == ...\"") == nil)
    #expect(LogLine("2026-12-26 20:27:36.737 Df UniversalControl[1:1] [com.apple.universalcontrol:LINK] IDS A: Device Lost SF <iWiFi DuetSync>") == nil)
    #expect(LogLine("Timestamp               Ty Process[PID:TID]") == nil)
    #expect(LogLine("2026-12-26 20:27:36.737 Df UniversalControl[1:1] [com.apple.universalcontrol:EVNT] IDS A: Disconnected") == nil)
}

@Test func hearingTheOtherMacAgainClearsTheSilence() {
    var watcher = LinkWatcher()
    _ = watcher.read(line("20:00:00.000", "LINK", "Device Lost SF <BLE>"))
    _ = watcher.read(line("20:00:10.000", "LINK", "Device Found SF <BLE>"))
    #expect(watcher.read(line("20:00:45.000", "CONN", "Disconnected (x)"))?.kind == .unknown)
}

@Test func devicesAreFollowedSeparately() {
    var watcher = LinkWatcher()
    #expect(watcher.link == .notSeenYet)
    _ = watcher.read(line("20:00:00.000", "CONN", "Connected"))
    _ = watcher.read(line("20:00:01.000", "CONN", "Connected", device: "B"))
    #expect(watcher.read(line("20:00:02.000", "CONN", "Disconnected (x)")) != nil)
    #expect(watcher.link == .connected)
    _ = watcher.read(line("20:00:03.000", "CONN", "Disconnected (x)", device: "B"))
    #expect(watcher.link == .dropped)
}

@Test func dropLogSurvivesAReopen() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: "drops.csv")
    var log = try DropLog(file: file)
    let old = Drop(time: Date(timeIntervalSince1970: 1_700_000_000), kind: .signalSilent)
    let new = Drop(time: Date(timeIntervalSince1970: 1_700_200_000), kind: .unknown)
    try log.add(old)
    try log.add(new)
    let reopened = try DropLog(file: file)
    #expect(reopened.drops == [old, new])
    #expect(reopened.today(new.time) == [new])
}

@Test func pausesAndStaysQuietAroundSleep() {
    var rules = Rules()
    let drop = { Drop(time: Date(timeIntervalSince1970: $0), kind: .unknown) }
    #expect(rules.shouldNudge && rules.shouldAlert(drop(0)))
    rules.sleep()
    #expect(!rules.shouldNudge && !rules.shouldAlert(drop(1)))
    rules.wake(at: Date(timeIntervalSince1970: 100))
    #expect(rules.shouldNudge && !rules.shouldAlert(drop(130)) && rules.shouldAlert(drop(161)))
    rules.paused = true
    #expect(!rules.shouldNudge && !rules.shouldAlert(drop(500)))
}

@Test func aRepeatedDisconnectIsOneDrop() {
    var watcher = LinkWatcher()
    #expect(watcher.read(line("20:00:00.000", "CONN", "Disconnected (x)")) != nil)
    #expect(watcher.read(line("20:00:01.000", "CONN", "Disconnected (x)")) == nil)
    _ = watcher.read(line("20:00:02.000", "CONN", "Connected"))
    #expect(watcher.read(line("20:00:03.000", "CONN", "Disconnected (x)")) != nil)
}

@Test func anOldConnectionIsSeenAtLaunch() {
    var watcher = LinkWatcher()
    _ = watcher.read(line("20:00:00.000", "SYNC", "Remote Connected Devices: [[[A,B]: [A: 1, B: 2]]]"))
    #expect(watcher.link == .connected)
}

@Test func aReconnectClearsTheOldReason() {
    var watcher = LinkWatcher()
    _ = watcher.read(line("20:00:00.000", "SYNC", "Remote Connected Devices: [[[A]: [A: 1, B: 2]]]"))
    _ = watcher.read(line("20:00:00.500", "CONN", "Connected"))
    #expect(watcher.read(line("20:00:01.000", "CONN", "Disconnected (x)"))?.kind == .unknown)
}

@Test func aDropThatCannotBeSavedIsNotCounted() throws {
    var log = try DropLog(file: URL(filePath: "/dev/null/drops.csv"))
    #expect(throws: (any Error).self) { try log.add(Drop(time: .now, kind: .unknown)) }
    #expect(log.drops.isEmpty)
}

@MainActor @Test func aMissingLogToolIsReportedNotACrash() async throws {
    var problems: [Bool] = []
    let reader = LogReader(tool: URL(filePath: "/nonexistent/log"), retry: .milliseconds(20),
                           onLine: { _, _ in }, onProblem: { problems.append($0) })
    try await Task.sleep(for: .milliseconds(300))
    reader.stop()
    #expect(problems.count > 1 && problems.allSatisfy { $0 })
}

/// A stand-in for `log`: `show` gives the past, `stream` gives one repeat and one new line, then stays open.
@MainActor @Test func readsThePastThenLiveLinesOnceEach() async throws {
    let tool = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: tool) }
    let row = { (second: Int, message: String) in "2026-12-26 20:00:0\(second).000 Df UniversalControl[1:1] [com.apple.universalcontrol:CONN] IDS A: \(message)" }
    try """
        #!/bin/sh
        echo "Timestamp Ty Process[PID:TID]"
        echo "\(row(1, "Connected"))"
        [ "$1" = show ] && exit
        echo "\(row(3, "Disconnected (x)"))"
        echo "\(row(3, "Connected"))"
        exec sleep 30
        """.write(to: tool, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
    var seen: [String] = []
    let reader = LogReader(tool: tool, started: at("20:00:02.000"),
                           onLine: { seen.append("\($0.event) \($1)") }, onProblem: { _ in })
    let giveUp = Date.now + 5
    while seen.count < 3, Date.now < giveUp { try await Task.sleep(for: .milliseconds(50)) }
    reader.stop()
    #expect(seen == ["connected false", "disconnected true", "connected true"])
}

@Test func staysAwakeOnlyWhenSwitchedOnAndPluggedIn() {
    var rules = Rules()
    #expect(!rules.shouldStayAwake(pluggedIn: true))
    rules.keepAwake = true
    #expect(rules.shouldStayAwake(pluggedIn: true))
    #expect(!rules.shouldStayAwake(pluggedIn: false))
}

@Test func pauseAndSleepLetTheMacSleep() {
    var rules = Rules()
    rules.keepAwake = true
    rules.paused = true
    #expect(!rules.shouldStayAwake(pluggedIn: true))
    rules.paused = false
    rules.sleep()
    #expect(!rules.shouldStayAwake(pluggedIn: true))
    rules.wake()
    #expect(rules.shouldStayAwake(pluggedIn: true))
}

@Test func screenSignalWaitsForBothKindsOfWakeAndSendsOnce() {
    var rules = Rules()
    let now = Date.now
    rules.sleep()
    rules.screenWoke(at: now)
    #expect(rules.takeSignal(ready: true, at: now) == false)
    rules.wake(at: now)
    #expect(rules.takeSignal(ready: false, at: now) == false)
    #expect(rules.takeSignal(ready: true, at: now + 15) == true)
    #expect(rules.takeSignal(ready: true, at: now + 15) == false)
}

@Test func staleAndPausedSignalsAreDropped() {
    var rules = Rules()
    let now = Date.now
    rules.screenWoke(at: now)
    #expect(rules.takeSignal(ready: true, at: now + 16) == false)
    rules.screenWoke(at: now)
    rules.paused = true
    #expect(rules.takeSignal(ready: true, at: now) == false)
    rules.paused = false
    #expect(rules.takeSignal(ready: true, at: now) == false)
    rules.paused = true
    rules.screenWoke(at: now)
    rules.paused = false
    #expect(rules.takeSignal(ready: true, at: now) == false)
}

@Test func onlyListenWhileDarkAndEnabled() {
    var rules = Rules()
    rules.screenDark = true
    #expect(!rules.shouldListen)
    rules.lightScreen = true
    #expect(rules.shouldListen)
    rules.sleep()
    #expect(!rules.shouldListen)
    rules.wake()
    rules.paused = true
    #expect(!rules.shouldListen)
    #expect(!rules.shouldLight(stillDark: true))
    rules.paused = false
    #expect(!rules.shouldLight(stillDark: false))
    rules.screenWoke()
    #expect(!rules.shouldListen)
    #expect(!rules.shouldLight(stillDark: true))
}

@Test func lightOnceAndDoNotEcho() {
    var rules = Rules()
    let now = Date.now
    rules.lightScreen = true
    rules.screenDark = true
    #expect(rules.shouldLight(stillDark: true))
    rules.litScreen(at: now)
    #expect(!rules.shouldLight(stillDark: true))
    rules.screenWoke(at: now + 9)
    #expect(rules.takeSignal(ready: true, at: now + 9) == false)
    rules.screenDark = true
    rules.screenWoke(at: now + 11)
    #expect(rules.takeSignal(ready: true, at: now + 11) == true)
}
