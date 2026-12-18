import Foundation
import Darwin

/// A fresh, read-only Codex session per refresh. Never infer the current
/// account from timestamps in an old conversation or inspect credentials.
enum CodexSource {
    private struct Account: Decodable, Equatable {
        struct Profile: Decodable, Equatable {
            let type: String
            let email, workspaceName: String?
        }
        struct Routing: Decodable, Equatable { let chatgptAccountId: String? }
        let account: Profile?
        let userId: String?
        let workspaceRouting: Routing?
    }

    private struct Usage: Decodable {
        struct Limits: Decodable {
            struct Window: Decodable {
                let usedPercent: Double
                let windowDurationMins: Int?
                let resetsAt: Double?
            }
            let limitId: String?
            let primary, secondary: Window?
        }
        let accountId: String?
        let rateLimitsByLimitId: [String:Limits]?
        let rateLimits: Limits?
    }

    static func fetch(onIdentity: (String?) -> Void = { _ in }) -> Reading {
        let bundles = ["/Applications", "~/Applications"].flatMap { dir in
            ["Codex", "ChatGPT"].flatMap { app in
                let base = "\(dir)/\(app).app/Contents/Resources/"
                return ["codex", "codex-cli/CodexCLI.app/Contents/MacOS/codex",
                        "codex-cli/bin/codex"].map { base + $0 }
            }
        }
        guard let url = Tools.find("codex", extra: bundles) else {
            onIdentity(nil)
            return .missingClient("Codex", L("按需安装 Codex 后登录 ChatGPT。", "Install Codex and sign in with ChatGPT to enable it."))
        }
        return fetch(executable: url, timeout: 22, retryTransport: true, onIdentity: onIdentity)
    }

    private static func empty(_ note: String, accountChanged: Bool? = nil) -> Reading {
        Reading(name: "Codex", remaining: nil, observed: nil, reset: nil, period: "", note: note, accountChanged: accountChanged)
    }

    private static func reading(_ account: Account, _ usage: Usage) -> Reading {
        let workspace = account.workspaceRouting?.chatgptAccountId
        if let workspace, let id = usage.accountId, workspace != id {
            return empty(L("Codex 工作区已变更，请刷新。", "Codex workspace changed. Refresh again."), accountChanged: true)
        }
        let keyed = usage.rateLimitsByLimitId ?? [:]
        let limits = keyed.isEmpty ? usage.rateLimits : keyed["codex"]
        let now = Date()
        var result = empty(L("当前账号暂无可用的 Codex 额度。", "No Codex quota for this account."))
        if let limits, (limits.limitId ?? "codex") == "codex" {
            let windows = [limits.primary, limits.secondary].compactMap { value -> QuotaCommand.Bucket? in
                guard let value, let n = value.windowDurationMins, n > 0 else { return nil }
                let title = n % 1440 == 0 ? L("\(n / 1440) 天", "\(n / 1440)d") :
                    (n % 60 == 0 ? L("\(n / 60) 小时", "\(n / 60)h") : L("\(n) 分钟", "\(n)m"))
                return .init(title: title, left: 100 - value.usedPercent,
                             reset: value.resetsAt.map { Date(timeIntervalSince1970: $0) }, minutes: n)
            }
            if var valid = QuotaCommand.reading("Codex", windows, "", now: now) {
                if windows.count < [limits.primary, limits.secondary].compactMap({ $0 }).count {
                    valid.missingWindow = true
                }
                result = valid
            }
        }
        return identified(result, account, usageID: usage.accountId)
    }

    private static func identified(_ row: Reading, _ account: Account, usageID: String?) -> Reading {
        var result = row
        let workspace = account.workspaceRouting?.chatgptAccountId
        let email = account.account?.email?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !email.isEmpty { result.account = Identity.mask(email) }
        // A workspace can contain several users. Its ID alone cannot own a cache entry.
        let user = account.userId ?? email.lowercased()
        let team = workspace ?? usageID ?? account.account?.workspaceName ?? ""
        guard !user.isEmpty else { return empty(L("无法识别 Codex 账号，请重新登录。", "Sign in to Codex again to verify your account.")) }
        result.owner = Identity.key("codex\u{0}" + user + "\u{0}" + team)
        return result
    }

    static func fetch(executable: URL, timeout: TimeInterval, retryTransport: Bool = false,
                      onIdentity: (String?) -> Void = { _ in }) -> Reading {
        do {
            let row = try query(executable: executable, timeout: timeout, onIdentity: onIdentity)
            if retryTransport && row.transient == true {
                Thread.sleep(forTimeInterval: 0.4)
                return fetch(executable: executable, timeout: timeout, onIdentity: onIdentity)
            }
            return row
        } catch {
            // The old process and pipes have closed. Retry one read-only session
            // after a transport failure, never a sign-out, switch or parsing error.
            if retryTransport && error is Failure {
                Thread.sleep(forTimeInterval: 0.4)
                return fetch(executable: executable, timeout: timeout, onIdentity: onIdentity)
            }
            if case Failure.timeout = error {
                var row = empty(L("Codex 查询超时，将自动重试。", "Codex timed out. Retrying automatically."))
                row.unverified = true
                return row
            }
            return empty(L("请检查 Codex 登录和网络后重试。", "Check Codex sign-in and connectivity, then retry."))
        }
    }

    private static func query(executable: URL, timeout: TimeInterval, onIdentity: (String?) -> Void) throws -> Reading {
        var probed = false
        defer { if !probed { onIdentity(nil) } }
        let process = Process(), input = Pipe(), output = Pipe()
        let done = DispatchSemaphore(value: 0)
        process.executableURL = executable
        process.arguments = ["app-server", "--listen", "stdio://"]
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        process.environment = Tools.environment(executable)
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in done.signal() }
        var deadline = ProcessInfo.processInfo.systemUptime + timeout
        do { try process.run() } catch { return empty(L("无法启动 Codex，请检查安装。", "Codex failed to start. Check the installation.")) }
        let writer = input.fileHandleForWriting
        let pid = process.processIdentifier
        let ownGroup = getpgid(pid) == pid
        defer {
            try? writer.close()
            try? output.fileHandleForReading.close()
            // An npm launcher may own the RPC process. Only signal a process
            // group when this invocation is its leader, never the app's group.
            if done.wait(timeout: .now() + 0.12) == .timedOut && process.isRunning {
                kill(ownGroup ? -pid : pid, SIGTERM)
                if done.wait(timeout: .now() + 0.12) == .timedOut && process.isRunning {
                    kill(ownGroup ? -pid : pid, SIGKILL)
                }
            }
        }

        struct Reply<T: Decodable>: Decodable { let result: T? }
        struct Header: Decodable { let id: Int? }
        let decoder = JSONDecoder()
        var pending = Data()
        var bytes = [UInt8](repeating: 0, count: 8192)
        var fd = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
        func nextReply() throws -> (Int, Data) {
            var inspected = 0
            while true {
                let left = deadline - ProcessInfo.processInfo.systemUptime
                guard left > 0 else { throw Failure.timeout }
                if let end = pending.dropFirst(inspected).firstIndex(of: 10) {
                    let data = pending.prefix(upTo: end)
                    guard data.count < 1_048_576 else { throw Failure.broken }
                    pending.removeSubrange(...end)
                    inspected = 0
                    // Notifications (including account/updated) are not RPC results.
                    if let id = (try? decoder.decode(Header.self, from: data))?.id { return (id, data) }
                    continue
                }
                inspected = pending.count
                guard inspected < 1_048_576 else { throw Failure.broken }
                let events = poll(&fd, 1, Int32(ceil(left * 1000)))
                if events == 0 { throw Failure.timeout }
                if events < 0 && errno == EINTR { continue }
                guard events > 0 else { throw Failure.broken }
                let count = Darwin.read(fd.fd, &bytes, bytes.count)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { throw Failure.broken }
                pending.append(contentsOf: bytes.prefix(count))
            }
        }
        func send(_ request: String) throws {
            try writer.write(contentsOf: Data((request + "\n").utf8))
        }
        guard fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else { throw Failure.broken }
        try send(#"{"id":0,"method":"initialize","params":{"clientInfo":{"name":"tide_quota","title":"TideQuota","version":"2.0"}}}"#)
        let (id, initialized) = try nextReply()
        guard id == 0, try decoder.decode(Reply<Header>.self, from: initialized).result != nil else { throw Failure.broken }
        try send(#"{"method":"initialized","params":{}}"#)
        // Run the two potentially network-bound RPCs concurrently.
        try send(#"{"id":1,"method":"account/read","params":{"refreshToken":false}}"#)
        try send(#"{"id":2,"method":"account/rateLimits/read"}"#)
        var identity: Account?
        var limits: Usage?
        var failure: Reading?
        while identity == nil || (limits == nil && failure == nil) {
            let id: Int, data: Data
            do {
                (id, data) = try nextReply()
            } catch Failure.timeout where identity != nil && pending.isEmpty {
                // Limits stalled. Only allow a short, read-only identity
                // confirmation. A late or partial limits reply fails closed.
                failure = empty(L("Codex 查询超时，请稍后刷新。", "Codex timed out. Refresh later."))
                deadline = ProcessInfo.processInfo.systemUptime + min(1.5, timeout)
                break
            }
            if id == 1 {
                guard let current = try decoder.decode(Reply<Account>.self, from: data).result else {
                    throw Failure.broken
                }
                guard let profile = current.account else { return empty(L("请先登录 Codex。", "Sign in to Codex.")) }
                guard profile.type == "chatgpt" else { return empty(L("请用 ChatGPT 账号登录 Codex。", "Sign in to Codex with ChatGPT.")) }
                identity = current
                probed = true
                if let team = current.workspaceRouting?.chatgptAccountId ?? limits?.accountId, !team.isEmpty,
                   limits?.accountId == nil || limits?.accountId == team {
                    onIdentity(identified(empty(""), current, usageID: team).owner)
                } else {
                    onIdentity(nil)
                }
            } else if id == 2 {
                limits = try decoder.decode(Reply<Usage>.self, from: data).result
                if limits == nil {
                    // Only classify explicit transport failures. Unknown RPC,
                    // authentication and subscription errors must clear data.
                    guard let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let error = reply["error"] as? [String: Any],
                          let code = error["code"] as? Int, (-32099 ... -32000).contains(code) || code == -32603,
                          let message = error["message"] as? String,
                          ["request timed out", "connection timed out", "network is unreachable", "operation timed out",
                           "failed to fetch codex rate limits: error sending request for url (https://chatgpt.com/backend-api/wham/usage)"]
                            .contains(message.lowercased()), error["data"] == nil else {
                        return empty(L("未能查询 Codex 额度，请检查登录和网络。", "Check your Codex sign-in and connection."))
                    }
                    failure = empty(L("Codex 暂时连不上，将自动重试。", "Codex is offline. Retrying automatically."))
                }
            }
        }
        try send(#"{"id":3,"method":"account/read","params":{"refreshToken":false}}"#)
        let (last, confirmation) = try nextReply()
        guard last == 3, let identity,
              try decoder.decode(Reply<Account>.self, from: confirmation).result == identity
        else {
            onIdentity(nil)
            return empty(L("Codex 账号已变更，请刷新。", "Codex account changed. Refresh again."), accountChanged: true)
        }
        if var failure {
            // A display name alone is insufficient to disambiguate workspaces.
            guard let team = identity.workspaceRouting?.chatgptAccountId, !team.isEmpty else {
                failure.unverified = true
                return failure
            }
            failure.transient = true
            return identified(failure, identity, usageID: nil)
        }
        guard let limits else { throw Failure.broken }
        return reading(identity, limits)
    }

    private enum Failure: Error { case timeout, broken }
}
