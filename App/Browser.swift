// WKWebView と、ページとのやりとり（仕様 4.3・5・6.3・9.4・12章）
import SwiftUI
import WebKit
import os

private let log = Logger(subsystem: "com.ninjin.komado", category: "page")

@Observable
final class Browser: NSObject, Identifiable, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandlerWithReply {
    enum Target: String, CaseIterable { case home, notifications, lists, search, trends, profile, chat, bookmarks }
    enum Sort: String { case recent, popular }

    let settings: Settings
    let mutes: MuteStore
    let webView: WKWebView
    /// この列が最初に開く画面と、幅（仕様 6.12）
    var column: Column { didSet { if column.kind != oldValue.kind { pushConfig() } } }
    @ObservationIgnored weak var deck: Deck?

    private(set) var page: PageKind
    private(set) var listID: String?
    private(set) var listName: String?
    private(set) var tab = HomeTab.unknown
    /// X のホームのタブ。利用者が足したものも含む。メモリにだけ持つ
    private(set) var tabNames: [String] = []
    private(set) var tabIndex = -1
    private(set) var canGoBack = false
    /// 開いている画面のパス。メモリにだけ持つ
    private(set) var path = ""
    /// 検索している語
    private(set) var word: String?
    /// アプリから切り替えて成功したときだけ分かる（仕様 6.4）
    private(set) var sort: Sort?
    private(set) var health: [String: Health] = [:]
    private(set) var missing: [String] = []
    private(set) var hidden = (ads: 0, mutes: 0)
    /// 外枠の明るさをページに合わせる（ページの明るさは X の設定で決まる）
    private(set) var isDark: Bool? { didSet { matchWindow() } }
    /// 自分の画面のパス。メモリにだけ持つ
    private(set) var selfPath: String?
    private(set) var loadError: Int?
    private(set) var stopped = false
    /// 自動更新の間だけ重ねる、直前の画面の写し。メモリにだけ持つ
    private(set) var cover: NSImage?
    @ObservationIgnored private var renewal = Renewal()
    /// 取り直しを始めた画面。リスト一覧なら nil。途中で打ち切られたら、戻れるように残す
    @ObservationIgnored private var renewing: URL?
    /// ページを丸ごと読み込んでいて、まだ一覧が出ていない。X の起動画面を見せないために使う（仕様 6.1）
    private(set) var isStarting: Bool
    /// 写真か動画を拡大しているか。その間は、ページを列から窓いっぱいへ移す
    private(set) var isViewing = false { didSet { if isViewing != oldValue { clear() } } }
    /// 拡大の間、列に残す一覧の写し。ページが窓いっぱいに移ると、列が空になる
    private(set) var still: NSImage?
    @ObservationIgnored private var viewTask: Task<Void, Never>?
    @ObservationIgnored private var startTask: Task<Void, Never>?
    @ObservationIgnored private var isReturning = false
    var notice: String?
    /// 一覧を引っ張っている長さと、離したあとの更新の途中か
    private(set) var pull = 0.0
    private(set) var isPulling = false
    /// 「おすすめを表示中」の帯。1回の起動で1度だけ出す
    var asksTab = false
    @ObservationIgnored private var askedTab = false
    /// 一覧の上の書き込み欄。この列で開いていなければ nil。開け閉めは Deck が行う
    var composer: Composer? { didSet { Task { _ = await call("return window.komado?.hold(on)", ["on": composer != nil]) } } }
    /// リスト一覧は、ホームを開いてからたどる
    @ObservationIgnored private var wantsLists = false
    /// 最近の投稿の札と、その相手のアイコンの場所（出していなければ nil）
    private(set) var peek: Peek?
    private(set) var peekBox: CGRect?
    @ObservationIgnored private var peekTask: Task<Void, Never>?
    @ObservationIgnored private var backWatch: NSKeyValueObservation?
    @ObservationIgnored private var pathWatch: NSKeyValueObservation?
    @ObservationIgnored private var lookWatch: NSKeyValueObservation?

    // 持ち続けないと領域が作り直され、スクリプトの変数が消える（仕様 4.3）
    @ObservationIgnored private let world = WKContentWorld.world(name: "komado")
    @ObservationIgnored private var restUntil = Date.distantPast
    @ObservationIgnored private var lastCrash = Date.distantPast
    /// ページを丸ごと読み込んだ時刻
    @ObservationIgnored private var loaded = Date.now
    @ObservationIgnored private var tidied = Date.distantPast
    @ObservationIgnored private var isTidying = false

    /// ログインして、X の画面が動いている
    var isReady: Bool { page != .login && !settings.plainMode }
    var isBroken: Bool { health.values.contains(.broken) }
    /// 列の最初の画面にいるか。DM は、会話の中も同じ種類の画面
    var isAtStart: Bool { column.isStart(page) && (page != .chat || path == "/i/chat") && (column.kind != .bookmarks || isBookmarks(path)) }
    var showsBack: Bool { canGoBack && (needsBack(page, path: path, own: ownPath) || deck?.isSingle == false && page != .login && !isAtStart) }
    var tabTitle: String {
        switch tab {
        case .following: "フォロー中"
        case .forYou: "おすすめ"
        case .other: tabNames[tabIndex]
        case .unknown: "ホーム"
        }
    }
    var listTitle: String { settings.lists.first { $0.id == listID }?.name ?? listName ?? "リスト" }
    var ownPath: String? { selfPath ?? (settings.ownName.isEmpty ? nil : "/" + settings.ownName) }

    init(settings: Settings, mutes: MuteStore, column: Column) {
        self.settings = settings
        self.mutes = mutes
        self.column = column
        page = settings.plainMode ? .raw : .home
        isStarting = !settings.plainMode
        let config = WKWebViewConfiguration()
        config.websiteDataStore = settings.account.dataStore
        config.preferences.isElementFullscreenEnabled = true
        let view = PullView(frame: .zero, configuration: config)
        webView = view
        super.init()
        view.mayPull = { [weak self] in
            guard let self, renewal.step == .idle, peekBox == nil, !isStarting, !isPulling, page != .lists else { return false }
            return await call("return window.komado?.canPull()") as? Bool == true
        }
        view.pulled = { [weak self] in self?.pull = $0 }
        view.released = { [weak self] in self?.pullDown() }
        view.touched = { [weak self] in if let self { deck?.activate(self) } }
        webView.allowsBackForwardNavigationGestures = true
        webView.navigationDelegate = self
        webView.uiDelegate = self
        #if DEBUG
        webView.isInspectable = true
        #endif
        config.userContentController.addScriptMessageHandler(self, contentWorld: world, name: "app")
        backWatch = webView.observe(\.canGoBack) { [weak self] view, _ in
            MainActor.assumeIsolated { self?.canGoBack = view.canGoBack }
        }
        pathWatch = webView.observe(\.url) { [weak self] view, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.path = view.url?.path() ?? ""
                self.word = view.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value }
                // 検索の列は、次の起動でも同じ語で開く
                if self.column.kind == .search, self.path == "/search", let query = view.url?.query() { self.remember { $0.detail = "/search?" + query } }
            }
        }
        lookWatch = NSApplication.shared.observe(\.effectiveAppearance) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.matchWindow() }
        }
        installScript()
        applySettings()
    }

    // MARK: 差し込み

    static var script: String {
        "(() => {\n" + ["markers", "mute", "modern", "main"].map { webFile($0, "js") }.joined(separator: "\n") + "\n})();"
    }

    private func installScript() {
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        guard !settings.plainMode else { return }
        controller.addUserScript(WKUserScript(source: Self.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: world))
    }

    private var paper: [String] { [false, true].compactMap { settings.backdrop.tint(settings.backdropDepth, dark: $0)?.css } }

    func paint() {
        if settings.backdrop != .photo { Task { _ = await call("return window.komado?.paint(paper)", ["paper": paper]) } }
    }

    var config: [String: Any] {
        ["hideAds": settings.hideAds, "autoRefresh": settings.autoRefresh, "writing": composer != nil, "place": column.kind.rawValue, "refreshSeconds": Renewal.pace(settings.refreshSeconds, columns: deck?.columns.count ?? 1), "hideSuggestions": settings.hideSuggestions, "wall": settings.backdrop == .photo, "paper": paper, "ownName": settings.ownName, "face": settings.account.faceURL ?? "",
         "mutes": mutes.rules.filter { $0.stopped == nil && !$0.isExpired() }.map(\.payload)]
    }

    func applySettings() {
        NSApplication.shared.appearance = switch settings.appearance {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
        webView.pageZoom = settings.pageZoom
        clear()
        pushConfig()
    }

    private func endViewing() {
        viewTask?.cancel()
        isViewing = false
        still = nil
    }

    /// 列の上に何かを出す前に、拡大を X のボタンで閉じる
    func closeViewer() { if isViewing { Task { _ = await call("return window.komado?.shut()") } } }

    /// 写しを敷いてからページを移し、戻すときは、ページが元の幅で描かれてから写しを外す（仕様 6.1）
    private func view(_ on: Bool) {
        viewTask?.cancel()
        if !on { isViewing = false }
        viewTask = Task {
            if on {
                let image = still == nil ? try? await webView.takeSnapshot(configuration: nil) : still
                if Task.isCancelled { return }
                still = image
                isViewing = true
            } else {
                try? await Task.sleep(for: .milliseconds(200))
                if !Task.isCancelled { still = nil }
            }
        }
    }

    /// 写真の背景と、写真の拡大では、ページを透かす。公開の方法がないので、使えない版ではふつうの地のままにする
    private func clear() {
        if webView.responds(to: Selector(("_setDrawsBackground:"))) { webView.setValue(settings.backdrop != .photo && !isViewing, forKey: "drawsBackground") }
    }

    func matchWindow() {
        // ページには本来の明るさを渡し続ける。窓に釣られると、X の「端末に合わせる」が戻らなくなる
        webView.appearance = NSApplication.shared.effectiveAppearance
        webView.window?.appearance = isDark.flatMap { NSAppearance(named: $0 ? .darkAqua : .aqua) }
    }

    func pushConfig() {
        Task { _ = await call("return window.komado?.setConfig(config)", ["config": config]) }
    }

    private func call(_ body: String, _ arguments: [String: Any] = [:]) async -> Any? {
        guard !settings.plainMode, webView.url?.host() == "x.com" else { return nil }
        do { return try await webView.callAsyncJavaScript(body, arguments: arguments, in: nil, contentWorld: world) } catch {
            log.error("script call failed \((error as NSError).code)")
            return nil
        }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
        let origin = message.frameInfo.securityOrigin
        guard isTrustedSender(isMainFrame: message.frameInfo.isMainFrame, scheme: origin.protocol, host: origin.host, port: origin.port),
              let known = PageMessage(message.body) else { return (nil, "refused") }
        return (receive(known), nil)
    }

    private func receive(_ message: PageMessage) -> Any? {
        switch message {
        case .hello:
            return ["config": config, "css": webFile("style", "css") + Glyph.css, "chat": webFile("chat", "css") + Glyph.css]
        case .route(let kind, let id):
            let wasOut = page == .login
            page = kind
            if wasOut, kind != .login { deck?.loggedIn() }
            // リスト一覧の列で 1 つ選んだら、そのリストの列になる
            if let id, kind == .list, column.kind == .lists || column.kind == .list { remember { $0.kind = .list; $0.detail = id; $0.name = settings.lists.first { $0.id == id }?.name } }
            peekBox = nil
            listID = id
            listName = nil
            health = [:]
            missing = []
            hidden = (0, 0)
            if kind == .login { selfPath = nil }
            if [.login, .raw, .editor, .chat].contains(kind) { isStarting = false }
            log.notice("page \(kind.rawValue, privacy: .public)")
        case .listName(let id, let name): if id == listID { listName = name; if column.detail == id { remember { $0.name = name } } }
        case .selfLinks(let profile):
            selfPath = profile
            let name = String(profile.dropFirst())
            if settings.ownName != name {
                settings.account.face = nil
                settings.account.faceURL = nil
                settings.ownName = name
            }
        case .face(let url, let image):
            settings.account.faceURL = url
            settings.account.face = image
        case .home(let new, let names, let index):
            // 自動更新の読み込み中は、前のタブの名前を出したままにする
            if new == .unknown, cover != nil || isStarting { break }
            if new != .following { sort = nil }
            tab = new
            tabNames = names
            tabIndex = index
            if new != .forYou { asksTab = false }
            if !askedTab, new != .unknown { askedTab = true; asksTab = new == .forYou }
        case .compose(let id): compose(replyTo: id)
        case .quote(let id): deck?.compose(quote: id)
        case .peek(let name?, let box): showPeek(name, box)
        case .peek(nil, _): leavePeek()
        case .refresh(let quick): autoReload(quick: quick)
        case .shown: Task { [stamp = renewal.stamp, startTask] in try? await Task.sleep(for: .milliseconds(400)); advance(.done, stamp); if startTask == self.startTask { isStarting = false }; if wantsLists { wantsLists = false; go(.lists) }; await deck?.prepareDesk() }
        case .health(let groups, let names):
            health = groups
            missing = names
            if isBroken { log.error("broken markers \(names.joined(separator: ","), privacy: .public)") }
        case .theme(let dark): isDark = dark
        case .viewing(let on): view(on)
        case .unread(let notices, let chats): deck?.tell(notices: notices, chats: chats, from: self)
        case .notices(let news): deck?.tell(news, from: self)
        case .stats(let ads, let count): hidden = (ads, count)
        case .ruleError(let id, let reason): if reason == "slow" { mutes.stop(id) }
        }
        return nil
    }

    /// 列を閉じる。知らせの受け口が自分を握っているので、外さないとページが裏で動き続ける
    func close() {
        composer = nil
        peekTask?.cancel()
        peek = nil
        peekBox = nil
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        controller.removeAllScriptMessageHandlers()
    }

    // MARK: 利用者の操作

    /// この列の画面を開く
    func start() {
        wantsLists = column.kind == .lists
        load(column.path(own: ownPath))
    }

    /// 窓に出さずに開く。読み終えたら close() する
    func startUnseen() {
        webView.frame = CGRect(x: 0, y: 0, width: 400, height: 800)
        webView.configuration.preferences.inactiveSchedulingPolicy = .none // 見えていないと、途中で止まる
        start()
    }

    /// DM の一覧にある、今届いた会話の相手の名前。会話は開かない
    func callers(_ count: Int) async -> [String] { await call("return window.komado?.callers(count)", ["count": count]) as? [String] ?? [] }

    private func remember(_ change: (inout Column) -> Void) {
        var new = column
        change(&new)
        if new != column { column = new; deck?.save() }
    }

    func load(_ path: String) { webView.load(URLRequest(url: URL(string: "https://x.com" + path)!)) }

    func reload() {
        stopped = false
        loadError = nil
        // リスト一覧だけは、直接読み込むと X が起動画面のまま止まる（仕様 6.3）
        if webView.url == nil { start() } else if page == .lists { load("/home") } else if let home = Renewal.wayBack(from: webView.url, to: renewing) { webView.load(URLRequest(url: home)) } else { webView.reload() }
    }

    /// quick は、もう届いている新着を出すか、上へ戻るだけで、通信が起きない。休んでいる間も行う
    private func autoReload(quick: Bool) {
        guard renewal.step == .idle, peekBox == nil else { return }
        if quick { Task { await renew(quick: true) }; return }
        guard restUntil < .now else { return }
        // 省電力モードでは 2 分に 1 回まで
        if ProcessInfo.processInfo.isLowPowerModeEnabled { restUntil = .now + 110 }
        Task { await renew() }
    }

    /// WebKit がため込んだ分を手放させる時か（仕様 6.17）
    var needsTidying: Bool { WKWebView.canReleaseSpare && !isTidying && max(tidied, loaded).timeIntervalSinceNow < -180 && page != .login && !isStarting && renewal.step == .idle && !isViewing && composer == nil && peekBox == nil }

    func tidy() async {
        isTidying = true
        defer { isTidying = false }
        guard await call("return window.komado?.isResting(10000) && !window.komado.isPlaying()") as? Bool == true, !isViewing, composer == nil, peekBox == nil, let stamp = await putCover() else { return }
        tidied = .now
        // 片づけた直後の 1 コマは、ページがまっ白になる。写しが画面に出てから、その下で行う
        await webView.releaseSpare { renewal.stamp == stamp }
        try? await Task.sleep(for: .milliseconds(500))
        advance(.done, stamp)
    }

    /// 通知の一覧を取り直し、増えた行の種類を知らせる。窓が隠れていても行う（仕様 6.16）。使っている途中など、見分けられなければ false
    func checkNotices() async -> Bool {
        guard renewal.step == .idle, peekBox == nil, !isViewing, composer == nil, restUntil < .now,
              await call("return window.komado?.isFree()") as? Bool == true else { return false }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { restUntil = .now + 110 }
        guard await renew() else { return false }
        return await call("return window.komado?.sift()") as? Bool == true
    }

    /// 引っ張って離した。利用者の操作なので、自動更新が休んでいても行う
    private func pullDown() {
        guard renewal.step == .idle else { return }
        isPulling = true
        Task { await renew() }
    }

    /// 今の画面の写しを重ねる。重ねたら、外すときに advance へ渡す番号を返す。重ねるのは一度に 1 つだけ
    private func putCover() async -> Int? {
        guard renewal.begin() else { return nil }
        watch()
        let stamp = renewal.stamp, image = try? await webView.takeSnapshot(configuration: nil)
        guard advance(image == nil ? .failed : .covered, stamp), let image else { return nil }
        cover = image
        return renewal.stamp
    }

    /// 途中を見せないよう、今の画面の写しを重ねてから一覧を取り直す（仕様 6.4）
    /// 読み直さずに取り直せたら true
    @discardableResult
    private func renew(quick: Bool = false) async -> Bool {
        guard let stamp = await putCover() else { return false }
        let here = webView.url
        renewing = page == .lists ? nil : here
        // 写しが画面に出る前にページが動くと、まっ白な画面が見える
        try? await Task.sleep(for: .milliseconds(120))
        guard renewal.stamp == stamp else { return false }
        // その間に利用者が別の画面へ移った。移った先には触らない
        guard webView.url == here else { advance(.stopped, stamp); return false }
        let isDone = await call("return window.komado?.renew(quick)", ["quick": quick]) as? Bool == true
        return advance(isDone ? .done : .failed, stamp) && isDone
    }

    /// 取り直しを進め、その段階に要ることをする
    @discardableResult
    private func advance(_ event: Renewal.Event, _ stamp: Int) -> Bool {
        guard renewal.on(event, stamp) else { return false }
        if renewal.step == .idle { cover = nil; isPulling = false }
        if event == .done { renewing = nil }
        if renewal.step == .reloading {
            // 投稿が出なかった。負担を重ねないよう 5 分休む
            restUntil = .now + 300
            // 途中の何もない画面にいるかもしれないので、読み直さずに、元の画面を開く
            if let renewing { webView.load(URLRequest(url: renewing)) } else { load("/home") }
        }
        watch()
        return true
    }

    /// 何も起きなくても、覆いを残さない
    private func watch() {
        guard let limit = renewal.limit else { return }
        Task { [weak self, stamp = renewal.stamp] in
            try? await Task.sleep(for: .seconds(limit), clock: .suspending) // Mac が眠っている間は数えない
            self?.advance(.expired, stamp)
        }
    }

    /// 素の表示の入り切りを反映する
    func applyPlain() {
        installScript()
        reload() // page を見て決めるので、page を変える前に
        page = .raw
        health = [:]
        missing = []
        isDark = nil
    }

    /// ページのリンクを押す。なければ URL を読み込む
    func go(_ target: Target) {
        let path: String
        switch target {
        case .home: path = "/home"
        case .notifications: path = "/notifications"
        case .search: path = "/explore"
        case .chat: path = "/i/chat"
        case .bookmarks: return visit("/i/bookmarks") // X のメニューの中にあり、リンクが出ていない
        case .trends: path = Column(kind: .trends).path(own: nil)
        case .profile: guard let own = ownPath else { return }; path = own
        case .lists:
            focusPage()
            Task { if await call("return window.komado?.openLists()") as? Bool != true { notice = "リスト一覧を開けませんでした" } }
            return
        }
        focusPage()
        Task {
            if await call("return window.komado?.navigate(target)", ["target": target.rawValue]) as? Bool != true { load(path) }
        }
    }

    /// 列の最初の画面へ戻る。履歴にあれば、見ていた位置のまま
    func goToStart() {
        if let item = webView.backForwardList.backList.last(where: { column.starts(at: $0.url.path(), own: ownPath) }) {
            focusPage()
            webView.go(to: item)
        } else if column.kind == .list, let id = column.detail { openList(id) } else if let target = Target(rawValue: column.kind.rawValue) { go(target) }
    }

    func openList(_ id: String) { visit("/i/lists/" + id) }

    /// X の画面の切り替えで移る。丸ごとの読み込みは十数回の通信になり、X の回数制限に近づくので、できないときだけ
    private func visit(_ path: String) {
        focusPage()
        Task { if await call("return window.komado?.open(path)", ["path": path]) as? Bool != true { load(path) } }
    }

    func selectHome(_ tab: HomeTab, _ sort: Sort? = nil) {
        asksTab = false
        focusPage()
        Task {
            let done = await call("return window.komado?.selectHome(tab, sort)", ["tab": tab.rawValue, "sort": sort?.rawValue ?? NSNull()]) as? Bool
            if done == true { self.sort = sort } else { notice = "切り替えられませんでした。もう一度選んでください" }
        }
    }

    func selectTab(_ index: Int) {
        focusPage()
        Task { if await call("return window.komado?.selectTab(index)", ["index": index]) as? Bool != true { notice = "切り替えられませんでした。もう一度選んでください" } }
    }

    func compose(replyTo id: String? = nil) { deck?.compose(replyTo: id) }

    private func showPeek(_ name: String, _ box: CGRect) {
        peekTask?.cancel()
        let peek = self.peek ?? Peek(store: webView.configuration.websiteDataStore) { [weak self] url in
            self?.peekBox = nil
            if destination(for: url) == .inside { self?.visit(url.path() + (url.query().map { "?" + $0 } ?? "")) } else if destination(for: url) == .browser { NSWorkspace.shared.open(url) }
        }
        self.peek = peek
        peek.inside = false // 札を押して閉じたときは、離れた知らせが来ない
        peek.show(name, zoom: settings.pageZoom)
        let zoom = settings.pageZoom
        peekBox = CGRect(x: box.minX * zoom, y: box.minY * zoom, width: box.width * zoom, height: box.height * zoom)
    }

    /// 札の上へ移る間だけ待って閉じる。しばらく使わなければ、メモリを空けるために捨てる
    func leavePeek() {
        peekTask?.cancel()
        peekTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, peek?.inside != true else { return }
            peekBox = nil
            try? await Task.sleep(for: .seconds(60))
            if !Task.isCancelled { peek = nil }
        }
    }

    /// ボタンを押したあとも、X のショートカットが効くようにする
    func focusPage() { webView.window?.makeFirstResponder(webView) }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        // 埋め込みの枠（X の本人確認など）は止めない
        if let frame = action.targetFrame, !frame.isMainFrame { return .allow }
        switch destination(for: url) {
        case .inside:
            isReturning = action.navigationType == .backForward
            return .allow
        case .browser where isPress(action): NSWorkspace.shared.open(url)
        default: log.notice("blocked navigation")
        }
        return .cancel
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = action.request.url else { return nil }
        switch destination(for: url) {
        case .inside where url.scheme == "https": webView.load(action.request)
        case .browser where page != .login && isPress(action): NSWorkspace.shared.open(url)
        default: if page == .login { notice = "このアプリではユーザー名とパスワードでログインしてください" }
        }
        return nil
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loadError = nil
        stopped = false
        loaded = .now
        sort = nil
        // 取り直しの途中で、利用者が読み直した
        if renewal.step != .reloading { advance(.stopped, renewal.stamp) }
        startTask?.cancel()
        endViewing()
        isStarting = !settings.plainMode && !isReturning && cover == nil
        startTask = Task {
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { isStarting = false }
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let code = (error as NSError).code
        // 102 は自分で移動を止めたとき、-999 は読み込みが重なったとき
        guard code != 102, code != NSURLErrorCancelled else { return }
        // 自動更新の失敗では、今の一覧を残して次を待つ
        if advance(.stopped, renewal.stamp) { return }
        isStarting = false
        loadError = code
        log.error("load failed \(code)")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        log.error("web content process terminated")
        advance(.stopped, renewal.stamp)
        endViewing() // 残すと、止まったページが窓を覆い、「読み直す」を押せない
        // 1回だけ自動で読み直す。5分以内にまた止まったら利用者に任せる
        if lastCrash.timeIntervalSinceNow < -300 { lastCrash = .now; reload() } else { stopped = true }
    }

    /// 投稿に付ける写真を選ぶ
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        await chooseFiles(parameters)
    }
}

extension WKWebView {
    private static let rest = Selector(("_processWillSuspendForTesting:")), wake = Selector(("_processDidResumeForTesting")), join = Selector(("_setRelatedWebView:"))
    static var canReleaseSpare: Bool { instancesRespond(to: rest) && instancesRespond(to: wake) && WKWebViewConfiguration.instancesRespond(to: join) }

    /// 休ませる前の片づけ（使っていないメモリ、展開した画像、組み立てたスクリプトを捨てる）だけをさせて、すぐ起こす。1 コマだけ白くなるので、写しの下で呼ぶ。自分のページだけに効く。公開の方法がないので、使えない版では何もしない
    func releaseSpare(if isCovered: () -> Bool = { true }) async {
        guard Self.canReleaseSpare else { return }
        // WebKit は、前に手放してから同じプロセスのどれかのページが窓に入り直すまで、何も手放さない。空のページを隣に作り、出さない窓へ入れる（仕様 6.17）
        let config = WKWebViewConfiguration()
        config.websiteDataStore = configuration.websiteDataStore
        config.perform(Self.join, with: self)
        let neighbor = WKWebView(frame: NSRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
        let room = NSWindow(contentRect: neighbor.frame, styleMask: [], backing: .buffered, defer: true)
        room.isReleasedWhenClosed = false
        room.contentView?.addSubview(neighbor)
        defer { neighbor.removeFromSuperview() }
        try? await Task.sleep(for: .milliseconds(150)) // 窓に入ったことが伝わり、写しが画面に出るまで
        guard isCovered() else { return }
        let done: @convention(block) () -> Void = {}
        perform(Self.rest, with: done)
        perform(Self.wake) // 返事を待つと、その 2.5 秒の間まっ白になる
    }
}

/// 本体のページのリンクを押したか。埋め込みの枠は、押されていなくても「押した」と届くことがある
func isPress(_ action: WKNavigationAction) -> Bool { action.navigationType == .linkActivated && action.sourceFrame.isMainFrame }

func chooseFiles(_ parameters: WKOpenPanelParameters) async -> [URL]? {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = parameters.allowsMultipleSelection
    return await panel.begin() == .OK ? panel.urls : nil
}

/// ページの入れ物。ページを別の入れ物へ移せるよう、自分の大きさが決まってから受け取る。一瞬でも大きさが 0 になると、X が一覧を組み直して位置が動く
final class Perch: NSView {
    var page: WKWebView? { didSet { if page !== oldValue { isTaken = false; settle() } } }
    private var isTaken = false

    override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); settle() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); settle() }

    /// 受け取るのは 1 回だけ。あとから別の入れ物へ移ったものは取り返さない
    private func settle() {
        guard let page, window != nil, !bounds.isEmpty else { return }
        if !isTaken { isTaken = true; page.frame = bounds; addSubview(page) }
        if page.superview === self, page.frame != bounds { page.frame = bounds }
    }
}

struct WebView: NSViewRepresentable {
    let view: WKWebView
    /// ウィンドウバーの後ろに入る高さ。X の置く位置をその分だけ下げる
    var top = 0.0
    /// 今はよその入れ物にいる
    var isAway = false
    func makeNSView(context: Context) -> Perch { Perch() }
    func updateNSView(_ perch: Perch, context: Context) {
        perch.page = isAway ? nil : view
        if isAway { return }
        view.obscuredContentInsets.top = top
        // 列が 1 つと 2 つ以上の間で入れ物が替わるとき、前の入れ物の値が残ることがある
        Task { if view.obscuredContentInsets.top != top { view.obscuredContentInsets.top = top } }
    }
}
