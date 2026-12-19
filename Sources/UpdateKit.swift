import Foundation
import CryptoKit

/// Only stable releases of the official repository. No account or authorization headers.
struct TideRelease: Codable, Equatable, Sendable {
    struct Asset: Codable, Equatable, Sendable {
        let name: String
        let size: Int
        let browser_download_url: URL
        let digest: String?
    }
    let tag_name: String
    let prerelease: Bool
    let draft: Bool
    let assets: [Asset]
    var version: String { String(tag_name.dropFirst()) }
    var imageName: String { "TideQuota-\(version)-macOS.dmg" }
    static let repo = "https://github.com/SHRaymondJ/TideQuota"
    static let endpoint = URL(string:"https://api.github.com/repos/SHRaymondJ/TideQuota/releases/latest")!
    static let latest = URL(string:repo + "/releases/latest")!
    static let officialID = "app.tidequota.mac"
    static let publicKey = "nyhCkwwI9YARmvgM+jFro1tf8co4bgQNI3X0vmxsGzs="
    static func numbers(_ label: String) -> [Int]? {
        let parts = label.split(separator:".",omittingEmptySubsequences:false)
        guard parts.count == 3 else { return nil }
        let values = parts.compactMap { Int($0) }
        guard values.count == 3, values.allSatisfy({ (0...999999).contains($0) }),
              values.map(String.init).joined(separator:".") == label else { return nil }
        return values
    }

    func newer(than installed: String) throws -> Bool {
        guard !prerelease, !draft, tag_name.hasPrefix("v"), let lhs = Self.numbers(installed),
              let rhs = Self.numbers(version) else { throw UpdateFailure.metadata }
        return lhs.lexicographicallyPrecedes(rhs)
    }

    func asset(_ name: String) throws -> Asset {
        guard Self.numbers(version) != nil, tag_name.hasPrefix("v"),
              name == imageName || name == imageName + ".sig",
              let item = assets.first(where: { $0.name == name }),
              item.browser_download_url.absoluteString == "\(Self.repo)/releases/download/\(tag_name)/\(name)",
              name.hasSuffix(".sig") ? item.size == 64 : (1...100_000_000).contains(item.size)
        else { throw UpdateFailure.metadata }
        return item
    }

    func verify(_ payload: Data, signature: Data, key: String = Self.publicKey) throws {
        let file = try asset(imageName)
        guard payload.count == file.size, signature.count == 64,
              let bytes = Data(base64Encoded:key),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation:bytes),
              publicKey.isValidSignature(signature,for:payload) else { throw UpdateFailure.verification }
        if let digest = file.digest {
            let hex = SHA256.hash(data:payload).map { String(format:"%02x",$0) }.joined()
            guard "sha256:" + hex == digest else { throw UpdateFailure.verification }
        }
    }

    static func configuration(for url: URL) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 25
        // Allow the same transfer window as install.sh for an active DMG transfer.
        // A stalled connection still times out after 25 seconds.
        config.timeoutIntervalForResource = url.pathExtension == "dmg" ? 600 : 120
        config.httpAdditionalHeaders = ["User-Agent":"TideQuota-Update"]
        return config
    }

    static func get(_ url: URL, limit: Int) async throws -> Data {
        let session = URLSession(configuration:configuration(for:url))
        defer { session.invalidateAndCancel() }
        let (stream,response) = try await session.bytes(from:url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let remote = http.url, remote.scheme == "https",
              let host = remote.host?.lowercased(),
              ["github.com","api.github.com","release-assets.githubusercontent.com","objects.githubusercontent.com"].contains(host),
              http.expectedContentLength <= Int64(limit) else { throw UpdateFailure.network }
        var result = Data()
        for try await byte in stream {
            guard result.count < limit else { throw UpdateFailure.metadata }
            result.append(byte)
        }
        return result
    }

    static func check(installed: String) async throws -> TideRelease? {
        let json = try await get(endpoint,limit:1_000_000)
        let candidate = try JSONDecoder().decode(TideRelease.self,from:json)
        return try candidate.newer(than:installed) ? candidate : nil
    }

    func download() async throws -> (Data,Data) {
        let image = try asset(imageName), sig = try asset(imageName+".sig")
        let signature = try await Self.get(sig.browser_download_url, limit:64)
        let bytes = try await Self.get(image.browser_download_url,limit:image.size)
        return (bytes,signature)
    }
}

enum UpdateFailure: Error { case metadata, network, verification, location, replace, launch }

enum UpdateInstaller {
    private static let fm = FileManager.default
    private static let stagingPrefix = ".TideQuota-"
    static let widgetSuffix = "/TideQuota.app/Contents/PlugIns/TideWidget.appex/Contents/MacOS/TideWidget"

    // The previous updater moves the swapped bundle to Trash as soon as the new app
    // launches. Match either location by executable path, without opening the Trash.
    static func isRetiredWidget(_ executable: String, beside app: URL, trash: URL) -> Bool {
        guard executable.hasSuffix(widgetSuffix) else { return false }
        let directory = executable.dropLast(widgetSuffix.count)
        for parent in [app.deletingLastPathComponent(), trash] {
            let prefix = parent.path + "/" + stagingPrefix
            if directory.hasPrefix(prefix),
               UUID(uuidString: String(directory.dropFirst(prefix.count))) != nil { return true }
        }
        return false
    }

    // Widget extensions are launched by macOS and are not NSRunningApplications.
    // Only on an upgrade, retire this user's extension still mapped to the old copy.
    static func retirePreviousWidgets(beside app: URL, trash: URL) -> Int {
        let scope = UInt32(PROC_UID_ONLY), uid = getuid()
        let size = proc_listpids(scope, uid, nil, 0)
        guard size > 0 else { return 0 }
        let stride = MemoryLayout<pid_t>.stride
        var pids = [pid_t](repeating: 0, count: Int(size) / stride + 32)
        let bytes = pids.withUnsafeMutableBytes { proc_listpids(scope, uid, $0.baseAddress, Int32($0.count)) }
        guard bytes > 0 else { return 0 }
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let capacity = UInt32(buffer.count)
        var retired = 0
        for pid in pids.prefix(Int(bytes) / stride) where pid > 1 && pid != getpid() {
            guard proc_name(pid, &buffer, capacity) > 0, String(cString: buffer) == "TideWidget",
                  proc_pidpath(pid, &buffer, capacity) > 0,
                  isRetiredWidget(String(cString: buffer), beside: app, trash: trash) else { continue }
            if kill(pid, SIGTERM) == 0 { retired += 1 }
        }
        return retired
    }

    static func supported(_ app: URL) -> Bool {
        let home = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        let dir = app.deletingLastPathComponent().standardizedFileURL
        let paths = [home.path,"/Applications"]
        return paths.contains(dir.path) && app.lastPathComponent == "TideQuota.app" &&
            dir.resolvingSymlinksInPath().path == dir.path && app.resolvingSymlinksInPath().path == app.path &&
            fm.isWritableFile(atPath:dir.path) && fm.isWritableFile(atPath:app.path)
    }

    private static func run(_ executable:String,_ arguments:[String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath:executable)
        p.arguments = arguments
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.currentDirectoryURL = fm.temporaryDirectory
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw UpdateFailure.verification }
    }

    static func validate(_ bundle:URL, version:String, identifier:String = TideRelease.officialID) throws {
        let widget = bundle.appendingPathComponent("Contents/PlugIns/TideWidget.appex")
        for (url,id,exe) in [(bundle,identifier,"TideQuota"),(widget,identifier+".Widget","TideWidget")] {
            let info = url.appendingPathComponent("Contents/Info.plist")
            guard url.resolvingSymlinksInPath().path == url.standardizedFileURL.path,
                  let plist = try PropertyListSerialization.propertyList(from:Data(contentsOf:info),format:nil) as? [String:Any],
                  plist["CFBundleIdentifier"] as? String == id,
                  plist["CFBundleShortVersionString"] as? String == version,
                  plist["CFBundleExecutable"] as? String == exe else { throw UpdateFailure.verification }
            try run("/usr/bin/codesign",["--verify","--deep","--strict","--all-architectures",url.path])
        }
    }

    // Stage beside the installed copy. Never request admin rights or remove quarantine.
    static func stage(_ data:Data, release:TideRelease, signature:Data, beside app:URL) throws -> URL {
        try release.verify(data,signature:signature)
        let parent = app.deletingLastPathComponent()
        let work = parent.appendingPathComponent(stagingPrefix + UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:work,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        let image = work.appendingPathComponent("TideQuota.dmg")
        let volume = work.appendingPathComponent("volume")
        let candidate = work.appendingPathComponent("TideQuota.app")
        var mounted = false
        do {
            try data.write(to:image,options:.withoutOverwriting)
            try fm.createDirectory(at:volume,withIntermediateDirectories:false)
            try run("/usr/bin/hdiutil",["attach","-readonly","-nobrowse","-noautoopen","-mountpoint",volume.path,image.path])
            mounted = true
            try run("/usr/bin/ditto",[volume.appendingPathComponent("TideQuota.app").path,candidate.path])
            try run("/usr/bin/hdiutil",["detach",volume.path])
            mounted = false
            try validate(candidate,version:release.version)
            try fm.removeItem(at:image)
            return candidate
        } catch {
            if mounted, (try? run("/usr/bin/hdiutil",["detach",volume.path])) != nil { mounted = false }
            // Never recursively remove a path while it may be a mounted filesystem.
            if !mounted { try? fm.removeItem(at:work) }
            throw error
        }
    }

    // RENAME_SWAP leaves the original in place if the operation fails.
    static func swap(_ a:URL,_ b:URL) throws {
        guard renamex_np(a.path,b.path,UInt32(RENAME_SWAP)) == 0 else { throw UpdateFailure.replace }
    }
}
