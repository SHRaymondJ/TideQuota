import Foundation
import CryptoKit

enum Identity {
    static func mask(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        let parts = s.split(separator:"@", omittingEmptySubsequences:false)
        guard let first = parts.first, !first.isEmpty else { return L("未识别账号","Unknown account") }
        let prefix = String(first.prefix(first.count > 4 ? 2 : 1))
        if parts.count == 2, let d = parts.last?.first {
            let suffix = parts[1].contains(".") ? "." + (parts[1].split(separator:".").last.map { String($0.prefix(6)) } ?? "") : ""
            return "\(prefix)•••@\(d)•••\(suffix)"
        }
        return "\(prefix)•••" + (first.count > 5 ? String(first.suffix(2)) : "")
    }

    static func key(_ raw:String) -> String {
        SHA256.hash(data:Data(raw.utf8)).prefix(12).map { String(format:"%02x",$0) }.joined()
    }
}

enum Tools {
    static func find(_ name:String, extra:[String] = []) -> URL? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let folders = ["/opt/homebrew/bin","/usr/local/bin","~/.local/bin","~/.npm-global/bin",
                       "~/.gemini/bin","~/.volta/bin","~/.bun/bin","~/.local/share/pnpm","~/bin"]
        var candidates = folders.map { $0 + "/" + name } + extra
        for sub in [".nvm/versions/node",".local/share/fnm/node-versions"] {
            let root = home + "/" + sub
            if let dirs = try? fm.contentsOfDirectory(atPath:root) {
                for dir in dirs.filter({$0.hasPrefix("v")}).sorted(by:{$0.localizedStandardCompare($1) == .orderedDescending}) {
                    candidates.append(root+"/"+dir+(sub.hasPrefix(".nvm") ? "/bin/" : "/installation/bin/")+name)
                }
            }
        }
        for path in candidates {
            let full = path.hasPrefix("~/") ? home + String(path.dropFirst()) : path
            var isDir: ObjCBool = false
            if full.hasPrefix("/"), fm.fileExists(atPath:full,isDirectory:&isDir), !isDir.boolValue, fm.isExecutableFile(atPath:full) {
                return URL(fileURLWithPath:full)
            }
        }
        return nil
    }

    static func environment(_ tool:URL) -> [String:String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = [tool.deletingLastPathComponent().path,find("node")?.deletingLastPathComponent().path, "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"].compactMap{$0}.joined(separator:":")
        // Never forward the launcher's project directory to a provider.
        for variable in ["PWD", "OLDPWD", "INIT_CWD"] { env.removeValue(forKey: variable) }
        env["LANG"] = "en_US.UTF-8"
        env["NO_COLOR"] = "1"
        return env
    }
}
