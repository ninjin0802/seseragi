// 横に並ぶ列（仕様 6.12）。1 つの列が 1 つの Browser。列が共有するもの（書き込み欄、設定の知らせ）はここで持つ
import SwiftUI

struct Column: Codable, Identifiable, Equatable {
    /// 最初に開く画面。左端の列の項目（Browser.Target）と、リスト 1 つ
    enum Kind: String, Codable { case home, notifications, lists, list, search, trends, profile }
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
        }
    }

    /// 最初の画面の URL か。検索・トレンド・通知は、X のタブごとに後ろが変わる
    func starts(at path: String, own: String?) -> Bool {
        switch kind {
        case .search, .trends: path == "/explore" || path.hasPrefix("/explore/")
        case .notifications: path.hasPrefix("/notifications")
        case .lists: own.map { path == $0 + "/lists" } ?? false
        case .home, .list, .profile: path == self.path(own: own)
        }
    }

    func matches(_ target: Browser.Target) -> Bool { kind.rawValue == target.rawValue || (kind == .list && target == .lists) }

    /// 余っていれば、比を保って埋める
    static func fit(_ widths: [Double], in room: Double) -> [Double] {
        let scale = max(1, room / max(1, widths.reduce(0, +)))
        return widths.map { $0 * scale }
    }
}

@Observable
final class Deck {
    let settings: Settings
    let mutes: MuteStore
    /// 先頭はタイムラインの定位置。ほかの画面を見せている間も、動かさず、保存するのはホーム
    private(set) var columns: [Browser] = []
    /// 最後に触った列
    private(set) var active: Browser
    /// 使い回す書き込み欄。閉じている間も持っておく
    @ObservationIgnored private var desk: Composer?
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
        mutes.changed = { [weak self] in self?.columns.forEach { $0.pushConfig() } }
    }

    func save() {
        guard !closed else { return }
        var all = columns.map(\.column)
        all[0] = Column(id: all[0].id, width: all[0].width)
        settings.account.columns = all
    }

    // MARK: 列をいじる

    func activate(_ browser: Browser) { if active !== browser { active = browser } }

    /// もう列にある画面は、左のドックに出さない
    func offers(_ target: Browser.Target) -> Bool { isSingle || !columns.contains { $0.column.matches(target) } }

    /// 左のドックの項目と、⌘1〜⌘6
    func go(_ target: Browser.Target) {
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
        guard canMove(browser, by: step), let i = columns.firstIndex(where: { $0 === browser }) else { return }
        columns.swapAt(i, i + step)
        save()
    }

    /// 見出しを offset だけ引いた。引いた側の隣の半分を越えていたら入れ替え、動いた分を返す
    func drag(_ browser: Browser, by offset: Double, _ widths: [Double]) -> Double {
        let step = offset < 0 ? -1 : 1
        guard canMove(browser, by: step), let next = columns.firstIndex(where: { $0 === browser }).map({ $0 + step }), widths.indices.contains(next), abs(offset) > widths[next] / 2 else { return 0 }
        move(browser, by: step)
        return Double(step) * widths[next]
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
    func compose(replyTo id: String? = nil) {
        let browser = writingColumn
        activate(browser)
        Task {
            if let composer {
                let isHere = browser.composer != nil
                if await composer.hasDraft() {
                    if id != nil || !isHere { browser.notice = "書きかけの投稿があります。先に送るか、消してください" }
                    return
                }
                putAway()
                if id == nil, isHere { return }
            }
            guard !closed, columns.contains(where: { $0 === browser }) else { return }
            let desk = self.desk ?? makeDesk()
            desk.open(replyTo: id, zoom: settings.pageZoom)
            browser.composer = desk
        }
    }

    private func makeDesk() -> Composer {
        let new = Composer(store: settings.account.dataStore) { [weak self] in self?.putAway() }
        desk = new
        return new
    }

    private func putAway() {
        composer?.rest()
        columns.forEach { $0.composer = nil }
    }

    /// 一覧が落ち着いてから、書き込み欄を 1 回だけ用意する
    func prepareDesk() async {
        guard desk == nil, !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
        try? await Task.sleep(for: .seconds(3))
        if desk == nil, !closed { makeDesk().warm() }
    }

    func togglePlain() {
        settings.plainMode.toggle()
        columns.forEach { $0.applyPlain() }
    }

    /// 1 つの列でログインしたら、ログイン画面のままの列も開き直す
    func loggedIn() { columns.filter { $0.page == .login }.forEach { $0.start() } }

    /// アカウントを離れる
    func close() {
        closed = true
        desk?.stop()
        desk = nil
        columns.forEach { $0.close() }
    }
}

// MARK: 見た目

/// 2 つ以上の列。入りきらなければ横に送る
struct DeckView: View {
    let deck: Deck
    @State private var start: [Double]?
    @State private var dragged: (id: Browser.ID, offset: Double, passed: Double)?

    var body: some View {
        GeometryReader { space in
            let stored = deck.columns.map(\.column.width), widths = Column.fit(stored, in: space.size.width), fills = stored.reduce(0, +) < space.size.width
            ScrollViewReader { scroller in
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(Array(deck.columns.enumerated()), id: \.element.id) { i, browser in
                            let isDragged = dragged?.id == browser.id
                            VStack(spacing: 0) {
                                ColumnHeader(deck: deck, browser: browser).gesture(reorder(browser, widths))
                                ColumnView(browser: browser)
                            }
                            .frame(width: widths[i], height: space.size.height)
                            .background(Color(nsColor: .textBackgroundColor))
                            .overlay(alignment: .trailing) {
                                if i < deck.columns.count - 1 || !fills { edge(i, scale: widths[i] / stored[i], fills: fills) }
                            }
                            .shadow(color: .black.opacity(isDragged ? 0.25 : 0), radius: 16)
                            .offset(x: isDragged ? dragged!.offset : 0)
                            .zIndex(isDragged ? 1 : 0)
                            .id(browser.id)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollDisabled(fills)
                .onChange(of: deck.active.id) { withAnimation(.snappy(duration: 0.25)) { scroller.scrollTo(deck.active.id) } }
            }
        }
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

    /// 見出しを引く。隣の半分を越えたら入れ替える
    private func reorder(_ browser: Browser, _ widths: [Double]) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { drag in
                guard !deck.isPinned(browser) else { return }
                var passed = dragged?.passed ?? 0
                passed += deck.drag(browser, by: drag.translation.width - passed, widths)
                dragged = (browser.id, drag.translation.width - passed, passed)
                deck.activate(browser)
            }
            .onEnded { _ in withAnimation(.snappy(duration: 0.2)) { dragged = nil } }
    }
}

private struct ColumnHeader: View {
    let deck: Deck, browser: Browser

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
        .onTapGesture { deck.activate(browser); browser.focusPage() }
        .overlay(alignment: .bottom) { Color.primary.opacity(0.1).frame(height: 1) }
    }

    @ViewBuilder private var title: some View {
        if browser.isReady, browser.page == .home {
            Menu { HomeChoices(browser: browser) } label: { chosen(browser.tabTitle) }
        } else if browser.isReady, browser.page == .list {
            Menu { ListChoices(browser: browser) } label: { chosen(browser.listTitle) }
        } else if browser.page != .login, !browser.column.isStart(browser.page) {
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
        }
    }

    private func chosen(_ name: String) -> some View {
        HStack(spacing: 4) { Text(name); Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary) }.contentShape(.rect)
    }

    private static let people = ["following": "フォロー中", "followers": "フォロワー", "verified_followers": "認証済みのフォロワー", "followers_you_follow": "知り合いのフォロワー", "retweets": "リポスト", "quotes": "引用", "likes": "いいね", "bookmarks": "ブックマーク", "history": "ブックマーク"]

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
        case .people: Self.people[browser.path.split(separator: "/").last.map(String.init) ?? ""] ?? "アカウント"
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
                Button(item.target == .lists ? "リスト一覧" : item.title, systemImage: item.icon) { deck.add(Column(kind: Column.Kind(rawValue: item.target.rawValue)!)) }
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
