// 通してよいものを決める、状態を持たない判断（仕様 5.1・5.2・12.2）
import Foundation

enum Destination: Equatable { case inside, browser, blocked }

func destination(for url: URL) -> Destination {
    if url.absoluteString == "about:blank" { return .inside }
    let inside = ["x.com", "www.x.com", "twitter.com", "www.twitter.com", "mobile.twitter.com"]
    switch url.scheme?.lowercased() {
    case "https": return inside.contains(url.host()?.lowercased() ?? "") ? .inside : .browser
    case "http": return .browser
    default: return .blocked
    }
}

func isTrustedSender(isMainFrame: Bool, scheme: String, host: String, port: Int) -> Bool {
    isMainFrame && scheme == "https" && host == "x.com" && (port == 0 || port == 443)
}

/// 書き込み欄を開けておく画面
func isComposing(_ path: String) -> Bool { path.hasPrefix("/compose/") || path.hasPrefix("/intent/") }

enum PageKind: String { case home, list, search, notifications, post, profile, people, editor, lists, explore, chat, raw, login }
/// X は /i/bookmarks を /i/history（「履歴」）に付け替える【確認済：2026-12-20】
func isBookmarks(_ path: String) -> Bool { path == "/i/bookmarks" || path == "/i/history" || path.hasPrefix("/i/history/") }
/// 左端の列から直接は開けない画面か（仕様 6.1）
func needsBack(_ page: PageKind, path: String, own: String?) -> Bool {
    switch page {
    case .people: !isBookmarks(path)
    case .post, .search, .editor, .raw: true
    case .chat: path != "/i/chat"
    case .profile: own.map { path.lowercased() != $0.lowercased() && !path.lowercased().hasPrefix($0.lowercased() + "/") } ?? true
    case .home, .list, .notifications, .lists, .explore, .login: false
    }
}

enum HomeTab: String { case following, forYou, other, unknown }
enum Health: String { case ok, broken, unknown }

/// ページから届く知らせ。形が合わないものは nil にして捨てる
enum PageMessage: Equatable {
    case hello
    case route(PageKind, listID: String?)
    case listName(id: String, name: String)
    case selfLinks(profile: String)
    case face(url: String, image: Data)
    case home(HomeTab, names: [String], index: Int)
    case compose(replyTo: String?)
    /// リポストのボタンを押し込んだ。引用を書き込み欄で開く（仕様 6.4）
    case quote(String)
    case refresh(quick: Bool), shown
    case peek(name: String?, box: CGRect)
    case health([String: Health], missing: [String])
    case theme(dark: Bool)
    case viewing(Bool)
    case unread(notices: Int, chats: Int)
    case notices([News])
    case stats(ads: Int, mutes: Int)
    case ruleError(id: String, reason: String)

    init?(_ body: Any) {
        guard let body = body as? [String: Any] else { return nil }
        func text(_ key: String, _ pattern: String = ".+") -> String? {
            guard let value = body[key] as? String, value.count <= 200, value.wholeMatch(of: try! Regex(pattern).dotMatchesNewlines()) != nil else { return nil }
            return value
        }
        switch body["type"] as? String {
        case "hello": self = .hello
        case "route":
            guard let kind = text("page").flatMap(PageKind.init) else { return nil }
            let id = text("listId", "[0-9]{1,20}")
            if kind == .list && id == nil { return nil }
            self = .route(kind, listID: id)
        case "listName":
            guard let id = text("listId", "[0-9]{1,20}"), let name = text("name") else { return nil }
            self = .listName(id: id, name: name)
        case "selfLinks":
            guard let profile = text("profile", "/[A-Za-z0-9_]{1,15}") else { return nil }
            self = .selfLinks(profile: profile)
        case "face":
            guard let url = text("url", "https://pbs\\.twimg\\.com/profile_images/.+"), let raw = body["image"] as? String, raw.count <= 40_000,
                  let image = Data(base64Encoded: raw), image.starts(with: [0xFF, 0xD8]) else { return nil }
            self = .face(url: url, image: image)
        case "home":
            guard let tab = text("tab").flatMap(HomeTab.init), let names = body["names"] as? [String], let index = body["index"] as? Int,
                  names.count <= 20, names.allSatisfy({ $0.count <= 100 }), names.indices.contains(index) || (index == -1 && tab == .unknown) else { return nil }
            self = .home(tab, names: names, index: index)
        case "refresh":
            guard let quick = body["quick"] as? Bool else { return nil }
            self = .refresh(quick: quick)
        case "shown": self = .shown
        case "peek":
            guard let name = body["name"] as? String, !name.isEmpty else { self = .peek(name: nil, box: .zero); return }
            let box = ["x", "y", "width", "height"].compactMap { body[$0] as? Double }
            guard text("name", "[A-Za-z0-9_]{1,15}") != nil, box.count == 4, box.allSatisfy({ abs($0) < 10_000 }) else { return nil }
            self = .peek(name: name, box: CGRect(x: box[0], y: box[1], width: box[2], height: box[3]))
        case "compose":
            guard let id = body["replyTo"] as? String, id.isEmpty || text("replyTo", "[0-9]{1,20}") != nil else { return nil }
            self = .compose(replyTo: id.isEmpty ? nil : id)
        case "quote":
            guard let id = text("id", "[0-9]{1,20}") else { return nil }
            self = .quote(id)
        case "health":
            guard let raw = body["groups"] as? [String: String], let missing = body["missing"] as? [String],
                  raw.count <= 20, missing.count <= 40, (raw.keys + missing).allSatisfy({ $0.count <= 40 }) else { return nil }
            let groups = raw.compactMapValues(Health.init)
            guard groups.count == raw.count else { return nil }
            self = .health(groups, missing: missing)
        case "theme":
            guard let dark = body["dark"] as? Bool else { return nil }
            self = .theme(dark: dark)
        case "viewing":
            guard let on = body["on"] as? Bool else { return nil }
            self = .viewing(on)
        case "unread":
            guard let notices = body["notices"] as? Int, let chats = body["chats"] as? Int, notices >= 0, chats >= 0 else { return nil }
            self = .unread(notices: notices, chats: chats)
        case "notices":
            guard let raw = body["rows"] as? [[String: String]], raw.count <= 50, case let news = raw.compactMap(News.init), news.count == raw.count else { return nil }
            self = .notices(news)
        case "stats":
            guard let ads = body["ads"] as? Int, let mutes = body["mutes"] as? Int, ads >= 0, mutes >= 0 else { return nil }
            self = .stats(ads: ads, mutes: mutes)
        case "ruleError":
            guard let id = text("id"), let reason = text("reason", "invalid|slow") else { return nil }
            self = .ruleError(id: id, reason: reason)
        default: return nil
        }
    }
}
