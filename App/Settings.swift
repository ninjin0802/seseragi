// 設定（仕様 11章）。範囲外の値を読んだら初期値に戻す
import AppKit

struct SavedList: Codable, Identifiable, Equatable { var id: String; var name: String }
enum Look: String, CaseIterable { case system, light, dark }

@Observable
final class Settings {
    static let zoomRange = 0.8...1.5
    static let refreshRange = 10.0...120
    static let columnRange = 1...10
    @ObservationIgnored private let store: UserDefaults
    @ObservationIgnored var changed: () -> Void = {}
    /// 背景の濃さだけが変わった。スライダーを引く間に何度も呼ばれるので、軽いものだけを更新する
    @ObservationIgnored var painted: () -> Void = {}

    var appearance: Look { didSet { store.set(appearance.rawValue, forKey: "appearance"); changed() } }
    var backdrop: Backdrop { didSet { store.set(backdrop.rawValue, forKey: "backdrop"); changed() } }
    var backdropDepth: Double { didSet { store.set(backdropDepth, forKey: "backdropDepth"); painted() } }
    private(set) var photo: Photo?
    var pageZoom: Double { didSet { store.set(pageZoom, forKey: "pageZoom"); changed() } }
    var hideAds: Bool { didSet { store.set(hideAds, forKey: "hideAds"); changed() } }
    var hideSuggestions: Bool { didSet { store.set(hideSuggestions, forKey: "hideSuggestions"); changed() } }
    var autoRefresh: Bool { didSet { store.set(autoRefresh, forKey: "autoRefresh"); changed() } }
    var refreshSeconds: Double { didSet { store.set(refreshSeconds, forKey: "refreshSeconds"); changed() } }
    /// 列の数の上限。下げても、今ある列は閉じない
    var columnLimit: Int { didSet { store.set(columnLimit, forKey: "columnLimit") } }
    /// 左のドックで開いたときに、列を増やすか
    var dockAddsColumns: Bool { didSet { store.set(dockAddsColumns, forKey: "dockAddsColumns") } }
    /// macOS の通知で知らせる種類
    var notices: Set<NoticeKind> { didSet { store.set(notices.map(\.rawValue), forKey: "notices") } }
    /// 通知で macOS の標準の音を鳴らすか
    var noticeSound: Bool { didSet { store.set(noticeSound, forKey: "noticeSound") } }
    var plainMode: Bool { didSet { store.set(plainMode, forKey: "plainMode") } }
    /// いつも1つ以上ある
    var accounts: [Account] { didSet { store.set(try? JSONEncoder().encode(accounts), forKey: "accounts") } }
    var accountID: UUID { didSet { store.set(accountID.uuidString, forKey: "account") } }

    var account: Account {
        get { accounts.first { $0.id == accountID } ?? accounts[0] }
        set { if let i = accounts.firstIndex(where: { $0.id == newValue.id }) { accounts[i] = newValue } }
    }
    var ownName: String { get { account.ownName } set { account.ownName = newValue; changed() } }
    var lists: [SavedList] { get { account.lists } set { account.lists = newValue } }

    init(store: UserDefaults = .standard) {
        self.store = store
        appearance = store.string(forKey: "appearance").flatMap(Look.init) ?? .system
        let chosen = store.string(forKey: "backdrop").flatMap(Backdrop.init) ?? .standard
        let photo = chosen == .photo ? Photo() : nil
        self.photo = photo
        backdrop = chosen == .photo && photo == nil ? .standard : chosen
        let depth = store.object(forKey: "backdropDepth") as? Double ?? 0.6
        backdropDepth = (0.1...1).contains(depth) ? depth : 0.6
        let zoom = store.object(forKey: "pageZoom") as? Double ?? 1
        pageZoom = Self.zoomRange.contains(zoom) ? zoom : 1
        hideAds = store.object(forKey: "hideAds") as? Bool ?? true
        hideSuggestions = store.object(forKey: "hideSuggestions") as? Bool ?? true
        autoRefresh = store.object(forKey: "autoRefresh") as? Bool ?? true
        let seconds = store.object(forKey: "refreshSeconds") as? Double ?? 30
        refreshSeconds = Self.refreshRange.contains(seconds) ? seconds : 30
        let limit = store.object(forKey: "columnLimit") as? Int ?? 5
        columnLimit = Self.columnRange.contains(limit) ? limit : 5
        dockAddsColumns = store.bool(forKey: "dockAddsColumns")
        notices = store.stringArray(forKey: "notices").map { Set($0.compactMap(NoticeKind.init)) } ?? [.chat, .reply, .repost]
        noticeSound = store.object(forKey: "noticeSound") as? Bool ?? true
        plainMode = store.bool(forKey: "plainMode")
        var saved = store.data(forKey: "accounts").flatMap { try? JSONDecoder().decode([Account].self, from: $0) } ?? []
        if saved.isEmpty {
            // 前の版の値を、最初のアカウントに引き継ぐ
            let lists = store.data(forKey: "lists").flatMap { try? JSONDecoder().decode([SavedList].self, from: $0) } ?? []
            saved = [Account(isFirst: true, ownName: store.string(forKey: "ownName") ?? "", lists: lists)]
        }
        for i in saved.indices where !Self.isName(saved[i].ownName) { saved[i].ownName = "" }
        accounts = saved
        let id = store.string(forKey: "account").flatMap(UUID.init)
        accountID = saved.first { $0.id == id }?.id ?? saved[0].id
        // id を決めたら、すぐ残す（didSet は init では動かない）
        store.set(try? JSONEncoder().encode(saved), forKey: "accounts")
    }

    static func isName(_ text: String) -> Bool { text.wholeMatch(of: /[A-Za-z0-9_]{1,15}/) != nil }

    /// 前に選んだ写真を、要るときに読む
    func loadPhoto(from url: URL = Photo.url) { if photo == nil { photo = Photo(url: url) } }

    /// 写真を写して、背景にする。開けなければ false
    func setPhoto(from original: URL, to url: URL = Photo.url) async -> Bool {
        let isOpen = original.startAccessingSecurityScopedResource()
        defer { if isOpen { original.stopAccessingSecurityScopedResource() } }
        guard (try? await Task.detached { try Photo.save(original, to: url) }.value) != nil, let new = Photo(url: url) else { return false }
        photo = new
        backdrop = .photo
        return true
    }

    func zoom(by step: Double) {
        let next = ((pageZoom + step) * 10).rounded() / 10
        pageZoom = min(max(next, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
    }
}
