// 一覧の取り直しの進み方（仕様 6.4・14.4）。画面にも時計にも触らないので、全部の場合を数え上げて確かめられる
import Foundation

struct Renewal: Equatable {
    /// 待っている / 画面の写しを撮っている / X に行って戻らせている / 丸ごと読み直している
    enum Step: CaseIterable { case idle, snapping, turning, reloading }
    /// 写しを重ねた / 一覧が出た / 出なかった / 期限が来た / 利用者の移動や異常で打ち切り
    enum Event: CaseIterable { case covered, done, failed, expired, stopped }

    private(set) var step = Step.idle
    /// 進むたびに増える番号。合図は、自分が始まったときの番号を添える。古い番号の合図は、遅れて届いたものなので捨てる
    private(set) var stamp = 0

    /// どの段階も、ここで決めた秒数で必ず終わる。ページの側は、待ちの合計がこれより短い
    var limit: Double? {
        switch step {
        case .idle: nil
        case .snapping: 3
        case .turning: 15
        case .reloading: 10
        }
    }

    mutating func begin() -> Bool {
        guard step == .idle else { return false }
        move(to: .snapping)
        return true
    }

    mutating func on(_ event: Event, _ stamp: Int) -> Bool {
        guard stamp == self.stamp else { return false }
        switch (step, event) {
        case (.idle, _), (.turning, .covered), (.reloading, .covered), (.snapping, .done): return false
        case (.snapping, .covered): move(to: .turning)
        case (.turning, .failed), (.turning, .expired): move(to: .reloading)
        default: move(to: .idle)
        }
        return true
    }

    private mutating func move(to next: Step) {
        step = next
        stamp += 1
    }

    /// 取り直しで通る、何もない画面（main.js の renew と同じ）
    static let stops = ["/i/blank", "/settings/about"]
    /// 通り道で打ち切られたあとに読み直すなら、その画面ではなく、始めた画面を開く
    static func wayBack(from now: URL?, to start: URL?) -> URL? { stops.contains(now?.path() ?? "") ? start : nil }

    /// 自動更新の間隔。どれだけ列を並べても、全部の列の合計が 15 分で 250 回（X の上限の半分）を超えない
    static func pace(_ chosen: Double, columns: Int) -> Double { max(chosen, (Double(columns) * 0.8).rounded(.up) * 5) }
}
