// 一覧の上の書き込み欄（仕様 6.4）。X の投稿画面をそのまま出し、離れたら閉じる
import SwiftUI
import WebKit
import os

private let log = Logger(subsystem: "com.ninjin.komado", category: "composer")

/// 1 枚を使い回す。起動には 1 秒以上かかるが、起動していれば X の画面の切り替えだけで開ける
@Observable
final class Composer: NSObject, WKNavigationDelegate, WKUIDelegate {
    let webView: WKWebView
    /// 書ける状態になったか。それまでは X の起動画面や前の中身を見せない
    private(set) var isReady = false
    /// 書いた分だけ伸びる高さ
    private(set) var height = low
    /// 書きかけで閉じようとして、X が「保存しますか？」と聞いている
    private(set) var asks = false
    @ObservationIgnored private let world = WKContentWorld.world(name: "komado")
    @ObservationIgnored private var watch: NSKeyValueObservation?
    @ObservationIgnored private var work: Task<Void, Never>?
    /// X が出している画面。読み込んでいなければ nil、投稿画面を離れていれば空
    @ObservationIgnored private var place: String?
    /// X の中で移っている途中。通り道のホームを、書き終えたと取り違えない
    @ObservationIgnored private var isMoving = false

    static var script: String { pageScript("compose") }
    private static let blank = "/compose/post"
    /// 何も書いていないときの高さ
    private static let low: CGFloat = 122

    init(store: WKWebsiteDataStore, done: @escaping @MainActor @Sendable () -> Void) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        config.userContentController.addUserScript(WKUserScript(source: Self.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: world))
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 330, height: Self.low), configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        watch = webView.observe(\.url) { [weak self] view, _ in
            MainActor.assumeIsolated {
                guard let self, let path = view.url?.path(), !isComposing(path), self.place != nil, self.place != "", !self.isMoving else { return }
                self.place = ""
                done()
            }
        }
    }

    /// 前もって用意する
    func warm() {
        sleeps(false) // 窓に出していないと、はじめから眠っている
        work = Task { [weak self] in
            await self?.move(to: Self.blank)
            if !Task.isCancelled { self?.sleeps(true); log.notice("warmed") }
        }
    }

    func open(replyTo id: String?, quote: String? = nil, zoom: Double, card: [String]) {
        let last = work
        last?.cancel()
        sleeps(false)
        isReady = false
        asks = false
        height = id == nil && quote == nil ? Self.low : 210
        webView.pageZoom = zoom
        let asked = Date.now
        work = Task { [weak self] in
            await last?.value // 前の移動の残りと重ねない
            if Task.isCancelled { return }
            // 引用は、X 自身がメニューの「引用」で使う画面
            await self?.move(to: id.map { "/intent/tweet?in_reply_to=" + $0 } ?? quote.map { "/compose/post?quote_tweet_id=" + $0 } ?? Self.blank)
            if Task.isCancelled { return }
            _ = await self?.ask("paint", argument: card)
            _ = await self?.ask("dress", 0.0)
            self?.isReady = true
            log.notice("ready in \(Int(-asked.timeIntervalSinceNow * 1000)) ms")
            self?.webView.window?.makeFirstResponder(self?.webView)
            _ = await self?.ask("focus")
            while let self, !Task.isCancelled {
                let fit = (await self.ask("dress", 0.0) * self.webView.pageZoom).rounded(.up)
                if fit > 0, fit != self.height { self.height = fit }
                let asks = await self.ask("asks")
                if asks != self.asks {
                    self.asks = asks
                    // 見えない X のボタンに、Return や Esc が届かないようにする
                    self.webView.window?.makeFirstResponder(asks ? nil : self.webView)
                    if !asks { _ = await self.ask("focus") }
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    /// 開いたまま背景を変えたとき
    func paint(_ card: [String]) { Task { _ = await ask("paint", argument: card) } }

    /// 次に備える。送信の途中かもしれないので、すぐには止めない
    func rest() {
        let last = work
        last?.cancel()
        work = Task { [weak self] in
            await last?.value
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { await self?.move(to: Self.blank) }
            if !Task.isCancelled { self?.sleeps(true) }
        }
    }

    func stop() {
        work?.cancel()
        webView.stopLoading()
    }

    /// 窓から外れている間に、ページの動きを止めるか
    private func sleeps(_ on: Bool) { webView.configuration.preferences.inactiveSchedulingPolicy = on ? .suspend : .none }

    private func move(to path: String) async {
        if place != nil {
            // 用意の途中なら、終わるのを待つ。もうその画面なら、そのまま使う
            let ready = place == "" ? true : await canWrite(within: 10)
            if Task.isCancelled || (ready && place == path) { return }
            place = path
            if ready {
                isMoving = true
                defer { isMoving = false }
                let went = await ask("go", argument: path)
                if went, await canWrite(within: 3) { return }
                // 途中で替わった。返信先が合っていないかもしれないので、次は必ず移り直す
                if Task.isCancelled { place = ""; return }
            }
            if Task.isCancelled { return }
        }
        place = path
        webView.load(URLRequest(url: URL(string: "https://x.com" + path)!))
        // 10 秒待っても出ないときは、X が出しているものをそのまま見せる
        _ = await canWrite(within: 10)
    }

    private func canWrite(within seconds: Double) async -> Bool {
        let end = Date.now + seconds
        while Date.now < end, !Task.isCancelled {
            if await ask("canWrite") { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    enum Answer: String { case save, discard }

    /// ポップアップで選んだことを、X のボタンで行う。nil なら書き続ける
    func answer(_ answer: Answer?) {
        Task {
            if let answer { _ = await ask("answer", argument: answer.rawValue) } else { _ = await ask("stay") }
        }
    }

    /// 空かどうかだけを聞く。文は受け取らない
    func hasDraft() async -> Bool { await ask("hasDraft") }

    private func ask<Answer>(_ question: String, _ fallback: Answer = false, argument: Any = "") async -> Answer {
        (try? await webView.callAsyncJavaScript("return window.komado?.\(question)(argument)", arguments: ["argument": argument], in: nil, contentWorld: world)) as? Answer ?? fallback
    }

    /// 眠っている間に片付けられることがある。次に開くときに読み込み直す
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { place = nil }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        if let frame = action.targetFrame, !frame.isMainFrame { return .allow }
        if destination(for: url) == .inside { return .allow }
        if destination(for: url) == .browser, isPress(action) { NSWorkspace.shared.open(url) }
        return .cancel
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        await chooseFiles(parameters)
    }
}

/// 書きかけで閉じようとしたときのポップアップ。「×」のすぐ下に出す
struct LeavePanel: View {
    let answer: (Composer.Answer?) -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            // 外側を押したら書き続ける
            Color(nsColor: .textBackgroundColor).opacity(0.6).contentShape(.rect).onTapGesture { answer(nil) }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("書きかけの投稿があります").font(.callout).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.bottom, 4)
                row("下書きに保存", "tray.and.arrow.down") { answer(.save) }
                row("破棄", "trash", role: .destructive) { answer(.discard) }
                row("書き続ける", "pencil") { answer(nil) }.keyboardShortcut(.cancelAction)
            }
            .buttonStyle(.plain)
            .padding(10)
            .frame(width: 210)
            .glassEffect(in: .rect(cornerRadius: 18))
            .shadow(color: .black.opacity(0.16), radius: 12, y: 4)
            .padding(.top, 40)
            .padding(.trailing, 10)
        }
    }

    private func row(_ title: String, _ icon: String, role: ButtonRole? = nil, action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).frame(width: 22)
                Text(title)
                Spacer()
            }
            .foregroundStyle(role == .destructive ? Color.red : Color.primary)
            .frame(minHeight: 30).padding(.horizontal, 4).contentShape(.rect)
        }
    }
}
