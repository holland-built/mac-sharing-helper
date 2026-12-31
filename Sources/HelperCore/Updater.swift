import Foundation
import Security

/// Gets a newer copy of the app from its GitHub releases. A copy is only used when it is signed with
/// the same key as the running app, so nobody else's download can take its place.
public struct Updater: Sendable {
    public enum Problem: Error { case noAnswer, badDownload, wrongSignature, notNewer, cannotReplace }

    struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
        }
        let tag_name: String
        let assets: [Asset]
    }

    let feed: URL
    let app: URL
    let version: String
    let requirement: String

    /// `requirement` says who must have signed the new copy, in Apple's code requirement language.
    public init(feed: URL, app: URL, version: String, requirement: String) {
        self.feed = feed
        self.app = app
        self.version = version
        self.requirement = requirement
    }

    /// Puts the newest version in place of `app`. False when there is nothing newer.
    public func run() async throws -> Bool {
        let release = try JSONDecoder().decode(Release.self, from: Data(contentsOf: try await fetch(feed)))
        guard Self.isNewer(release.tag_name, than: version) else { return false }
        guard let asset = release.assets.first(where: { $0.name.hasSuffix(".zip") }) else { throw Problem.badDownload }

        let files = FileManager.default
        let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? files.removeItem(at: folder) }
        try await unpack(fetch(asset.browser_download_url), into: folder)
        guard let new = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .first(where: { $0.pathExtension == "app" }) else { throw Problem.badDownload }

        try checkSignature(of: new)
        let info = NSDictionary(contentsOf: new.appending(path: "Contents/Info.plist"))
        guard let found = info?["CFBundleShortVersionString"] as? String,
              Self.isNewer(found, than: version), release.tag_name == "v" + found else { throw Problem.notNewer }

        // Swaps the two in one step, so there is a whole app in place at every moment.
        guard renamex_np(new.path, app.path, UInt32(RENAME_SWAP)) == 0 else { throw Problem.cannotReplace }
        return true
    }

    static func isNewer(_ tag: String, than version: String) -> Bool {
        let tag = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return tag.wholeMatch(of: /\d+(\.\d+)*/) != nil && tag.compare(version, options: .numeric) == .orderedDescending
    }

    private func fetch(_ url: URL) async throws -> URL {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        let (file, response) = try await URLSession.shared.download(for: request)
        if let web = response as? HTTPURLResponse, web.statusCode != 200 { throw Problem.noAnswer }
        return file
    }

    private func unpack(_ zip: URL, into folder: URL) async throws {
        let ditto = Process()
        ditto.executableURL = URL(filePath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", zip.path, folder.path]
        ditto.standardError = FileHandle.nullDevice
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else { throw Problem.badDownload }
    }

    private func checkSignature(of new: URL) throws {
        var code: SecStaticCode?
        var rule: SecRequirement?
        let strict = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard SecStaticCodeCreateWithPath(new as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(requirement as CFString, [], &rule) == errSecSuccess, let rule,
              SecStaticCodeCheckValidity(code, strict, rule) == errSecSuccess else { throw Problem.wrongSignature }
    }

    /// Who signed the running app, as a rule its updates must meet.
    public static func ownRequirement() -> String? {
        var me: SecCode?
        var file: SecStaticCode?
        var rule: SecRequirement?
        var text: CFString?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &file) == errSecSuccess, let file,
              SecCodeCopyDesignatedRequirement(file, [], &rule) == errSecSuccess, let rule,
              SecRequirementCopyString(rule, [], &text) == errSecSuccess else { return nil }
        return text as String?
    }
}
