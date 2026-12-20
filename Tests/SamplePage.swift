// 手書きの作り物のページ（仕様 14.2）。文・名前・番号はすべて架空
import Foundation
import WebKit
@testable import Komado

struct SamplePost {
    var text = "作り物の文"
    var quote: String?
    var ad = false
    var video = false
}

enum Sample {
    static func post(_ i: Int, _ p: SamplePost) -> String {
        let id = 1_000_000_000_000_000_001 + i
        let video = p.video ? "<div data-testid=placementTracking><div data-testid=videoPlayer>動画</div></div>" : ""
        let quote = p.quote.map { "<div role=link><div data-testid=tweetText>\($0)</div></div>" } ?? ""
        let article = """
        <article data-testid=tweet tabindex=0 style="display:block;padding:16px"><div><div>
        <div><div><div style="padding-top:12px"></div></div></div>
        <div style="display:flex"><div><div data-testid=Tweet-User-Avatar style="width:40px;height:40px"><img></div></div>
        <div style="padding-bottom:12px;flex:1"><div><a href="/sample_user_1">作り物</a> <a href="/sample_user_1/status/\(id)">1分</a><button data-testid=caret>…</button></div>
        <div data-testid=tweetText style="font-size:15px;line-height:20px">\(p.text)</div>\(quote)\(video)
        <div role=group style="height:40px"><button data-testid=reply>返信</button><button>いいね</button></div></div></div>
        </div></div></article>
        """
        return "<div data-testid=cellInnerDiv><div>\(p.ad ? "<div data-testid=placementTracking>\(article)</div>" : article)</div></div>"
    }

    static let news = "<div data-testid=cellInnerDiv><div><button>3 件のポストを表示</button></div></div>"

    /// 書き込み欄。幅は、本物と同じように欄より広くしてある
    static let compose = """
    <!doctype html><meta charset=utf-8><body style="margin:0;background-color:rgb(255,255,255)"><div id=box style="position:relative;display:flex;flex-direction:column;min-height:100vh">
    <div style="height:53px;background:white"><div style="position:relative"><button data-testid=app-bar-back>戻る</button><div style="position:relative"><button data-testid=unsentButton>下書き</button><button data-testid=tweetButton>投稿</button></div></div></div>
    <div style="flex:1"><div style="padding:0 16px"><div data-testid=tweetTextarea_0_label style="min-height:104px"><div data-testid=tweetTextarea_0 contenteditable=true></div></div>
    <div data-testid=toolBar style="position:relative;display:flex;height:56px"><nav><div role=tablist style="display:flex;width:700px"><div role=presentation style="width:350px"><button>写真</button></div><div role=presentation style="width:350px"><button>絵文字</button></div></div></nav></div></div></div></div>
    """

    static func page(_ posts: [SamplePost], extraRows: String = "") -> String {
        """
        <!doctype html><meta charset=utf-8><meta http-equiv=Content-Security-Policy content="default-src 'none'; style-src-attr 'unsafe-inline'">
        <body style="background-color:rgb(21,32,43)"><header role=banner><a data-testid=AppTabBar_Home_Link href="/home">ホーム</a><a data-testid=AppTabBar_Profile_Link href="/sample_user_1">自分</a></header>
        <main><div data-testid=primaryColumn><div>
        <div style="position:sticky;top:0"><div id=tabs><button data-testid=app-bar-back>戻る</button><div role=tablist><div role=tab aria-selected=true>おすすめ</div><div role=tab aria-selected=false>フォロー中</div><div role=tab aria-selected=false>作り物の題</div></div></div>
        <div id=news><button><div data-testid=pillLabel>新しい投稿</div></button></div></div>
        <div id=composer><div><div data-testid=tweetTextarea_0>いまどうしてる</div></div></div>
        <div id=list>\(posts.enumerated().map { post($0, $1) }.joined())\(extraRows)</div></div></div><div data-testid=sidebarColumn>トレンド</div></main>
        """
    }
}

/// 差し込みを、本物と同じ領域・同じ時期で動かす。通信はしない
final class SampleBrowser: NSObject, WKScriptMessageHandlerWithReply {
    let web: WKWebView
    let world = WKContentWorld.world(name: "komado-test")
    private let window: NSWindow
    private(set) var messages: [PageMessage] = []
    private(set) var refused = 0
    var config: [String: Any] = ["hideAds": true, "hideSuggestions": true, "ownName": "", "mutes": [Any]()]

    init(script: String = Browser.script) {
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 420, height: 800))
        window = NSWindow(contentRect: web.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        // 見えない窓では、WebKit が待ち時間を 1 秒刻みに間引く（50 ミリ秒の待ちが約 1 秒になる【実測：2026-12-20】）。遅い Mac で落ちる元なので、テストでは切る
        web.configuration.preferences.setValue(false, forKey: "hiddenPageDOMTimerThrottlingEnabled")
        window.contentView = web
        let controller = web.configuration.userContentController
        controller.addScriptMessageHandler(self, contentWorld: world, name: "app")
        // テストの窓は「隠れている」扱いになり、健康診断が始まらないので、見えていることにする。動きを減らす設定は、Mac によらず切っておく（GitHub の Mac では入っている）。描く合図も間引かれるので、16 ミリ秒ずつ進む作り物の時計で代え、位置を残す
        controller.addUserScript(WKUserScript(source: "Object.defineProperty(document, 'hidden', { value: false }); const media = matchMedia.bind(window); window.matchMedia = q => q.includes('reduced-motion') ? { matches: !!window.still } : media(q); let frame = 0; window.path = []; window.requestAnimationFrame = f => { const c = new MessageChannel(); c.port1.onmessage = () => { window.path.push(scrollY); f(frame += 16); }; c.port2.postMessage(0); }", injectionTime: .atDocumentStart, forMainFrameOnly: true, in: world))
        controller.addUserScript(WKUserScript(source: script, injectionTime: script == Browser.script ? .atDocumentStart : .atDocumentEnd, forMainFrameOnly: true, in: world))
    }

    /// 合図は、ページの呼び出しの返事より先に届く。その順番を守るため、ここは async にしない
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage, replyHandler reply: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        guard let known = PageMessage(message.body) else { refused += 1; return reply(nil, "refused") }
        messages.append(known)
        reply(known == .hello ? ["config": config, "css": webFile("style", "css") + Glyph.css, "chat": webFile("chat", "css") + Glyph.css] : nil, nil)
    }

    func open(_ url: String, _ html: String) async throws {
        messages = []
        web.loadSimulatedRequest(URLRequest(url: URL(string: url)!), responseHTML: html)
        repeat { try await Task.sleep(for: .milliseconds(50)) } while web.isLoading
        try await Task.sleep(for: .milliseconds(400))
    }

    @discardableResult
    func js(_ body: String, _ arguments: [String: Any] = [:]) async throws -> Any? {
        try await web.callAsyncJavaScript(body, arguments: arguments, in: nil, contentWorld: world)
    }

    func settle() async throws { try await Task.sleep(for: .milliseconds(350)) }

    /// 隠れている行の番号
    func hidden() async throws -> [Int] {
        try await js("return [...document.querySelectorAll('[data-testid=cellInnerDiv]')].flatMap((r, i) => r.hasAttribute('data-app-hide') ? [i] : [])") as? [Int] ?? []
    }
    func count(_ selector: String) async throws -> Int { try await js("return document.querySelectorAll(s).length", ["s": selector]) as? Int ?? -1 }
    func height(_ row: Int) async throws -> Int { try await js("return document.querySelectorAll('[data-testid=cellInnerDiv]')[i].offsetHeight", ["i": row]) as? Int ?? -1 }
}
