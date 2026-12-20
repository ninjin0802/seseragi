// ウィンドウバー、左端の列、書き込み欄、一覧、知らせの札（仕様 6.1・6.3・6.4・9.3）
import SwiftUI

struct SidebarItem {
    let title: String, icon: String, target: Browser.Target, pages: Set<PageKind>

    static let all = [
        SidebarItem(title: "ホーム", icon: "house", target: .home, pages: [.home]),
        SidebarItem(title: "通知", icon: "bell", target: .notifications, pages: [.notifications]),
        SidebarItem(title: "リスト", icon: "list.bullet", target: .lists, pages: [.lists, .list]),
        SidebarItem(title: "検索", icon: "magnifyingglass", target: .search, pages: [.explore, .search]),
        SidebarItem(title: "トレンド", icon: "chart.line.uptrend.xyaxis", target: .trends, pages: [.explore, .search]),
        SidebarItem(title: "プロフィール", icon: "person", target: .profile, pages: [.profile]),
        SidebarItem(title: "DM", icon: "envelope", target: .chat, pages: [.chat]),
        SidebarItem(title: "ブックマーク", icon: "bookmark", target: .bookmarks, pages: [.people]),
    ]

    func isReady(_ browser: Browser) -> Bool {
        browser.page != .login && (![.lists, .profile].contains(target) || browser.ownPath != nil)
    }
}

struct MainView: View {
    /// 左端の列が使う幅
    static let sidebarWidth = 55.0
    let deck: Deck, accounts: Accounts
    @State private var showsAccounts = false
    @State private var room = CGSize.zero

    var body: some View {
        let browser = deck.active
        HStack(spacing: 0) {
            Sidebar(deck: deck, accounts: accounts, showsAccounts: $showsAccounts).zIndex(1)
            Group {
                if deck.isSingle { ColumnView(browser: browser) } else { DeckView(deck: deck).padding(.leading, 3) }
            }
            .frame(maxWidth: .infinity)
            .background { Paper().ignoresSafeArea() }
            // アカウントの板の外を押したら閉じる
            .overlay { if showsAccounts { Color.clear.contentShape(.rect).onTapGesture { showsAccounts = false }.accessibilityHidden(true) } }
        }
        .overlay { if let browser = deck.columns.first(where: \.isViewing) { Viewer(deck: deck, browser: browser).transition(.opacity) } }
        .animation(.easeOut(duration: 0.18), value: deck.columns.contains(where: \.isViewing))
        .background {
            Paper(isBare: true).ignoresSafeArea()
                .background { Color.clear.onGeometryChange(for: CGSize.self) { CGSize(width: $0.size.width + $0.safeAreaInsets.leading + $0.safeAreaInsets.trailing, height: $0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom) } action: { room = $0 } }
        }
        .environment(\.room, room)
        .frame(minWidth: 400, minHeight: 480)
        .toolbar {
            if deck.isSingle, browser.showsBack {
                ToolbarItem(placement: .navigation) {
                    Button("戻る", systemImage: "chevron.backward") { browser.webView.goBack() }.help("戻る")
                }
            }
            ToolbarSpacer(.flexible)
            ToolbarItem(placement: .primaryAction) {
                Menu("列を追加", systemImage: "rectangle.badge.plus") { ColumnChoices(deck: deck) }
                    .menuIndicator(.hidden)
                    .help("列を追加")
            }
        }
        .toolbar(removing: .title)
        .environment(deck.settings)
    }
}

/// 写真と動画の拡大。列のページを、そのまま窓いっぱいに移す（仕様 6.1）
private struct Viewer: View {
    let deck: Deck, browser: Browser

    var body: some View {
        // 列が 1 つのときは、列にいるときと同じく、ページの上をウィンドウバーの後ろへ入れる
        let hasBar = deck.isSingle
        GeometryReader { space in
            // 消えていく途中でまた開いたとき、もう一度ページを受け取れるよう、閉じたら手放す
            WebView(view: browser.webView, top: hasBar ? space.safeAreaInsets.top : 0, isAway: !browser.isViewing).ignoresSafeArea(edges: hasBar ? .top : [])
        }
        .background { Rectangle().fill(.regularMaterial).ignoresSafeArea() }
        // 移すと、キーの届く先が外れる。矢印と Esc は X が受け取る
        .onAppear { browser.focusPage() }
        .onDisappear { if deck.composer == nil { browser.focusPage() } }
    }
}

/// 1 つの列：書き込み欄と一覧
struct ColumnView: View {
    let browser: Browser
    @State private var room: CGFloat = 800
    @Environment(Settings.self) private var settings: Settings?
    @Environment(\.colorScheme) private var scheme
    private var card: Color { settings?.backdrop.card(settings?.backdropDepth ?? 0, dark: scheme == .dark)?.color ?? Color(nsColor: .textBackgroundColor) }

    var body: some View {
        VStack(spacing: 0) {
            if let composer = browser.composer {
                WebView(view: composer.webView)
                    .id(ObjectIdentifier(composer))
                    .overlay { if !composer.isReady { card.overlay { ProgressView().controlSize(.small) } } }
                    .frame(height: min(composer.height, max(120, room - 190))) // 一覧に 160 pt 残す
                    .frame(maxWidth: 490) // shortcut: これより広いと X が別の作りで出す。新しい作りに対応したら外す
                    .clipShape(.rect(cornerRadius: 18))
                    .overlay(alignment: .topTrailing) { if composer.asks { LeavePanel(answer: composer.answer).transition(.opacity) } }
                    .animation(.easeOut(duration: 0.12), value: composer.asks)
                    .glassEffect(in: .rect(cornerRadius: 18))
                    .padding([.horizontal, .bottom], 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(1) // ガラスの影を、一覧の四角い面で切らせない
            }
            GeometryReader { space in
                if browser.pull > 0 || browser.isPulling { PullMark(distance: browser.pull, isBusy: browser.isPulling) }
                WebView(view: browser.webView, top: space.safeAreaInsets.top, isAway: browser.isViewing)
                    // 覆うだけだと、X の黒い画面がウィンドウバーのガラスに映る
                    .opacity(browser.isStarting ? 0 : 1)
                    // 写しには、ウィンドウバーの後ろに入る高さが含まれない
                    .overlay {
                        if let cover = browser.cover ?? browser.still {
                            Image(nsImage: cover).resizable().offset(y: space.safeAreaInsets.top).background(Paper()).clipped().accessibilityHidden(true)
                                .compositingGroup() // 写しと地を別々に薄くすると、途中が明るくなる
                                .transition(.asymmetric(insertion: .identity, removal: browser.isPulling ? .identity : .opacity)) // だんだん濃くすると、裏の画面が透ける。引っ張ったときは、戻る動きと重なってぶれる
                        } else if browser.isStarting {
                            Draft().padding(.top, space.safeAreaInsets.top).background(Paper()).accessibilityLabel("読み込み中")
                        }
                    }
                    .ignoresSafeArea(edges: .top)
                    .offset(y: browser.isPulling ? PullMark.height : PullMark.offset(browser.pull))
                    .animation(.snappy(duration: 0.25), value: browser.pull == 0)
                    .animation(.snappy(duration: 0.25), value: browser.isPulling)
                    // 書き込み欄の下で、一覧の四角い上端を見せない
                    .overlay(alignment: .top) {
                        if browser.composer != nil {
                            Paper().mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom))
                                .frame(height: 14).allowsHitTesting(false)
                        }
                    }
                // X の見出しの帯がある画面では、帯の上に後ろの投稿を透かさない
                if ![.home, .post, .editor, .raw, .login, .chat].contains(browser.page) {
                    Paper().frame(height: space.safeAreaInsets.top).offset(y: -space.safeAreaInsets.top).accessibilityHidden(true)
                }
                if let box = browser.peekBox, let peek = browser.peek {
                    PeekPanel(peek: peek, box: box, room: space.size, left: browser.leavePeek).transition(.opacity)
                }
            }
                .animation(.easeOut(duration: 0.15), value: browser.peekBox == nil)
                .animation(.easeOut(duration: 0.2), value: browser.cover == nil && !browser.isStarting)
                .overlay { if browser.loadError != nil || browser.stopped { failure } }
                .overlay(alignment: .bottom) { Notice(browser: browser) }
                .frame(minHeight: 160)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { room = $0 }
        .animation(.snappy(duration: 0.2), value: browser.composer == nil)
        .animation(.snappy(duration: 0.15), value: browser.composer?.height)
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
            .onAppear {
                browser.matchWindow()
                if browser.webView.url == nil { browser.start() }
            }
    }

    private var failure: some View {
        ContentUnavailableView {
            Label(browser.stopped ? "ページが止まりました" : "x.com につながりません", systemImage: "wifi.exclamationmark")
        } description: {
            if let code = browser.loadError { Text("エラー \(code)") }
        } actions: {
            Button(browser.stopped ? "読み直す" : "もう一度") { browser.reload() }.buttonStyle(.glass)
        }
        .background(.background)
    }
}

private struct Sidebar: View {
    let deck: Deck, accounts: Accounts
    private var browser: Browser { deck.active }
    @Namespace private var glide
    @Binding var showsAccounts: Bool
    @State private var showsHealth = false
    /// マウスが乗っている項目
    @State private var hovered: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 10) {
            dock
            Button { browser.compose() } label: { Image(systemName: "square.and.pencil").font(.system(size: 17)).foregroundStyle(.secondary).frame(width: 47, height: 47).contentShape(.circle) }
                .buttonStyle(.plain)
                .glassEffect(in: .circle)
                .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
                .disabled(!browser.isReady)
                .accessibilityLabel("新しい投稿")
                .modifier(DockItem(name: "新しい投稿", hovered: $hovered))
                .onHover { if $0 { deck.warmDesk() } }
        }
        .padding(.leading, 8)
        .frame(maxHeight: .infinity)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: deck.columns.map(\.column.kind))
        .onChange(of: browser.page) { showsAccounts = false }
    }

    @ViewBuilder private var dock: some View {
        let broken = deck.columns.first(where: \.isBroken), items = SidebarItem.all.filter { deck.offers($0.target) }
        VStack(spacing: 4) {
            ForEach(items, id: \.title) { item in
                button(item)
                    .disabled(!item.isReady(browser))
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(isOn(item) ? .isSelected : [])
                    .modifier(DockItem(name: item.title, hovered: $hovered))
                    .transition(.opacity)
            }
            if let broken {
                Button { showsHealth = true } label: { icon("exclamationmark.triangle.fill", on: false).foregroundStyle(.orange) }
                    .accessibilityLabel("止まっている機能があります")
                    .popover(isPresented: $showsHealth, arrowEdge: .trailing) { HealthView(browser: broken).padding().frame(width: 280) }
            }
            Divider().frame(width: 26)
            Button { showsAccounts.toggle() } label: { AccountFace(account: accounts.settings.account).frame(width: 47, height: 40).contentShape(.rect) }
                .accessibilityLabel("アカウント：\(accounts.settings.account.label)")
                .modifier(DockItem(name: accounts.settings.account.label, hovered: $hovered))
        }
        .buttonStyle(.plain)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .padding(.vertical, 6)
        .frame(width: 47)
        .glassEffect(in: .rect(cornerRadius: 23.5))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
        .overlay(alignment: .bottomLeading) {
            if showsAccounts {
                AccountPanel(accounts: accounts) { showsAccounts = false }
                    .glassEffect(in: .rect(cornerRadius: 22))
                    .fixedSize()
                    .offset(x: 55)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .bouncy(duration: 0.45), value: SidebarItem.all.firstIndex(where: isOn))
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: items.map(\.title))
        .animation(.snappy(duration: 0.2), value: showsAccounts)
        .onChange(of: items.map(\.title)) { hovered = nil }
    }

    /// 列が 2 つ以上なら、列にある画面はここに出ないので、選ばれている項目もない
    private func isOn(_ item: SidebarItem) -> Bool {
        guard deck.isSingle, item.pages.contains(browser.page) else { return false }
        // 検索とトレンドは同じ種類の画面なので、どちらから開いたかで分ける
        return switch item.target {
        case .trends: browser.column.kind == .trends
        case .search: browser.column.kind != .trends
        case .bookmarks: isBookmarks(browser.path)
        default: true
        }
    }

    @ViewBuilder private func button(_ item: SidebarItem) -> some View {
        let on = isOn(item), lists = browser.settings.lists
        if deck.isSingle, item.target == .home, on, browser.isReady {
            Menu { HomeChoices(browser: browser) } label: { icon(item.icon, on: true, caption: browser.tabTitle) }
        } else if deck.isSingle, item.target == .lists, browser.isReady, !lists.isEmpty || browser.page == .list {
            Menu { ListChoices(browser: browser, openSettings: openSettings) } label: { icon(item.icon, on: on, caption: browser.page == .list ? browser.listTitle : nil) }
        } else {
            Button { deck.go(item.target) } label: { icon(item.icon, on: on) }
        }
    }

    private func icon(_ name: String, on: Bool, caption: String? = nil) -> some View {
        VStack(spacing: 3) {
            Image(systemName: name).symbolVariant(on ? .fill : .none).font(.system(size: 17)).frame(height: 20)
            // 文字がなくても場所は空けておく。切り替えでアイコンが動かないように
            Text(caption ?? " ").font(.system(size: 8, weight: .semibold)).lineLimit(1)
        }
        .padding(.horizontal, 2)
        .frame(width: 47, height: 42)
        .background {
            if on {
                // 文字がない項目では、アイコンを真ん中にする
                Droplet()
                    .matchedGeometryEffect(id: "on", in: glide)
                    .frame(width: caption == nil ? 38 : 45, height: caption == nil ? 36 : 44)
                    .offset(y: caption == nil ? -7 : 0)
            }
        }
        .foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        .contentShape(.rect)
    }
}

/// 今の選択に印を付ける
private func choice(_ name: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
    Toggle(name, isOn: Binding { on } set: { _ in action() })
}

/// ホームの切り替え（仕様 6.4）
struct HomeChoices: View {
    let browser: Browser

    var body: some View {
        choice("フォロー中（最新）", browser.tab == .following && browser.sort == .recent) { browser.selectHome(.following, .recent) }
        choice("フォロー中（人気）", browser.tab == .following && browser.sort == .popular) { browser.selectHome(.following, .popular) }
        choice("おすすめ", browser.tab == .forYou) { browser.selectHome(.forYou) }
        ForEach(Array(browser.tabNames.enumerated().dropFirst(2)), id: \.offset) { i, name in
            choice(name, browser.tabIndex == i) { browser.selectTab(i) }
        }
    }
}

struct ListChoices: View {
    let browser: Browser, openSettings: OpenSettingsAction

    var body: some View {
        let lists = browser.settings.lists
        ForEach(lists) { list in choice(list.name, browser.page == .list && browser.listID == list.id) { browser.openList(list.id) } }
        Divider()
        Button("すべてのリスト") { browser.go(.lists) }
        if let id = browser.listID, !lists.contains(where: { $0.id == id }) {
            Button("このリストを追加") { browser.settings.lists.append(SavedList(id: id, name: browser.listName ?? "リスト \(lists.count + 1)")) }
        }
        Button("リストを整理…") { UserDefaults.standard.set("lists", forKey: "settingsTab"); openSettings() }
    }
}

/// 一覧の形をした薄い下絵。寸法は style.css の投稿に合わせる
private struct Draft: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<14, id: \.self) { i in
                HStack(alignment: .top, spacing: 10) {
                    RoundedRectangle(cornerRadius: 8).frame(width: 32, height: 32)
                    VStack(alignment: .leading, spacing: 8) {
                        Capsule().frame(width: [120, 90, 140][i % 3], height: 9)
                        Capsule().frame(height: 9)
                        Capsule().frame(width: [150, 210, 100][i % 3], height: 9)
                    }
                    .padding(.top, 4)
                }
                .padding(EdgeInsets(top: 8, leading: 12, bottom: 14, trailing: 24))
            }
        }
        .foregroundStyle(.primary.opacity(0.06))
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
        .clipped()
    }
}

/// 選ばれている項目の水滴。ガラスの上にガラスは重ねられないので、光と影だけで描く
private struct Droplet: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark, shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
        shape
            // 水の厚み：上は影、下には光が集まる
            .fill(LinearGradient(colors: [.black.opacity(dark ? 0.16 : 0.035), .white.opacity(dark ? 0.03 : 0.5), .white.opacity(dark ? 0.18 : 1)], startPoint: .top, endPoint: .bottom)
                .shadow(.inner(color: .black.opacity(dark ? 0.45 : 0.16), radius: 2.5, y: 1.5))
                .shadow(.inner(color: .white.opacity(dark ? 0.3 : 1), radius: 2, y: -2.5)))
            // ふちで光が分かれる
            .strokeBorder(AngularGradient(colors: [Color.cyan, .white, .pink, .yellow, .white, .mint, .cyan].map { $0.opacity(0.4) }, center: .center), lineWidth: 1.25)
            .strokeBorder(LinearGradient(colors: [.white.opacity(dark ? 0.4 : 0.9), .black.opacity(dark ? 0.2 : 0.07), .white.opacity(dark ? 0.5 : 1)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.75)
            // 照り返し
            .overlay(alignment: .topLeading) {
                Capsule().fill(.white.opacity(dark ? 0.5 : 1)).frame(width: 13, height: 4.5).rotationEffect(.degrees(-24)).blur(radius: 0.7).offset(x: 6, y: 5)
            }
            .overlay(alignment: .bottomTrailing) {
                Circle().fill(.white.opacity(dark ? 0.4 : 1)).frame(width: 3.5).blur(radius: 0.4).offset(x: -9, y: -5)
            }
            .shadow(color: .black.opacity(dark ? 0.5 : 0.17), radius: 4, y: 3)
            .accessibilityHidden(true)
    }
}

/// Dock のように、マウスを乗せると横に名前を出す
private struct DockItem: ViewModifier {
    let name: String
    @Binding var hovered: String?

    func body(content: Content) -> some View {
        content
            .onHover { if $0 { hovered = name } else if hovered == name { hovered = nil } }
            .overlay(alignment: .leading) {
                if hovered == name {
                    Text(name).font(.callout).fixedSize()
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .glassEffect(in: .capsule)
                        .offset(x: 72)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}

/// 一覧の下に浮く札。「おすすめ」の案内か、知らせ
private struct Notice: View {
    let browser: Browser

    var body: some View {
        if let notice = browser.notice {
            card(notice) { browser.notice = nil }
        } else if browser.asksTab && browser.page == .home {
            card("おすすめを表示中", action: ("フォロー中にする", { browser.selectHome(.following, .recent) })) { browser.asksTab = false }
        }
    }

    private func card(_ text: String, action: (String, () -> Void)? = nil, close: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Text(text).lineLimit(2)
            if let action { Button(action.0, action: action.1).controlSize(.small) }
            Button("閉じる", systemImage: "xmark", action: close).labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .glassEffect(in: .capsule)
        .padding(14)
    }
}
