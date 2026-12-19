import CryptoKit
import Foundation

@main
enum Test {
    static let image = "TideQuota-2.10.0-macOS.dmg"
    static let prefix = "https://github.com/SHRaymondJ/TideQuota/releases/download/v2.10.0/"
    static let fm = FileManager.default

    static func asset(_ name: String, size: Int, digest: String? = nil, url: String? = nil) -> TideRelease.Asset {
        TideRelease.Asset(name: name, size: size, browser_download_url: URL(string: url ?? prefix + name)!, digest: digest)
    }

    static func release(_ tag: String = "v2.10.0", prerelease: Bool = false,
                        draft: Bool = false, assets: [TideRelease.Asset] = []) -> TideRelease {
        TideRelease(tag_name: tag, prerelease: prerelease, draft: draft, assets: assets)
    }

    static func check(_ condition: Bool, line: UInt = #line) {
        precondition(condition, "Update check failed on line \(line)")
    }

    static func rejects<T>(_ expected: UpdateFailure, _ action: @autoclosure () throws -> T,
                           line: UInt = #line) {
        do {
            _ = try action()
            preconditionFailure("Expected rejection on line \(line)")
        } catch {
            check(error as? UpdateFailure == expected, line: line)
        }
    }

    static func transferTimeouts() {
        let dmg = URL(string:prefix + image)!
        let signature = dmg.appendingPathExtension("sig")
        for url in [TideRelease.endpoint, signature, dmg] {
            let config = TideRelease.configuration(for:url)
            check(config.timeoutIntervalForRequest == 25)
            check(config.timeoutIntervalForResource == (url == dmg ? 600 : 120))
            check(config.httpCookieStorage == nil && !config.httpShouldSetCookies)
            check(config.urlCredentialStorage == nil)
        }
    }

    static func metadata() throws {
        check(try release().newer(than: "2.9.99"))
        check(try release("v3.0.0").newer(than: "2.99.99"))
        check(try release("v2.10.1").newer(than: "2.10.0"))
        check(try !release().newer(than: "2.10.0"))
        check(try !release().newer(than: "2.11.0"))
        rejects(.metadata, try release(prerelease: true).newer(than: "2.0.0"))
        rejects(.metadata, try release(draft: true).newer(than: "2.0.0"))
        rejects(.metadata, try release().newer(than: "v1.0.0"))
        for tag in ["", "2.10.0", "v2", "v2..0", "v2.1.3.4", "v2.010.0", "v2.+1.0", "v2.1.-2",
                    "v2.1.0-beta", "v2.1.0/../a", "v1000000.1.0", "v999999999999999999999.0.1"] {
            rejects(.metadata, try release(tag).newer(than: "1.0.0"))
        }

        let sig = image + ".sig"
        let assets = [asset(image, size: 100_000_000), asset(sig, size: 64)]
        let json = try JSONEncoder().encode(release(assets: assets))
        let decoded = try JSONDecoder().decode(TideRelease.self, from: json)
        check(try decoded.asset(image) == assets[0])
        check(try decoded.asset(sig) == assets[1])
        rejects(.metadata, try release().asset(image))
        rejects(.metadata, try decoded.asset(image + ".zip"))
        for size in [-1, 0, 100_000_001] {
            rejects(.metadata, try release(assets: [asset(image, size: size)]).asset(image))
        }
        for size in [0, 63, 65] {
            rejects(.metadata, try release(assets: [asset(sig, size: size)]).asset(sig))
        }
        for url in ["https://example.invalid/" + image, "file:///tmp/" + image,
                    prefix.replacingOccurrences(of: "https:", with: "http:") + image,
                    prefix.replacingOccurrences(of: "v2.10.0", with: "v1.0.0") + image,
                    prefix + image + "?other=1", prefix + image + ".zip"] {
            rejects(.metadata, try release(assets: [asset(image, size: 10, url: url)]).asset(image))
        }
    }

    static func signatures() throws {
        let data = Data("offline mock image".utf8)
        let digest = "sha256:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let signer = Curve25519.Signing.PrivateKey()
        let key = signer.publicKey.rawRepresentation.base64EncodedString()
        let signature = try signer.signature(for: data)
        let candidate = release(assets: [asset(image, size: data.count, digest: digest)])
        try candidate.verify(data, signature: signature, key: key)
        // A provider digest is optional. A valid detached signature is always required.
        try release(assets: [asset(image, size: data.count)]).verify(data, signature: signature, key: key)
        let wrongKey = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        rejects(.verification, try candidate.verify(data, signature: signature, key: wrongKey))
        rejects(.verification, try candidate.verify(data, signature: signature, key: "invalid"))
        rejects(.verification, try candidate.verify(data, signature: signature.dropLast(), key: key))
        var broken = signature
        broken[0] ^= 1
        rejects(.verification, try candidate.verify(data, signature: broken, key: key))
        var modified = data
        modified[0] ^= 1
        rejects(.verification, try candidate.verify(modified, signature: signature, key: key))
        let wrongSize = release(assets: [asset(image, size: data.count + 1)])
        rejects(.verification, try wrongSize.verify(data, signature: signature, key: key))
        let wrongDigest = release(assets: [asset(image, size: data.count, digest: "sha256:" + String(repeating: "0", count: 64))])
        rejects(.verification, try wrongDigest.verify(data, signature: signature, key: key))
    }

    static func exchange() throws {
        let root = fm.temporaryDirectory.appendingPathComponent("UpdateTests-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: root) }
        let current = root.appendingPathComponent("TideQuota.app")
        let staged = root.appendingPathComponent("stage/TideQuota.app")
        func marker(_ app: URL) -> URL { app.appendingPathComponent("marker") }
        let old = Data("old".utf8), new = Data("new".utf8)
        try fm.createDirectory(at: current, withIntermediateDirectories: false)
        try old.write(to: marker(current))
        check(!UpdateInstaller.supported(current))
        rejects(.replace, try UpdateInstaller.swap(current, staged))
        check(try Data(contentsOf: marker(current)) == old)
        try fm.createDirectory(at: staged, withIntermediateDirectories: true)
        try new.write(to: marker(staged))
        try UpdateInstaller.swap(current, staged)
        check(try Data(contentsOf: marker(current)) == new)
        check(try Data(contentsOf: marker(staged)) == old)
        try UpdateInstaller.swap(current, staged) // simulate a failed launch
        check(try Data(contentsOf: marker(current)) == old)
        check(try Data(contentsOf: marker(staged)) == new)
    }

    static func widgetHandoff() throws {
        // proc_pidpath returns the physical path, including /private on macOS.
        guard let physical = realpath(fm.temporaryDirectory.path, nil) else { throw UpdateFailure.location }
        defer { free(physical) }
        let temp = URL(fileURLWithPath: String(cString: physical))
        let root = temp.appendingPathComponent(UUID().uuidString)
        let app = root.appendingPathComponent("TideQuota.app")
        let trash = root.appendingPathComponent(".Trash")
        let stage = ".TideQuota-" + UUID().uuidString
        let old = root.appendingPathComponent(stage + "/TideQuota.app")
        let executable = root.path + UpdateInstaller.widgetSuffix
        func matches(_ path: String) -> Bool {
            UpdateInstaller.isRetiredWidget(path, beside: app, trash: trash)
        }
        check(!matches(executable))
        check(!matches(root.path + "/.TideQuota-fake" + UpdateInstaller.widgetSuffix))
        check(!matches(root.path + "/other/" + stage + UpdateInstaller.widgetSuffix))
        check(!matches(trash.path + "/" + stage + UpdateInstaller.widgetSuffix + "-other"))
        check(matches(root.path + "/" + stage + UpdateInstaller.widgetSuffix))
        check(matches(trash.path + "/" + stage + UpdateInstaller.widgetSuffix))

        // Use a disposable copy of this test runner, never an installed extension.
        let child = Process()
        defer {
            if child.isRunning { child.terminate(); child.waitUntilExit() }
            try? fm.removeItem(at: root)
        }
        let binary = URL(fileURLWithPath: executable)
        try fm.createDirectory(at: binary.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: URL(fileURLWithPath: CommandLine.arguments[0]), to: binary)
        try fm.createDirectory(at: old, withIntermediateDirectories: true)
        child.executableURL = binary
        child.arguments = ["--widget-fixture"]
        try child.run()
        func retire() -> Int { UpdateInstaller.retirePreviousWidgets(beside: app, trash: trash) }
        check(retire() == 0 && child.isRunning)
        try UpdateInstaller.swap(app, old)
        try UpdateInstaller.swap(app, old) // failed launch: the original must keep running
        check(retire() == 0 && child.isRunning)
        try UpdateInstaller.swap(app, old)
        try fm.createDirectory(at: trash, withIntermediateDirectories: true)
        try fm.moveItem(at: old.deletingLastPathComponent(), to: trash.appendingPathComponent(stage))
        check(retire() == 1)
        child.waitUntilExit()
        check(child.terminationReason == .uncaughtSignal && child.terminationStatus == SIGTERM)
        check(retire() == 0)
    }

    static func locations() throws {
        // Only the test runner's disposable home qualifies. Never create a real Applications directory.
        guard let tmp = ProcessInfo.processInfo.environment["TMPDIR"] else { return }
        let root = URL(fileURLWithPath: tmp, isDirectory: true).resolvingSymlinksInPath()
        let home = root.appendingPathComponent("home", isDirectory: true)
        guard root.lastPathComponent.hasPrefix("TideQuota-tests."),
              let fixed = ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"],
              URL(fileURLWithPath: fixed).resolvingSymlinksInPath().path == home.path,
              fm.homeDirectoryForCurrentUser.path == home.path else {
            print("Skipping home fixture outside isolated Tests/run.sh")
            return
        }
        let apps = home.appendingPathComponent("Applications", isDirectory: true)
        try fm.createDirectory(at: apps, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: apps) }
        let renamed = apps.appendingPathComponent("Renamed.app")
        let target = apps.appendingPathComponent("TideQuota.app")
        try fm.createDirectory(at: renamed, withIntermediateDirectories: false)
        check(!UpdateInstaller.supported(renamed))
        try fm.createSymbolicLink(at: target, withDestinationURL: renamed)
        check(!UpdateInstaller.supported(target))
        try fm.removeItem(at: target)
        try fm.createDirectory(at: target, withIntermediateDirectories: false)
        check(UpdateInstaller.supported(target))
    }

    static func main() throws {
        if CommandLine.arguments.contains("--widget-fixture") {
            Thread.sleep(forTimeInterval: 10)
            return
        }
        transferTimeouts()
        try metadata()
        try signatures()
        try exchange()
        try widgetHandoff()
        try locations()
        print("Update offline checks passed.")
    }
}
