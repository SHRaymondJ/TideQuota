import Foundation

@main
struct Verify {
    static func main() {
        if CommandLine.arguments.contains("--live") {
            let started = ProcessInfo.processInfo.systemUptime
            let result = GravitySource.fetch { owner in
                let elapsed = ProcessInfo.processInfo.systemUptime - started
                print(String(format: "身份等待时间 %.2fs",elapsed),owner != nil)
            }
            print(String(format: "总耗时 %.2fs", ProcessInfo.processInfo.systemUptime-started),
                  "有额度",result.percent != nil,"已脱敏",result.account?.contains("•••") == true,
                  "摘要长度",result.owner?.count ?? 0)
            return
        }

        let usage = Data(#"{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"window":"weekly","remaining_fraction":0.6,"reset_time":"2040-02-03T00:00:00Z"},{"window":"5h","remaining_fraction":0.38,"reset_time":"2040-02-02T00:00:00Z"}]}]}}}"#.utf8)
        let firstAddress = "alpha+demo@example.invalid"
        let a = Data("Signed in as \(firstAddress) (Google OAuth).\n".utf8)
        let b = Data("Signed in as bravo@example.invalid (Google OAuth).\n".utf8)
        let err = Data("Error: contact support@example.invalid".utf8)
        func run(_ statuses: [Data?], _ payload: Data?) -> (Reading, [String?]) {
            var queue = statuses
            var callbacks = [String?]()
            let result = GravitySource.fetch(onIdentity:{ callbacks.append($0) }) { args in
                if args == ["login","--status"] { return queue.removeFirst() }
                precondition(args == ["usage","--json"])
                return payload
            }
            precondition(queue.isEmpty)
            return (result, callbacks)
        }
        let (ok,owners) = run([a,a],usage)
        precondition(ok.percent == 38 && ok.period == L("5 小时","5h"))
        precondition(ok.owner != nil && owners == [ok.owner])
        precondition(ok.account?.contains("•••") == true)
        precondition(!String(decoding: try! JSONEncoder().encode(ok),as:UTF8.self).contains(firstAddress))
        let (switching, updates) = run([a,b],usage)
        precondition(switching.percent == nil && switching.owner != ok.owner && updates == [ok.owner,switching.owner])
        let (next,_) = run([b,b],usage)
        precondition(next.percent == 38 && next.owner == switching.owner)
        for bad in [err,Data(),nil] as [Data?] {
            let (missing,updates) = run([bad],usage)
            precondition(missing.owner == nil && missing.percent == nil && updates == [nil])
            precondition(missing.unverified == true && missing.transient != true && missing.cached != true)
            let (failed,events) = run([a,bad],usage)
            precondition(failed.owner == nil && failed.percent == nil && events == [ok.owner,nil])
            precondition(failed.unverified == true && failed.transient != true && failed.cached != true)
            let (invalid,_) = run([a],bad)
            precondition(invalid.percent == nil)
        }
        let rejected = Data(String(decoding:usage,as:UTF8.self).replacingOccurrences(of:"SUCCESS",with:"ERROR").utf8)
        precondition(run([a],rejected).0.percent == nil)
        print("Antigravity identity and quota checks passed")
    }
}
