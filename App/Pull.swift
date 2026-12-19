// 一覧を下に引っ張って更新する（仕様 6.4）。X は引っ張っても動かないので、指の動きをここで読む
import SwiftUI
import WebKit

/// ここまで引いたら、離したときに更新する
private let enough = 80.0

final class PullView: WKWebView {
    /// 引いた長さ。離したら 0
    var pulled: (Double) -> Void = { _ in }
    /// 十分に引いてから離した
    var released: () -> Void = {}
    /// 今、引っ張ってよいか（いちばん上にいるか）
    var mayPull: () async -> Bool = { false }
    /// この列を触った
    var touched: () -> Void = {}
    private var ready = false, distance = 0.0, gesture = 0
    private var first: NSEvent?, scroller: NSScrollView?

    override func mouseDown(with event: NSEvent) {
        touched()
        super.mouseDown(with: event)
    }

    /// 列を並べているとき、2 本指で 2 回たたいたら戻る（仕様 6.12）
    override func smartMagnify(with event: NSEvent) {
        touched()
        if enclosingScrollView != nil { goBack() } else { super.smartMagnify(with: event) }
    }

    /// 列を並べているときは、どの列の上でも、横に払ったら列の並びを送る。「戻る」には使わない（仕様 6.12）
    private func movesColumns(_ event: NSEvent) -> Bool { enclosingScrollView != nil && abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) }

    private func passesSideways(_ event: NSEvent) -> Bool {
        // ふつうのマウスのホイール（Shift を押しながら、など）には始まりと終わりがない
        if event.phase.isEmpty, event.momentumPhase.isEmpty {
            guard movesColumns(event) else { return false }
            enclosingScrollView?.scrollWheel(with: event)
            return true
        }
        if event.phase == .began { first = event; scroller = nil } else if event.phase == .changed, let began = first {
            first = nil
            if movesColumns(event), let outer = enclosingScrollView {
                scroller = outer
                outer.scrollWheel(with: began)
            }
        }
        guard let scroller, event.phase != .began else { return false }
        scroller.scrollWheel(with: event)
        return true
    }

    override func scrollWheel(with event: NSEvent) {
        if passesSideways(event) { return }
        if event.phase == .began {
            finish()
            gesture += 1
            let mine = gesture
            Task { if await mayPull(), mine == gesture { ready = true } }
        } else if event.phase == .changed, ready {
            // 横に払ったら「戻る」。引っ張りにはしない
            if distance == 0, abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) || event.scrollingDeltaY < 0 { ready = false }
            else {
                let before = distance
                distance = max(0, distance + event.scrollingDeltaY)
                if before < enough, distance >= enough { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
                if distance != before { pulled(distance) }
                return
            }
        } else if event.phase == .ended || event.phase == .cancelled {
            let done = event.phase == .ended && distance >= enough
            finish()
            if done { released() }
        }
        super.scrollWheel(with: event)
    }

    private func finish() {
        gesture += 1
        ready = false
        if distance > 0 { distance = 0; pulled(0) }
    }
}

/// 引いた分だけ閉じていく輪。更新の間は回る
struct PullMark: View {
    static let height = 45.0
    let distance: Double, isBusy: Bool

    /// 引くほど重くなる
    static func offset(_ distance: Double) -> Double { 2 * height * distance / (distance + enough) }

    var body: some View {
        Group {
            if isBusy { ProgressView().controlSize(.small) } else {
                Circle().trim(from: 0, to: min(1, distance / enough))
                    .stroke(distance >= enough ? Color.accentColor : .secondary, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90)).frame(width: 16, height: 16)
            }
        }
        .frame(maxWidth: .infinity).frame(height: Self.height)
        .accessibilityHidden(!isBusy).accessibilityLabel("更新中")
    }
}
