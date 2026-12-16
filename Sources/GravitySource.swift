import Foundation

enum GravitySource {
    private static let name = "Antigravity"
    private static let statusArgs = ["login", "--status"]

    private struct Account {
        let key: String
        let label: String

        init?(_ status: Data?) {
            // The CLI prints "Signed in as … (Google OAuth)." Never infer the
            // account from the separate Gemini CLI, a profile path or an error.
            guard let status, status.count <= 4096,
                  let line = String(data: status, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  line.range(of: #"^Signed in as [^@\s<>]+@[^@\s<>]+\.[^@\s<>.]+(?: \([^\r\n@]+\)\.?)?$"#,
                             options: .regularExpression) != nil else { return nil }
            let address = String(line.dropFirst("Signed in as ".count).prefix { !$0.isWhitespace }).lowercased()
            key = Identity.key("agy:" + address)
            label = Identity.mask(address)
        }
    }

    private static func run(_ tool: URL, _ args: [String]) -> Data? {
        QuotaCommand.invoke(tool, args, folder: FileManager.default.homeDirectoryForCurrentUser,
                            timeout: args == statusArgs ? 12 : 32)
    }

    static func currentKey() -> String? {
        guard let tool = Tools.find("agy") else { return nil }
        return Account(run(tool, statusArgs))?.key
    }

    private static func unavailable(_ note: String, _ account: Account? = nil, accountChanged: Bool? = nil) -> Reading {
        Reading(name: name, remaining: nil, observed: nil, reset: nil, period: "", note: note,
                account: account?.label, owner: account?.key, accountChanged: accountChanged)
    }

    static func fetch() -> Reading { fetch { _ in } }

    static func fetch(onIdentity: @escaping (String?) -> Void) -> Reading {
        guard let tool = Tools.find("agy") else {
            onIdentity(nil)
            return .missingClient(name, L("按需安装 Antigravity CLI（agy）并登录。", "Install Antigravity CLI (agy) and sign in to enable it."))
        }
        return fetch(onIdentity: onIdentity, invoke: { run(tool, $0) })
    }

    static func fetch(onIdentity: @escaping (String?) -> Void,
                      invoke: @escaping ([String]) -> Data?) -> Reading {
        // agy usage does not identify its owner. Probe independently while the
        // quota command is in flight, and check again before publishing data.
        let first = DispatchQueue(label: "TideQuota.agy.status")
        var initial: Account?
        let check = DispatchWorkItem {
            initial = Account(invoke(statusArgs))
            onIdentity(initial?.key)
        }
        first.async(execute: check)
        let payload = invoke(["usage", "--json"])
        check.wait()
        guard let initial else {
            return unavailable(L("无法确认账号，请用 agy login --status 检查登录状态。", "Run agy login --status to verify your account."))
        }
        guard let payload, let response = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
              response["status"] as? String == "SUCCESS",
              (response["command"] as? [String: Any])?["name"] as? String == "usage",
              var reading = Gravity.parse(payload, now: Date()) else {
            return unavailable(L("暂未取得 Gemini 额度，请稍后刷新。", "Gemini quota unavailable. Refresh later."), initial)
        }
        guard let final = Account(invoke(statusArgs)) else {
            onIdentity(nil)
            return unavailable(L("未能复核当前账号，请重新刷新。", "Could not verify the account. Refresh again."))
        }
        guard final.key == initial.key else {
            onIdentity(final.key)
            return unavailable(L("检测到账号切换，请刷新新账号的额度。", "Account changed. Refresh for the new account."), final, accountChanged: true)
        }
        reading.account = final.label
        reading.owner = final.key
        return reading
    }
}
