import Foundation
import Darwin

@main
enum Test {
    static func main() {
        if CommandLine.arguments.contains("app-server") {
            fakeServer(ProcessInfo.processInfo.environment["TIDE_CASE"]!)
            return
        }
        if CommandLine.arguments.contains("--live") {
            let start = Date()
            let r = CodexSource.fetch()
            print("Codex",Int(Date().timeIntervalSince(start) * 1000),"ms", "masked",r.account?.contains("•") == true,"quota",r.percent != nil)
            return
        }
        let tool = URL(fileURLWithPath:CommandLine.arguments[0])
        for mode in ["ok","retryOnce","offline","offlineSwitch","offlineRetry","authError","secondary","expired","over","flat","switch","mismatch","wrongBucket","timeout","exitEarly","exitInit","signedOut","apiKey","malformed","unknown","noUser","overflow"] {
            setenv("TIDE_CASE",mode,1)
            let start=Date()
            let r=CodexSource.fetch(executable:tool,timeout:0.7,retryTransport:mode=="retryOnce" || mode=="offlineRetry")
            let elapsed=Date().timeIntervalSince(start)
            print("Codex",mode,Int(elapsed * 1000),"ms")
            precondition(elapsed < 3, "Codex stalled: \(mode)")
            switch mode {
            case "ok","flat","retryOnce","offlineRetry":
                precondition(r.percent == 27 && r.period == L("7 天","7d") && r.owner != nil)
                precondition(r.account == Identity.mask("fixture@example.invalid"))
            case "secondary": precondition(r.percent == 50 && r.period == L("5 小时","5h"))
            case "offline": precondition(r.transient == true && r.owner != nil && r.percent == nil)
            case "offlineSwitch": precondition(r.owner == nil && r.accountChanged == true && r.percent == nil)
            case "authError": precondition(r.transient != true && r.owner == nil && r.percent == nil)
            case "timeout": precondition(r.percent == nil && r.note.contains(L("超时","timed out")))
            default: precondition(r.percent == nil)
            }
            let data = String(data:try! JSONEncoder().encode(r),encoding:.utf8)!
            precondition(!data.contains("fixture@example.invalid") && !data.contains("fakeID"))
        }
        print("all simulated cases passed")
    }

    static func fakeServer(_ mode:String) {
        if mode=="timeout" { signal(SIGTERM,SIG_IGN);sleep(12);return }
        if mode=="exitEarly" {return}
        if mode=="retryOnce" {
            let marker = URL(fileURLWithPath:CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("retry")
            if !FileManager.default.fileExists(atPath:marker.path) {
                try! Data().write(to:marker)
                return
            }
        }
        func emit(_ obj: [String:Any]) {
            let data = try! JSONSerialization.data(withJSONObject:obj)
            FileHandle.standardOutput.write(data.prefix(3))
            FileHandle.standardOutput.write(data.dropFirst(3))
            FileHandle.standardOutput.write(Data([10]))
        }
        while let line=readLine(),let rpc=try? JSONSerialization.jsonObject(with:Data(line.utf8)) as? [String:Any] {
            guard let id=rpc["id"] as? Int else {continue}
            if id==0 {
                emit(["id":0,"result":["userAgent":"test"]])
                if mode=="exitInit" { return }
            }
            if id==1 || id==3 {
                guard (rpc["params"] as? [String:Bool])?["refreshToken"] == false else {return}
                if id==1 {continue}
            }
            if id==2 {
                if mode=="overflow" {
                    FileHandle.standardOutput.write(Data(repeating:65,count:1_100_000))
                    return
                }
                if mode=="malformed" { emit(["id":2,"result":false]);return }
                let resets = Date().timeIntervalSince1970 + (mode=="expired" ? -30 : 300)
                let windows: [String:Any] = [
                    "limitId":mode=="wrongBucket" ? "other" : "codex",
                    "primary":["usedPercent":mode=="over" ? 110 : 50,"windowDurationMins":300,"resetsAt":resets],
                    "secondary":["usedPercent":mode=="over" ? -10 : 73,"windowDurationMins":10080,"resetsAt":mode=="secondary" ? Double(0) : resets]
                ]
                var result:[String:Any]=["accountId":mode=="mismatch" ? "fakeID2" : "fakeID","rateLimits":windows]
                if mode != "flat" {result["rateLimitsByLimitId"]=[mode=="wrongBucket" ? "other" : "codex":windows]}
                emit(["method":"account/updated","params":["status":"fake"]])
                let marker = URL(fileURLWithPath:CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("network-retry")
                if mode=="offline" || mode=="offlineSwitch" || mode=="authError" || (mode=="offlineRetry" && !FileManager.default.fileExists(atPath:marker.path)) {
                    if mode=="offlineRetry" { try! Data().write(to:marker) }
                    let message = mode=="authError" ? "failed to fetch codex rate limits: 401 unauthorized" : "failed to fetch codex rate limits: error sending request for url (https://chatgpt.com/backend-api/wham/usage)"
                    emit(["id":2,"error":["code":-32603,"message":message]])
                } else {
                    emit(["id":2,"result":result])
                }
            }
            if id==2 || id==3 {
                var details: [String:Any]=["account":["type":mode=="apiKey" ? "apiKey":"chatgpt","email":"fixture@example.invalid"],"userId": (mode=="switch" || mode=="offlineSwitch") && id==3 ? "fakeID2":"fakeID", "workspaceRouting":["chatgptAccountId":"fakeID"]]
                if mode=="signedOut" { details["account"]=NSNull() }
                if mode=="noUser" {details["account"]=["type":"chatgpt"];details["userId"]=NSNull()}
                if mode=="unknown" {details["account"]=["type":"other"]}
                emit(["id":id==2 ? 1 : 3,"result":details])
            }
        }
    }
}
