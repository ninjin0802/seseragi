// 差し込むスクリプトのテスト（仕様 14.1）
import Foundation
import Testing
@testable import Komado

@Suite(.serialized)
struct PageTests {
    private func mute(_ pattern: String, kind: String = "word", expiresAt: String? = nil, id: String = "m") -> [String: Any] {
        ["id": id, "kind": kind, "pattern": pattern, "expiresAt": expiresAt as Any? ?? NSNull()]
    }

    @Test func packsPostsAndHidesOnlyAds() async throws {
        let b = SampleBrowser()
        try await b.open("https://x.com/home", Sample.page([SamplePost(), SamplePost(ad: true), SamplePost(video: true)]))
        #expect(try await b.hidden() == [1])
        #expect(try await b.height(1) == 1)
        let packed = try await b.height(0)
        #expect(b.messages.contains(.route(.home, listID: nil)))
        #expect(b.messages.contains(.selfLinks(profile: "/sample_user_1")))
        #expect(b.messages.contains(.home(.forYou, names: ["おすすめ", "フォロー中", "作り物の題"], index: 0)))
        #expect(b.messages.contains(.theme(dark: true)))
        #expect(b.messages.contains(.stats(ads: 1, mutes: 0)))
        #expect(b.refused == 0)
        #expect(try await b.count("header[data-app-gone], [data-testid=sidebarColumn][data-app-gone]") == 2)
        // 止めると、印も高さも元に戻る
        try await b.js("window.komado.disable()")
        #expect(try await b.count("[data-app-post], [data-app-hide], [data-app-gone], [data-app-on]") == 0)
        #expect(Double(try await b.height(0)) / Double(packed) >= 1.5)
    }

    @Test func laterRowsAndReusedRowsAreJudgedAgain() async throws {
        let b = SampleBrowser()
        b.config["mutes"] = [mute("ネタバレ")]
        try await b.open("https://x.com/home", Sample.page([SamplePost(), SamplePost(text: "ネタバレです")]))
        #expect(try await b.hidden() == [1])
        try await b.js("document.querySelectorAll('[data-testid=tweetText]')[0].textContent = 'ネタバレに変わった'; document.querySelectorAll('[data-testid=tweetText]')[1].textContent = 'ふつう'")
        try await b.settle()
        #expect(try await b.hidden() == [0])
        try await b.js("document.querySelector('#list').insertAdjacentHTML('beforeend', html)", ["html": Sample.post(9, SamplePost(ad: true))])
        try await b.settle()
        #expect(try await b.hidden() == [0, 2])
    }

    @Test func muteRules() async throws {
        let b = SampleBrowser()
        b.config["mutes"] = [mute("ｃａｆｅ"), mute("第\\d+話.*感想", kind: "regex"), mute("切れた", expiresAt: "2020-01-01T00:00:00Z"),
                             mute("引用の中"), mute("🍣"), mute("(", kind: "regex", id: "bad")]
        let texts = ["Cafeに行く", "第12話の感想", "切れたルール", "ふつう", "<img alt=🍣>を食べる", "感想 第12話"]
        var posts = texts.map { SamplePost(text: $0) }
        posts.append(SamplePost(quote: "これは引用の中の文"))
        try await b.open("https://x.com/home", Sample.page(posts))
        #expect(try await b.hidden() == [0, 1, 4, 6])
        #expect(b.messages.contains(.ruleError(id: "bad", reason: "invalid")))
        // プロフィールではミュートしない
        try await b.open("https://x.com/sample_user_1", Sample.page(posts))
        #expect(try await b.hidden() == [])
        #expect(try await b.count("[data-app-post]") == 7)
        // 開いた投稿そのものは隠さず、ボタンも重ねない
        try await b.open("https://x.com/sample_user_1/status/1000000000000000001", Sample.page(posts))
        #expect(try await b.hidden() == [1, 4, 6])
        #expect(try await b.count("[data-app-actions]") == 6)
    }

    /// 判定に 50 ミリ秒より長くかかったルールは止める。Mac の速さで変わらないよう、かかった時間は作り物の時計で決める
    @Test(arguments: [40, 60]) func slowRuleStops(cost: Int) async throws {
        let b = SampleBrowser()
        try await b.open("https://x.com/home", Sample.page([SamplePost(text: "作り物"), SamplePost()]))
        b.config["mutes"] = [mute("合わない言葉", kind: "regex", id: "slow")]
        try await b.js("let now = Date.now(); Date.now = () => now += cost; window.komado.setConfig(c)", ["cost": cost, "c": b.config])
        try await b.settle()
        #expect(b.messages.contains(.ruleError(id: "slow", reason: "slow")) == (cost > 50))
    }

    /// 短い文でも終わらなくなる形は、保存も判定もしない。ふつうの正規表現は使える
    @Test func repeatedGroupsAreRefused() {
        let tester = MuteTester()
        let problem = { (pattern: String) in tester.problem(with: MuteRule(kind: .regex, pattern: pattern)) }
        for bad in ["(a+)+$", "(a|a)*b", "(a+){9,}", "[)](a+)+"] { #expect(problem(bad) != nil) }
        // 見分ける式そのものも、固まらない
        #expect(problem("[" + String(repeating: "\\\\", count: 90)) != nil)
        for good in ["(自動車|バイク)の日", "\\)+", "[)]+", "a+b*", "(広告)?です"] { #expect(problem(good) == nil) }
    }

    /// 読み込みが遅いだけで「壊れた」としても、投稿が並んだら作り替えを戻し、直ったと知らせる
    @Test(.timeLimit(.minutes(1))) func lateListIsDressedAfterAll() async throws {
        let b = SampleBrowser()
        try await b.open("https://x.com/home", Sample.page([SamplePost()]))
        // 15 秒は待たず、別の画面から戻ったときの時計を縮めて試す
        try await b.js("""
        const real = setTimeout, list = document.querySelector('#list');
        window.setTimeout = (work, wait) => real(work, wait >= 3000 ? 50 : wait);
        window.kept = [...list.children];
        list.replaceChildren();
        for (const path of ['/notifications', '/home']) { history.pushState(null, '', path); list.append(document.createElement('i')); await new Promise(done => real(done, 100)); }
        """)
        let broken = { b.messages.last { if case .health = $0 { true } else { false } }.map { if case .health(let groups, _) = $0 { groups["timeline"] == .broken } else { false } } ?? false }
        while !broken() { try await Task.sleep(for: .milliseconds(100)) }
        #expect(try await b.count("[data-app-post]") == 0)
        try await b.js("document.querySelector('#list').replaceChildren(...window.kept)")
        try await b.settle()
        #expect(try await b.count("[data-app-post]") == 1)
        while broken() { try await Task.sleep(for: .milliseconds(300)) }
    }

    /// 終わらない式でも、画面を固めない
    @Test(.timeLimit(.minutes(1))) func endlessRuleDoesNotFreeze() async throws {
        let b = SampleBrowser()
        b.config["mutes"] = [mute(".*.*x", kind: "regex", id: "endless")]
        let start = Date.now
        try await b.open("https://x.com/home", Sample.page([SamplePost(text: String(repeating: "あ", count: 10000))]))
        try await b.settle()
        #expect(Date.now.timeIntervalSince(start) < 10)
        #expect(try await b.count("[data-app-post]") == 1)
    }

    @Test func replyIgnoresTheQuotedPost() async throws {
        let b = SampleBrowser()
        try await b.open("https://x.com/home", Sample.page([SamplePost(quote: "<a href='/sample_user_5/status/1000000000000000099'>引用</a>")]))
        try await b.js("const post = document.querySelector('article'); post.prepend(post.querySelector('[role=link]')); document.querySelector('[data-testid=reply]').dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, button: 0 }))")
        try await b.settle()
        #expect(b.messages.contains(.compose(replyTo: "1000000000000000001")))
    }

    @Test func oldLayoutNeverPressesLookalikes() async throws {
        let b = SampleBrowser()
        b.config["autoRefresh"] = true
        let row = "<div data-testid=cellInnerDiv><div data-testid=UserCell><button>1 件を表示</button></div></div>"
        try await b.open("https://x.com/home", Sample.page([SamplePost()]).replacing("<div id=list>", with: "<div id=list>" + row))
        #expect(try await b.js("let hits = 0; document.querySelectorAll('button').forEach(e => e.addEventListener('click', () => hits++)); window.komado.refresh(1e9); return hits") as? Int == 0)
    }

    @Test func longRunsKeepThinRows() async throws {
        let b = SampleBrowser()
        b.config["mutes"] = [mute("全部")]
        try await b.open("https://x.com/home", Sample.page((0..<35).map { _ in SamplePost(text: "全部") }))
        #expect(try await b.count("[data-app-slim]") == 5)
        #expect(try await b.height(30) == 20)
        #expect(try await b.height(29) == 1)
    }

    @Test(arguments: ["https://x.com/login", "https://x.com/i/flow/login", "https://x.com/settings/account", "https://x.com/messages", "https://example.com/home", "https://x.com.example.com/home"])
    func doesNothingElsewhere(url: String) async throws {
        let b = SampleBrowser()
        try await b.open(url, Sample.page([SamplePost(), SamplePost(ad: true)]))
        #expect(try await b.count("[data-app-on], [data-app-post], [data-app-hide], [data-app-gone]") == 0)
        #expect(!b.messages.contains { if case .selfLinks = $0 { true } else { false } })
    }

    @Test func unknownPagesHideOnlyTheSideMenu() async throws {
        let b = SampleBrowser()
        try await b.open("https://x.com/home", Sample.page([SamplePost()]))
        try await b.js("history.pushState(null, '', '/sample_user_1/article/1000000000000000001'); document.querySelector('#list').replaceChildren()")
        try await b.settle()
        #expect(b.messages.last { if case .route = $0 { true } else { false } } == .route(.raw, listID: nil))
        #expect(try await b.js("return getComputedStyle(document.querySelector('header')).display") as? String == "none")
        #expect(try await b.count("[data-app-on], [data-app-post]") == 0)
        try await b.js("history.pushState(null, '', '/i/trending/1000000000000000001'); document.body.append('')")
        try await b.settle()
        #expect(try await b.count("[data-app-on=search]") == 1)
    }

    @Test func overlayKeepsTheListBehind() async throws {
        let b = SampleBrowser()
        try await b.open("https://x.com/home", Sample.page([SamplePost(), SamplePost(ad: true)]))
        try await b.js("history.pushState(null, '', '/sample_user_1/status/1000000000000000001/photo/1'); document.body.insertAdjacentHTML('beforeend', '<div role=dialog>写真</div>')")
        try await b.settle()
        #expect(try await b.count("[data-app-on=home]") == 1)
        #expect(try await b.hidden() == [1])
        try await b.js("document.querySelector('[role=dialog]').remove(); history.pushState(null, '', '/settings'); document.querySelector('#list').replaceChildren()")
        try await b.settle()
        #expect(try await b.count("[data-app-on]") == 0)
        #expect(b.messages.last { if case .route = $0 { true } else { false } } == .route(.raw, listID: nil))
    }

    @Test func missingMarkersStopOnlyThatPart() async throws {
        let posts = (0..<6).map { SamplePost(ad: $0 == 1) }
        func health(_ html: String) async throws -> (SampleBrowser, [String: Health], [String]) {
            let b = SampleBrowser()
            try await b.open("https://x.com/home", html)
            // 診断は 3 秒後に始まる。遅い Mac でも、届くまで待つ
            for _ in 0..<200 {
                for case .health(let groups, let missing) in b.messages.reversed() { return (b, groups, missing) }
                try await Task.sleep(for: .milliseconds(100))
            }
            return (b, [:], [])
        }
        let html = Sample.page(posts)
        let sound = try await health(html).1
        #expect(sound.count == 6 && sound.values.allSatisfy { $0 == .ok })
        let (_, text, names) = try await health(html.replacing("data-testid=tweetText", with: ""))
        #expect(text["text"] == .broken && names == ["postText"] && text["ads"] == .ok)
        let (b, actions, _) = try await health(html.replacing("data-testid=reply", with: ""))
        #expect(actions["actions"] == .broken)
        #expect(try await b.count("[data-app-actions]") == 0)
        #expect(try await b.count("[data-app-post]") == 6)
        #expect(try await health(html.replacing("data-testid=caret", with: "")).1["ads"] == .broken)
    }

    @Test func firstClickSelectsSecondOpens() async throws {
        let b = SampleBrowser()
        try await b.open("https://x.com/home", Sample.page([SamplePost(), SamplePost()]))
        let click = """
        window.hits ??= (document.querySelector('#list').addEventListener('click', () => window.hits++), 0);
        const e = document.querySelectorAll(s)[i], o = { bubbles: true, cancelable: true, button: 0 };
        e.dispatchEvent(new MouseEvent('mousedown', o)); e.dispatchEvent(new MouseEvent('click', o));
        return [window.hits, [...document.querySelectorAll('article')].indexOf(document.activeElement)]
        """
        func press(_ selector: String, _ i: Int) async throws -> [Int]? { try await b.js(click, ["s": selector, "i": i]) as? [Int] }
        #expect(try await press("[data-testid=tweetText]", 0) == [0, 0])
        #expect(try await press("[data-testid=tweetText]", 0) == [1, 0])
        #expect(try await press("[data-testid=tweetText]", 1) == [1, 1])
        #expect(try await press("button[data-testid=caret]", 0) == [2, 1])
    }

    @Test func hidesOnlyWhatTheMacPartsReplace() async throws {
        let b = SampleBrowser()
        let html = Sample.page([SamplePost(), SamplePost()])
        func gone() async throws -> [String]? {
            try await b.js("return [...document.querySelectorAll('main [id][data-app-gone], main button[data-app-gone]')].map(e => e.id || 'back')") as? [String]
        }
        try await b.open("https://x.com/home", html)
        #expect(try await gone() == ["tabs", "composer"])
        #expect(try await b.count("[data-app-dark]") == 1)
        // 一覧が空でも隠す
        try await b.open("https://x.com/home", Sample.page([]))
        #expect(try await gone() == ["tabs", "composer"])
        // 詳細では見出しの帯だけ。返信欄は残す
        try await b.open("https://x.com/sample_user_1/status/1000000000000000001", html)
        #expect(try await gone() == ["tabs"])
        // 検索画面のトレンドは隠さない
        try await b.open("https://x.com/explore", html)
        #expect(try await b.count("#list[data-app-gone], #list [data-app-hide]") == 0)
        // ほかの画面では「戻る」だけ
        try await b.open("https://x.com/notifications", html)
        #expect(try await gone() == ["back"])
    }

    @Test func hidesPromotedTrendsAndPremiumUpsells() async throws {
        func row(_ body: String) -> String { "<div data-testid=cellInnerDiv><div data-testid=trend>\(body)</div></div>" }
        let trends = row("<span>作り物の話題</span>") + row("<span>作り物の品</span><span>作り物の会社によるプロモーション</span>")
            + row("<span>Promoted by Sample</span>") + row("<span>プロモーション</span><span>1,000 件のポスト</span>")
        let b = SampleBrowser()
        try await b.open("https://x.com/explore", Sample.page([], extraRows: trends))
        #expect(try await b.hidden() == [1, 2])

        let profile = """
        <!doctype html><meta charset=utf-8><body><main><div data-testid=primaryColumn><div>
        <div id=info><div data-testid=UserName><span>作り物</span><div id=badge><a href="/i/premium_sign_up?x=1"><span>認証される</span></a></div></div>
        <a id=followers href="/sample_user_1/verified_followers">10 フォロワー</a></div>
        <div id=box><div><b>まだ認証されていません</b><button>閉じる</button></div><div><button>認証を受ける</button></div></div>
        <div id=tabs><div role=tab>ポスト</div></div>
        <div id=list>\(Sample.post(0, SamplePost(text: "<a href='/i/premium_sign_up'>作り物</a><button>認証を受ける</button>")))</div>
        </div></div></main>
        """
        let shown = "return ['badge', 'followers', 'box', 'info', 'tabs', 'list'].filter(id => document.getElementById(id).offsetHeight)"
        try await b.open("https://x.com/sample_user_1", profile)
        #expect(try await b.js(shown) as? [String] == ["followers", "info", "tabs", "list"])
        #expect(try await b.count("article [data-app-upsell]") == 0)
        #expect(try await b.hidden() == [])
        // 設定を切れば、どちらも出る
        b.config["hideAds"] = false
        try await b.open("https://x.com/sample_user_1", profile)
        #expect(try await b.count("[data-app-upsell]") == 0)
        try await b.open("https://x.com/explore", Sample.page([], extraRows: trends))
        #expect(try await b.hidden() == [])
    }

    @Test func searchAndTrendsShowDifferentParts() async throws {
        let b = SampleBrowser()
        let page = """
        <!doctype html><meta charset=utf-8><body style="background-color:rgb(255,255,255)"><main><div data-testid=primaryColumn><div>
        <div id=bar><div id=field><form><input></form></div><nav id=tabs><div role=tab>話題を検索</div><div role=tab>トレンド</div></nav></div>
        <section id=list><div data-testid=cellInnerDiv><div data-testid=trend><span>作り物の話題</span></div></div></section></div></div></main>
        """
        let shown = "return ['field', 'tabs', 'list'].filter(id => document.getElementById(id).offsetHeight)"
        func show(_ place: String) async throws -> [String]? {
            b.config["place"] = place
            try await b.js("window.komado.setConfig(c)", ["c": b.config])
            return try await b.js(shown) as? [String]
        }
        b.config["place"] = "trends"
        try await b.open("https://x.com/explore/tabs/trending", page)
        #expect(try await b.js(shown) as? [String] == ["tabs", "list"])
        #expect(try await show("search") == ["field"])
        #expect(try await show("home") == ["field", "tabs", "list"])
        // 前の画面の位置を引き継がない
        #expect(try await b.js("document.body.style.height = '5000px'; scrollTo(0, 900); return [window.komado.navigate('trends'), scrollY === 0, location.pathname === '/explore/tabs/trending']") as? [Bool] == [true, true, true])
        // 検索の結果では、どこから来ても全部出す
        #expect(try await show("trends") == ["tabs", "list"])
        try await b.js("history.pushState(null, '', '/search?q=a'); document.querySelector('#list').insertAdjacentHTML('beforeend', '<p>結果</p>')")
        try await b.settle()
        #expect(try await b.js(shown) as? [String] == ["field", "tabs", "list"])
    }

    @Test func tabsAndSearchFieldAreRebuilt() async throws {
        let b = SampleBrowser()
        let chevron = "<svg viewBox='0 0 24 24' style='height:1.5em'></svg>"
        let tab = { (name: String, on: Bool) in "<div role=presentation style='flex:1 0 auto'><a role=tab aria-selected=\(on) href='/search' style='display:flex;height:53px;padding:0 16px'><div><div style='padding:16px 0'><span>\(name)</span><div class=line style='height:4px;width:80px;background:rgb(29,155,240)'></div></div></div></a></div>" }
        try await b.open("https://x.com/search?q=a", """
        <!doctype html><meta charset=utf-8><body style="margin:0;background-color:rgb(255,255,255)"><main><div data-testid=primaryColumn><div>
        <div style="position:sticky;top:0"><div id=bar><div style="height:53px"><div id=row style="display:flex;height:53px;padding:0 16px">
        <div id=left style="width:56px"><button data-testid=app-bar-back>戻る</button></div>
        <div style="flex:1"><div style="padding-top:8px"><form role=search><div><div id=field style="border:1px solid;min-height:40px"><div><input style="height:40px;width:100%"><button id=clear>消す</button></div></div></div></form></div></div>
        <div id=right style="width:56px"><button id=more><svg width=20 height=20></svg></button></div></div></div>
        <nav><div style="height:53px"><div role=tablist style="display:flex">\(tab("話題のポスト", true))\(tab("最新\(chevron)", false))</div></div></nav></div></div>
        <section><div data-testid=cellInnerDiv><p>結果</p></div></section></div></div></main>
        """)
        let size = "const h = q => document.querySelector(q).getBoundingClientRect(); return "
        #expect(try await b.js(size + "[h('#field').height, h('nav').height, h('[role=tab]').height, h('#bar').height]") as? [Double] == [28, 37, 24, 79])
        #expect(try await b.js(size + "[h('#left').width, h('.line').height, h('#row input').left < 20, h('#more').width, h('#clear').width > 0]") as? [Double] == [0, 0, 1, 24, 1])
        #expect(try await b.js("const [a, b] = [...document.querySelectorAll('[role=tab]')].map(e => getComputedStyle(e).backgroundColor); return a !== b && b === 'rgba(0, 0, 0, 0)'") as? Bool == true)
        // 中に小さな印があっても、札の高さに収まる
        #expect(try await b.js(size + "h('[role=tab] svg').width === 10 && h('[role=tab]:has(svg) span').height <= 24") as? Bool == true)
    }

    @Test func noticesTrendsAndProfilesAreRebuilt() async throws {
        let b = SampleBrowser()
        let trend = { (rank: String, name: String) in "<div data-testid=cellInnerDiv><div><div role=link data-testid=trend style='padding:12px 16px'><div style='position:relative;display:flex;flex-direction:column'><div style='display:flex'><div>\(rank)</div><div>·</div><div>作り物の分類</div></div><div>\(name)</div><div>12件のポスト</div><div class=tools style='position:absolute'><button>…</button></div></div></div></div></div>" }
        b.config["place"] = "trends"
        try await b.open("https://x.com/explore/tabs/trending", Sample.page([], extraRows: "<div data-testid=cellInnerDiv id=banner><div role=button><img></div></div><div data-testid=cellInnerDiv id=heading><h2>今日の見出し</h2></div>" + trend("1", "作り物の話題") + trend("分類", "順位のない話題")))
        // 順位のあるものだけ、順位・言葉・数が同じ行に並ぶ
        #expect(try await b.js("const top = e => Math.round(e.getBoundingClientRect().top), t = [...document.querySelectorAll('[data-testid=trend] > div')], [about, word, count] = t[0].children; return [top(about.firstElementChild) === top(word), top(word) <= top(count) && top(count) - top(word) < 8, top(about.lastElementChild) > top(word), top(t[1].children[1]) > top(t[1].children[0]), getComputedStyle(t[0].lastElementChild).opacity === '0']") as? [Bool] == [true, true, true, true, true])
        #expect(try await b.js("return [...document.querySelectorAll('#banner > *')].every(e => !e.offsetHeight) && document.querySelector('#heading').hasAttribute('data-app-heading')") as? Bool == true)

        try await b.open("https://x.com/notifications", Sample.page([], extraRows: "<div data-testid=cellInnerDiv><div><article data-testid=notification><div style='display:flex'><div style='flex:0 0 40px'><svg width=30 height=30></svg></div><div><div style='margin-bottom:12px'><ul role=list><div>顔</div></ul></div><div>作り物の知らせ</div><div data-testid=tweetText>作り物の本文</div></div></div></article></div></div>"))
        #expect(try await b.js("return [document.querySelector('article svg').getBoundingClientRect().width, document.querySelectorAll('[data-app-faces]').length, document.querySelectorAll('[data-app-quoted]').length]") as? [Double] == [32, 1, 1])

        let profile = "<div style='position:sticky;top:0'><div id=bar><h2 role=heading>作り物</h2></div></div><div><a id=cover style='display:flex;height:150px'></a><div id=about><div><div data-testid=UserAvatar-Container-sample_user_1>顔</div><div id=deeds><button>編集</button></div></div><div data-testid=UserName><div><div id=name><span>作り物</span></div><div><span>@sample_user_1</span></div></div></div></div></div>"
        try await b.open("https://x.com/sample_user_1", "<!doctype html><meta charset=utf-8><body style='background-color:rgb(255,255,255)'><main><div data-testid=primaryColumn><div>\(profile)<section><div data-testid=cellInnerDiv><p>行</p></div><div data-testid=cellInnerDiv id=suggest><h2>おすすめユーザー</h2></div></section></div></div></main>")
        #expect(try await b.js("const h = id => document.getElementById(id).offsetHeight; return [h('bar'), h('cover'), document.querySelectorAll('#name[data-app-myname], #deeds[data-app-deeds]').length]") as? [Double] == [0, 104, 2])
        // おすすめユーザーは、見出しごと消える
        #expect(try await b.js("return document.querySelector('#suggest').offsetHeight") as? Double ?? 9 <= 1)
    }

    @Test func peopleListsAndOpenedPostsAreRebuilt() async throws {
        let b = SampleBrowser()
        let person = { (kind: String) in "<div data-testid=cellInnerDiv><div><div data-testid=UserCell role=button style='padding:12px 16px'><div data-testid=UserAvatar-Container-sample_user_1>顔</div><span>作り物の人</span><span data-testid=userFollowIndicator>フォローされています</span><button data-testid=1000000000000000001-\(kind) style='height:32px;border:1px solid'><span>\(kind)</span></button></div></div></div>" }
        let bar = "<div style='position:sticky;top:0'><div><div id=head><h2 role=heading>作り物</h2></div><nav><div role=tablist><a role=tab aria-selected=true>フォロー中</a></div></nav></div></div>"
        let page = "<!doctype html><meta charset=utf-8><body style='background-color:rgb(255,255,255)'><main><div data-testid=primaryColumn><div>\(bar)<section>\(person("follow"))\(person("unfollow"))</section></div></div></main>"
        try await b.open("https://x.com/sample_user_1/following", page)
        #expect(b.messages.contains(.route(.people, listID: nil)))
        #expect(try await b.js("return [document.querySelector('#head').offsetHeight, document.querySelectorAll('[data-app-person]').length, document.querySelectorAll('[data-app-chip]').length, document.querySelectorAll('[data-app-solid]').length, document.querySelector('[data-app-chip]').offsetHeight]") as? [Double] == [0, 2, 2, 1, 26])
        #expect(try await b.js("return document.querySelector('[data-testid=userFollowIndicator]').offsetWidth > 0") as? Bool == true)
        try await b.open("https://x.com/sample_user_1/followers", page)
        #expect(try await b.js("return document.querySelector('[data-testid=userFollowIndicator]').offsetWidth") as? Double == 0)
        for path in ["status/1000000000000000001/retweets", "status/1000000000000000001/quotes"] {
            try await b.open("https://x.com/sample_user_1/" + path, page)
            #expect(b.messages.contains(.route(.people, listID: nil)))
        }
    }

    @Test func menusFromPostButtonsLookLikeOursAndDoNotCoverThem() async throws {
        let b = SampleBrowser()
        try await b.open("https://x.com/home", Sample.page((0..<20).map { _ in SamplePost() }))
        let open = """
        window.pressed ??= 0;
        document.querySelectorAll('[role=menu]').forEach(e => e.remove());
        const post = document.querySelectorAll('article')[i], button = post.querySelectorAll('[role=group] button')[1];
        post.focus({ preventScroll: true });
        button.onclick = () => {
          const r = button.getBoundingClientRect();
          document.body.insertAdjacentHTML('beforeend', `<div role=menu style="position:fixed;top:${r.top}px;right:0;width:258px;background:red"><div role=menuitem style="display:flex;padding:12px 16px"><div><svg width=18 height=18></svg></div><div><span>作り物</span></div></div></div>`);
          document.querySelector('[role=menuitem]').onclick = () => window.pressed++;
        };
        button.click();
        await new Promise(r => setTimeout(r, 200));
        const a = button.getBoundingClientRect(), m = document.querySelector('[role=menu]').getBoundingClientRect();
        return [m.top >= a.bottom, m.bottom <= a.top, m.left >= 0 && m.right <= innerWidth && m.height < 45, document.querySelector('[role=menu] svg').getBoundingClientRect().width === 0, window.pressed === 0]
        """
        #expect(try await b.js(open, ["i": 0]) as? [Bool] == [true, false, true, true, true])
        // 下が狭ければ、ボタンの上に出す
        let low = try await b.js("return [...document.querySelectorAll('article')].findLastIndex(e => e.getBoundingClientRect().top + 50 < innerHeight)") as? Int ?? 0
        #expect(try await b.js(open, ["i": low]) as? [Bool] == [false, true, true, true, true])
        // タブから開くメニュー（プロフィールの「ポスト」）も、左をそろえてすぐ下に出す
        try await b.open("https://x.com/sample_user_1", Sample.page([SamplePost()]).replacingOccurrences(of: "<main>", with: "<main><div data-testid=primaryColumn><nav><div role=tablist><a role=tab id=tab style='position:absolute;left:20px;top:90px'>ポスト</a></div></nav></div>"))
        #expect(try await b.js("""
        const tab = document.querySelector('#tab');
        tab.onclick = () => document.body.insertAdjacentHTML('beforeend', '<div role=menu style="position:fixed;top:0;left:0"><div role=menuitem>作り物</div></div>');
        tab.click();
        await new Promise(r => setTimeout(r, 200));
        const a = tab.getBoundingClientRect(), m = document.querySelector('[role=menu]').getBoundingClientRect();
        return [m.top >= a.bottom, Math.abs(m.left - a.left) < 1]
        """) as? [Bool] == [true, true])
    }

    @Test func opensTabsAndPostMenu() async throws {
        let b = SampleBrowser()
        try await b.open("https://x.com/home", Sample.page([SamplePost()]))
        try await b.js("""
        window.log = [];
        document.querySelectorAll('[role=tab]').forEach(e => e.addEventListener('click', () => window.log.push(e.textContent)));
        document.querySelector('[data-testid=caret]').addEventListener('click', e => { const r = e.target.getBoundingClientRect(); window.log.push(`${Math.round(r.left)},${Math.round(r.top)}`); });
        """)
        #expect(try await b.js("return window.komado.selectTab(2)") as? Bool == true)
        #expect(try await b.js("return window.komado.selectTab(9)") as? Bool == false)
        // 右クリック：本文の上では押した場所に開く。リンクの上ではふつうのメニュー
        let press = "return !document.querySelector(s).dispatchEvent(new MouseEvent('contextmenu', { bubbles: true, cancelable: true, button: 2, clientX: 123, clientY: 45 }))"
        #expect(try await b.js(press, ["s": "[data-testid=tweetText]"]) as? Bool == true)
        #expect(try await b.js(press, ["s": "article a"]) as? Bool == false)
        #expect(try await b.js("return window.log") as? [String] == ["作り物の題", "123,45"])
    }

    @Test func refreshesOnlyAtTheTopAndNotTooOften() async throws {
        let b = SampleBrowser()
        b.config["autoRefresh"] = true
        try await b.open("https://x.com/home", Sample.page((0..<30).map { _ in SamplePost() }))
        // 30 秒たつまでは頼まない。たったら、アプリに1回だけ読み直しを頼む
        let move = "const go = async (y, own) => { await new Promise(r => setTimeout(r, own ? 0 : 1200)); if (own) dispatchEvent(new WheelEvent('wheel')); scrollTo(0, y); await new Promise(r => setTimeout(r, 100)); }; "
        func asked() -> Int { b.messages.filter { $0 == .refresh }.count }
        #expect(try await b.js("return window.komado.refresh()") as? Bool == false)
        try await b.js("window.komado.refresh(0); window.komado.refresh()")
        try await b.settle() // 知らせは、呼び出しの返事より遅れて届くことがある
        #expect(asked() == 1)
        // 自分で下へ送ったら頼まない。X が新着を上に積んでずれただけなら、上へ戻す
        let wait = "await new Promise(r => setTimeout(r, 1700)); "
        #expect(try await b.js(move + "await go(900, true); window.komado.refresh(0); " + wait + "const y = scrollY; await go(0, true); return y > 400") as? Bool == true)
        #expect(asked() == 1)
        #expect(try await b.js(move + "await go(900, false); window.komado.refresh(); " + wait + "return scrollY") as? Int == 0)
        // 下を読んでいても、手を止めて 60 秒たてば上へ戻る。マウスを動かすか、書き込み欄を開いていれば戻らない
        let later = "const real = performance.now.bind(performance); const past = ms => { performance.now = () => real() + ms; }; await go(900, true); "
        let stir = "const e = new MouseEvent('mousemove', { bubbles: true }); Object.defineProperty(e, 'movementX', { value: 3 }); document.body.dispatchEvent(e); "
        #expect(try await b.js(move + later + "past(50000); const a = window.komado.refresh(0); " + stir + "past(70000); const b = window.komado.refresh(0); past(120000); window.komado.hold(true); const c = window.komado.refresh(0); window.komado.hold(false); const d = window.komado.refresh(0); " + wait + "performance.now = real; return [a, b, c, d, scrollY === 0]") as? [Bool] == [false, false, false, true, true])
        #expect(asked() == 1)
        try await b.js("""
        window.hits = 0;
        document.querySelector('#list').insertAdjacentHTML('afterbegin', html);
        document.querySelector('#list button').addEventListener('click', () => window.hits++);
        """, ["html": Sample.news])
        let show = "return window.komado.refresh()"
        // 下を読んでいる間は押さない
        #expect(try await b.js(move + "await go(900, true); " + show) as? Bool == false)
        #expect(try await b.js(move + "await go(0, true); " + show) as? Bool == true)
        #expect(try await b.js("return window.hits") as? Int == 0) // 押すのは、アプリが写しを重ねてから
        // 操作した直後は押さない
        #expect(try await b.js("document.body.dispatchEvent(new MouseEvent('mousedown', { bubbles: true })); " + show) as? Bool == false)
        // 間隔は設定で変わる
        let after = "performance.now = () => 1e9 + ms; return window.komado.refresh()"
        try await b.open("https://x.com/home", Sample.page([SamplePost()]))
        try await b.js("performance.now = () => 1e9; window.komado.refresh(0)")
        #expect(try await b.js(after, ["ms": 20000]) as? Bool == false)
        b.config["refreshSeconds"] = 20
        try await b.js("window.komado.setConfig(c)", ["c": b.config])
        #expect(try await b.js(after, ["ms": 19000]) as? Bool == false)
        #expect(try await b.js(after, ["ms": 20000]) as? Bool == true)
        // 設定で止まる。操作の記録が残らないよう、新しい画面で確かめる
        try await b.open("https://x.com/home", Sample.page([SamplePost()]).replacing("<div id=list>", with: "<div id=list>" + Sample.news))
        #expect(try await b.js("return window.komado.refresh()") as? Bool == true)
        b.config["autoRefresh"] = false
        try await b.js("window.komado.setConfig(c)", ["c": b.config])
        #expect(try await b.js("return window.komado.refresh()") as? Bool == false)
    }

    @Test func switchingScreensNeverShowsHiddenParts() async throws {
        let b = SampleBrowser()
        try await b.open("https://x.com/home", Sample.page([SamplePost()]))
        // 画面が変わった直後、遅らせた付け直し（0.2 秒後）より前に見る
        let shown = try await b.js("""
        history.pushState(null, '', '/notifications');
        document.querySelector('#list').insertAdjacentHTML('beforeend', '<p>通知</p>');
        return await new Promise(done => setTimeout(() => done([
          document.documentElement.dataset.appOn, document.querySelector('header').hasAttribute('data-app-gone'), document.documentElement.hasAttribute('data-app-dark')]), 0));
        """) as? [AnyHashable]
        #expect(shown == ["notifications", true, true])
    }

    @Test func replyAndNewPostGoToTheSmallWindow() async throws {
        let b = SampleBrowser()
        try await b.open("https://x.com/home", Sample.page([SamplePost(), SamplePost()]))
        // X の側には届かず、アプリに番号だけが届く
        let hits = try await b.js("""
        let hits = 0;
        const button = document.querySelectorAll('[data-testid=reply]')[1];
        button.addEventListener('click', () => hits++);
        button.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, button: 0 }));
        const key = (e, k) => e.dispatchEvent(new KeyboardEvent('keydown', { key: k, bubbles: true, cancelable: true }));
        key(document.body, 'r');
        key(document.body, 'n');
        document.body.insertAdjacentHTML('beforeend', '<input>');
        key(document.querySelector('input'), 'n');
        return hits
        """) as? Int
        #expect(hits == 0)
        try await b.settle()
        #expect(b.messages.filter { if case .compose = $0 { true } else { false } } == [.compose(replyTo: "1000000000000000002"), .compose(replyTo: nil)])
    }

    @Test(arguments: [("<div data-testid=tweetTextarea_0_label>いまどうしてる？<div data-testid=tweetTextarea_0 contenteditable=true></div></div>", false), ("<div data-testid=tweetTextarea_0 contenteditable=true>書きかけ</div>", true),
                      ("<div data-testid=tweetTextarea_0 contenteditable=true></div><div data-testid=attachments></div>", true), ("", false)])
    func knowsWhetherADraftExists(html: String, want: Bool) async throws {
        let b = SampleBrowser()
        try await b.open("https://x.com/compose/post", html)
        #expect(try await b.js(webFile("markers", "js") + "\nreturn hasDraft();") as? Bool == want)
    }

    @Test func switchesToLatestWithOnePressEach() async throws {
        let b = SampleBrowser()
        try await b.open("https://x.com/home", Sample.page([SamplePost()]))
        // X のまね：タブを押すと選ばれ、選ばれたタブを押すとメニューが開く
        try await b.js("""
        window.log = [];
        document.querySelectorAll('[role=tab]').forEach(t => t.addEventListener('click', () => {
          window.log.push(t.textContent);
          if (t.ariaSelected === 'true') document.body.insertAdjacentHTML('beforeend', '<div role=menu><div role=menuitem>人気</div><div role=menuitem id=latest>最新</div></div>');
          document.querySelectorAll('[role=tab]').forEach(o => o.ariaSelected = String(o === t));
          document.querySelector('#latest')?.addEventListener('click', () => window.log.push('最新を押した'));
        }))
        """)
        #expect(try await b.js("return window.komado.selectHome('following', 'recent')") as? Bool == true)
        #expect(try await b.js("return window.log") as? [String] == ["フォロー中", "フォロー中", "最新を押した"])
    }

    @Test func reachesListsThroughTheMenu() async throws {
        let b = SampleBrowser()
        try await b.open("https://x.com/home", Sample.page([SamplePost()]))
        // X のまね：「もっと見る」を押すとメニューが出て、リンクで画面が移る
        try await b.js("""
        window.log = [];
        document.querySelector('header').insertAdjacentHTML('beforeend', '<button data-testid=AppTabBar_More_Menu>もっと見る</button>');
        document.querySelector('header button').addEventListener('click', () => {
          window.log.push('more');
          document.body.insertAdjacentHTML('beforeend', '<div role=menu><a href="/sample_user_1/lists">リスト</a></div>');
          document.querySelector('[role=menu] a').addEventListener('click', e => { e.preventDefault(); window.log.push('lists'); history.pushState(null, '', '/sample_user_1/lists'); });
        });
        """)
        #expect(try await b.js("return window.komado.openLists()") as? Bool == true)
        #expect(try await b.js("return window.komado.openLists()") as? Bool == true)
        #expect(try await b.js("return window.log") as? [String] == ["more", "lists"])
    }

    @Test func actionsFloatOverThePost() async throws {
        let b = SampleBrowser()
        // X の箱はどれも position: relative
        try await b.open("https://x.com/home", Sample.page([SamplePost(text: String(repeating: "長い文", count: 60))]))
        try await b.js("document.querySelectorAll('article div:not([role=group])').forEach(e => e.style.position = 'relative')")
        let gap = try await b.js("return document.querySelector('[role=group]').getBoundingClientRect().top - document.querySelector('article').getBoundingClientRect().top") as? Double
        #expect(gap == 5)
    }

    @Test func composeBoxNeverScrollsAndGrowsWithText() async throws {
        let b = SampleBrowser(script: Composer.script)
        try await b.open("https://x.com/compose/post", Sample.compose)
        let empty = try #require(try await b.js("return window.komado.dress()") as? Double)
        #expect(try await b.js("return document.documentElement.scrollWidth <= innerWidth && document.documentElement.scrollHeight <= innerHeight") as? Bool == true)
        #expect(try await b.js("const r = document.querySelector('[data-testid=toolBar]').getBoundingClientRect(), s = document.querySelector('[data-testid=tweetButton]').getBoundingClientRect(); return r.right <= s.left && s.right <= innerWidth && s.bottom <= innerHeight") as? Bool == true)
        #expect(try await b.js("return window.komado.hasDraft()") as? Bool == false)
        try await b.js("document.querySelector('[contenteditable]').innerText = text", ["text": String(repeating: "長い文\n", count: 12)])
        let long = try #require(try await b.js("return window.komado.dress()") as? Double)
        #expect(long > empty + 100)
        #expect(try await b.js("return window.komado.hasDraft()") as? Bool == true)
        // 書き始めると X が足す輪と「＋」で、道具の列が潰れず、ボタンとも重ならない
        #expect(try await b.js("""
        const bar = document.querySelector('[data-testid=toolBar]'), nav = bar.querySelector('nav'), box = e => e.getBoundingClientRect();
        bar.style.flexDirection = 'column';
        nav.style.flex = '1 1 0%';
        const before = box(nav).height;
        bar.insertAdjacentHTML('beforeend', '<div style="display:flex;height:31px"><div>輪</div><div><div style="width:1px"></div><button>＋</button></div></div>');
        const more = box(bar.lastElementChild);
        const good = box(nav).height === before && more.bottom <= box(nav).top && more.right <= innerWidth && more.bottom <= box(document.querySelector('[data-testid=tweetButton]')).top;
        bar.lastElementChild.remove();
        return good;
        """) as? Bool == true)
        // 消したら縮む
        try await b.js("document.querySelector('[contenteditable]').textContent = ''")
        #expect(try await b.js("return window.komado.dress()") as? Double == empty)
        // カーソルだけ置かれた入力欄は、正式に選ぶ（そうしないと、打った文字が二重になる）
        #expect(try await b.js("document.activeElement.blur(); getSelection().collapse(document.querySelector('[contenteditable]'), 0); await new Promise(r => setTimeout(r, 100)); return document.activeElement === document.querySelector('[contenteditable]')") as? Bool == true)
        // 書きかけで閉じるときの X の確認画面は隠し、選ばれたら X のボタンを押す。ほかの確認には手を付けない
        let sheet = "window.hits = []; document.body.insertAdjacentHTML('beforeend', `<div id=ask><div data-testid=confirmationSheetDialog><button>${first}</button><button>破棄</button></div></div>`); document.querySelectorAll('#ask button').forEach(b => b.onclick = () => window.hits.push(b.textContent)); await new Promise(r => setTimeout(r, 50)); "
        #expect(try await b.js(sheet + "const all = window.komado.asks() || window.komado.answer('discard'); document.querySelector('#ask').remove(); return all", ["first": "消す"]) as? Bool == false)
        #expect(try await b.js(sheet + "return window.komado.asks() && getComputedStyle(document.querySelector('#ask')).display === 'none'", ["first": "保存"]) as? Bool == true)
        #expect(try await b.js("return window.komado.dress()") as? Double == empty)
        #expect(try await b.js("window.komado.answer('save'); window.komado.answer('discard'); const hits = window.hits; document.querySelector('#ask').remove(); return hits") as? [String] == ["保存", "破棄"])
        // X の中で移る。前の入力欄が残っている間は、まだ書けない
        #expect(try await b.js("return window.komado.canWrite()") as? Bool == true)
        #expect(try await b.js("return window.komado.go('/intent/tweet?in_reply_to=1') && location.pathname === '/intent/tweet' && !window.komado.canWrite()") as? Bool == true)
        try await b.js("const old = document.querySelector('[contenteditable]'); old.replaceWith(old.cloneNode(true))")
        #expect(try await b.js("return window.komado.canWrite()") as? Bool == true)
        // 入力欄のない画面では、素に戻す
        try await b.js("document.querySelector('#box').remove()")
        try await b.js("window.komado.dress()")
        #expect(try await b.count("[data-app-compose]") == 0)
    }

    @Test func holdingAnAvatarAsksAfterAPauseAndRestingDoesNot() async throws {
        let b = SampleBrowser()
        try await b.open("https://x.com/home", Sample.page([SamplePost()]))
        try await b.js("""
        window.seen = 0;
        document.body.addEventListener('mouseover', () => window.seen++);
        const avatar = document.querySelector('[data-testid=Tweet-User-Avatar]');
        avatar.insertAdjacentHTML('beforeend', '<a href="/sample_user_2"><i>絵</i></a>');
        window.send = (type, e = avatar.querySelector('i')) => e.dispatchEvent(new MouseEvent(type, { bubbles: true, cancelable: true, button: 0 }));
        window.send('mouseover');
        """)
        let asked = { b.messages.filter { if case .peek(let name?, _) = $0 { name == "sample_user_2" } else { false } }.count }
        try await Task.sleep(for: .milliseconds(800))
        #expect(asked() == 0)
        // X に届くので、X のプロフィールの札が出る
        #expect(try await b.js("return window.seen") as? Int == 1)
        try await b.js("window.send('mousedown')")
        try await Task.sleep(for: .milliseconds(800))
        #expect(asked() == 1)
        try await b.js("window.send('mouseup'); window.send('mouseover', document.querySelector('[data-testid=tweetText]'))")
        try await b.settle()
        #expect(b.messages.last { if case .peek = $0 { true } else { false } } == .peek(name: nil, box: .zero))
    }

    @Test func peekShowsThreeOwnPosts() async throws {
        let b = SampleBrowser(script: Peek.script)
        try await b.open("https://x.com/sample_user_1", Sample.page([SamplePost(text: "固定"), SamplePost(text: "宣伝", ad: true)] + (1...4).map { SamplePost(text: "投稿\($0)") }))
        try await b.js("document.querySelector('article').insertAdjacentHTML('afterbegin', '<div data-testid=socialContext>固定</div>')")
        #expect(try await b.js("return window.komado.show('someone_else', false)") as? Double == 0)
        #expect(try #require(try await b.js("return window.komado.show('Sample_User_1', false)") as? Double) > 100)
        #expect(try await b.js("return [...document.querySelectorAll('[data-app-says]')].map(e => e.textContent)") as? [String] == ["投稿1", "投稿2", "投稿3"])
        // 後ろのページは動かず、収まらない札だけが自分の中で動く
        #expect(try await b.js("return getComputedStyle(document.documentElement).overflowY") as? String == "hidden")
        #expect(try await b.js("const p = document.querySelector('[data-app-peek]'); return p.scrollHeight <= p.clientHeight") as? Bool == true)
        #expect(try await b.js("const p = document.querySelector('[data-app-peek]'); p.style.maxHeight = '60px'; return getComputedStyle(p).overflowY === 'auto' && p.scrollHeight > p.clientHeight") as? Bool == true)
        // 写しなので、いいねなどのボタンは入らない
        #expect(try await b.count("[data-app-peek] button") == 0)
    }

    @Test func movesInsideThePageAndLeavesNoTrace() async throws {
        let b = SampleBrowser()
        try await b.open("https://x.com/home", Sample.page([SamplePost()]))
        // 本物と同じように、行き先に合わせて一覧を出し入れする
        try await b.js("""
        const list = document.querySelector('#list'), rows = window.rows = [...list.children];
        window.went = [];
        addEventListener('popstate', () => { window.went.push(location.pathname); list.replaceChildren(...location.pathname === '/home' ? rows : []); });
        window.before = history.length;
        """)
        #expect(try await b.js("return window.komado.canPull()") as? Bool == true)
        #expect(try await b.js("return window.komado.renew()") as? Bool == true)
        #expect(try await b.js("return window.went") as? [String] == ["/settings/about", "/home"])
        #expect(try await b.js("return history.length - window.before") as? Int == 0)
        try await b.settle()
        #expect(b.messages.filter { if case .route = $0 { true } else { false } } == [.route(.home, listID: nil)])
        #expect(b.messages.filter { $0 == .shown }.count == 1)
        #expect(try await b.js("return window.komado.open('/sample_user_1/status/1000000000000000001')") as? Bool == true)
        try await b.settle()
        #expect(b.messages.contains(.route(.post, listID: nil)))
        // 検索の語を落とさずに戻る。下へ送っている間は引っ張れない
        try await b.js("window.komado.open('/search?q=abc'); list.replaceChildren(...rows); addEventListener('popstate', () => list.replaceChildren(...location.pathname === '/search' ? rows : []))".replacing("list.", with: "document.querySelector('#list').").replacing("rows", with: "window.rows"))
        #expect(try await b.js("return await window.komado.renew() && location.pathname + location.search") as? String == "/search?q=abc")
        #expect(try await b.js("document.body.style.height = '5000px'; scrollTo(0, 300); return window.komado.canPull()") as? Bool == false)
    }

    /// 窓が隠れて待ちが 1 秒刻みに延びても、時計で決めた長さで終わる。回数で数えていたときは 40 秒かかった
    @Test func renewEndsByTheClock() async throws {
        let b = SampleBrowser()
        try await b.open("https://x.com/home", Sample.page([SamplePost()]))
        let result = try await b.js("""
        const real = setTimeout, from = performance.now();
        window.setTimeout = (work, wait) => real(work, Math.max(wait, 1000));
        const first = window.komado.renew(), second = await window.komado.renew(), ok = await first;
        window.setTimeout = real;
        return [ok, second, performance.now() - from < 6500];
        """) as? [Bool]
        // 一覧が消えないので失敗。重ねて頼まれた 2 つ目は、失敗と答えない
        #expect(result == [false, true, true])
    }

    /// 取り直しの途中で別の画面へ移ったら、すぐやめる。移った先の位置を動かさず、失敗とも答えない（答えると、アプリが元の画面へ引き戻す）
    @Test(arguments: ["/settings/about", "/home"])
    func renewLetsTheUserLeave(at moment: String) async throws {
        let b = SampleBrowser()
        try await b.open("https://x.com/home", Sample.page((0..<30).map { _ in SamplePost() }))
        let result = try await b.js("""
        const list = document.querySelector('#list'), rows = [...list.children], from = performance.now();
        addEventListener('popstate', () => {
          if (location.pathname !== moment) return list.replaceChildren();
          setTimeout(() => { history.pushState(null, '', '/sample_user_1'); list.replaceChildren(...rows.slice(5)); scrollTo(0, 500); }, 150);
          if (moment === '/home') list.replaceChildren();
        });
        const ok = await window.komado.renew(), quick = performance.now() - from < 2000;
        await new Promise(r => setTimeout(r, 900));
        return [ok, quick, scrollY === 500, location.pathname === '/sample_user_1'];
        """, ["moment": moment]) as? [Bool]
        #expect(result == [true, true, true, true])
    }

    @Test func renewKeepsThePlaceThenFlowsToNewPosts() async throws {
        let b = SampleBrowser()
        b.config["autoRefresh"] = true
        try await b.open("https://x.com/home", Sample.page((0..<30).map { _ in SamplePost() }))
        // 戻ったとき、上に 3 件増えている
        let result = try await b.js("""
        const list = document.querySelector('#list'), rows = [...list.children], old = rows.slice(3), top = () => old[0].getBoundingClientRect().top;
        rows.slice(0, 3).forEach(e => e.remove());
        addEventListener('popstate', () => list.replaceChildren(...location.pathname === '/home' ? rows : []));
        const before = top();
        const ok = await window.komado.renew(), kept = Math.abs(top() - before) < 1.5, y = scrollY;
        await new Promise(r => setTimeout(r, 1500));
        // 戻らず、1 コマで大きく飛ばず、最後は上に着く
        const path = window.path, step = Math.max(...path.slice(1).map((v, i) => path[i] - v));
        return [ok, kept, y > 50, path.every((v, i) => !i || v <= path[i - 1]), path.length > 40 && step < y / 12, scrollY === 0]
        """) as? [Bool]
        #expect(result == [true, true, true, true, true, true])
        // 遠くからは、アプリに写しを頼む。その下で近くへ移し、そこから流す
        try await b.open("https://x.com/home", Sample.page((0..<80).map { _ in SamplePost() }))
        let far = try await b.js("""
        scrollTo(0, 3000);
        await new Promise(r => setTimeout(r, 1200));
        const from = scrollY;
        window.path.length = 0;
        const asked = window.komado.refresh(), stays = scrollY === 3000, list = document.querySelector('#list'), rows = [...list.children];
        addEventListener('popstate', () => list.replaceChildren(...location.pathname === '/home' ? rows : []));
        const ok = await window.komado.renew(), near = scrollY < innerHeight;
        await new Promise(r => setTimeout(r, 2500));
        return [from === 3000 && asked && stays, ok, near, Math.max(...window.path) < innerHeight, scrollY === 0]
        """) as? [Bool]
        #expect(far == [true, true, true, true, true])
        // 「視差効果を減らす」がオンなら、流さずに移る
        #expect(try await b.js("window.still = true; scrollTo(0, 300); await new Promise(r => setTimeout(r, 1200)); window.komado.refresh(); return scrollY") as? Double == 0)
    }

    @Test func peekMovesToAnotherPerson() async throws {
        let b = SampleBrowser(script: Peek.script)
        try await b.open("https://x.com/sample_user_1", Sample.page([SamplePost(text: "前の人"), SamplePost(), SamplePost()]))
        try await b.js("document.querySelectorAll('[data-testid=Tweet-User-Avatar]').forEach(e => e.insertAdjacentHTML('beforeend', '<a href=\"/sample_user_1\"></a>')); window.komado.show('sample_user_1', false)")
        #expect(try await b.count("[data-app-card]") == 3)
        #expect(try await b.js("return window.komado.go('sample_user_2')") as? Bool == true)
        // 前の人の投稿が残っていても、出さない
        #expect(try await b.js("return window.komado.show('sample_user_2', false)") as? Double == 0)
        try await b.js("document.querySelectorAll('article a[href=\"/sample_user_1\"]').forEach(e => e.setAttribute('href', '/sample_user_2'))")
        #expect(try #require(try await b.js("return window.komado.show('sample_user_2', false)") as? Double) > 50)
    }
}
