// 一覧の取り直しが、止まったまま残らないことの証明（仕様 14.4）。起こりうる場合をすべて数え上げる
import Foundation
import Testing
@testable import Komado

struct RenewalTests {
    /// 次に起こりうることの全部：始める、いまの番号の合図、遅れて届いた古い番号の合図
    private func next(_ now: Renewal) -> [(old: Bool, event: Renewal.Event?, after: Renewal, moved: Bool)] {
        var all: [(Bool, Renewal.Event?, Renewal, Bool)] = []
        var begun = now
        let ok = begun.begin()
        all.append((false, nil, begun, ok))
        for event in Renewal.Event.allCases {
            for stamp in 0...now.stamp {
                var after = now
                let moved = after.on(event, stamp)
                all.append((stamp < now.stamp, event, after, moved))
            }
        }
        return all
    }

    /// 動きは段階と「番号が同じか」だけで決まる。だから、4 つの段階に古い番号と今の番号を当てれば、無限に続く場合も含めて全部になる
    private func reachable() -> [Renewal] {
        var seen: [Renewal] = [Renewal()], i = 0
        while i < seen.count {
            for step in next(seen[i]) where step.after.stamp <= 8 && !seen.contains(step.after) { seen.append(step.after) }
            i += 1
        }
        return seen
    }

    @Test func everyStepIsReached() { #expect(Set(reachable().map(\.step)) == Set(Renewal.Step.allCases)) }

    /// I1：同時に 1 つしか走らない
    @Test func onlyOneRunsAtATime() {
        for now in reachable() { #expect(next(now)[0].moved == (now.step == .idle)) }
    }

    /// I2：待っていないなら必ず期限があり、期限が来るたびに終わりへ近づく。ほかに何も起きなくても 25 秒で終わる
    @Test func coverAlwaysComesOff() {
        for start in reachable() {
            var now = start, covered = 0.0, count = 0
            while now.step != .idle, count < 9 {
                if now.step != .snapping { covered += now.limit ?? .infinity }
                #expect(now.limit != nil)
                let moved = now.on(.expired, now.stamp)
                #expect(moved)
                count += 1
            }
            #expect(now.step == .idle && count <= 2 && covered <= 25)
        }
    }

    /// I3：遅れて届いた合図は、何も変えない。進めば番号は必ず増える
    @Test func lateSignalsChangeNothing() {
        for now in reachable() {
            for step in next(now) {
                if step.old { #expect(!step.moved) }
                #expect(step.moved ? step.after.stamp == now.stamp + 1 : step.after == now)
            }
        }
    }

    /// I4：丸ごとの読み直しは、1 回の取り直しで 1 回まで。読み直しからは、終わることしかない
    @Test func reloadsAtMostOnce() {
        for now in reachable() where now.step == .reloading {
            for step in next(now) where step.moved { #expect(step.after.step == .idle) }
        }
    }

    /// 通り道の途中で読み直しても、何もない画面に取り残されない
    @Test func reloadOnTheWayReturnsToTheStart() {
        let start = URL(string: "https://x.com/search?q=a")!
        for stop in Renewal.stops {
            #expect(Renewal.wayBack(from: URL(string: "https://x.com" + stop), to: start) == start)
            #expect(webFile("main", "js").contains("'\(stop)'"))
        }
        #expect(Renewal.wayBack(from: URL(string: "https://x.com/home"), to: start) == nil)
        #expect(Renewal.wayBack(from: URL(string: "https://x.com/settings/about"), to: nil) == nil)
    }

    /// I5：全部の列の合計が、15 分で 250 回を超えない。1 つの列の回数は、端の分を足した多めの数
    @Test func allColumnsStayUnderHalfTheLimit() {
        for columns in Settings.columnRange {
            for chosen in stride(from: Settings.refreshRange.lowerBound, through: Settings.refreshRange.upperBound, by: 5) {
                let pace = Renewal.pace(chosen, columns: columns)
                #expect(pace >= chosen)
                // ページは 0.5 秒早くてもよいことにしている
                #expect(columns * (Int(900 / (pace - 0.5)) + 1) <= 250)
            }
        }
        #expect(Renewal.pace(30, columns: 5) == 30)
    }
}
