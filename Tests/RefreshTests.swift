import Foundation

@main struct RefreshTests {
    static func main() throws {
        let t = Date(timeIntervalSince1970:1800000000)
        var good = Reading(name:"Claude",remaining:33,observed:t,reset:t.addingTimeInterval(4000),
                           period:"7d",note:"",owner:"sample-A")
        var timeout = Reading.unavailable("Claude")
        timeout.transient = true
        timeout.owner = good.owner
        let backup = RefreshPolicy.merge(timeout,previous:good,at:t.addingTimeInterval(30))
        precondition(backup.observed == t && backup.cached == true && backup.percent == 33)
        precondition(RefreshPolicy.merge(timeout,previous:backup,at:t.addingTimeInterval(1800)).percent == nil)
        timeout.owner = "sample-B"
        precondition(RefreshPolicy.merge(timeout,previous:good,at:t).percent == nil)
        timeout.owner = nil
        precondition(RefreshPolicy.merge(timeout,previous:good,at:t).remaining == nil)
        timeout.owner = good.owner
        timeout.needsLogin = true
        precondition(RefreshPolicy.merge(timeout,previous:good,at:t).percent == nil)
        timeout.needsLogin = nil
        timeout.unverified = true
        precondition(RefreshPolicy.merge(timeout,previous:good,at:t).percent == nil)
        timeout.unverified = nil
        timeout.transient = false
        precondition(RefreshPolicy.merge(timeout,previous:good,at:t).cached != true)
        good.windows = [QuotaWindow(title:"5h",remaining:55,reset:t.addingTimeInterval(15),minutes:300),
                        QuotaWindow(title:"7d",remaining:33,reset:good.reset,minutes:10080)]
        let next = t.addingTimeInterval(36)
        let current = good.validated(at:next)
        precondition(current.windows?.count == 1)
        precondition(RefreshPolicy.due(current,last:t,interval:600,now:next,pendingReset:t.addingTimeInterval(15)))
        precondition(!RefreshPolicy.due(current,last:next,interval:600,now:next,pendingReset:t.addingTimeInterval(15)))
        precondition(RefreshPolicy.interval(setting:0,lastUse:t,failures:0,now:next) == 120)
        precondition(RefreshPolicy.interval(setting:0,lastUse:t,failures:0,now:t.addingTimeInterval(5000)) == 600)
        precondition(RefreshPolicy.interval(setting:120,lastUse:t,failures:15,now:next) == 900)
        precondition(RefreshPolicy.interval(setting:600,lastUse:t,failures:1,now:next,recovering:true) == 24)
        precondition(RefreshPolicy.interval(setting:600,lastUse:t,failures:2,now:next,recovering:true) == 120)
        precondition(RefreshPolicy.interval(setting:600,lastUse:t,failures:3,now:next,recovering:true) == 900)
        precondition(RefreshPolicy.interval(setting:600,lastUse:t,failures:1,now:next) == 900)
        precondition(RefreshPolicy.providers([-1,2,2,77,0]) == [2,0])
        precondition(RefreshPolicy.providers([]) == [0,1,2])
        let url = URL(string:"app.tidequota.mac://refresh?provider=1")!
        precondition(RefreshPolicy.destination(url,bundle:"app.tidequota.mac") == 1)
        precondition(RefreshPolicy.destination(url,bundle:"other") == nil)
        precondition(RefreshPolicy.destination(URL(string:"app.tidequota.mac://refresh?provider=-1")!,bundle:"app.tidequota.mac") == nil)
        print("Refresh, ownership, cache, selection and timing checks passed.")
    }
}
