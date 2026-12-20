import Foundation
import Testing
import WebKit
@testable import Komado

struct AppTests {
    @Test(arguments: [
        ("https://x.com/home", Destination.inside), ("https://mobile.twitter.com/", .inside), ("about:blank", .inside),
        ("http://x.com/", .browser), ("https://x.com.evil.example/", .browser), ("https://help.x.com/", .browser),
        ("https://x.com@evil.example/", .browser), ("https://t.co/a", .browser),
        ("mailto:a@example.com", .blocked), ("javascript:alert(1)", .blocked), ("file:///etc/hosts", .blocked),
    ])
    func destinations(url: String, want: Destination) { #expect(destination(for: URL(string: url)!) == want) }

    @Test func trustsOnlyTheMainPage() {
        #expect(isTrustedSender(isMainFrame: true, scheme: "https", host: "x.com", port: 0))
        #expect(!isTrustedSender(isMainFrame: false, scheme: "https", host: "x.com", port: 0))
        #expect(!isTrustedSender(isMainFrame: true, scheme: "http", host: "x.com", port: 0))
        #expect(!isTrustedSender(isMainFrame: true, scheme: "https", host: "x.com.evil.example", port: 0))
        #expect(!isTrustedSender(isMainFrame: true, scheme: "https", host: "x.com", port: 8443))
    }

    @Test func composerStaysOnlyOnTheWritingPages() {
        #expect(isComposing("/compose/post") && isComposing("/intent/tweet") && isComposing("/compose/post/unsent/drafts"))
        #expect(!isComposing("/home") && !isComposing("/composer"))
    }

    /// ページを別の入れ物へ移す途中で、大きさが 0 にならない。なると X が一覧を組み直し、見ていた位置が動く
    @MainActor @Test func pagesNeverShrinkToNothingWhileMoving() {
        final class Page: WKWebView {
            var sizes: [NSSize] = []
            override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); sizes.append(size) }
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: .borderless, backing: .buffered, defer: true)
        let page = Page(frame: .zero), column = Perch(frame: NSRect(x: 0, y: 0, width: 300, height: 500)), wide = Perch(frame: .zero)
        window.contentView?.addSubview(column)
        column.page = page
        #expect(page.superview === column && page.frame.size == column.frame.size)
        page.sizes = []
        column.page = nil
        window.contentView?.addSubview(wide)
        wide.page = page
        #expect(page.superview === column)
        wide.setFrameSize(NSSize(width: 900, height: 600))
        #expect(page.superview === wide)
        column.setFrameSize(NSSize(width: 310, height: 500))
        #expect(page.superview === wide && page.frame.width == 900)
        column.page = page
        wide.setFrameSize(NSSize(width: 800, height: 600))
        #expect(page.superview === column && page.frame.width == 310)
        #expect(page.sizes.allSatisfy { $0.width >= 300 && $0.height >= 500 })
    }

    @Test func refusesOddMessages() {
        #expect(PageMessage(["type": "compose", "replyTo": ""]) == .compose(replyTo: nil))
        #expect(PageMessage(["type": "compose", "replyTo": "1&text=a"]) == nil)
        #expect(PageMessage(["type": "quote", "id": "1000000000000000001"]) == .quote("1000000000000000001"))
        #expect(PageMessage(["type": "quote", "id": "1&text=a"]) == nil && PageMessage(["type": "quote", "id": ""]) == nil)
        #expect(PageMessage(["type": "route", "page": "list", "listId": "12"]) == .route(.list, listID: "12"))
        for body: Any in ["text", ["type": "nope"], ["type": "route", "page": "list"], ["type": "route", "page": "evil"],
                          ["type": "selfLinks", "profile": "/a/../b"], ["type": "selfLinks", "profile": "//evil.example"],
                          ["type": "listName", "listId": "1", "name": String(repeating: "a", count: 201)],
                          ["type": "home", "tab": "other", "names": ["a"], "index": 1], ["type": "home", "tab": "other", "names": [String](), "index": -2],
                          ["type": "theme", "dark": "yes"], ["type": "viewing"], ["type": "viewing", "on": "yes"], ["type": "unread", "notices": -1, "chats": 0], ["type": "notices", "rows": [["kind": "evil", "name": ""]]], ["type": "notices", "rows": [["kind": "like", "name": String(repeating: "a", count: 51)]]], ["type": "stats", "ads": -1, "mutes": 0],
                          ["type": "health", "groups": ["ads": "evil"], "missing": [String]()]] as [Any] {
            #expect(PageMessage(body) == nil)
        }
    }

    /// 開く前からあった未読と、読んで減った分は知らせない
    @Test func onlyNewUnreadIsCounted() {
        var unread = Unread()
        var chats: [Int] = [], waiting: [Int] = []
        for (n, c) in [(5, 1), (7, 1), (8, 1), (1, 1), (0, 0), (1, 2)] { chats.append(unread.update(notices: n, chats: c)); waiting.append(unread.waiting) }
        #expect(chats == [0, 0, 0, 0, 0, 2] && waiting == [0, 2, 3, 1, 0, 1])
        unread.told()
        #expect(unread.waiting == 0)
    }

    @Test func noticesSayWhoAndWhat() {
        let news = [News(.repost), News(.reply), News(.repost), News(.like, "甲"), News(.other, "乙")]
        #expect(noticeText(news, chosen: [.chat, .reply, .repost]) ?? ("", "") == ("返信・メンション 1 件、リポスト 2 件", ""))
        #expect(noticeText([News(.like, "甲"), News(.other, "乙")], chosen: [.reply, .other]) == nil) // 選んでいない種類は、名前も出さない
        #expect(noticeText([News(.chat, "甲")], chosen: [.chat]) ?? ("", "") == ("甲", "DM 1 件"))
        #expect(noticeText([News(.reply, "甲"), News(.repost, "乙"), News(.repost, "甲"), News(.repost, "丙"), News(.reply)], chosen: [.reply, .repost]) ?? ("", "") == ("甲、乙 ほか 1 人", "返信・メンション 2 件、リポスト 3 件"))
    }

    @Test func bookmarksAreAStartPage() {
        for path in ["/i/bookmarks", "/i/history", "/i/history/likes"] {
            #expect(Column(kind: .bookmarks).starts(at: path, own: nil) && !needsBack(.people, path: path, own: nil))
        }
        #expect(needsBack(.people, path: "/sample_user_1/followers", own: nil) && !isBookmarks("/i/historyx"))
    }

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func mutesSurviveReopening() throws {
        let url = try folder().appending(path: "sub/mutes.json")
        let store = MuteStore(url: url)
        let rule = MuteRule(kind: .regex, pattern: "a+", createdAt: Date(timeIntervalSince1970: 1), expiresAt: Date(timeIntervalSince1970: 2))
        store.save(rule)
        store.stop(rule.id.uuidString)
        #expect(MuteStore(url: url).rules.map(\.stopped) == ["slow"])
        #expect(MuteStore(url: url).rules.first?.expiresAt == rule.expiresAt)
        store.remove([rule.id])
        #expect(MuteStore(url: url).rules.isEmpty)
    }

    @Test func brokenFileIsKept() throws {
        let dir = try folder(), url = dir.appending(path: "mutes.json")
        try Data("{壊れた".utf8).write(to: url)
        let store = MuteStore(url: url)
        #expect(store.problem != nil)
        store.save(MuteRule(pattern: "a"))
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
        #expect(names.count == 2 && names[0].hasPrefix("mutes.broken-"))
        #expect(try String(contentsOf: dir.appending(path: names[0]), encoding: .utf8) == "{壊れた")
    }

    @Test func newerFileIsNotTouched() throws {
        let url = try folder().appending(path: "mutes.json"), text = #"{"version":2,"rules":{}}"#
        try Data(text.utf8).write(to: url)
        let store = MuteStore(url: url)
        store.save(MuteRule(pattern: "a"))
        #expect(store.problem != nil)
        #expect(try String(contentsOf: url, encoding: .utf8) == text)
    }

    @Test func testerAgreesWithThePage() {
        let tester = MuteTester()
        #expect(tester.problem(with: MuteRule(pattern: " ")) != nil)
        #expect(tester.problem(with: MuteRule(kind: .regex, pattern: "(")) != nil)
        #expect(tester.problem(with: MuteRule(kind: .word, pattern: "(")) == nil)
        #expect(tester.matches(MuteRule(pattern: "ＣＡＴ"), "education"))
        #expect(!tester.matches(MuteRule(kind: .regex, pattern: "^cat"), "education"))
    }

    @Test func oddSettingsFallBack() {
        let store = UserDefaults(suiteName: UUID().uuidString)!
        store.set(9.0, forKey: "pageZoom"); store.set(1.0, forKey: "refreshSeconds"); store.set("pink", forKey: "appearance"); store.set("../x", forKey: "ownName")
        let settings = Settings(store: store)
        #expect(settings.pageZoom == 1 && settings.refreshSeconds == 30 && settings.appearance == .system && settings.ownName == "" && settings.hideAds)
        for _ in 0..<9 { settings.zoom(by: 0.1) }
        #expect(settings.pageZoom == 1.5)
    }

    @Test func accountsKeepTheirOwnLists() {
        let store = UserDefaults(suiteName: UUID().uuidString)!
        store.set("sample_user_1", forKey: "ownName")
        store.set(try? JSONEncoder().encode([SavedList(id: "1", name: "a")]), forKey: "lists")
        let first = Settings(store: store)
        #expect(first.account.isFirst && first.ownName == "sample_user_1" && first.lists.count == 1)
        let new = Account()
        first.accounts.append(new); first.accountID = new.id; first.ownName = "sample_user_2"
        #expect(first.lists.isEmpty && first.accounts[0].ownName == "sample_user_1")
        // 起動し直しても、選んだアカウントと id が変わらない
        let again = Settings(store: store)
        #expect(again.accounts == first.accounts && again.accountID == new.id && !again.account.isFirst)
    }

    @Test func accountsFromBeforeColumnsStillLoad() throws {
        // 列のなかった版の保存が読めないと、ログインの記録ごと消える
        let store = UserDefaults(suiteName: UUID().uuidString)!
        let id = UUID()
        store.set(Data(#"[{"id":"\#(id)","isFirst":true,"ownName":"sample_user_1","lists":[]}]"#.utf8), forKey: "accounts")
        let settings = Settings(store: store)
        #expect(settings.account.id == id && settings.ownName == "sample_user_1" && settings.account.columns == nil)
    }

    @Test func columnsOpenOnlyKnownPages() {
        #expect(Column(kind: .list, detail: "12").path(own: nil) == "/i/lists/12" && Column(kind: .list, detail: "../a").path(own: nil) == "/home")
        #expect(Column(kind: .search, detail: "/search?q=a%20b").path(own: nil) == "/search?q=a%20b" && Column(kind: .search, detail: "//evil.example").path(own: nil) == "/explore")
        #expect(Column(kind: .trends).starts(at: "/explore/tabs/news", own: nil) && !Column(kind: .trends).starts(at: "/search", own: nil))
        #expect(Column(kind: .profile).starts(at: "/me", own: "/me") && !Column(kind: .profile).starts(at: "/me/status/1", own: "/me") && !Column(kind: .lists).starts(at: "/me", own: "/me"))
        #expect(Column(kind: .trends).path(own: nil) == "/explore/tabs/trending" && Browser.Target.allCases.allSatisfy { Column.Kind(rawValue: $0.rawValue) != nil })
        #expect(Column(kind: .chat).path(own: nil) == "/i/chat" && Column(kind: .chat).starts(at: "/i/chat", own: nil) && !Column(kind: .chat).starts(at: "/i/chat/1-2", own: nil))
        #expect(needsBack(.chat, path: "/i/chat/1-2", own: nil) && !needsBack(.chat, path: "/i/chat", own: nil))
        #expect(Column(kind: .profile).path(own: "/sample_user_1") == "/sample_user_1" && Column(kind: .profile).path(own: nil) == "/home")
        #expect(Column.fit([300, 600], in: 1800) == [600, 1200] && Column.fit([300, 600], in: 500) == [300, 600])
    }

    /// どこまで引いても、行き先は範囲の中で、列は重ならず、放した見た目と入れ替えた後の並びが一致する
    @Test func liftedColumnLandsWhereTheGapIs() {
        let id = ObjectIdentifier(Settings.self), widths = [300.0, 400, 500, 350]
        #expect(Lift(id: id, from: 2, widths: widths, pull: -200).to == 2 && Lift(id: id, from: 2, widths: widths, pull: -201).to == 1)
        #expect(Lift(id: id, from: 1, widths: widths, pull: 200, scrolled: 51).to == 2 && Lift(id: id, from: 3, widths: widths, pull: -9999).to == 1)
        for from in 1..<4 {
            var before = 1
            for pull in stride(from: -2000.0, through: 2000, by: 7) {
                var lift = Lift(id: id, from: from, widths: widths, pull: pull)
                #expect((1..<4).contains(lift.to) && lift.to >= before)
                before = lift.to
                lift.isHeld = false
                var order = Array(widths.indices)
                order.insert(order.remove(at: from), at: lift.to)
                var x = 0.0
                for i in order {
                    #expect(abs(widths[..<i].reduce(0, +) + lift.offset(i) - x) < 0.001)
                    if i == from { #expect(abs(lift.slot - x) < 0.001) }
                    x += widths[i]
                }
            }
        }
    }

    @Test func columnsCanBeRearrangedAndComeBack() async throws {
        let store = UserDefaults(suiteName: UUID().uuidString)!
        let mutes = MuteStore(url: try folder().appending(path: "mutes.json")), settings = Settings(store: store)
        settings.account.isFirst = false // 本物の保存領域を使わない
        let deck = Deck(settings: settings, mutes: mutes)
        #expect(deck.isSingle && deck.offers(.home))
        deck.add(Column(kind: .notifications)); deck.add(Column(kind: .list, detail: "12"))
        #expect(deck.active === deck.columns[2])
        deck.move(deck.columns[2], by: -1)
        // いちばん左は、動かず、閉じられず、その左にも置けない
        deck.move(deck.columns[1], by: -1); deck.move(deck.columns[0], by: 1); deck.remove(deck.columns[0])
        try await Task.sleep(for: .milliseconds(50))
        #expect(deck.columns.map(\.column.kind) == [.home, .list, .notifications])
        deck.move(deck.columns[2], by: -9999); deck.move(deck.columns[1], by: 9999)
        #expect(deck.columns.map(\.column.kind) == [.home, .list, .notifications])
        // 窓を埋めているときは隣と分け合い、下限で止まる
        deck.resize(0, from: [360, 360, 360], by: 100, shared: true)
        #expect(deck.columns.map(\.column.width) == [400, 320, 360])
        deck.resize(0, from: [360, 360, 360], by: 9999, shared: false)
        #expect(deck.columns[0].column.width == 600)
        deck.save()
        // もうある画面は、増やさずに移る
        deck.go(.notifications); deck.go(.lists)
        #expect(deck.columns.count == 3 && deck.active === deck.columns[1])
        let again = Deck(settings: Settings(store: store), mutes: mutes)
        #expect(again.columns.map(\.column) == deck.columns.map(\.column))
        // ドックからは増やさず、いちばん左の中身が切り替わる。覚えておくのはタイムライン
        #expect(!deck.offers(.home) && !deck.offers(.lists) && !deck.offers(.notifications) && deck.offers(.search) && deck.offers(.profile))
        deck.go(.search)
        #expect(deck.offers(.home) && !deck.offers(.search))
        #expect(deck.writingColumn === deck.columns[0]) // ホームもプロフィールもない
        #expect(deck.columns.map(\.column.kind) == [.search, .list, .notifications] && deck.active === deck.columns[0])
        #expect(Deck(settings: Settings(store: store), mutes: mutes).columns.map(\.column.kind) == [.home, .list, .notifications])
        deck.save()
        #expect(settings.account.columns?.map(\.kind) == [.home, .list, .notifications])
        deck.go(.notifications); deck.go(.home)
        deck.activate(deck.columns[2])
        #expect(deck.writingColumn === deck.columns[0])
        deck.go(.home)
        #expect(deck.columns.map(\.column.kind) == [.home, .list, .notifications] && deck.active === deck.columns[0])
        // ドックから増やすのは、設定で選んだときだけ。上限まで
        settings.dockAddsColumns = true; settings.columnLimit = 4
        deck.go(.search); deck.go(.profile)
        #expect(deck.columns.map(\.column.kind) == [.profile, .list, .notifications, .search])
        // 上限を下げても、今ある列は残る
        settings.columnLimit = 2
        #expect(deck.columns.count == 4 && Deck(settings: Settings(store: store), mutes: mutes).columns.count == 4)
        // 前の版で保存した並びは、ホームを左に寄せる
        settings.account.columns = [.profile, .home, .search, .notifications].map { Column(kind: $0) }
        #expect(Deck(settings: settings, mutes: mutes).columns.map(\.column.kind) == [.home, .profile, .search, .notifications])
        // 書き込み欄は、ホームがあればホーム、切り替わっていればプロフィール
        let three = Deck(settings: settings, mutes: mutes)
        three.activate(three.columns[2])
        #expect(three.writingColumn === three.columns[0])
        three.go(.trends)
        #expect(three.writingColumn === three.columns[1])
        settings.columnLimit = 6
        for _ in 0..<9 { deck.add(Column()) }
        #expect(deck.columns.count == 6)
        while deck.columns.count > 1 { let n = deck.columns.count; deck.remove(deck.columns[1]); while deck.columns.count == n { try await Task.sleep(for: .milliseconds(10)) } }
        deck.remove(deck.active)
        try await Task.sleep(for: .milliseconds(50))
        #expect(deck.isSingle)
    }

    @Test func faceMustBeASmallJpegFromX() {
        let jpeg = Data([0xFF, 0xD8, 0xFF]), url = "https://pbs.twimg.com/profile_images/1/a.jpg"
        #expect(PageMessage(["type": "face", "url": url, "image": jpeg.base64EncodedString()]) == .face(url: url, image: jpeg))
        #expect(PageMessage(["type": "face", "url": "https://example.com/a.jpg", "image": jpeg.base64EncodedString()]) == nil)
        #expect(PageMessage(["type": "face", "url": url, "image": Data("<html>".utf8).base64EncodedString()]) == nil)
        #expect(PageMessage(["type": "face", "url": url, "image": String(repeating: "A", count: 40_004)]) == nil)
    }

    @Test func peekTakesOnlyANameAndABox() {
        #expect(PageMessage(["type": "peek", "name": "sample_user_1", "x": 1.0, "y": 2.5, "width": 3.0, "height": 4.0]) == .peek(name: "sample_user_1", box: CGRect(x: 1, y: 2.5, width: 3, height: 4)))
        #expect(PageMessage(["type": "peek", "name": ""]) == .peek(name: nil, box: .zero))
        #expect(PageMessage(["type": "peek", "name": "a/b", "x": 1.0, "y": 2.0, "width": 3.0, "height": 4.0]) == nil)
        #expect(PageMessage(["type": "peek", "name": "a"]) == nil)
    }

    @Test func backShowsOnlyWhereNeeded() {
        #expect(needsBack(.post, path: "/a/status/1", own: "/me") && needsBack(.profile, path: "/meme", own: "/me"))
        #expect(!needsBack(.home, path: "/home", own: "/me") && !needsBack(.profile, path: "/Me/likes", own: "/me"))
    }

    /// 仕様 1.3・4.2・12.4：書いてはいけないもの
    @Test func webFilesKeepTheRules() {
        let files = [("markers", "js"), ("mute", "js"), ("modern", "js"), ("main", "js"), ("compose", "js"), ("style", "css"), ("chat", "css"), ("compose", "css"), ("peek", "js"), ("peek", "css")].map { ($0.0, webFile($0.0, $0.1)) }
        for (name, text) in files {
            for word in ["fetch(", "XMLHttpRequest", "WebSocket", "document.cookie", "localStorage", "__react", "console.", "innerHTML", "http://", "scrollBy"] {
                #expect(!text.contains(word), "\(name) に \(word)")
            }
            // 位置を動かすのは main.js の place だけ
            #expect(text.components(separatedBy: "scrollTo").count == (name == "main" ? 2 : 1))
            if name != "markers" && name != "chat" { #expect(!text.contains("data-testid"), "\(name) に X のセレクター") }
            // 新しい版だけの作りは modern.js にも書く
            if name != "markers" && name != "modern" { #expect(!text.contains("[role="), "\(name) に X のセレクター") }
        }
        // 仕様 8.1：X の作りを指す書き方も、スクリプトでは markers.js と modern.js にだけ。CSS は 8.1 の例外の 1 か所だけ
        for name in ["main", "compose", "peek", "mute"] {
            for word in ["[role", "data-key", "data-icon", "data-slot"] { #expect(!webFile(name, "js").contains(word), "\(name) に X のセレクター \(word)") }
        }
        // 仕様 12.1・14.1：埋め込みの枠では、最初の行で何もせず終わる
        for name in ["main", "compose", "peek"] { #expect(webFile(name, "js").split(separator: "\n").dropFirst().first?.contains("window !== top") == true, "\(name)") }
        for name in ["style", "compose", "peek"] {
            #expect(webFile(name, "css").components(separatedBy: "data-slot").count == (name == "style" ? 2 : 1), "\(name).css に X のセレクター")
        }
    }

    /// 仕様 6.18：使う絵がすべてあり、使わない絵を配らない
    @Test func everyIconIsBundled() throws {
        let used = Set(Glyph.names.values.map { $0.replacing("*", with: "") } + SidebarItem.all.map(\.icon) + ["square-pen", "triangle-alert"])
        let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Icons")
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(Set(files.filter { $0.hasSuffix(".svg") }.map { $0.replacing(".svg", with: "") }) == used)
        #expect(files.contains("LICENSE"))
        for name in used { #expect(NSImage(data: Data(Glyph.svg(name).utf8))?.isValid == true, "\(name)") }
        #expect(Glyph.svg("heart*").contains(#"fill="currentColor""#) && !Glyph.svg("heart").contains(#"fill="currentColor""#))
    }

    @Test func samplesAreMadeUp() throws {
        let dir = URL(filePath: #filePath).deletingLastPathComponent()
        for file in ["SamplePage.swift", "NewSample.swift"] {
            let text = try String(contentsOf: dir.appending(path: file), encoding: .utf8)
            #expect(!text.contains("twimg" + ".com") && !text.contains("t.co" + "/"))
            let pages: Set<Substring> = ["home", "explore", "notifications", "search", "i", "testable", "discardableResult", "escaping", "MainActor", "Sendable"]
            for match in text.matches(of: /(?:href=["']\/|@)(\w+)/) where !pages.contains(match.1) { #expect(match.1.hasPrefix("sample_user_"), "\(match.1)") }
        }
    }
}
