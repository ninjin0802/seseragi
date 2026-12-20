// 新しい版の X に差し込むスクリプトのテスト（仕様 8.4・14.1）。1 つのテストで 1 つの動きだけを見る
import AppKit
import Foundation
import Testing
import WebKit
@testable import Komado

@Suite(.serialized)
struct NewPageTests {
    private func ready(_ path: String, _ html: String, _ change: [String: Any] = [:]) async throws -> SampleBrowser {
        let b = SampleBrowser()
        b.config.merge(change) { $1 }
        try await b.open("https://x.com" + path, html)
        return b
    }
    private func mute(_ word: String) -> [String: Any] { ["mutes": [["id": "m", "kind": "word", "pattern": word, "expiresAt": NSNull()] as [String: Any]]] }
    private let post = "/sample_user_1/status/1000000000000000001"

    // MARK: 見分けと、外枠

    /// DM（仕様 6.15）。影の木に見た目を足し、自分と相手を分ける。文は外へ出さず、X の部品も押さない
    @Test func chatIsDressedWithoutReadingIt() async throws {
        let b = try await ready("/i/chat/1-2", New.chat)
        let find = "const chat = document.querySelector('#host').shadowRoot; "
        for _ in 0..<60 where try await b.js(find + "return !!chat.querySelector('[data-app-side]')") as? Bool != true { try await Task.sleep(for: .milliseconds(50)) }
        #expect(b.messages.contains(.route(.chat, listID: nil)) && b.messages.contains(.health(["chat": .ok], missing: [])))
        #expect(try await b.js(find + "return [...chat.querySelectorAll('[data-dm-message-row]')].map(e => e.dataset.appSide).join()") as? String == "other,own")
        #expect(try await b.js(find + "return getComputedStyle(document.querySelector('main')).visibility + getComputedStyle(chat.querySelector('#voice')).display + getComputedStyle(chat.querySelector('#call')).display + getComputedStyle(chat.querySelector('#send')).display") as? String == "visiblenonenoneblock")
        // 後から届いた行も分ける
        _ = try await b.js(find + "chat.querySelector('#rows').insertAdjacentHTML('beforeend', '<div data-dm-message-row style=\"display:flex;justify-content:flex-end\">架空の文</div>')")
        for _ in 0..<60 where try await b.js(find + "return !!chat.querySelector('#rows > :last-child[data-app-side]')") as? Bool != true { try await Task.sleep(for: .milliseconds(50)) }
        #expect(try await b.js(find + "return chat.querySelector('#rows').lastElementChild.dataset.appSide") as? String == "own")
        // X が行を使い回しても、付け直す
        _ = try await b.js(find + "const row = chat.querySelector('#rows').firstElementChild; row.style.justifyContent = 'flex-end'; row.append('')")
        for _ in 0..<60 where try await b.js(find + "return chat.querySelector('#rows').firstElementChild.dataset.appSide") as? String != "own" { try await Task.sleep(for: .milliseconds(50)) }
        #expect(try await b.js(find + "return chat.querySelector('#rows').firstElementChild.dataset.appSide") as? String == "own")
        // 明るさだけが変わっても、ついていく
        _ = try await b.js("document.documentElement.dataset.theme = 'dark'")
        for _ in 0..<60 where !b.messages.contains(.theme(dark: true)) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(b.messages.contains(.theme(dark: true)))
        // DM の欄で打った n や r は、投稿の近道にならない
        let before = b.messages.count
        _ = try await b.js(find + "for (const key of ['n', 'r']) chat.querySelector('textarea').dispatchEvent(new KeyboardEvent('keydown', { key, bubbles: true, composed: true }))")
        #expect(!b.messages.dropFirst(before).contains { if case .compose = $0 { true } else { false } })
        #expect(!String(describing: b.messages).contains("架空の文"))
        #expect(try await b.js(find + "return chat.querySelector('#send').dataset.clicked ?? 'no'") as? String == "no")
        // 止めたら、足した見た目も外れる
        _ = try await b.js("return window.komado.disable()")
        #expect(try await b.js(find + "return chat.adoptedStyleSheets.length") as? Int == 0)
    }

    /// 記号を Lucide にする（仕様 6.18）。X の要素は残し、名前が替われば絵も替わる。知らない名前は X の絵のまま
    @Test func iconsAreDrawnWithLucide() async throws {
        let b = try await ready("/home", New.page([New.tweet(0), New.notice(1)]))
        _ = try await b.js("""
        const at = document.querySelector('[data-engagement-action=like] button');
        at.innerHTML = '<svg id=named data-icon="icon-heart"><path d="M0 0h9v9z"/></svg><svg id=used><use href="#icon-reply"/></svg><svg id=other data-icon="icon-logo-x"><path d="M0 0h9v9z"/></svg>';
        document.querySelector('article svg').dataset.icon = 'icon-heart-fill';
        """)
        let look = "const c = getComputedStyle(document.querySelector(s)); return [c.maskImage, c.backgroundColor === c.color, getComputedStyle(document.querySelector(s + ' > *') ?? document.body).display].join(' ')"
        func looks(_ s: String) async throws -> String { try #require(try await b.js(look, ["s": s]) as? String) }
        func picture(_ name: String) -> String { Data(Glyph.svg(name).utf8).base64EncodedString() }
        let heart = try await looks("#named"), reply = try await looks("#used")
        #expect(heart.contains(picture("heart")) && heart.hasSuffix("true none"))
        #expect(reply.contains(picture("message-circle")) && reply.hasSuffix("true none"))
        #expect(try await looks("#other").hasPrefix("none false") )
        // いいねをしたとき、X は同じ場所の名前を替える
        _ = try await b.js("document.querySelector('#named').dataset.icon = 'icon-heart-fill'")
        #expect(try await looks("#named").contains(picture("heart*")))
        // 返信の通知は投稿と同じ形。最初の絵（認証バッジや「…」）を、種類の札にしない
        let reply2 = try await ready("/notifications", New.page([New.row("notification-2", New.post(0, head: "<article><svg data-icon=icon-verified></svg></article>").replacing("<article>", with: "<div data-navigation-stop><article>").replacing("</article>", with: "</article></div>"))]))
        #expect(try await reply2.count("[data-app-tile]") == 0)
        // 返信のボタンがあとから届いても、札の印を残さない
        let late = try await ready("/notifications", New.page([New.notice(3)]))
        #expect(try await late.count("[data-app-tile]") == 1)
        _ = try await late.js("document.querySelector('li article').insertAdjacentHTML('beforeend', '<div data-engagement-action=reply><button>返信</button></div>')")
        try await late.settle()
        #expect(try await late.count("[data-app-tile]") == 0)
        // 通知の種類の札は、絵の後ろに薄い地を残す
        let tile = try await looks("[data-app-tile]")
        #expect(tile.contains(picture("heart*")) && tile.contains("linear-gradient"))
        _ = try await b.js("return window.komado.disable()")
        #expect(try await looks("#named").hasPrefix("none"))
    }

    /// 背景の色と、写真のために透かすこと
    @Test func pageTakesTheBackdrop() async throws {
        let rows = New.page([New.tweet(0)], theme: "light"), ask = "return getComputedStyle(document.body).backgroundColor"
        #expect(try await ready("/home", rows).js(ask) as? String == "rgb(255, 255, 255)")
        #expect(try await ready("/home", rows, ["paper": ["rgb(230 240 250)", "rgb(20 30 40)"]]).js(ask) as? String == "rgb(230, 240, 250)")
        let c = try await ready("/home", rows)
        _ = try await c.js("return window.komado.paint(['rgb(230 240 250)', 'rgb(20 30 40)'])")
        #expect(try await c.js(ask) as? String == "rgb(230, 240, 250)")
        let b = try await ready("/home", rows, ["wall": true])
        #expect(try await b.js(ask) as? String == "rgba(0, 0, 0, 0)")
        #expect(try await b.js("return getComputedStyle(document.documentElement).backgroundColor") as? String == "rgba(0, 0, 0, 0)")
    }

    /// X が足した知らないタブも、公式の見た目のままにしない
    @Test(arguments: [("/sample_user_1/all", "profile"), ("/sample_user_1/brand-new_tab", "profile"), ("/i/communities/1000000000000000001", "people"), ("/i/lists/1000000000000000001/members", "people")])
    func unknownTabsAreOursToo(_ path: String, _ page: String) async throws {
        let b = try await ready(path, New.page([New.tweet(0)]))
        #expect(try await b.count("[data-app-on=\(page)]") == 1)
        #expect(try await b.count("[data-app-post]") == 1)
    }

    /// 利用者名ではない場所や、知らないリストの画面は、一覧として扱わない
    @Test(arguments: ["/en/privacy", "/oauth/authorize", "/i/lists/1000000000000000001/edit"])
    func placesThatAreNotProfilesStayRaw(_ path: String) async throws {
        #expect(try await ready(path, New.page([New.tweet(0)])).count("[data-app-on]") == 0)
    }

    /// リストの上に重なるメンバーの札では、後ろのリストの種類を変えない
    @Test func panelsOverAListKeepTheList() async throws {
        let b = try await ready("/i/lists/1000000000000000001", New.page([New.tweet(0)]))
        try await b.js("document.body.insertAdjacentHTML('beforeend', '<div role=dialog id=over></div>'); history.pushState(null, '', '/i/lists/1000000000000000001/members'); document.querySelector('main').append('')")
        try await b.settle()
        #expect(try await b.count("[data-app-on=list]") == 1)
        try await b.js("document.querySelector('#over').remove()")
        try await b.settle()
        #expect(try await b.count("[data-app-on=people]") == 1)
    }

    /// 記事や設定は並びに触らず、色と書体だけをそろえる。ログインの画面には何もしない
    @Test func otherPagesTakeOnlyTheColors() async throws {
        let ask = "const s = getComputedStyle(document.documentElement); return [getComputedStyle(document.body).backgroundColor, s.getPropertyValue('--x-bg-primary').trim() && 'set', s.getPropertyValue('--x-font-brand').trim()]"
        let paper: [String: Any] = ["paper": ["rgb(230 240 250)", "rgb(20 30 40)"]]
        let b = try await ready("/settings/account", New.page([New.tweet(0)], theme: "light"), paper)
        #expect(try await b.js(ask) as? [String] == ["rgb(230, 240, 250)", "set", "system-ui"])
        #expect(try await b.count("[data-app-on], [data-app-post], [data-app-hide]") == 0)
        _ = try await b.js("document.documentElement.dataset.theme = 'dark'")
        for _ in 0..<60 where try await b.count("[data-app-dark]") == 0 { try await Task.sleep(for: .milliseconds(50)) }
        #expect((try await b.js(ask) as? [String])?.first == "rgb(20, 30, 40)")
        _ = try await b.js("history.pushState(null, '', '/login'); document.body.append('')")
        try await b.settle()
        #expect(try await b.count("[data-app-bare], [data-app-dark]") == 0)
    }

    /// 下へ送っても、地の色が途中で切れない。計算上の色ではなく、描かれた画素を見る
    @Test(arguments: ["light", "dark"]) func backdropReachesTheWholePage(_ theme: String) async throws {
        let b = try await ready("/home", New.page([New.tweet(0)], before: "<div style='height:3000px'></div>", theme: theme), ["paper": ["rgb(255 0 0)", "rgb(255 0 0)"]])
        try await b.js("scrollTo(0, 1200)")
        let image = try await b.web.takeSnapshot(configuration: nil)
        let pixels = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init))
        for y in stride(from: 0.3, through: 0.95, by: 0.05) {
            let color = try #require(pixels.colorAt(x: pixels.pixelsWide / 2, y: Int(Double(pixels.pixelsHigh) * y))?.usingColorSpace(.sRGB))
            #expect(color.redComponent > 0.9 && color.greenComponent < 0.3, "\(theme) \(y) \(color)")
        }
    }

    @Test func homeTellsTheAppWhatItShows() async throws {
        let b = try await ready("/home", New.page([New.tweet(0), New.ad(1)]))
        #expect(b.refused == 0)
        #expect(b.messages.contains(.route(.home, listID: nil)))
        #expect(b.messages.contains(.home(.forYou, names: ["おすすめ", "フォロー中", "作り物の題"], index: 0)))
        #expect(b.messages.contains(.theme(dark: true)))
        #expect(b.messages.contains(.stats(ads: 1, mutes: 0)))
        #expect(b.messages.contains(.shown))
    }

    @Test func lightPageIsLight() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)], theme: "light"))
        #expect(b.messages.contains(.theme(dark: false)))
        #expect(try await b.count("[data-app-dark]") == 0)
    }

    /// 「新しいポスト」の札に並ぶ、ほかの人の顔と取り違えない
    @Test func ownNameComesFromTheAccountButton() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        #expect(b.messages.filter { if case .selfLinks = $0 { true } else { false } } == [.selfLinks(profile: "/sample_user_9")])
    }

    @Test func bottomMenuGoesOnlyWhenTheOwnNameIsKnown() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)], top: "<button>作り物</button>"))
        #expect(try await b.count("#bottom[data-app-gone]") == 0)
        b.config["ownName"] = "sample_user_9"
        try await b.js("window.komado.setConfig(c)", ["c": b.config])
        #expect(try await b.js("return document.querySelector('#bottom').offsetHeight") as? Int == 0)
    }

    @Test func homeHidesTheBarsOfX() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        #expect(try await b.marked("gone").sorted() == ["bottom", "chrome", "tabs"])
    }

    @Test func notificationsKeepTheTabs() async throws {
        let b = try await ready("/notifications", New.page([New.notice(1)]))
        #expect(try await b.count("#tabs[data-app-gone]") == 0)
        #expect(try await b.count("#tabs [data-app-tab]") == 3)
    }

    @Test func tabsLoseTheDoubledLetters() async throws {
        let b = try await ready("/notifications", New.page([New.notice(1)]))
        #expect(try await b.count("[data-app-tab] span[aria-hidden][data-app-ghost]") == 3)
        #expect(try await b.count("[data-tab-underline][data-app-ghost]") == 1)
    }

    @Test(arguments: ["/settings/account", "/i/grok", "/login", "/i/flow/login"])
    func leavesOtherPagesAlone(path: String) async throws {
        let b = try await ready(path, New.page([New.tweet(0), New.ad(1)]))
        #expect(try await b.count("[data-app-on], [data-app-post], [data-app-hide]") == 0)
    }

    @Test(arguments: ["/i/bookmarks", "/i/history"])
    func savedPostsAreRebuiltToo(path: String) async throws {
        let b = try await ready(path, New.page([New.tweet(0)]))
        #expect(b.messages.contains(.route(.people, listID: nil)))
        #expect(try await b.count("[data-app-post]") == 1)
    }

    /// 設定は一覧の上に重なる札なので、後ろの一覧は作り替えたまま
    @Test func dialogKeepsTheListBehind() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        try await b.js("history.pushState(null, '', '/settings/account'); document.body.insertAdjacentHTML('beforeend', '<div role=dialog>設定</div>')")
        try await b.settle()
        #expect(try await b.js("return document.documentElement.dataset.appOn") as? String == "home")
        #expect(try await b.count("[data-app-post]") == 1)
    }

    // MARK: 投稿

    @Test func postPartsAreFound() async throws {
        let b = try await ready("/home", New.page([New.row("tweet-1", New.post(0, social: true))]))
        for name in ["post", "sheet", "spot", "who", "face2", "by", "lead", "title-row", "time", "caret", "caret-box", "text", "actions", "context"] {
            #expect(try await b.count("[data-app-\(name)]") == 1, "\(name)")
        }
    }

    @Test func postsGetShorter() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        let packed = try #require(try await b.js("return document.querySelector('li').offsetHeight") as? Double)
        try await b.js("window.komado.disable()")
        #expect(try #require(try await b.js("return document.querySelector('li').offsetHeight") as? Double) >= packed * 1.5)
    }

    @Test func photosArePackedButVideosAreNot() async throws {
        let photo = "<a href='\(post)/photo/1'><img></a>", video = "<video></video>"
        let b = try await ready("/home", New.page([New.row("tweet-1", New.post(0, media: photo)), New.row("tweet-2", New.post(1, media: video))]))
        #expect(try await b.marked("media").count == 2)
        #expect(try await b.js("return [...document.querySelectorAll('[data-app-photos]')].map(e => e.id)") as? [String] == ["p0-attachments"])
    }

    @Test func laterPostsAreDressedToo() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        try await b.js("document.querySelector('#list').insertAdjacentHTML('beforeend', html)", ["html": New.tweet(1) + New.ad(2)])
        try await b.settle()
        #expect(try await b.count("[data-app-post]") == 3)
        #expect(try await b.hiddenKeys() == ["promoted-tweet"])
    }

    @Test func openedPostIsNotPacked() async throws {
        let b = try await ready(post, New.page([New.opened(0), New.tweet(1)]))
        #expect(try await b.count("[data-app-opened]") == 1)
        #expect(try await b.marked("verbs") == ["verbs"])
        #expect(try await b.marked("stamp") == ["stamp"])
        #expect(try await b.count("[data-app-actions]") == 1)
        #expect(try await b.marked("gone").contains("要約"))
    }

    @Test func disableLeavesNothing() async throws {
        let rows = [New.tweet(0), New.ad(1), New.person(2, "フォロー"), New.trend(1), New.notice(1)]
        let b = try await ready("/notifications", New.page(rows))
        try await b.js("window.komado.disable()")
        #expect(try await b.js("return [...new Set([...document.querySelectorAll('*')].flatMap(e => [...e.attributes]).map(a => a.name).filter(n => n.startsWith('data-app-') && n !== 'data-app-frame'))]") as? [String] == [])
        #expect(try await b.js("return document.adoptedStyleSheets.length") as? Int == 0)
    }

    // MARK: 隠すもの

    @Test func adsAreHiddenOnlyWhenAsked() async throws {
        let rows = New.page([New.tweet(0), New.ad(1)])
        #expect(try await ready("/home", rows).hiddenKeys() == ["promoted-tweet"])
        #expect(try await ready("/home", rows, ["hideAds": false]).hiddenKeys() == [])
    }

    @Test func promotedTrendIsAnAd() async throws {
        let b = try await ready("/explore", New.page([New.trend(1), New.row("trend-2", "<div role=link data-href='/search?q=b'><svg data-icon=icon-promoted-fill></svg></div>")]), ["place": "trends"])
        #expect(try await b.hiddenKeys() == ["trend"])
    }

    @Test func suggestionsAreHiddenOnlyWhenAsked() async throws {
        let rows = New.page([New.tweet(0), New.row("who-to-follow-1", "おすすめ"), New.row("list-to-follow-module-1", "リスト")])
        #expect(try await ready("/home", rows).hiddenKeys() == ["who-to-follow", "list-to-follow-module"])
        #expect(try await ready("/home", rows, ["hideSuggestions": false]).hiddenKeys() == [])
    }

    @Test func mutedPostsAreHidden() async throws {
        let b = try await ready("/home", New.page([New.tweet(0), New.tweet(1, "ネタバレの話")]), mute("ネタバレ"))
        #expect(try await b.hiddenKeys() == ["tweet"])
        #expect(b.messages.contains(.stats(ads: 0, mutes: 1)))
    }

    @Test func mutedWordInAQuoteHidesThePost() async throws {
        let quote = "<div data-slot=embedded-tweet-frame><div dir=auto>ネタバレの話</div></div>"
        let b = try await ready("/home", New.page([New.row("tweet-1", New.post(0, quote: quote))]), mute("ネタバレ"))
        #expect(try await b.hiddenKeys() == ["tweet"])
    }

    /// 会話は 1 行にいくつも入る。一部だけなら、その投稿だけを消す
    @Test func mutedReplyLeavesTheRestOfTheConversation() async throws {
        let b = try await ready("/home", New.page([New.row("conversationthread-1", New.post(0) + New.post(1, "ネタバレの話"))]), mute("ネタバレ"))
        #expect(try await b.hiddenKeys() == [])
        #expect(try await b.js("return [...document.querySelectorAll('[role=article]')].map(e => e.offsetHeight > 0)") as? [Bool] == [true, false])
    }

    @Test func wholeMutedConversationIsHidden() async throws {
        let b = try await ready("/home", New.page([New.row("conversationthread-1", New.post(0, "ネタバレ1") + New.post(1, "ネタバレ2"))]), mute("ネタバレ"))
        #expect(try await b.hiddenKeys() == ["conversationthread"])
    }

    @Test func openedPostIsNeverMuted() async throws {
        let b = try await ready(post, New.page([New.opened(0, "ネタバレの話"), New.tweet(1, "ネタバレの返信")]), mute("ネタバレ"))
        #expect(try await b.js("return [...document.querySelectorAll('li')].map(e => e.hasAttribute('data-app-hide'))") as? [Bool] == [false, true])
    }

    @Test func profilesAreNotMuted() async throws {
        let b = try await ready("/sample_user_1", New.page([New.tweet(0, "ネタバレの話")]), mute("ネタバレ"))
        #expect(try await b.hiddenKeys() == [])
    }

    @Test func removingAMuteBringsThePostBack() async throws {
        let b = try await ready("/home", New.page([New.tweet(0, "ネタバレの話")]), mute("ネタバレ"))
        #expect(try await b.hiddenKeys() == ["tweet"])
        b.config["mutes"] = [Any]()
        try await b.js("window.komado.setConfig(c)", ["c": b.config])
        #expect(try await b.hiddenKeys() == [])
    }

    // MARK: ほかの画面

    @Test func noticesAreRebuilt() async throws {
        let b = try await ready("/notifications", New.page([New.notice(1)]))
        for name in ["note", "tile", "faces"] { #expect(try await b.count("[data-app-\(name)]") == 1, "\(name)") }
    }

    @Test func rankedTrendsAreRebuilt() async throws {
        let b = try await ready("/explore", New.page([New.trend(1), New.trend(2)]), ["place": "trends"])
        #expect(try await b.marked("rank") == ["1", "2"])
        #expect(try await b.marked("word") == ["作り物の話題1", "作り物の話題2"])
        #expect(try await b.marked("count") == ["1,234件", "1,234件"])
    }

    @Test(arguments: [("search", false, true), ("trends", true, false)])
    func searchAndTrendsShowDifferentParts(place: String, field: Bool, tabs: Bool) async throws {
        let top = "<button><img alt='@sample_user_9'></button><form role=search><input></form>"
        let b = try await ready("/explore", New.page([New.trend(1)], top: top), ["place": place])
        #expect(try await b.js("return !document.querySelector('input').offsetHeight") as? Bool == field)
        #expect(try await b.js("return !document.querySelector('[role=tab]').offsetHeight") as? Bool == tabs)
        // 欄の右に何もなくても、下のタブや一覧を歯車の大きさにしない
        #expect(try await b.count("[data-app-tail]") == 0)
    }

    /// ホームから検索へ移ると、X は同じ帯を使い回し、検索欄をあとから入れる。先に隠した帯を戻す
    @Test func searchFieldAppearsEvenWhenItComesLate() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]), ["place": "search"])
        _ = try await b.js("history.pushState({}, '', '/explore'); document.querySelector('#list').replaceChildren()")
        for _ in 0..<60 where try await b.count("#chrome [data-app-gone], #chrome[data-app-gone]") == 0 || !b.messages.contains(.route(.explore, listID: nil)) { try await Task.sleep(for: .milliseconds(50)) }
        try await b.settle()
        _ = try await b.js("document.querySelector('#topbar').innerHTML = '<div style=\"display:flex;gap:12px;padding:0 16px\"><div style=\"width:32px\"><button><img alt=\"@sample_user_9\"></button></div><div style=\"flex:1\"><form role=search><div><input></div></form></div><div><a id=gear>歯車</a></div></div>'")
        try await b.settle()
        #expect(try await b.js("return document.querySelector('input').offsetHeight > 0") as? Bool == true)
        #expect(try await b.js("return document.querySelector('[role=tab]').offsetHeight") as? Int == 0)
        // 左のアイコンの場所を詰め、左右いっぱいの低い欄にする。下には案内を出す
        #expect(try await b.js("const f = document.querySelector('form').getBoundingClientRect(), g = document.querySelector('#gear').getBoundingClientRect(); return [f.left, f.height, innerWidth - g.right].map(Math.round)") as? [Int] == [12, 28, 12])
        // 右の歯車と左のボタンが入れ替わっても、形を保つ
        _ = try await b.js("const s = document.querySelector('[data-app-slot]'); s.nextElementSibling.remove(); s.previousElementSibling.outerHTML = '<button id=back>戻る</button>'; s.insertAdjacentHTML('afterend', '<div><button id=dots>…</button></div>')")
        try await b.settle()
        #expect(try await b.js("return [document.querySelector('#back').offsetWidth, document.querySelector('#dots').offsetWidth]") as? [Int] == [0, 24])
        #expect(try await b.js("return getComputedStyle(document.querySelector('main'), '::after').content") as? String == "\"探したい言葉を入れてください\"")
    }

    /// 検索の候補。大きな行と丸いアイコンを、低い行と角丸の四角にする【確認済：2026-12-20、本物の並び】
    @Test func searchGuessesAreLowRows() async throws {
        let b = try await ready("/explore", New.page([New.trend(1)], top: "<button><img alt='@sample_user_9'></button><form role=search><input></form>"), ["place": "search"])
        _ = try await b.js("""
        document.body.insertAdjacentHTML('beforeend', '<div id=sheet style="position:fixed;top:53px"><div role=listbox><a role=option style="display:flex;padding:10px 12px"><span><span style="display:flex;gap:12px"><div id=face style="width:40px;height:40px;border-radius:99px"><img></div><div><span>作り物</span><span>@sample_user_2</span></div></span></span></a><a role=option><span><span style="display:flex"><span id=words>作り物の長い言葉を検索</span><span></span></span></span></a></div></div>');
        """)
        try await b.settle()
        #expect(try await b.js("const f = getComputedStyle(document.querySelector('#face')); return [f.width, f.borderRadius, document.querySelector('#sheet').getBoundingClientRect().top, document.querySelector('[role=option]').offsetHeight < 50].join()") as? String == "28px,8px,42,true")
        // 絵のない候補は、文字を切らない
        #expect(try await b.js("return document.querySelector('#words').offsetWidth > 100") as? Bool == true)
    }

    /// 検索結果にはさまる質問。X の箱と色をやめ、押せるボタンは残す【確認済：2026-12-20、本物の並び】
    @Test func relevanceQuestionIsQuiet() async throws {
        func button(_ name: String) -> String { "<button style='height:32px;border:1px solid red;color:red'><span><span>\(name)</span></span><span><svg data-icon=icon-checkmark></svg></span></button>" }
        let row = New.row("relevanceprompt-0", "<div style='padding:12px 16px'><div role=group style='padding:12px;background:#eee'><div style='display:grid'><p style='margin:0'>関連していますか？</p><div style='display:flex'>\(button("いいえ"))\(button("はい"))</div></div></div></div>")
        let b = try await ready("/search?q=a", New.page([New.tweet(0), row]), ["place": "search"])
        #expect(try await b.marked("chip") == ["いいえ", "はい"])
        #expect(try await b.js("const q = document.querySelector('[data-app-query]'); return [getComputedStyle(q.firstElementChild).backgroundColor, q.querySelector('button').offsetHeight, q.querySelector('svg').getBoundingClientRect().width, q.offsetHeight < 50].join()") as? String == "rgba(0, 0, 0, 0),26,0,true")
    }

    @Test func followButtonsAreSolidOnlyBeforeFollowing() async throws {
        let b = try await ready("/sample_user_1/following", New.page([New.person(2, "フォロー"), New.person(3, "フォロー中"), New.person(4, "フォローバック")]))
        #expect(try await b.js("return [...document.querySelectorAll('li button')].map(e => e.hasAttribute('data-app-solid'))") as? [Bool] == [true, false, true])
        #expect(try await b.count("li [data-app-ghost]") == 3)
    }

    @Test(arguments: [("following", false), ("followers", true)])
    func followsYouBadgeIsNotRepeatedAmongFollowers(tab: String, gone: Bool) async throws {
        let b = try await ready("/sample_user_1/" + tab, New.page([New.person(2, "フォロー", badge: true)]))
        #expect(try await b.js("return document.querySelector('.badge').offsetHeight === 0") as? Bool == gone)
    }

    @Test func profileHeadIsRebuilt() async throws {
        let b = try await ready("/sample_user_1", New.page([New.tweet(0)], before: New.profile))
        for (name, id) in [("cover", "cover"), ("info", "info"), ("face3", "portrait"), ("deeds2", "deeds"), ("names", "names"), ("stats2", "stats"), ("talk", "talk")] {
            #expect(try await b.marked(name) == [id])
        }
        #expect(try await b.marked("deed") == ["編集"])
        #expect(try await b.js("return document.querySelector('#names a').offsetHeight") as? Int == 0)
    }

    // MARK: 押したときの動き

    private let press = """
    window.hits ??= (document.querySelector('#list').addEventListener('click', e => { e.preventDefault(); window.hits++; }), 0);
    const e = document.querySelectorAll(s)[i], o = { bubbles: true, cancelable: true, button: 0 };
    e.dispatchEvent(new MouseEvent('mousedown', o)); e.dispatchEvent(new MouseEvent('click', o));
    return [window.hits, [...document.querySelectorAll('[role=article]')].indexOf(document.activeElement)]
    """

    /// 投稿の全面に X のリンクがかぶせてある
    @Test func firstClickSelectsSecondOpens() async throws {
        let b = try await ready("/home", New.page([New.tweet(0), New.tweet(1)]))
        func click(_ i: Int) async throws -> [Int]? { try await b.js(press, ["s": "[data-app-sheet]", "i": i]) as? [Int] }
        #expect(try await click(0) == [0, 0])
        #expect(try await click(0) == [1, 0])
        #expect(try await click(1) == [1, 1])
    }

    @Test(arguments: ["[data-engagement-action=like] button", "[id$='-author'] a", "[data-slot=xds-menu-trigger]"])
    func buttonsAndLinksWorkAtOnce(selector: String) async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        #expect((try await b.js(press, ["s": selector, "i": 0]) as? [Int])?.first == 1)
    }

    @Test func replyGoesToTheAppNotToX() async throws {
        let b = try await ready("/home", New.page([New.tweet(0), New.tweet(1)]))
        #expect((try await b.js(press, ["s": "[data-engagement-action=reply] button", "i": 1]) as? [Int])?.first == 0)
        try await b.settle()
        #expect(b.messages.contains(.compose(replyTo: "1000000000000000002")))
    }

    /// X のリポストのボタンをまねる。メニューはマウスを押したときと、キーボードのクリックで開く。作り物の 2 つの項目は、押されたら名前を残して閉じる
    private let reposting = """
    const button = document.querySelectorAll('[data-engagement-action=retweet] button')[0];
    button.id = 'rt'; window.done = []; window.quiet = null;
    const open = () => {
      if (document.querySelector('[role=menu]')) return;
      document.body.insertAdjacentHTML('beforeend', `<div role=menu aria-labelledby=rt><div role=menuitem id=rp>${icons ? '<svg><use href="#icon-repost"></use></svg>' : ''}リポスト</div><div role=menuitem id=qt>${icons ? '<svg data-icon=icon-edit-line></svg>' : ''}引用</div></div>`);
      const menu = document.querySelector('[role=menu]');
      menu.querySelectorAll('[role=menuitem]').forEach(e => e.onclick = () => { done.push(e.id); window.quiet = menu.hasAttribute('data-app-quiet'); menu.remove(); });
    };
    button.addEventListener('mousedown', open);
    button.addEventListener('click', e => { if (!e.detail) open(); });
    const o = { bubbles: true, cancelable: true, button: 0, detail };
    button.dispatchEvent(new MouseEvent('mousedown', o));
    await new Promise(r => setTimeout(r, hold));
    button.dispatchEvent(new MouseEvent('mouseup', o)); button.dispatchEvent(new MouseEvent('click', o));
    await new Promise(r => setTimeout(r, 300));
    const menu = document.querySelector('[role=menu]');
    return [done.join(), window.quiet, !!menu, !!menu?.hasAttribute('data-app-quiet')]
    """

    /// クリックはすぐリポスト。メニューは見せない（仕様 6.5・1.3）
    @Test func clickingRepostRepostsAtOnce() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        let r = try await b.js(reposting, ["icons": true, "detail": 1, "hold": 0]) as? [Any]
        #expect(r?[0] as? String == "rp")
        #expect(r?[1] as? Bool == true)
        #expect(r?[2] as? Bool == false)
    }

    /// キーボードからのクリックと、見分けられないメニューでは、何も押さずにメニューを見せる
    @Test(arguments: [(true, 0), (false, 1)])
    func repostMenuStaysWhenUnsure(icons: Bool, detail: Int) async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        let r = try await b.js(reposting, ["icons": icons, "detail": detail, "hold": 0]) as? [Any]
        #expect(r?[0] as? String == "")
        #expect(r?[2] as? Bool == true)
        #expect(r?[3] as? Bool == false)
    }

    /// ダブルクリックしても 1 回だけ。リポストしてすぐ取り消すことはない（仕様 1.3「押し直さない」）
    @Test func doubleClickingRepostsOnce() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        _ = try await b.js(reposting, ["icons": true, "detail": 1, "hold": 0])
        let again = try await b.js("""
        const button = document.querySelector('#rt'), o = { bubbles: true, cancelable: true, button: 0, detail: 2 };
        button.dispatchEvent(new MouseEvent('mousedown', o)); button.dispatchEvent(new MouseEvent('mouseup', o)); button.dispatchEvent(new MouseEvent('click', o));
        await new Promise(r => setTimeout(r, 300));
        return [done.join(), !!document.querySelector('[role=menu]')]
        """) as? [Any]
        #expect(again?[0] as? String == "rp")
        #expect(again?[1] as? Bool == false)
    }

    /// 長押しのあとに押し込んでも、引用は 1 回だけ
    @Test func holdThenDeepPressQuotesOnce() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        try await b.js("""
        const button = document.querySelector('[data-engagement-action=retweet] button'), o = { bubbles: true, cancelable: true, button: 0, detail: 1 };
        button.dispatchEvent(new MouseEvent('mousedown', o));
        await new Promise(r => setTimeout(r, 650));
        button.dispatchEvent(new Event('webkitmouseforcedown', { bubbles: true }));
        button.dispatchEvent(new MouseEvent('mouseup', o)); button.dispatchEvent(new MouseEvent('click', o));
        """)
        try await b.settle()
        #expect(b.messages.filter { $0 == .quote("1000000000000000001") }.count == 1)
    }

    /// 長押しは引用。何も押さず、書き込み欄に任せる
    @Test func holdingRepostQuotes() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        let r = try await b.js(reposting, ["icons": true, "detail": 1, "hold": 650]) as? [Any]
        #expect(r?[0] as? String == "")
        #expect(r?[2] as? Bool == false)
        #expect(b.messages.contains(.quote("1000000000000000001")))
    }

    /// アイコンに乗ったまま窓を離れても、片づけを待たせない（仕様 6.17）
    @Test func staleHoverDoesNotBlockTidying() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        try await b.js("document.querySelector('[data-anchor-to-hovered-child] img').dispatchEvent(new MouseEvent('mouseover', { bubbles: true }))")
        #expect(try await b.js("return window.komado.isResting(0)") as? Bool == true)
    }

    private let quoting = "<div data-slot=embedded-tweet-frame><a href='/sample_user_5/status/1000000000000000099'>引用</a></div>"

    /// 引用された投稿ではなく、開いている投稿へ返信する
    @Test func replyToAnOpenedPostIgnoresTheQuote() async throws {
        let html = New.opened(0).replacing("<div id=stamp>", with: quoting + "<div id=stamp>")
        let b = try await ready(post, New.page([html]))
        _ = try await b.js(press, ["s": "#verbs [data-engagement-action=reply] button", "i": 0])
        try await b.settle()
        #expect(b.messages.contains(.compose(replyTo: "1000000000000000001")))
    }

    @Test func replyInAListIgnoresTheQuote() async throws {
        let b = try await ready("/home", New.page([New.row("tweet-1", New.post(0, quote: quoting))]))
        _ = try await b.js(press, ["s": "[data-engagement-action=reply] button", "i": 0])
        try await b.settle()
        #expect(b.messages.contains(.compose(replyTo: "1000000000000000001")))
    }

    @Test func rightClickOpensTheMenuOfThePost() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        let script = """
        let opened = 0;
        document.querySelector('[data-app-caret]').addEventListener('click', () => opened++);
        const shown = !document.querySelector(s).dispatchEvent(new MouseEvent('contextmenu', { bubbles: true, cancelable: true, button: 2, clientX: 99, clientY: 30 }));
        return [shown, opened === 1]
        """
        #expect(try await b.js(script, ["s": "[id$='-text']"]) as? [Bool] == [true, true])
        #expect(try await b.js(script, ["s": "[id$='-author'] a"]) as? [Bool] == [false, false])
    }

    @Test func picksATabByNumber() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        try await b.js("window.log = []; document.querySelectorAll('[role=tab]').forEach((e, i) => e.addEventListener('click', () => window.log.push(i)))")
        #expect(try await b.js("return window.komado.selectTab(2)") as? Bool == true)
        #expect(try await b.js("return window.komado.selectTab(0)") as? Bool == true) // もう選ばれている
        #expect(try await b.js("return window.komado.selectTab(9)") as? Bool == false)
        #expect(try await b.js("return window.log") as? [Int] == [2])
    }

    @Test func switchesToLatestWithOnePressEach() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        try await b.js("""
        window.log = [];
        document.querySelectorAll('[role=tab]').forEach(t => t.addEventListener('click', () => {
          window.log.push(t.dataset.pinnedTimeline);
          if (t.ariaSelected === 'true') document.body.insertAdjacentHTML('beforeend', '<div role=menu><div role=menuitemradio aria-checked=true>人気</div><div role=menuitemradio id=latest>最新</div></div>');
          document.querySelectorAll('[role=tab]').forEach(o => o.ariaSelected = String(o === t));
          document.querySelector('#latest')?.addEventListener('click', () => window.log.push('latest'));
        }))
        """)
        #expect(try await b.js("return window.komado.selectHome('following', 'recent')") as? Bool == true)
        #expect(try await b.js("return window.log") as? [String] == ["following", "following", "latest"])
    }

    @Test func listsAndProfileOpenWithoutTheMenuOfX() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        #expect(try await b.js("return window.komado.openLists()") as? Bool == false) // 自分の名前がまだ分からない
        b.config["ownName"] = "sample_user_9"
        try await b.js("window.komado.setConfig(c)", ["c": b.config])
        #expect(try await b.js("return await window.komado.openLists() && location.pathname") as? String == "/sample_user_9/lists")
        #expect(try await b.js("return window.komado.navigate('profile') && location.pathname") as? String == "/sample_user_9")
    }

    // MARK: 自動更新

    @Test func renewPassesThroughAnEmptyPageAndComesBack() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        try await b.js("""
        const list = document.querySelector('#list'), rows = [...list.children];
        window.went = []; window.before = history.length;
        addEventListener('popstate', () => { window.went.push(location.pathname); list.replaceChildren(...location.pathname === '/home' ? rows : []); });
        """)
        #expect(try await b.js("return window.komado.renew()") as? Bool == true)
        #expect(try await b.js("return window.went") as? [String] == ["/i/blank", "/home"])
        #expect(try await b.js("return history.length - window.before") as? Int == 0)
        try await b.settle()
        #expect(b.messages.filter { if case .route = $0 { true } else { false } } == [.route(.home, listID: nil)])
    }

    /// 通知の列の上に増えた行だけを、種類だけで知らせる。はじめからある行と、下へ送って出た古い行は知らせない
    @Test func onlyNewNoticesAreTold() async throws {
        let b = try await ready("/notifications", New.page([New.notice(1), New.notice(2)]))
        try await b.js("window.count = () => document.querySelectorAll('#list > li').forEach((e, i) => e.dataset.index = i); count(); document.body.append(document.createElement('i'))")
        try await Task.sleep(for: .milliseconds(400))
        let told = { b.messages.compactMap { if case .notices(let news) = $0 { news } else { nil } } }
        #expect(told().isEmpty)
        try await b.js("const old = document.querySelector('#list > li').cloneNode(true); old.dataset.key = 'notification-9'; document.querySelector('#list').append(old); count()")
        try await Task.sleep(for: .milliseconds(400))
        #expect(told().isEmpty)
        try await b.js("""
        const add = (key, inside) => { const e = document.querySelector('#list > li').cloneNode(true); e.dataset.key = 'notification-' + key; if (inside) e.innerHTML = inside; document.querySelector('#list').prepend(e); return e; };
        const a = add('a'); a.querySelector('svg').dataset.icon = 'icon-heart-fill'; a.querySelector('span').innerHTML = '<a href="/sample_user_3"><img alt=花></a><a href="/sample_user_3/status/1">作り物の文</a>'; const b = add('b'); b.querySelector('svg').dataset.icon = 'icon-repost-fill'; b.querySelector('span').innerHTML = '<a href="/sample_user_2"></a><a href="/sample_user_2"> 作り物\\n二 </a>さんがリポスト'; add('c', post); count();
        """, ["post": New.post(3)])
        for _ in 0..<50 where told().isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        #expect(told() == [[News(.reply, "作り物"), News(.repost, "作り物 二"), News(.like)]])
        // 見ていた行が全部押し出されるほど、まとめて届いたとき
        try await b.js("[...document.querySelectorAll('#list > li')].forEach((e, i) => e.dataset.key = 'notification-z' + i)")
        #expect(try await b.js("return window.komado.sift()") as? Bool == true)
        #expect(told().map(\.count) == [3, 6])
        // 上に別の行があっても、いちばん上と分かる
        try await b.js("const e = document.querySelector('#list > li').cloneNode(true); e.dataset.key = 'notification-y'; const tip = document.createElement('li'); tip.dataset.key = 'promoted-1'; document.querySelector('#list').prepend(tip, e); count()")
        #expect(try await b.js("return window.komado.sift()") as? Bool == true)
        #expect(told().map(\.count) == [3, 6, 1])
        // 「@ツイート」のタブでは見分けられない。アプリは件数だけを知らせる
        #expect(try await b.js("history.pushState(null, '', '/notifications/mentions'); return window.komado.sift()") as? Bool == false)
    }

    /// 今届いた会話の相手だけを返す。固定された古い会話と、文は返さない
    @Test func callersAreTheNewestChats() async throws {
        let b = try await ready("/i/chat", New.chat)
        try await b.js("""
        const root = [...document.querySelectorAll('main *')].find(e => e.shadowRoot).shadowRoot;
        const row = (i, name, when) => `<div data-testid=dm-conversation-item-${i}><a role=option><div id=_xchat-embed-${i}><span><span></span><b>${name}</b></span><span>${when}</span><span>今</span></div></a></div>`;
        root.firstElementChild.insertAdjacentHTML('beforeend', row(0, '作り物 一', '5時間') + row(1, ' 作り物 二 ', '2分') + row(2, '作り物 三', '10秒') + row(3, '作り物 四', '30分') + row(4, '作り物 五', '12月3日'));
        """)
        #expect(try await b.js("return window.komado.callers(1)") as? [String] == ["作り物 二"])
        #expect(try await b.js("return window.komado.callers(5)") as? [String] == ["作り物 二", "作り物 三"])
        #expect(b.messages.allSatisfy { if case .notices = $0 { false } else { true } })
    }

    /// 片づけは非公開の口を使う。macOS から消えたら、ここで分かる
    @Test func pageLivesOnAfterTidying() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        #expect(try await b.js("return window.komado.isResting(10000)") as? Bool == true)
        #expect(WKWebView.canReleaseSpare)
        await b.web.releaseSpare()
        try await Task.sleep(for: .seconds(1))
        try await b.js("window.kept = 1; document.querySelector('[role=article]').dispatchEvent(new MouseEvent('mousedown', { bubbles: true }))")
        #expect(try await b.js("return window.kept") as? Int == 1)
        #expect(try await b.js("return window.komado.isResting(10000)") as? Bool == false) // 触った直後は片づけない
        // マウスが動いただけでも待つ
        try await b.open("https://x.com/home", New.page([New.tweet(0)]))
        try await b.js("dispatchEvent(new MouseEvent('mousemove', { bubbles: true, movementX: 3 }))")
        #expect(try await b.js("return window.komado.isResting(0) && !window.komado.isResting(10000)") as? Bool == true)
    }

    /// WebKit は、プロセスの中のページが窓に入り直さないと、2 回目から何も手放さない（仕様 6.17）
    @Test func tidyingWorksEveryTime() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        try await b.js("window.told = 0; document.addEventListener('visibilitychange', () => told++); addEventListener('resize', () => told++)")
        for _ in 0..<3 {
            try await b.js("window.spare = Array.from({ length: 100 }, () => new WeakRef({}))")
            try await Task.sleep(for: .milliseconds(300))
            await b.web.releaseSpare()
            try await Task.sleep(for: .milliseconds(500))
            let left = try #require(try await b.js("return spare.filter(r => r.deref()).length") as? Int)
            #expect(left < 20)
        }
        #expect(try await b.js("return window.told") as? Int == 0) // ページには気付かせない
    }

    @Test func unreadCountsComeFromTheMenu() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        try await b.js("const a = document.querySelector('nav a[href=\"/notifications\"]'); a.setAttribute('aria-label', '通知（未読のお知らせ1,203件）'); a.insertAdjacentHTML('afterend', '<a href=\"/i/chat\" aria-label=チャット></a>'); window.komado.tally(); window.komado.tally(0)")
        #expect(!b.messages.contains { if case .unread = $0 { true } else { false } }) // 2 回続けて同じになるまで送らない
        try await b.js("window.komado.tally(0)")
        #expect(b.messages.filter { if case .unread = $0 { true } else { false } } == [.unread(notices: 1203, chats: 0)])
    }

    /// 取り直して戻った直後は、見出しの帯だけが先に出て、タブと一覧はあとから入る
    @Test(arguments: ["/notifications", "/sample_user_1/followers", "/sample_user_1"])
    func listArrivingAfterTheBarIsNeverHidden(path: String) async throws {
        let b = try await ready(path, New.page([New.notice(1)]))
        try await b.js("""
        const main = document.querySelector('main'), bar = '<div id=wrap><div id=head data-top-chrome><div id=row><button><img alt="@sample_user_9"></button><h1>題名</h1></div></div></div>', wait = () => new Promise(r => setTimeout(r, 60));
        main.innerHTML = bar;
        await wait();
        document.querySelector('#head').insertAdjacentHTML('beforeend', tabs);
        await wait();
        document.querySelector('#wrap').insertAdjacentHTML('beforeend', list);
        """, ["tabs": "<div role=tablist><button role=tab aria-selected=true>すべて</button></div>", "list": "<ul>\(New.notice(2))</ul>"])
        try await b.settle()
        #expect(try await b.js("return ['li', '[role=tab]', '#row'].map(s => document.querySelector(s).offsetHeight > 0)") as? [Bool] == [true, true, false])
    }

    @Test func newPostsRowIsPressedByTheApp() async throws {
        let b = try await ready("/home", New.page([New.news, New.tweet(0)]), ["autoRefresh": true])
        #expect(try await b.hiddenKeys() == ["leading-row"])
        #expect(try await b.js("let hits = 0; window.hits = () => hits; document.querySelector('li button').addEventListener('click', e => { hits++; e.target.closest('li').remove(); }); window.komado.refresh(1e9); return hits") as? Int == 0)
        try await b.settle()
        #expect(b.messages.contains(.refresh(quick: true))) // アプリが写しを重ねてから、renew で押す。何もない画面は通らない
        #expect(try await b.js("window.went = 0; addEventListener('popstate', () => window.went++); return await window.komado.renew(true) && window.hits() === 1 && window.went === 0") as? Bool == true)
    }

    /// 押しても消えない行を押し続けない（ずっと写しのままになる）。写しの間に送り始めた人を、上へ引き戻さない
    @Test func newPostsNeverTrapTheReader() async throws {
        let b = try await ready("/home", New.page([New.news] + (0..<30).map { New.tweet($0) }), ["autoRefresh": true])
        #expect(try await b.js("window.hits = 0; document.querySelector('li button').addEventListener('click', () => window.hits++); const ok = await window.komado.renew(true); return ok && window.hits === 1 && !window.komado.refresh()") as? Bool == true)
        try await b.open("https://x.com/home", New.page([New.news] + (0..<30).map { New.tweet($0) }))
        let y = try await b.js("document.querySelector('li button').addEventListener('click', e => { e.target.closest('li').remove(); setTimeout(() => { dispatchEvent(new WheelEvent('wheel')); scrollTo(0, 600); }, 30); }); await window.komado.renew(true); await new Promise(r => setTimeout(r, 2500)); return scrollY") as? Int
        #expect(y == 600)
    }

    /// 名前は書いた人が決められる。似た文字のボタンは押さない
    @Test func autoRefreshNeverPressesLookalikes() async throws {
        let b = try await ready("/notifications", New.page([New.person(2, "1 件を表示"), New.notice(1)]), ["autoRefresh": true])
        #expect(try await b.js("let hits = 0; document.querySelectorAll('button').forEach(e => e.addEventListener('click', () => hits++)); window.komado.refresh(1e9); return hits") as? Int == 0)
    }

    @Test func newPostsRowStaysWithoutAutoRefresh() async throws {
        let b = try await ready("/home", New.page([New.news, New.tweet(0)]), ["autoRefresh": false])
        #expect(try await b.hiddenKeys() == [])
    }

    // MARK: 戻す・送り直す

    @Test func removingTheLastMuteBringsBackPartOfATalk() async throws {
        let talk = New.row("home-conversation-1", New.post(0) + New.post(1, "見たくない言葉", user: 2))
        let b = try await ready("/home", New.page([talk]), mute("見たくない"))
        let gone = "return [...document.querySelectorAll('[role=article]')].map(e => e.hasAttribute('data-app-gone'))"
        #expect(try await b.js(gone) as? [Bool] == [false, true])
        b.config["mutes"] = [Any]()
        try await b.js("window.komado.setConfig(config)", ["config": b.config])
        #expect(try await b.js(gone) as? [Bool] == [false, false])
    }

    @Test func listNameIsSentAgainAfterComingBack() async throws {
        let b = try await ready("/i/lists/1000000000000000001", New.page([New.tweet(0)], before: "<h1>作り物のリスト</h1>"))
        try await b.settle()
        let names = { b.messages.filter { if case .listName = $0 { true } else { false } }.count }
        #expect(names() == 1)
        for path in [post, "/i/lists/1000000000000000001"] {
            try await b.js("history.pushState(null, '', path); document.querySelector('main').append(document.createElement('i'))", ["path": path])
            try await b.settle()
        }
        #expect(names() == 2)
    }

    /// 並び順が見つからなければ、見えないメニューを残さない
    @Test func failedSortLeavesNoInvisibleMenu() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        let result = try await b.js("""
        window.keys = 0;
        window.setTimeout = work => { const c = new MessageChannel(); c.port1.onmessage = work; c.port2.postMessage(0); }; // 4 秒を待たない
        addEventListener('keydown', e => { if (e.key === 'Escape') window.keys++; });
        document.querySelector('[data-pinned-timeline=following]').addEventListener('click', e => {
          document.querySelectorAll('[role=tab]').forEach(t => t.setAttribute('aria-selected', t === e.currentTarget));
          document.querySelector('[role=menu]') ?? document.body.insertAdjacentHTML('beforeend', '<div role=menu><div role=menuitemradio>知らない言葉</div></div>');
        });
        const done = await window.komado.selectHome('following', 'recent');
        return [done, !!document.querySelector('[data-app-quiet]'), window.keys === 1];
        """) as? [Bool]
        #expect(result == [false, false, true])
    }

    // MARK: アイコンの長押し・押し込み

    private func peeks(_ b: SampleBrowser) -> [String?] { b.messages.compactMap { if case .peek(let name, _) = $0 { .some(name) } else { nil } } }

    /// アイコンの上で、決めた合図を順に出す
    private func face(_ b: SampleBrowser, _ types: String...) async throws {
        try await b.js("const face = document.querySelector('[data-app-face2] img'); for (const t of types) face.dispatchEvent(new MouseEvent(t, { bubbles: true, cancelable: true, button: 0 }))", ["types": types])
    }

    @Test func restingOnAFaceIsLeftToX() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        try await b.js("window.seen = 0; document.querySelector('#list').addEventListener('mouseover', () => window.seen++)")
        try await face(b, "pointerover", "mouseover")
        try await Task.sleep(for: .milliseconds(900))
        #expect(peeks(b) == [])
        #expect(try await b.js("return window.seen") as? Int == 1)
    }

    @Test func holdingAFaceOpensOnceWithoutMoving() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        try await b.js("window.hits = 0; document.querySelector('#list').addEventListener('click', e => { e.preventDefault(); window.hits++; })")
        try await face(b, "mouseover", "mousedown")
        try await Task.sleep(for: .milliseconds(200))
        #expect(peeks(b) == [])
        try await Task.sleep(for: .milliseconds(600))
        #expect(peeks(b) == ["sample_user_1"])
        try await face(b, "mouseup", "click")
        #expect(try await b.js("return window.hits") as? Int == 0)
        // 離れたら閉じる
        try await b.js("document.querySelector('[id$=\"-text\"]').dispatchEvent(new MouseEvent('mouseover', { bubbles: true }))")
        try await b.settle()
        #expect(peeks(b) == ["sample_user_1", nil])
    }

    @Test func aShortClickOnAFaceStillOpensTheProfile() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        try await b.js("window.hits = 0; document.querySelector('#list').addEventListener('click', e => { e.preventDefault(); window.hits++; })")
        try await face(b, "mouseover", "mousedown", "mouseup", "click")
        try await Task.sleep(for: .milliseconds(800))
        #expect(peeks(b) == [])
        #expect(try await b.js("return window.hits") as? Int == 1)
    }

    @Test func leavingAFaceWhileHoldingOpensNothing() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        try await face(b, "mouseover", "mousedown")
        try await b.js("document.querySelector('[id$=\"-text\"]').dispatchEvent(new MouseEvent('mouseover', { bubbles: true }))")
        try await Task.sleep(for: .milliseconds(800))
        #expect(peeks(b) == [])
    }

    /// 人物の札。X の部品は残し、並びと見た目だけを変える
    @Test func thePersonCardIsOurs() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        for (html, cover) in [(New.card(), ["banner"]), (New.card(banner: false, follow: "フォロー"), [])] {
            try await b.js("document.querySelector('[data-base-ui-portal]')?.remove(); document.body.insertAdjacentHTML('beforeend', html)", ["html": html])
            for _ in 0..<60 where try await b.count("[data-app-vcard2]") == 0 { try await Task.sleep(for: .milliseconds(50)) }
            for (name, ids) in [("vcard2", ["card"]), ("vcover", cover), ("vbody", ["cardbody"]), ("vtop", ["cardtop"]), ("vface", ["cardface"]), ("vnames", ["cardnames"]), ("vabout", ["cardabout"]), ("deed", ["dm", "follow"])] {
                #expect(try await b.marked(name) == ids, "\(name)")
            }
            #expect(try await b.js("return ['dm', 'follow', 'mutual', 'cardcounts', 'cardabout', 'brief'].map(id => document.getElementById(id).offsetHeight > 0)") as? [Bool] == [true, true, true, true, true, false])
            #expect(try await b.js("return getComputedStyle(document.querySelector('#cardface')).backgroundColor") as? String != "rgba(0, 0, 0, 0)")
            // 名前はアイコンの横。ボタンは名前に重ならない
            #expect(try await b.js("const at = id => document.getElementById(id).getBoundingClientRect(); return at('cardnames').left >= at('cardface').right && at('follow').bottom <= at('cardnames').top + 5 && at('follow').right <= at('card').right") as? Bool == true)
        }
        #expect(try await b.js("return document.querySelector('#follow').hasAttribute('data-app-solid')") as? Bool == true)
    }

    /// 写真の拡大。黒い幕をなくし、写真はボタンにかぶらず、返信はこちらの書き込み欄で開く
    @Test func thePhotoViewerIsOurs() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)], theme: "light"))
        try await b.js("history.pushState(null, '', '/sample_user_3/status/1000000000000000009/photo/1'); document.body.insertAdjacentHTML('beforeend', html); document.querySelector('#shot').src = URL.createObjectURL(new Blob(['<svg xmlns=\"http:' + '//www.w3.org/2000/svg\" width=\"900\" height=\"1600\"><rect width=\"900\" height=\"1600\" fill=\"teal\"/></svg>'], { type: 'image/svg+xml' }))", ["html": New.viewer])
        for _ in 0..<60 where try await b.count("[data-app-viewer]") == 0 { try await Task.sleep(for: .milliseconds(50)) }
        for (name, ids) in [("viewer", ["viewer"]), ("stage", ["stage"]), ("dockbar", ["foot"]), ("deck", ["deck"]), ("knob", ["shut", "dots"])] { #expect(try await b.marked(name) == ids, "\(name)") }
        #expect(try await b.js("return getComputedStyle(document.querySelector('#viewer')).backgroundColor") as? String != "rgb(0, 0, 0)")
        #expect(try await b.js("const at = id => document.getElementById(id).getBoundingClientRect(), p = at('shot'); return p.top >= at('x').bottom && p.bottom <= at('deck').top && p.left >= 0 && p.right <= innerWidth") as? Bool == true)
        // X が帯だけ暗い色で描いても、白い帯に白いアイコンを置かない
        let ink = { (id: String) in try await b.js("return getComputedStyle(document.querySelector('\(id) svg')).color.match(/[\\d.]+/g).slice(0, 3).join()") as? String }
        #expect(try await ink("#share") == ink("#x"))
        // 次の写真へ移って X が帯を作り直しても、公式の見た目に戻らない
        try await b.js("const foot = document.querySelector('#foot'); foot.replaceWith(Object.assign(foot.cloneNode(true), { id: 'foot2' })); document.querySelectorAll('#foot2, #foot2 *').forEach(e => [...e.attributes].forEach(a => a.name.startsWith('data-app-') && e.removeAttribute(a.name)))")
        for _ in 0..<60 where try await b.count("[data-app-deck]") == 0 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(try await b.marked("dockbar") == ["foot2"])
        #expect(try await b.marked("deck") == ["deck"])
        // いいね済みの色は残す
        #expect(try await b.js("return getComputedStyle(document.querySelector('#heart svg')).color") as? String == "rgb(249, 24, 128)")
        // 書き込み欄は一覧の上に出るので、返信を押したら拡大は閉じる
        try await b.js("document.querySelector('#x').onclick = () => { history.back(); document.querySelector('#layer').remove(); }; document.querySelector('#answer').click()")
        #expect(try await b.js("return window.komado.shut()") as? Bool == true) // アプリが、書き込み欄を出す前に呼ぶ
        #expect(try await b.js("return window.komado.shut()") as? Bool == false) // 2 回戻らない
        try await b.settle()
        #expect(b.messages.contains(.compose(replyTo: "1000000000000000009")))
        #expect(b.messages.last { if case .viewing = $0 { true } else { false } } == .viewing(false))
        #expect(try await b.count("[data-app-on=home]") == 1)
    }

    /// 拡大でページが窓いっぱいに広がり、また戻るまで、後ろの一覧の幅は変わらない。X に組み直されると、見ていた位置が動く
    @Test func theListStaysPutWhileViewing() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)], theme: "light"))
        let width = { try await b.js("return document.querySelector('#list').getBoundingClientRect().width") as? Double }
        let usual = try await width(), frame = b.web.frame
        try await b.js("window.widths = []; new ResizeObserver(() => widths.push(document.querySelector('#list').getBoundingClientRect().width)).observe(document.querySelector('#list')); history.pushState(null, '', '/sample_user_3/status/1000000000000000009/photo/1'); document.body.insertAdjacentHTML('beforeend', html)", ["html": New.viewer])
        for _ in 0..<60 where !b.messages.contains(.viewing(true)) { try await Task.sleep(for: .milliseconds(50)) }
        b.web.setFrameSize(NSSize(width: frame.width * 3, height: frame.height))
        for _ in 0..<60 where try await b.js("return innerWidth") as? Double == Double(frame.width) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(try await width() == usual)
        try await b.js("history.back(); document.querySelector('#layer').remove()")
        for _ in 0..<60 where !b.messages.contains(.viewing(false)) { try await Task.sleep(for: .milliseconds(50)) }
        // すぐ閉じると、広がったときの合図があとから届く。戻ったと取り違えない
        try await b.js("dispatchEvent(new Event('resize'))")
        #expect(try await width() == usual)
        b.web.setFrameSize(frame.size)
        for _ in 0..<60 where try await b.count("[data-app-viewing]") == 1 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(try await b.count("[data-app-viewing]") == 0)
        #expect(try await b.js("return [...new Set(widths)].length") as? Int == 1)
    }

    /// 拡大は、広がって形が決まるまで見せない。X が途中で動かした写真が見えると、ちらつく
    @Test func theViewerIsShownOnlyOnceItHasSettled() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)], theme: "light")), frame = b.web.frame
        // 描かれるたびに、見えている写真の場所を控える。サンプルでは画像を読み込まないので、大きさを持たせる
        try await b.js("""
        window.seen = []; window.empty = 0;
        const look = () => {
          const shot = document.querySelector('#shot'), list = document.querySelector('[data-app-frame]');
          if (shot && document.documentElement.hasAttribute('data-app-seen')) { const r = shot.getBoundingClientRect(), at = [r.x, r.y, r.width].map(Math.round).join(); if (seen.at(-1) !== at) seen.push(at); }
          if (innerWidth === usual && getComputedStyle(list).visibility === 'hidden') empty++;
        }, usual = innerWidth;
        setInterval(look, 8); // 画面に出ていない窓では、描画に合わせた待ちが進まない
        history.pushState(null, '', '/sample_user_3/status/1000000000000000009/photo/1'); document.body.insertAdjacentHTML('beforeend', html);
        document.querySelector('#shot').style.minWidth = '300px'
        """, ["html": New.viewer])
        for _ in 0..<60 where !b.messages.contains(.viewing(true)) { try await Task.sleep(for: .milliseconds(20)) }
        #expect(try await b.count("[data-app-seen]") == 0)
        #expect(try await b.js("return getComputedStyle(document.querySelector('#viewer')).opacity") as? String == "0")
        // 写真が届いていても、広がるまでは見せない
        try await Task.sleep(for: .milliseconds(300))
        #expect(try await b.count("[data-app-seen]") == 0)
        b.web.setFrameSize(NSSize(width: frame.width * 3, height: frame.height))
        try await b.js("let n = 0; const move = setInterval(() => { document.querySelector('#shot').style.translate = `${++n * 9}px`; if (n === 5) clearInterval(move); }, 30)")
        for _ in 0..<60 where try await b.count("[data-app-seen]") == 0 { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .milliseconds(250))
        #expect(try await b.js("return seen.length") as? Int == 1)
        #expect(try await b.js("return empty") as? Int == 0)
        // 閉じ始めたら、もう見せない
        try await b.js("history.back()")
        for _ in 0..<60 where !b.messages.contains(.viewing(false)) { try await b.js("document.body.append(document.createElement('i'))"); try await Task.sleep(for: .milliseconds(50)) }
        #expect(try await b.count("[data-app-seen]") == 0)
    }

    /// 投稿の画面から、その返信の写真を開いたとき。横の列の返信は、後ろの投稿ではなく、写真の投稿へ
    @Test func replyingBesideAPhotoGoesToThatPost() async throws {
        let b = try await ready("/sample_user_1/status/1000000000000000001", New.page([New.tweet(1)]))
        try await b.js("""
        history.pushState(null, '', '/sample_user_3/status/1000000000000000009/photo/1'); document.body.insertAdjacentHTML('beforeend', html);
        const row = document.querySelector('[data-app-frame] li[data-key]').cloneNode(true); row.id = 'beside'; row.querySelector('[data-href]').removeAttribute('data-href'); document.querySelector('#viewer').append(row);
        """, ["html": New.viewer])
        try await b.settle()
        try await b.js("document.querySelector('#beside [data-engagement-action=reply] button').click()")
        try await b.settle()
        #expect(b.messages.contains(.compose(replyTo: "1000000000000000009")))
    }

    /// 写真が届かないときは X の見た目に戻し、ページが動くたびに開け閉めを繰り返さない
    @Test func aViewerWithoutAPhotoIsGivenUpOnce() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        try await b.js("history.pushState(null, '', '/sample_user_3/status/1000000000000000009/photo/1'); document.body.insertAdjacentHTML('beforeend', html); document.querySelector('#shot').remove()", ["html": New.viewer])
        for _ in 0..<80 where !b.messages.contains(.viewing(false)) { try await Task.sleep(for: .milliseconds(50)) }
        for _ in 0..<5 { try await b.js("document.querySelector('#viewer').append(document.createElement('i'))"); try await Task.sleep(for: .milliseconds(50)) }
        #expect(b.messages.filter { if case .viewing = $0 { true } else { false } } == [.viewing(true), .viewing(false)])
        #expect(try await b.js("return getComputedStyle(document.querySelector('#viewer')).opacity") as? String == "1")
    }

    /// 中身がまだの札や、ほかの板には触らない
    @Test func otherPanelsAreLeftAlone() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        try await b.js("document.body.insertAdjacentHTML('beforeend', '<div data-base-ui-portal><div data-open data-side=bottom><div data-base-ui-focusable><div><div><a href=\"/sample_user_3\"><img></a></div></div></div></div></div>')")
        try await b.settle()
        #expect(try await b.count("[data-app-vcard2], [data-app-vbody]") == 0)
    }

    @Test func theProfileCardHidesOnlyWhileThePostsAreShown() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        try await b.js("document.body.insertAdjacentHTML('beforeend', '<div data-base-ui-portal><div data-open data-side=bottom role=presentation><div id=theirs data-open data-side=bottom data-base-ui-focusable>人物</div></div></div>')")
        try await b.settle()
        let seen = "return getComputedStyle(document.querySelector('#theirs')).visibility"
        #expect(try await b.js(seen) as? String == "visible")
        try await face(b, "mouseover", "mousedown", "webkitmouseforcedown")
        #expect(try await b.js(seen) as? String == "hidden")
        try await b.js("document.querySelector('[id$=\"-text\"]').dispatchEvent(new MouseEvent('mouseover', { bubbles: true }))")
        #expect(try await b.js(seen) as? String == "visible")
    }

    @Test func pressingDeepOnAFaceOpensAtOnceWithoutMoving() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        let stopped = try await b.js("""
        const face = document.querySelector('[data-app-face2] img'), go = (type, e = face) => !e.dispatchEvent(new MouseEvent(type, { bubbles: true, cancelable: true, button: 0 }));
        window.hits = 0;
        document.querySelector('#list').addEventListener('click', e => { e.preventDefault(); window.hits++; });
        const first = go('webkitmouseforcewillbegin');
        go('mousedown'); go('webkitmouseforcedown'); go('mouseup');
        return [first, go('click'), window.hits === 0]
        """) as? [Bool]
        #expect(stopped == [true, true, true])
        try await Task.sleep(for: .milliseconds(100))
        #expect(peeks(b) == ["sample_user_1"])
        // 次のふつうのクリックは、いつもどおりプロフィールへ
        #expect(try await b.js("const face = document.querySelector('[data-app-face2] img'); for (const t of ['mousedown', 'click']) face.dispatchEvent(new MouseEvent(t, { bubbles: true, cancelable: true, button: 0 })); return window.hits") as? Int == 1)
    }

    @Test func pressingDeepElsewhereIsLeftToTheMac() async throws {
        let b = try await ready("/home", New.page([New.tweet(0)]))
        #expect(try await b.js("const e = document.querySelector('[id$=\"-text\"]'); const on = t => e.dispatchEvent(new MouseEvent(t, { bubbles: true, cancelable: true })); const free = on('webkitmouseforcewillbegin'); on('webkitmouseforcedown'); return free") as? Bool == true)
        try await b.settle()
        #expect(peeks(b) == [])
    }

    @Test func peekShowsThreeOwnPosts() async throws {
        let b = SampleBrowser(script: Peek.script)
        let rows = [New.row("tweet-9", New.post(9, "固定", social: true)), New.ad(8), New.row("tweet-7", New.post(7, "ほかの人", user: 2))] + (1...4).map { New.tweet($0, "投稿\($0)") }
        try await b.open("https://x.com/sample_user_1", New.page(rows))
        #expect(try #require(try await b.js("return window.komado.show('sample_user_1', true)") as? Double) > 50)
        #expect(try await b.js("return [...document.querySelectorAll('[data-app-says]')].map(e => e.textContent)") as? [String] == ["投稿1", "投稿2", "投稿3"])
        #expect(try await b.count("[data-app-peek] button") == 0)
    }

    // MARK: 書き込み欄

    private func writing(_ html: String) async throws -> SampleBrowser {
        let b = SampleBrowser(script: Composer.script)
        try await b.open("https://x.com/compose/post", html)
        _ = try await b.js("return window.komado.dress()")
        return b
    }

    /// X は開いたままの札を使い回し、閉じた直後も前の返信先を覚えている。違う相手への返信を書かせない
    @Test(arguments: [(50, true), (100_000, false)])
    func movingInsideNeverKeepsTheOldReply(_ forgets: Int, _ opens: Bool) async throws {
        let b = try await writing(New.compose())
        try await b.js("""
        const sheet = document.querySelector('[role=dialog]'), spot = Object.assign(document.createElement('div'), { id: 'quoted' });
        addEventListener('popstate', () => {
          const now = performance.now(), id = /in_reply_to=(\\d+)/.exec(location.search)?.[1];
          if (location.pathname === '/home') { sheet.remove(); window.left = now; return; }
          if (sheet.isConnected) return;
          if (!spot.isConnected && !sheet.contains(spot) || now - (window.left ?? 0) > forgets) {
            spot.innerHTML = `<div><div data-post-avatar></div></div><a href="/sample_user_1/status/${id}"></a>`;
            if (id) sheet.querySelector('form').prepend(spot); else spot.remove();
          }
          document.body.append(sheet);
        });
        """, ["forgets": forgets])
        #expect(try await b.js("return await window.komado.go('/intent/tweet?in_reply_to=1')") as? Bool == true)
        #expect(try await b.count("[role=dialog] [data-post-avatar]") == 1)
        #expect(try await b.js("return await window.komado.go('/intent/tweet?in_reply_to=2')") as? Bool == opens)
        if opens { #expect(try await b.js("return document.querySelector('#quoted a').getAttribute('href')") as? String == "/sample_user_1/status/2") }
        #expect(try await b.js("return await window.komado.go('/compose/post')") as? Bool == opens)
        if opens { #expect(try await b.count("[role=dialog] [data-post-avatar]") == 0) }
    }

    /// 引用も同じ欄で書く。前の返信先や引用を残さない（仕様 6.4）
    @Test func quotingMovesInsideWithoutLeftovers() async throws {
        let b = try await writing(New.compose())
        try await b.js("""
        const sheet = document.querySelector('[role=dialog]');
        addEventListener('popstate', () => {
          if (location.pathname === '/home') { sheet.remove(); return; }
          sheet.querySelectorAll('#spot, article').forEach(e => e.remove());
          const reply = /in_reply_to=(\\d+)/.exec(location.search)?.[1], quote = /quote_tweet_id=(\\d+)/.exec(location.search)?.[1];
          if (reply) sheet.querySelector('form').insertAdjacentHTML('afterbegin', `<div id=spot><div><div data-post-avatar></div></div><article>引用のある返信先</article></div>`);
          if (quote) sheet.querySelector('#line').insertAdjacentHTML('afterend', `<article><div data-post-avatar></div><a href="/sample_user_1/status/${quote}">引用</a></article>`);
          document.body.append(sheet);
        });
        """)
        let state = "return [document.querySelectorAll('#spot').length, document.querySelectorAll('#line ~ article').length]"
        for (path, want) in [("/compose/post?quote_tweet_id=5", [0, 1]), ("/intent/tweet?in_reply_to=2", [1, 0]), ("/compose/post?quote_tweet_id=6", [0, 1]), ("/compose/post", [0, 0])] {
            #expect(try await b.js("return await window.komado.go(p)", ["p": path]) as? Bool == true)
            #expect(try await b.js(state) as? [Int] == want)
            _ = try await b.js("return window.komado.dress()")
            #expect(try await b.count("[data-app-quotecard]") == want[1])
        }
    }

    @Test func composerPartsAreFound() async throws {
        let b = try await writing(New.compose())
        for (name, id) in [("closecompose", "close"), ("drafts", "drafts"), ("sendbutton", "send"), ("finish", "finish"), ("plus", "more"), ("tools", "tools"), ("foot", "foot"), ("line", "line")] {
            #expect(try await b.marked(name) == [id])
        }
        #expect(try await b.count("[data-app-fresh]") == 1)
        #expect(try await b.count("[data-app-reply]") == 0)
    }

    /// 道具はよく使う 3 つと、残りを開く X の「もっと見る」だけ。少なければ全部を並べる
    @Test func onlyTheMainToolsAreShown() async throws {
        let seen = "return [...document.querySelectorAll('#tools > *')].filter(e => e.offsetWidth).map(e => e.id)"
        #expect(try await writing(New.compose(tools: 7)).js(seen) as? [String] == ["tool1", "tool2", "tool3", "more3"])
        #expect(try await writing(New.compose()).js(seen) as? [String] == ["tool1", "tool2"])
        // X は道具の列を、中身で幅が決まらない箱にしている。つぶれて重ならないこと
        for tools in [2, 7] {
            let apart = "const at = [...document.querySelectorAll('#foot button')].map(e => e.getBoundingClientRect()).filter(r => r.width); return at.length > 2 && at.every((r, i) => r.width >= 20 && r.left >= 0 && (!i || r.left >= at[i - 1].right - .5))"
            #expect(try await writing(New.compose(tools: tools)).js(apart) as? Bool == true, "\(tools)")
        }
    }

    @Test func composerTakesTheBackdrop() async throws {
        let b = try await writing(New.compose()), ask = "return getComputedStyle(document.querySelector('[data-composer]')).backgroundColor"
        #expect(try await b.js(ask) as? String == "rgb(255, 255, 255)")
        _ = try await b.js("return window.komado.paint(['rgb(230 240 250)', 'rgb(20 30 40)'])")
        #expect(try await b.js(ask) as? String == "rgb(230, 240, 250)")
        _ = try await b.js("return window.komado.paint([])")
        #expect(try await b.js(ask) as? String == "rgb(255, 255, 255)")
    }

    /// 「下書き」は書く前だけ。「もっと見る」のメニューには、その分だけ場所を空ける
    @Test func draftsAndMenusGetOutOfTheWay() async throws {
        let shows = "return document.querySelector('#drafts').offsetHeight > 0"
        let b = try await writing(New.compose().replacing("<textarea>", with: "<textarea placeholder=いまどうしてる>"))
        #expect(try await b.js(shows) as? Bool == true)
        let low = try #require(try await b.js("return window.komado.dress()") as? Double)
        let high = try #require(try await b.js("document.body.insertAdjacentHTML('beforeend', '<div role=menu style=\"position:fixed\"><div role=menuitem>投票</div></div>'); return window.komado.dress()") as? Double)
        #expect(high > low + 20 && high < 300)
        // 長く書いていても、メニューを開いて縮まない
        let tall = try #require(try await b.js("document.querySelector('form').style.setProperty('min-height', '700px', 'important'); return window.komado.dress()") as? Double)
        #expect(tall >= 700)
        _ = try await b.js("document.querySelector('textarea').value = '書きかけ'")
        #expect(try await b.js(shows) as? Bool == false)
    }

    @Test func replyShowsWhoItIsFor() async throws {
        let b = try await writing(New.compose(quoted: true))
        #expect(try await b.count("[data-app-reply]") == 1)
        #expect(try await b.marked("quoted") == ["quoted"])
    }

    @Test(arguments: [("", false), ("  ", false), ("書きかけ", true)])
    func knowsWhetherADraftExists(text: String, want: Bool) async throws {
        #expect(try await writing(New.compose(text: text)).js("return window.komado.hasDraft()") as? Bool == want)
    }

    /// 書き始めると X が「＋」と文字数の輪を足す。道具と送信のボタンは、大きさも位置も変わらない
    @Test func typingNeverMovesTheButtons() async throws {
        let b = try await writing(New.compose())
        #expect(try await b.js("""
        const finish = document.querySelector('#finish'), where = () => { window.komado.dress(); return JSON.stringify([...document.querySelectorAll('#tools button, #send')].map(e => { const r = e.getBoundingClientRect(); return [r.x, r.y, r.width, r.height]; })); };
        finish.firstElementChild.remove();
        const before = where();
        finish.insertAdjacentHTML('afterbegin', '<div style="display:flex;width:53px"><div role=progressbar>-12</div></div><span style="transform:scale(.5)"><button><svg width=20 height=20></svg></button></span>');
        const plus = finish.querySelector('button').getBoundingClientRect();
        return where() === before && plus.width > 0;
        """) as? Bool == true)
        #expect(try await b.js("const a = document.querySelector('#finish').getBoundingClientRect(), k = document.querySelector('#tools').getBoundingClientRect(); return k.right <= a.left && a.right <= innerWidth") as? Bool == true)
    }

    @Test func pickersGetRoomWhileOpen() async throws {
        let b = try await writing(New.compose())
        let closed = try #require(try await b.js("return window.komado.dress()") as? Double)
        #expect(closed < 400)
        #expect(try #require(try await b.js("document.body.insertAdjacentHTML('beforeend', '<div role=grid id=emoji></div>'); return window.komado.dress()") as? Double) >= 560)
        #expect(try await b.js("document.querySelector('#emoji').remove(); return window.komado.dress()") as? Double == closed)
    }

    @Test func savingOrDiscardingPressesTheButtonOfX() async throws {
        let b = try await writing(New.compose(text: "書きかけ"))
        let closed = try await b.js("return window.komado.dress()") as? Double
        try await b.js("document.body.insertAdjacentHTML('beforeend', html); window.hits = []; document.querySelectorAll('#ask button').forEach(e => e.onclick = () => window.hits.push(e.textContent))", ["html": New.ask()])
        #expect(try await b.js("return window.komado.asks() && document.querySelector('#ask').offsetHeight === 0") as? Bool == true)
        #expect(try await b.js("return window.komado.dress()") as? Double == closed)
        #expect(try await b.js("window.komado.answer('save'); window.komado.answer('discard'); return window.hits") as? [String] == ["保存", "破棄"])
    }

    @Test func keepWritingClosesTheQuestionWithEscape() async throws {
        let b = try await writing(New.compose(text: "書きかけ") + New.ask())
        #expect(try await b.js("let key = ''; document.querySelector('[data-nested]').addEventListener('keydown', e => key = e.key); window.komado.stay(); return key") as? String == "Escape")
    }

    @Test func otherQuestionsAreLeftAlone() async throws {
        let b = try await writing(New.compose(text: "書きかけ") + New.ask("消す"))
        #expect(try await b.js("return window.komado.asks() || window.komado.answer('discard') || window.komado.stay()") as? Bool == false)
    }
}
