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

    private static func run(_ tool: URL, _ args: [String], onTimeout: () -> Void = {}) -> Data? {
        // Two identity checks plus usage fit the 55-second pending indicator.
        QuotaCommand.invoke(tool, args, folder: FileManager.default.homeDirectoryForCurrentUser,
                            timeout: args == statusArgs ? 12 : 29, onTimeout: onTimeout)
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
        var usageTimedOut = false
        return fetch(onIdentity: onIdentity, timedOut: { usageTimedOut }) { args in
            run(tool, args) { if args != statusArgs { usageTimedOut = true } }
        }
    }

    static func fetch(onIdentity: (String?) -> Void, timedOut: () -> Bool = { false },
                      invoke: ([String]) -> Data?) -> Reading {
        func unverified() -> Reading {
            // A failed status command can indicate a network problem. Keep
            // the old balance hidden until both account checks succeed.
            var row = unavailable(L("暂时无法确认账号，将自动重试。仍失败请检查 agy login --status。",
                                    "Retrying account check. If it persists, run agy login --status."))
            row.unverified = true
            return row
        }
        // agy usage does not identify its owner. A concurrent first probe
        // could finish after the usage call and identify a different account.
        let initial = Account(invoke(statusArgs))
        onIdentity(initial?.key)
        guard let initial else { return unverified() }
        var reading: Reading
        if let payload = invoke(["usage", "--json"]) {
            guard let response = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
                  response["status"] as? String == "SUCCESS",
                  (response["command"] as? [String: Any])?["name"] as? String == "usage" else {
                return unavailable(L("请检查 Antigravity 的登录状态和网络。", "Check Antigravity sign-in and connectivity."))
            }
            guard let quota = Gravity.parse(payload, now: Date()) else {
                return unavailable(L("Antigravity 未返回可用的 Gemini 额度。", "Antigravity reported no usable Gemini quota."))
            }
            reading = quota
        } else if timedOut() {
            reading = unavailable(L("Gemini 额度查询超时，请稍后刷新。", "Gemini usage timed out. Refresh later."))
            reading.transient = true
        } else {
            var row = unavailable(L("暂未取得 Gemini 额度，将自动重试。", "Gemini quota unavailable. Retrying automatically."))
            row.unverified = true
            return row
        }
        guard let final = Account(invoke(statusArgs)) else {
            onIdentity(nil)
            return unverified()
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
