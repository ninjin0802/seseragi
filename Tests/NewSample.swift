// 2026-12-20 から届いている新しい版の X をまねた、手書きのページ（仕様 14.2）。文・名前・番号はすべて架空
import Foundation
import WebKit
@testable import Komado

enum New {
    static func id(_ i: Int) -> Int { 1_000_000_000_000_000_001 + i }

    static func face(_ user: Int) -> String {
        "<div data-anchor-to-hovered-child style='position:relative;z-index:1'><div><a tabindex=-1 href='/sample_user_\(user)'><img style='width:40px;height:40px'></a></div></div>"
    }
    /// DM。X は影の木の中に組む
    static let chat = """
        <!doctype html><html data-theme=light><body><div data-app-frame><main><div id=host></div></main></div><script>
        const chat = document.querySelector('#host').attachShadow({ mode: 'open' });
        chat.innerHTML = `<div data-xchat-root><section data-testid=dm-conversation-panel><span data-header-surface id=call><button><svg data-icon=icon-phone-stroke></svg></button></span>
        <div id=rows><div data-dm-message-row style="display:flex;justify-content:flex-start"><span data-message-text>架空の文</span></div><div data-dm-message-row style="display:flex;justify-content:flex-end"><span data-message-text>架空の文</span></div></div>
        <textarea data-testid=dm-composer-textarea></textarea><button id=voice data-testid=dm-composer-voice-button></button><button id=send style="display:block"></button></section></div>`;
        chat.querySelector('#send').addEventListener('click', e => e.target.dataset.clicked = 'yes');
        </script></body></html>
        """
    /// 一覧の中の投稿
    static func post(_ i: Int, _ text: String = "作り物の文", user: Int = 1, social: Bool = false, quote: String = "", media: String = "", head: String = "") -> String {
        let link = "/sample_user_\(user)/status/\(id(i))"
        return """
        \(head)<div role=article tabindex=0 data-navigation-stop data-href="\(link)" style="display:block;position:relative;padding:16px">
        <a tabindex=-1 href="\(link)" style="position:absolute;inset:0"></a>\(social ? "<div id=p\(i)-social>作り物さんがリポスト</div>" : "")
        <div style="display:flex"><div data-post-avatar style="width:40px;height:40px"></div><div style="flex:1"><div><div><div>
        <div>\(face(user))<div id=p\(i)-author><span><a href="/sample_user_\(user)"><div>作り物</div></a></span><a tabindex=-1 href="/sample_user_\(user)"><span>@sample_user_\(user)</span></a></div></div>
        <a id=p\(i)-time href="\(link)">1分</a></div><div><button data-slot=xds-menu-trigger aria-label=もっと見る>…</button></div></div>
        <span id=p\(i)-text style="font-size:15px;line-height:20px"><span>\(text)</span></span></div>\(quote)\(media.isEmpty ? "" : "<div id=p\(i)-attachments>\(media)</div>")
        <div role=group id=p\(i)-counts style="height:40px;display:flex"><div data-engagement-action=reply><button>返信</button></div><div data-engagement-action=retweet><button data-slot=xds-menu-trigger>リポスト</button></div><div data-engagement-action=like><button>いいね</button></div></div>
        </div></div></div>
        """
    }
    static func row(_ key: String, _ inside: String) -> String { "<li data-key=\"\(key)\" style=\"display:block\">\(inside)</li>" }
    static func tweet(_ i: Int, _ text: String = "作り物の文") -> String { row("tweet-\(id(i))", post(i, text)) }
    static func ad(_ i: Int) -> String { row("promoted-tweet-\(id(i))", post(i, "宣伝")) }

    /// 詳細で開いている投稿。リンクがなく、日時が本文の下にある
    static func opened(_ i: Int, _ text: String = "開いた文") -> String {
        row("tweet-\(id(i))", """
        <div><div data-navigation-stop tabindex=0><div><div data-post-avatar></div>\(face(1))<div id=o\(i)-author>作り物</div><div><button>要約</button><button data-slot=xds-menu-trigger aria-label=もっと見る>…</button></div></div>
        <div dir=auto lang=ja>\(text)</div><div id=stamp><a id=o\(i) href="/sample_user_1/status/\(id(i))">午前9:00</a></div>
        <div id=verbs><div data-engagement-action=reply><button>返信</button></div><div data-engagement-action=like><button>いいね</button></div></div></div></div>
        """)
    }
    static func person(_ user: Int, _ button: String, badge: Bool = false) -> String {
        row("user-\(user)", "<div role=link data-href='/sample_user_\(user)'><a href='/sample_user_\(user)'><img></a><div><a tabindex=-1 href='/sample_user_\(user)'>作り物</a>\(badge ? "<span class=badge>フォローされています</span>" : "")</div><div><button>\(button)</button><span>\(button)</span></div></div>")
    }
    static func trend(_ rank: Int) -> String {
        row("trend-\(rank)", "<div role=link data-href='/search?q=a\(rank)'><a tabindex=-1 href='/search?q=a\(rank)'></a><div><div><div><span>\(rank)</span><span>日本のトレンド</span></div><div>作り物の話題\(rank)</div><div>1,234件</div></div><button>…</button></div></div>")
    }
    static func notice(_ i: Int) -> String {
        row("notification-\(i)", "<div role=link data-href='/sample_user_1'><article><svg width=30 height=30></svg><div data-measured>顔</div><span>作り物さんがいいねしました</span></article></div>")
    }
    static let news = row("leading-row", "<button>3 件のポストを表示</button>")

    static let homeTabs = """
    <button role=tab aria-selected=true data-pinned-timeline=for-you><span>おすすめ<span aria-hidden=true>おすすめ</span></span><i data-tab-underline></i></button>
    <button role=tab aria-selected=false data-pinned-timeline=following><span>フォロー中<span aria-hidden=true>フォロー中</span></span></button>
    <button role=tab aria-selected=false><span>作り物の題<span aria-hidden=true>作り物の題</span></span></button>
    """

    /// 上の帯・一覧・下のメニュー。top は、上の帯の中身。html にも地の色があり、html と body の高さは 1 画面ぶんしかない【確認済：2026-12-20、本物】
    static func page(_ rows: [String], top: String? = nil, before: String = "", theme: String = "dark") -> String {
        """
        <!doctype html><html data-theme=\(theme) style="height:100%;background-color:\(theme == "light" ? "#fff" : "#000")"><meta charset=utf-8><meta http-equiv=Content-Security-Policy content="default-src 'none'; style-src-attr 'unsafe-inline'">
        <body style="margin:0;height:100%"><div data-app-frame><main>
        <div id=chrome data-top-chrome style="position:sticky;top:0"><div id=topbar>\(top ?? "<button id=me aria-label=アカウントメニュー><img alt='@sample_user_9'></button>")</div></div>
        <div id=tabs data-top-chrome><div><div role=tablist>\(homeTabs)</div></div></div>
        <button data-top-chrome-follow><img alt='@sample_user_5'>新しいポスト</button>\(before)
        <ul id=list data-virtualized style="margin:0;padding:0">\(rows.joined())</ul></main>
        <div id=bottom><nav data-bottom-bar><a href="/home">ホーム</a><a href="/explore">検索</a><a href="/notifications">通知</a></nav><button id=write>投稿</button></div></div>
        """
    }

    static let profile = """
    <div id=head><a id=cover href="/sample_user_1/header_photo"><img></a>
    <div id=info><div id=deeds><a id=portrait href="/sample_user_1/photo"><img></a><button>編集</button></div><div id=names><h1>作り物</h1>@sample_user_1 <a href="/i/premium_sign_up">認証される</a></div><p>作り物の紹介</p><div id=stats><a href="/sample_user_1/following">1 フォロー中</a><a href="/sample_user_1/followers">2 フォロワー</a></div></div>
    <div id=talk><div><button>フォロー</button><span>フォロー</span></div></div></div>
    """

    /// 名前やアイコンに置くと出る、人物の札【確認済：2026-12-20、本物の並び。ボタン・共通のフォロワー・概要はログイン時だけ】
    static func card(banner: Bool = true, follow: String = "フォロー中") -> String {
        """
        <div data-base-ui-portal><div data-open data-side=bottom role=presentation><div id=card data-open data-side=bottom data-base-ui-focusable style="width:324px"><div>\(banner ? "<div id=banner><img></div>" : "")
        <div id=cardbody><div id=cardtop><div id=cardrow><div id=cardface style="width:76px;height:76px;margin-top:-26px"><a href="/sample_user_3"><div><img></div></a></div><div><button id=dm><svg></svg></button><button id=follow><span>\(follow)</span></button></div></div>
        <div id=cardnames><span><a href="/sample_user_3">作り物</a></span><span><a href="/sample_user_3">@sample_user_3</a></span></div></div><div id=cardabout>作り物の紹介<button><svg></svg></button></div>
        <div><div id=cardcounts><a href="/sample_user_3/following"><div><span>1</span><span>フォロー中</span></div></a><a href="/sample_user_3/verified_followers"><div><span>2</span><span>フォロワー</span></div></a></div></div>
        <a id=mutual href="/sample_user_3/followers_you_follow">共通の人</a><div id=brief><button><svg></svg><span>プロフィールの概要</span></button></div></div></div></div></div></div>
        """
    }

    /// 写真の拡大【確認済：2026-12-20、本物の並び】。一覧の上に重なる
    static let viewer = """
    <div id=layer style="position:fixed;inset:0;z-index:50;display:flex"><div id=viewer role=dialog style="position:relative;display:flex;width:100%;height:100%;background:#000"><div style="display:flex;width:100%"><div style="position:relative;display:flex;flex-direction:column;width:100%">
    <div id=stage style="position:relative;display:flex;flex:1"><div style="display:flex;width:100%"><div style="position:relative;width:100%"><div style="position:absolute;inset:0"><img id=shot style="position:absolute;inset:0;width:100%;height:100%;object-fit:contain"></div></div></div></div>
    <div id=foot style="position:relative;height:48px"><div data-theme=dark style="color-scheme:dark"><div role=group id=deck style="display:flex;height:48px;padding:0 16px"><div data-engagement-action=reply><button id=answer><span><svg></svg></span></button></div><div data-engagement-action=like><button id=heart aria-pressed=true><span style="color:rgb(249,24,128)"><svg></svg></span></button></div><button id=share><span><svg></svg></span></button></div></div></div>
    <div id=shut style="position:absolute;top:0;left:0;width:60px;height:60px"><button id=x><svg data-icon=icon-close-md></svg></button></div><div id=dots style="position:absolute;top:0;right:0;width:60px;height:60px"><button id=menu><svg></svg></button></div></div></div></div></div>
    """

    /// 書き込みの札。X はホームの上に重ねて出す。道具は、1 つごとに「もっと見る」（data-truncator）が付く
    static func compose(quoted: Bool = false, text: String = "", tools: Int = 2) -> String {
        """
        <!doctype html><html data-theme=light><meta charset=utf-8><body style="margin:0"><div data-app-frame><main></main></div>
        <div role=dialog data-composer style="position:fixed;inset:0"><div data-slot=xds-modal-header><button id=close><svg data-icon=icon-close-md></svg></button><button id=drafts>下書き</button></div>
        <div data-slot=xds-modal-body><form>\(quoted ? "<div id=quoted><div><div data-post-avatar></div></div><div>返信先の文</div></div>" : "")
        <div id=line><div><img></div><div><textarea>\(text)</textarea></div></div>
        <div id=foot style="display:flex"><div style="display:flex"><div id=tools style="display:flex;container-type:inline-size">\((1...tools).map { "<div data-truncator=\($0 - 1) id=more\($0 - 1)><button><svg></svg></button></div><div data-truncated-item=\($0) id=tool\($0)><button><svg></svg></button></div>" }.joined())</div></div><div id=finish style="display:flex"><button id=more><svg></svg></button><button id=send>投稿する</button></div></div></form></div></div>
        """
    }
    static func ask(_ first: String = "保存") -> String { "<div id=ask><div role=dialog data-nested><button>\(first)</button><button>破棄</button></div></div>" }
}

extension SampleBrowser {
    /// 隠れている行の名前の、頭の部分
    func hiddenKeys() async throws -> [String] {
        try await js("return [...document.querySelectorAll('li[data-app-hide]')].map(e => e.dataset.key.replace(/-\\d+$/, ''))") as? [String] ?? []
    }
    /// 印の付いた要素の id か文字
    func marked(_ name: String) async throws -> [String] {
        try await js("return [...document.querySelectorAll(`[data-app-${n}]`)].map(e => e.id || e.textContent.trim())", ["n": name]) as? [String] ?? []
    }
}
