// アイコンにマウスを置いたときの、最近の投稿（仕様 6.11）
import SwiftUI
import WebKit

@Observable
final class Peek: NSObject, WKNavigationDelegate {
    let webView: WKWebView
    /// 出している人の利用者名。メモリにだけ持ち、ログに残さない
    private(set) var name = ""
    /// 札の高さ。読み込み中は nil、出せなかったら 0
    private(set) var height: CGFloat?
    var inside = false
    @ObservationIgnored private let world = WKContentWorld.world(name: "komado")
    @ObservationIgnored private let open: (URL) -> Void
    @ObservationIgnored private var loaded = Date.distantPast
    @ObservationIgnored private var work: Task<Void, Never>?

    static var script: String { pageScript("peek") }

    init(store: WKWebsiteDataStore, open: @escaping (URL) -> Void) {
        self.open = open
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.userContentController.addUserScript(WKUserScript(source: Self.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: world))
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
    }

    func show(_ name: String, zoom: Double) {
        // 2 分以内に同じ人なら、読み込み直さない
        guard name != self.name || loaded.timeIntervalSinceNow < -120 else { return }
        self.name = name
        loaded = .now
        height = nil
        webView.pageZoom = zoom
        work?.cancel()
        work = Task { [weak self] in
            // もう X が動いていれば、その中で移る。丸ごと開くのは最初だけ
            if await self?.call("return window.komado?.go(name)", ["name": name]) as? Bool != true {
                guard !Task.isCancelled else { return }
                self?.webView.load(URLRequest(url: URL(string: "https://x.com/" + name)!))
            }
            for i in 1...50 {
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled, let self else { return }
                let found = await self.call("return window.komado?.show(name, last)", ["name": name, "last": i == 50]) as? Double
                guard !Task.isCancelled else { return }
                if let found, found > 0 { self.height = (found * zoom).rounded(.up); return }
            }
            self?.height = 0
            self?.loaded = .distantPast
        }
    }

    private func call(_ body: String, _ arguments: [String: Any]) async -> Any? {
        try? await webView.callAsyncJavaScript(body, arguments: arguments, in: nil, contentWorld: world)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        if let frame = action.targetFrame, !frame.isMainFrame { return .allow }
        if url.host() == "x.com", url.path() == "/" + name { return .allow }
        if isPress(action) { open(url) }
        return .cancel
    }
}

struct PeekPanel: View {
    static let width = 300.0
    let peek: Peek, box: CGRect, room: CGSize, left: () -> Void

    var body: some View {
        // 広く空いているほうに出す。読み込みのあとで場所が飛ばないよう、札の高さでは決めない
        let below = room.height - box.maxY - 14, above = box.minY - 14, down = below >= above
        let height = min(peek.height.map { $0 > 0 ? $0 : 44 } ?? 64, max(120, max(below, above) - 8))
        WebView(view: peek.webView)
            // 読み込み中は背を高くして、X が投稿を並べる場所を作る
            .frame(width: Self.width, height: peek.height == nil ? 1400 : height)
            .allowsHitTesting(peek.height != nil)
            .frame(width: Self.width, height: height, alignment: .top)
            .overlay {
                if peek.height == nil || peek.height == 0 {
                    Color(nsColor: .textBackgroundColor)
                        .overlay { if peek.height == nil { ProgressView().controlSize(.small) } else { Text("読み込めませんでした").font(.callout).foregroundStyle(.secondary) } }
                }
            }
            .clipShape(.rect(cornerRadius: 16))
            .padding(4)
            .glassEffect(in: .rect(cornerRadius: 20))
            .shadow(color: .black.opacity(0.18), radius: 14, y: 5)
            .onHover { peek.inside = $0; if !$0 { left() } }
            .offset(x: min(max(8, box.minX), room.width - Self.width - 16), y: down ? box.maxY + 6 : max(0, box.minY - 14 - height))
            .animation(.snappy(duration: 0.2), value: peek.height)
    }
}
