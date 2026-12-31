import Foundation
import Testing
@testable import HelperCore

/// Makes a tiny signed app, and a pretend release that offers a newer one.
private struct Stage {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    var app: URL { folder.appending(path: "Installed/Tiny.app") }
    var feed: URL { folder.appending(path: "latest.json") }

    init(tag: String, inside version: String, tamper: Bool = false) throws {
        try Self.make(app, "0.2.0")
        let new = folder.appending(path: "New/Tiny.app")
        try Self.make(new, version)
        if tamper { try "changed".write(to: new.appending(path: "Contents/Resources/note.txt"), atomically: true, encoding: .utf8) }
        let zip = folder.appending(path: "Tiny.zip")
        try Self.run("/usr/bin/ditto", ["-c", "-k", "--keepParent", new.path, zip.path])
        let json = ["tag_name": tag, "assets": [["name": "Tiny.zip", "browser_download_url": zip.absoluteString]]] as [String: Any]
        try JSONSerialization.data(withJSONObject: json).write(to: feed)
    }

    func updater(signedBy rule: String = "identifier \"test.tiny\"") -> Updater {
        Updater(feed: feed, app: app, version: "0.2.0", requirement: rule)
    }

    var installed: String? {
        NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
    }

    func clean() { try? FileManager.default.removeItem(at: folder) }

    private static func make(_ app: URL, _ version: String) throws {
        let files = FileManager.default
        try files.createDirectory(at: app.appending(path: "Contents/MacOS"), withIntermediateDirectories: true)
        try files.createDirectory(at: app.appending(path: "Contents/Resources"), withIntermediateDirectories: true)
        try "original".write(to: app.appending(path: "Contents/Resources/note.txt"), atomically: true, encoding: .utf8)
        try files.copyItem(atPath: "/usr/bin/true", toPath: app.appending(path: "Contents/MacOS/Tiny").path)
        let info: NSDictionary = ["CFBundleIdentifier": "test.tiny", "CFBundleExecutable": "Tiny",
                                  "CFBundlePackageType": "APPL", "CFBundleShortVersionString": version]
        try info.write(to: app.appending(path: "Contents/Info.plist"))
        try run("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
    }

    private static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
    }
}

@Test func comparesVersionsAsNumbers() {
    #expect(Updater.isNewer("v0.10.0", than: "0.9.0"))
    #expect(!Updater.isNewer("v0.2.0", than: "0.2.0"))
    #expect(!Updater.isNewer("v0.1.9", than: "0.2.0"))
    #expect(!Updater.isNewer("latest", than: "0.2.0"))
}

@Test func installsANewerSignedCopy() async throws {
    let stage = try Stage(tag: "v0.3.0", inside: "0.3.0")
    defer { stage.clean() }
    #expect(try await stage.updater().run())
    #expect(stage.installed == "0.3.0")
}

@Test func doesNothingWhenCurrent() async throws {
    let stage = try Stage(tag: "v0.2.0", inside: "0.3.0")
    defer { stage.clean() }
    #expect(try await !stage.updater().run())
    #expect(stage.installed == "0.2.0")
}

@Test func refusesAnotherSigner() async throws {
    let stage = try Stage(tag: "v0.3.0", inside: "0.3.0")
    defer { stage.clean() }
    await #expect(throws: Updater.Problem.wrongSignature) { try await stage.updater(signedBy: "identifier \"someone.else\"").run() }
    #expect(stage.installed == "0.2.0")
}

@Test func refusesAChangedCopy() async throws {
    let stage = try Stage(tag: "v0.3.0", inside: "0.3.0", tamper: true)
    defer { stage.clean() }
    await #expect(throws: Updater.Problem.wrongSignature) { try await stage.updater().run() }
    #expect(stage.installed == "0.2.0")
}

@Test func refusesAnOldCopyUnderANewTag() async throws {
    let stage = try Stage(tag: "v0.3.0", inside: "0.1.0")
    defer { stage.clean() }
    await #expect(throws: Updater.Problem.notNewer) { try await stage.updater().run() }
    #expect(stage.installed == "0.2.0")
}

@Test func refusesACopyThatDoesNotMatchItsTag() async throws {
    let stage = try Stage(tag: "v0.4.0", inside: "0.3.0")
    defer { stage.clean() }
    await #expect(throws: Updater.Problem.notNewer) { try await stage.updater().run() }
    #expect(stage.installed == "0.2.0")
}

@Test func keepsTheOldCopyWhenItCannotBeReplaced() async throws {
    let stage = try Stage(tag: "v0.3.0", inside: "0.3.0")
    let place = stage.app.deletingLastPathComponent().path
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: place)
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: place)
        stage.clean()
    }
    await #expect(throws: Updater.Problem.cannotReplace) { try await stage.updater().run() }
    #expect(stage.installed == "0.2.0")
}
