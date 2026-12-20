// 横に並ぶ列（仕様 6.12）。1 つの列が 1 つの Browser。列が共有するもの（書き込み欄、設定の知らせ）はここで持つ
import SwiftUI

struct Column: Codable, Identifiable, Equatable {
    /// 最初に開く画面。左端の列の項目（Browser.Target）と、リスト 1 つ
    enum Kind: String, Codable { case home, notifications, lists, list, search, trends, profile, chat, bookmarks }
    static let widths = 320.0...600.0

    var id = UUID()
    var kind = Kind.home
    /// リストの番号か、検索のパス
    var detail: String?
    var name: String?
    var width = 360.0

    func path(own: String?) -> String {
        switch kind {
        case .home: "/home"
        case .notifications: "/notifications"
        case .list: detail.flatMap { $0.wholeMatch(of: /[0-9]{1,20}/) != nil ? "/i/lists/" + $0 : nil } ?? "/home"
        case .search: detail.flatMap { $0.hasPrefix("/search?") && URL(string: "https://x.com" + $0) != nil ? $0 : nil } ?? "/explore"
        case .trends: "/explore/tabs/trending"
        case .profile: own ?? "/home"
        case .chat: "/i/chat"
        case .bookmarks: "/i/bookmarks"
        case .lists: "/home" // 直接読み込むと X が止まる。開いてからたどる（仕様 6.3）
        }
    }

    func isStart(_ page: PageKind) -> Bool {
        switch kind {
        case .home: page == .home
        case .notifications: page == .notifications
        case .lists: page == .lists
        case .list: page == .list
        case .search, .trends: page == .explore
        case .profile: page == .profile
        case .chat: page == .chat
        case .bookmarks: page == .people
        }
    }

    /// 最初の画面の URL か。検索・トレンド・通知は、X のタブごとに後ろが変わる
    func starts(at path: String, own: String?) -> Bool {
        switch kind {
        case .search, .trends: path == "/explore" || path.hasPrefix("/explore/")
        case .notifications: path.hasPrefix("/notifications")
        case .bookmarks: isBookmarks(path)
        case .lists: own.map { path == $0 + "/lists" } ?? false
        case .home, .list, .profile, .chat: path == self.path(own: own)
        }
    }

    func matches(_ target: Browser.Target) -> Bool { kind.rawValue == target.rawValue || (kind == .list && target == .lists) }

    /// 余っていれば、比を保って埋める
    static func fit(_ widths: [Double], in room: Double) -> [Double] {
        let scale = max(1, room / max(1, widths.reduce(0, +)))
        return widths.map { $0 * scale }
    }
}

/// 見出しを引いて、持ち上げている列。放すまで列の並びは変えず、位置だけをずらす
struct Lift: Equatable {
    let id: Browser.ID, from: Int, widths: [Double]
    /// 持ち上げてからの、指と、横送りの動き
    var pull = 0.0, scrolled = 0.0
    var isHeld = true

    /// 隣の半分を越えるごとに、1 つ先へ。いちばん左には置けない
    var to: Int {
        let step = pull + scrolled < 0 ? -1 : 1
        var to = from, rest = abs(pull + scrolled)
        while to + step > 0, to + step < widths.count, rest > widths[to + step] / 2 { to += step; rest -= widths[to] }
        return to
    }

    /// i 番目の列の、元の位置からのずれ
    func offset(_ i: Int) -> Double {
        if i != from { return i > from && i <= to ? -widths[from] : i < from && i >= to ? widths[from] : 0 }
        guard isHeld else { return slot - widths[..<from].reduce(0, +) }
        // 置けない所まで引いたら、重くする
        let low = -widths[1..<from].reduce(0, +), high = widths[(from + 1)...].reduce(0, +), offset = pull + scrolled, held = min(max(offset, low), high)
        return held + (offset - held) / 5
    }

    /// 空いている場所の左端
    var slot: Double { (to > from ? widths[...to].reduce(0, +) - widths[from] : widths[..<to].reduce(0, +)) }
}

@Observable
final class Deck {
    let settings: Settings
    let mutes: MuteStore
    /// 先頭はタイムラインの定位置。ほかの画面を見せている間も、動かさず、保存するのはホーム
    private(set) var columns: [Browser] = [] { didSet { if columns.count != oldValue.count { columns.forEach { $0.pushConfig() } } } } // 更新の間隔は、列の数で変わる
    /// 最後に触った列
    private(set) var active: Browser
    /// 使い回す書き込み欄。閉じている間も持っておく
    @ObservationIgnored private var desk: Composer?
    @ObservationIgnored private var deskTimer: Task<Void, Never>?
    @ObservationIgnored private var isPrepared = false
    @ObservationIgnored private var unread = Unread()
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    /// 通知の一覧を見に行くのは、60 秒に 1 回まで
    @ObservationIgnored private var lookedAt = Date.distantPast
    /// 届いたのに、まだ知らせていない DM の数
    @ObservationIgnored private var newCalls = 0
    @ObservationIgnored private var callTask: Task<Void, Never>?
    /// DM の一覧を、次に見えないところで開いてよい時刻
    @ObservationIgnored private var calledAt = Date.distantPast
    @ObservationIgnored private var tidyTask: Task<Void, Never>?
    @ObservationIgnored private var closed = false

    var isFull: Bool { columns.count >= settings.columnLimit }
    var isSingle: Bool { columns.count == 1 }
    var composer: Composer? { columns.lazy.compactMap(\.composer).first }

    init(settings: Settings, mutes: MuteStore) {
        self.settings = settings
        self.mutes = mutes
        var saved = settings.account.columns ?? []
        let home = saved.firstIndex { $0.kind == .home }.map { saved.remove(at: $0) } ?? Column()
        saved = [home] + saved.prefix(Settings.columnRange.upperBound - 1)
        for i in saved.indices where !Column.widths.contains(saved[i].width) { saved[i].width = Column().width }
        let all = saved.map { Browser(settings: settings, mutes: mutes, column: $0) }
        active = all[0]
        columns = all
        all.forEach { $0.deck = self }
        settings.changed = { [weak self] in self?.columns.forEach { $0.applySettings() } }
        settings.painted = { [weak self] in
            guard let self else { return }
            columns.forEach { $0.paint() }
            desk?.paint(paper)
        }
        mutes.changed = { [weak self] in self?.columns.forEach { $0.pushConfig() } }
        // 列を 1 つずつ片づける（仕様 6.17）
        tidyTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                for column in self?.columns ?? [] where column.needsTidying {
                    Task { await column.tidy() } // 1 つの列が止まっても、ほかの列を待たせない
                    try? await Task.sleep(for: .seconds(3))
                }
            }
        }
    }

    func save() {
        guard !closed else { return }
        var all = columns.map(\.column)
        all[0] = Column(id: all[0].id, width: all[0].width)
        settings.account.columns = all
    }

    // MARK: 通知（仕様 6.16）

    /// 未読の数が変わった。どの列にも同じ数が届くので、いちばん左のものだけを使う
    func tell(notices: Int, chats: Int, from browser: Browser) {
        guard browser === columns[0] else { return }
        let newChats = unread.update(notices: notices, chats: chats)
        if newChats > 0, settings.notices.contains(.chat) {
            newCalls += newChats
            if callTask == nil { callTask = Task { [weak self] in await self?.tellCalls() } }
        }
        guard noticeTask == nil, unread.waiting > 0 else { return }
        noticeTask = Task { [weak self, rest = 60 + lookedAt.timeIntervalSinceNow] in
            if rest > 0 { try? await Task.sleep(for: .seconds(rest)) }
            if !Task.isCancelled { await self?.lookAtNotices() }
        }
    }

    private func tellCalls() async {
        defer { callTask = nil }
        while newCalls > 0, !closed {
            let count = newCalls
            newCalls = 0
            let names = await callers(count), left = min(count, unread.chats) // 調べている間に、ほかの端末で読まれた分は知らせない
            if closed { return }
            post(noticeText((0..<left).map { News(.chat, names.indices.contains($0) ? names[$0] : "") }, chosen: [.chat]), opens: .chat)
        }
    }

    /// DM がだれからか。一覧だけを見て、会話は開かない（開くと既読になる）。一覧が出ていなければ、見えないところで開いて、読んだら捨てる。分からなければ空
    private func callers(_ count: Int) async -> [String] {
        let shown = columns.first { $0.path == "/i/chat" }
        if shown == nil {
            // 前面にいる間は、どのみち通知は出ない。開くのは 60 秒に 1 回まで、開けなかったら 10 分休む
            guard !NSApplication.shared.isActive, !ProcessInfo.processInfo.isLowPowerModeEnabled, calledAt < .now, await !NoticeCenter.shared.isDenied() else { return [] }
        }
        let browser = shown ?? Browser(settings: settings, mutes: mutes, column: Column(kind: .chat))
        if shown == nil { browser.startUnseen() }
        defer { if shown == nil { browser.close() } }
        var names: [String] = []
        for _ in 0..<(shown == nil ? 60 : 10) where names.count < count && !closed {
            try? await Task.sleep(for: .milliseconds(500))
            names = await browser.callers(count)
        }
        if shown == nil { calledAt = .now + (names.isEmpty ? 600 : 60) }
        return names
    }

    /// 種類は、通知の列を取り直して見分ける。できなければ、数だけを知らせる。待つ間に読まれたか、知らせ終えていれば、何もしない
    private func lookAtNotices() async {
        defer { noticeTask = nil }
        guard unread.waiting > 0, !settings.notices.subtracting([.chat]).isEmpty else { return unread.told() }
        lookedAt = .now
        let column = settings.autoRefresh ? columns.first { $0.path == "/notifications" } : nil
        if let column, await column.checkNotices() {
            // 前の一覧が先に出て、新しい行はあとから届く。届くと tell(_:from:) が知らせて、waiting が 0 になる
            for _ in 0..<30 where unread.waiting > 0 { try? await Task.sleep(for: .milliseconds(200)) }
        }
        if unread.waiting > 0, !closed { post(("新しい通知 \(unread.waiting) 件", ""), opens: .notifications) }
        unread.told()
    }

    /// 通知の列に、新しい行が出た。同じ画面の列が 2 つあっても、1 回だけ
    func tell(_ news: [News], from browser: Browser) {
        guard browser === columns.first(where: { $0.page == .notifications }) else { return }
        unread.told()
        post(noticeText(news, chosen: settings.notices), opens: .notifications)
    }

    private func post(_ text: (title: String, body: String)?, opens target: Browser.Target) {
        if let text { NoticeCenter.shared.post(text, opens: target, sounds: settings.noticeSound) }
    }

    // MARK: 列をいじる

    /// 拡大は窓いっぱいに出るので、残すと、後ろの列や書き込み欄にキーが届いてしまう
    private func closeViewer() { columns.forEach { $0.closeViewer() } }

    func activate(_ browser: Browser) { if active !== browser { active = browser } }

    /// もう列にある画面は、左のドックに出さない
    func offers(_ target: Browser.Target) -> Bool { isSingle || !columns.contains { $0.column.matches(target) } }

    /// 左のドックの項目と、⌘1〜⌘8
    func go(_ target: Browser.Target) {
        closeViewer()
        let first = columns[0], kind = Column.Kind(rawValue: target.rawValue)!
        if !isSingle, active.column.matches(target) {
            if target == .lists, active.column.kind == .list, let id = active.column.detail { active.openList(id) } else { active.go(target) }
        } else if !isSingle, let found = columns.first(where: { $0.column.matches(target) }), target != .home || found === first {
            activate(found)
            found.focusPage()
        } else if isSingle || target == .home || isFull || !settings.dockAddsColumns {
            first.column = Column(id: first.column.id, kind: kind, width: first.column.width)
            activate(first)
            first.go(target)
        } else { add(Column(kind: kind)) }
    }

    func add(_ column: Column) {
        guard !isFull else { active.notice = "列は \(settings.columnLimit) つまでです。設定で増やせます"; return }
        let new = Browser(settings: settings, mutes: mutes, column: column)
        new.deck = self
        let window = active.webView.window
        columns.append(new)
        active = new
        save()
        widen(window)
    }

    func remove(_ browser: Browser) {
        Task {
            if await browser.composer?.hasDraft() == true { browser.notice = "書きかけの投稿があります。先に送るか、消してください"; return }
            guard let i = columns.firstIndex(where: { $0 === browser }), i > 0 else { return }
            if browser.composer != nil { putAway() }
            columns.remove(at: i)
            if active === browser { active = columns[min(i, columns.count - 1)] }
            browser.close()
            save()
        }
    }

    func isPinned(_ browser: Browser) -> Bool { columns[0] === browser }

    func canMove(_ browser: Browser, by step: Int) -> Bool {
        guard let i = columns.firstIndex(where: { $0 === browser }), i > 0 else { return false }
        return i + step > 0 && i + step < columns.count
    }

    func move(_ browser: Browser, by step: Int) {
        guard step != 0, canMove(browser, by: step), let i = columns.firstIndex(where: { $0 === browser }) else { return }
        columns.insert(columns.remove(at: i), at: i + step)
        save()
    }

    /// i 番目の右の境目を動かす。窓を埋めているときは、隣と分け合う
    func resize(_ i: Int, from start: [Double], by distance: Double, shared: Bool) {
        let range = Column.widths
        var change = min(max(start[i] + distance, range.lowerBound), range.upperBound) - start[i]
        if shared, start.indices.contains(i + 1) {
            change = start[i + 1] - min(max(start[i + 1] - change, range.lowerBound), range.upperBound)
            columns[i + 1].column.width = start[i + 1] - change
        }
        columns[i].column.width = start[i] + change
    }

    /// 増やした列が見えるよう、画面に収まる範囲で窓を広げる
    private func widen(_ window: NSWindow?) {
        guard let window, let screen = window.screen?.visibleFrame, !window.styleMask.contains(.fullScreen) else { return }
        var frame = window.frame
        frame.size.width = max(frame.width, min(screen.width, MainView.sidebarWidth + columns.map(\.column.width).reduce(0, +)))
        frame.origin.x = max(screen.minX, min(frame.minX, screen.maxX - frame.width))
        window.setFrame(frame, display: true, animate: true)
    }

    // MARK: 列が共有するもの

    /// 書き込み欄を出す列。ホーム、なければプロフィール
    var writingColumn: Browser { columns.first { $0.column.kind == .home } ?? columns.first { $0.column.kind == .profile } ?? columns[0] }

    /// 書き込み欄を開くだけ。送るのは利用者（仕様 6.4）。返信先なしで、もう開いていれば閉じる
    func compose(replyTo id: String? = nil, quote: String? = nil) {
        let browser = writingColumn
        closeViewer()
        activate(browser)
        Task {
            if let composer {
                let isHere = browser.composer != nil
                if await composer.hasDraft() {
                    if id != nil || quote != nil || !isHere { browser.notice = "書きかけの投稿があります。先に送るか、消してください" }
                    return
                }
                putAway()
                if id == nil, quote == nil, isHere { return }
            }
            guard !closed, columns.contains(where: { $0 === browser }) else { return }
            let desk = self.desk ?? makeDesk()
            desk.open(replyTo: id, quote: quote, zoom: settings.pageZoom, card: paper)
            browser.composer = desk
        }
    }

    /// 書き込み欄の紙の色。明るいとき、暗いときの順。色を付けないなら空
    private var paper: [String] { [false, true].compactMap { settings.backdrop.card(settings.backdropDepth, dark: $0)?.css } }

    private func makeDesk() -> Composer {
        let new = Composer(store: settings.account.dataStore) { [weak self] in self?.putAway() }
        desk = new
        return new
    }

    private func putAway() {
        composer?.rest()
        columns.forEach { $0.composer = nil }
        keepDesk()
    }

    /// 書き込み欄は 1 枚で 200 MB 以上使う。しばらく使わなければ手放す
    private func keepDesk() {
        deskTimer?.cancel()
        deskTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(180))
            guard !Task.isCancelled, let self, composer == nil else { return }
            desk?.stop()
            desk = nil
        }
    }

    /// すぐ開けるように用意する。ボタンにマウスを乗せたときにも呼ぶ
    func warmDesk() {
        guard !closed, composer == nil, !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
        if desk == nil { makeDesk().warm() }
        keepDesk()
    }

    /// 一覧が落ち着いてから、書き込み欄を 1 回だけ用意する
    func prepareDesk() async {
        guard !isPrepared else { return }
        isPrepared = true
        try? await Task.sleep(for: .seconds(3))
        warmDesk()
    }

    func togglePlain() {
        settings.plainMode.toggle()
        columns.forEach { $0.applyPlain() }
    }

    /// 1 つの列でログインしたら、ログイン画面のままの列も開き直す
    func loggedIn() { columns.filter { $0.page == .login }.forEach { $0.start() } }

    /// アカウントを離れる
    func close() {
        noticeTask?.cancel()
        tidyTask?.cancel()
        closed = true
        deskTimer?.cancel()
        desk?.stop()
        desk = nil
        columns.forEach { $0.close() }
    }
}

// MARK: 見た目

/// 2 つ以上の列。入りきらなければ横に送る
struct DeckView: View {
    let deck: Deck
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: [Double]?
    @State private var lift: Lift?
    @State private var origin = 0.0
    @State private var scroll = ScrollPosition()
    @State private var scrolled = 0.0
    /// 端まで引いている間の、横送りの速さ
    @State private var drift = 0.0
    @GestureState private var isPulling = false

    private var settling: Animation? { reduceMotion ? nil : .spring(duration: 0.38, bounce: 0.16) }

    var body: some View {
        GeometryReader { space in
            let stored = deck.columns.map(\.column.width), widths = Column.fit(stored, in: space.size.width), fills = stored.reduce(0, +) < space.size.width
            ScrollViewReader { scroller in
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(Array(deck.columns.enumerated()), id: \.element.id) { i, browser in
                            let isLifted = lift?.id == browser.id, isHeld = isLifted && lift?.isHeld == true
                            VStack(spacing: 0) {
                                ColumnHeader(deck: deck, browser: browser, isHeld: isHeld)
                                    .gesture(reorder(browser, widths, in: space.frame(in: .global)))
                                ColumnView(browser: browser)
                            }
                            .frame(width: widths[i], height: space.size.height)
                            .background(Paper())
                            .clipShape(.rect(cornerRadius: isHeld ? 14 : 0))
                            .overlay(alignment: .trailing) {
                                if lift == nil, i < deck.columns.count - 1 || !fills { edge(i, scale: widths[i] / stored[i], fills: fills) }
                            }
                            .background { RoundedRectangle(cornerRadius: isHeld ? 14 : 0).fill(Color(nsColor: .textBackgroundColor)).shadow(color: .black.opacity(isHeld ? 0.28 : 0), radius: 22, y: 8) }
                            .scaleEffect(isHeld && !reduceMotion ? 0.965 : 1)
                            .animation(settling, value: isHeld)
                            .offset(x: lift?.offset(i) ?? 0)
                            .animation(isHeld ? nil : settling, value: lift?.offset(i))
                            .zIndex(isLifted ? 1 : 0)
                            .id(browser.id)
                        }
                    }
                    .background(alignment: .topLeading) { if let lift { slot(lift) } }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition($scroll)
                .onScrollGeometryChange(for: Double.self) { $0.contentOffset.x } action: { before, now in
                    scrolled = now
                    if lift?.isHeld == true { lift?.scrolled += now - before }
                }
                .scrollDisabled(fills)
                .onChange(of: deck.active.id) { if lift == nil { withAnimation(.snappy(duration: 0.25)) { scroller.scrollTo(deck.active.id) } } }
                .onChange(of: isPulling) { if !isPulling { drop(in: space.size.width) } }
                .sensoryFeedback(.alignment, trigger: lift?.to) { $0 != nil && $1 != nil }
                .task(id: drift) {
                    let end = max(0, widths.reduce(0, +) - space.size.width)
                    while drift != 0, !Task.isCancelled {
                        scroll.scrollTo(x: min(max(scrolled + drift, 0), end))
                        try? await Task.sleep(for: .milliseconds(16))
                    }
                }
            }
        }
    }

    /// 放したら入る場所
    private func slot(_ lift: Lift) -> some View {
        RoundedRectangle(cornerRadius: 14)
            .fill(.primary.opacity(0.05))
            .strokeBorder(.primary.opacity(0.08))
            .padding(6)
            .frame(width: lift.widths[lift.from])
            .offset(x: lift.slot)
            .animation(settling, value: lift.slot)
            .accessibilityHidden(true)
    }

    private func edge(_ i: Int, scale: Double, fills: Bool) -> some View {
        Color.primary.opacity(0.12).frame(width: 1)
            .overlay {
                Color.clear.frame(width: 9).contentShape(.rect)
                    .pointerStyle(.columnResize)
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { drag in
                            let from = start ?? deck.columns.map(\.column.width)
                            start = from
                            deck.resize(i, from: from, by: drag.translation.width / scale, shared: fills)
                        }
                        .onEnded { _ in start = nil; deck.save() })
            }
            .accessibilityHidden(true)
    }

    /// 見出しを引く
    private func reorder(_ browser: Browser, _ widths: [Double], in frame: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .updating($isPulling) { _, isPulling, _ in isPulling = true }
            .onChanged { drag in
                if lift == nil, !deck.isPinned(browser), let i = deck.columns.firstIndex(where: { $0 === browser }) {
                    lift = Lift(id: browser.id, from: i, widths: widths)
                    origin = drag.translation.width // 前の列が収まるのを待つ間に、もう引いていることがある
                    deck.activate(browser)
                }
                guard lift?.id == browser.id, lift?.isHeld == true else { return }
                lift?.pull = drag.translation.width - origin
                let x = drag.location.x, reach = 48.0
                let speed = x < frame.minX + reach ? x - frame.minX - reach : max(0, x - frame.maxX + reach)
                drift = (min(max(speed, -reach), reach) / 4).rounded()
            }
    }

    /// 空いた場所へ滑らせ、着いてから並びを変える。見た目の位置は変わらない。隠れる所なら、同時に送る
    private func drop(in room: Double) {
        drift = 0
        guard let held = lift, held.isHeld else { return }
        withAnimation(settling) {
            lift?.isHeld = false
            let seen = max(min(scrolled, held.slot), held.slot + held.widths[held.from] - room)
            if seen != scrolled { scroll.scrollTo(x: seen) }
        } completion: {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                if let browser = deck.columns.first(where: { $0.id == held.id }) { deck.move(browser, by: held.to - held.from) }
                lift = nil
            }
        }
    }
}

private struct ColumnHeader: View {
    let deck: Deck, browser: Browser
    let isHeld: Bool
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let isActive = deck.active === browser
        HStack(spacing: 8) {
            if browser.showsBack {
                Button("戻る", systemImage: "chevron.backward") { browser.webView.goBack() }.labelStyle(.iconOnly).fontWeight(.semibold).help("戻る")
            }
            title.font(.system(size: 13, weight: .semibold)).lineLimit(1).foregroundStyle(isActive ? .primary : .secondary)
            Spacer(minLength: 4)
            Menu {
                Button("左へ動かす") { deck.move(browser, by: -1) }.disabled(!deck.canMove(browser, by: -1))
                Button("右へ動かす") { deck.move(browser, by: 1) }.disabled(!deck.canMove(browser, by: 1))
                Divider()
                Button("この列を閉じる") { deck.remove(browser) }.disabled(deck.isPinned(browser))
            } label: { Image(systemName: "ellipsis").frame(width: 24, height: 24).contentShape(.rect) }
                .foregroundStyle(.secondary).accessibilityLabel("列の操作")
        }
        .buttonStyle(.plain)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .padding(.leading, 14).padding(.trailing, 8)
        .frame(height: 34)
        .contentShape(.rect)
        .pointerStyle(deck.isPinned(browser) ? nil : isHeld ? .grabActive : .grabIdle)
        .onTapGesture { deck.activate(browser); browser.focusPage() }
        .overlay(alignment: .bottom) { Color.primary.opacity(0.1).frame(height: 1) }
    }

    @ViewBuilder private var title: some View {
        // Menu は押した瞬間に開き、見出しを引けなくなる。離したときに開く
        if browser.isReady, browser.page == .home {
            Button { NSHostingMenu(rootView: HomeChoices(browser: browser)).popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil) } label: { chosen(browser.tabTitle) }
        } else if browser.isReady, browser.page == .list {
            Button { NSHostingMenu(rootView: ListChoices(browser: browser, openSettings: openSettings)).popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil) } label: { chosen(browser.listTitle) }
        } else if browser.page != .login, !browser.isAtStart {
            HStack(spacing: 5) {
                Button(root) { browser.goToStart() }.foregroundStyle(.secondary).help("\(root)に戻る").fixedSize()
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                Text(name)
            }
        } else { Text(name) }
    }

    /// 列の最初の画面の名前
    private var root: String {
        switch browser.column.kind {
        case .home: "ホーム"
        case .notifications: "通知"
        case .lists: "リスト一覧"
        case .list: browser.column.name ?? "リスト"
        case .search: "検索"
        case .trends: "トレンド"
        case .profile: "プロフィール"
        case .chat: "DM"
        case .bookmarks: "ブックマーク"
        }
    }

    private func chosen(_ name: String) -> some View {
        HStack(spacing: 4) { Text(name); Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary) }.contentShape(.rect)
    }

    private static let people = ["following": "フォロー中", "followers": "フォロワー", "verified_followers": "認証済みのフォロワー", "followers_you_follow": "知り合いのフォロワー", "retweets": "リポスト", "quotes": "引用", "likes": "いいね", "bookmarks": "ブックマーク", "history": "ブックマーク", "members": "メンバー", "communities": "コミュニティ", "topics": "話題", "events": "イベント"]

    private var name: String {
        switch browser.page {
        case .home: "ホーム"
        case .notifications: "通知"
        case .lists: "リスト一覧"
        case .list: browser.listTitle
        case .explore: browser.column.kind == .trends ? "トレンド" : "検索"
        case .search: browser.word ?? (browser.column.kind == .trends ? "話題" : "検索")
        case .profile: browser.path.split(separator: "/").first.map { "@" + $0 } ?? "プロフィール"
        case .post: "ポスト"
        case .chat: browser.path == "/i/chat" ? "DM" : "会話"
        case .people: browser.path.split(separator: "/").reversed().lazy.compactMap { Self.people[String($0)] }.first ?? "アカウント"
        case .editor: "プロフィールを編集"
        case .login: "ログイン"
        case .raw: "X"
        }
    }
}

/// 「列を追加」の中身。ウィンドウバーとメニューで同じもの
struct ColumnChoices: View {
    let deck: Deck
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Group {
            ForEach(SidebarItem.all, id: \.title) { item in
                Button { deck.add(Column(kind: Column.Kind(rawValue: item.target.rawValue)!)) } label: { Label { Text(item.target == .lists ? "リスト一覧" : item.title) } icon: { Glyph.image(item.icon, size: 16) } }
                    .disabled(!item.isReady(deck.active))
            }
            if !deck.settings.lists.isEmpty {
                Divider()
                ForEach(deck.settings.lists) { list in Button(list.name) { deck.add(Column(kind: .list, detail: list.id, name: list.name)) } }
            }
        }
        .disabled(deck.isFull || !deck.active.isReady)
        Divider()
        Button("列の数を設定…") { UserDefaults.standard.set("general", forKey: "settingsTab"); openSettings() }
    }
}
