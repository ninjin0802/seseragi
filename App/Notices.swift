// macOS の通知（仕様 6.16）。相手の名前と、種類と件数だけを出す。文は扱わない。名前は保存もログへの記録もしない
import AppKit
import UserNotifications
import os

private let log = Logger(subsystem: "com.ninjin.komado", category: "notices")

/// other は、お知らせなど知らせないもの
enum NoticeKind: String, CaseIterable {
    case chat, reply, repost, like, follow, other
    static let choices = allCases.filter { $0 != .other }
    var title: String {
        switch self {
        case .chat: "DM"
        case .reply: "返信・メンション"
        case .repost: "リポスト"
        case .like: "いいね"
        case .follow: "フォロー"
        case .other: "お知らせ"
        }
    }
}

/// 知らせる 1 件。だれからか分からなければ name は空
struct News: Equatable {
    let kind: NoticeKind
    var name = ""

    init(_ kind: NoticeKind, _ name: String = "") { self.kind = kind; self.name = name }

    init?(_ body: [String: String]) {
        guard let kind = body["kind"].flatMap(NoticeKind.init), let name = body["name"], name.utf16.count <= 50 else { return nil }
        self.init(kind, name)
    }
}

/// 題名は「名前、名前 ほか 2 人」、本文は「返信・メンション 1 件、リポスト 2 件」。名前が 1 つも分からなければ、件数を題名にする。選んでいない種類は入れない。何も残らなければ nil
func noticeText(_ news: [News], chosen: Set<NoticeKind>) -> (title: String, body: String)? {
    let told = news.filter { $0.kind != .other && chosen.contains($0.kind) }
    let counts = NoticeKind.choices.compactMap { kind in
        let count = told.count { $0.kind == kind }
        return count == 0 ? nil : "\(kind.title) \(count) 件"
    }.joined(separator: "、")
    var names: [String] = []
    for item in told where !item.name.isEmpty && !names.contains(item.name) { names.append(item.name) }
    if counts.isEmpty { return nil }
    if names.isEmpty { return (counts, "") }
    return (names.prefix(2).joined(separator: "、") + (names.count > 2 ? " ほか \(names.count - 2) 人" : ""), counts)
}

/// X のメニューにある未読の数。最初に届いた数は、開く前からあったものなので数えない
struct Unread {
    private var last: (notices: Int, chats: Int)?
    /// 増えたのに、まだ知らせていない通知の数。読まれて減ったら、その分は知らせない
    private(set) var waiting = 0
    var chats: Int { last?.chats ?? 0 }

    /// 増えた DM の数を返す
    mutating func update(notices: Int, chats: Int) -> Int {
        defer { last = (notices, chats) }
        guard let last else { return 0 }
        waiting = min(waiting + max(0, notices - last.notices), notices)
        return max(0, chats - last.chats)
    }

    mutating func told() { waiting = 0 }
}

/// 前面にいる間は出さない（macOS の決まりどおり）。押したら、その画面を開く
final class NoticeCenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NoticeCenter()
    var open: (Browser.Target) -> Void = { _ in }

    func start() { UNUserNotificationCenter.current().delegate = self }

    func post(_ text: (title: String, body: String), opens target: Browser.Target, sounds: Bool) {
        Task {
            do {
                // 聞かれるのは、はじめの 1 回だけ
                guard try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) else { return }
                let content = UNMutableNotificationContent()
                content.title = text.title
                content.body = text.body
                if sounds { content.sound = .default }
                content.userInfo = ["target": target.rawValue]
                try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
                log.notice("posted")
            } catch { log.error("not posted \((error as NSError).code)") }
        }
    }

    private func go(_ target: Browser.Target) { open(target) }

    /// macOS の設定で止められているか
    func isDenied() async -> Bool { await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied }

    func clear() { UNUserNotificationCenter.current().removeAllDeliveredNotifications() }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let target = (response.notification.request.content.userInfo["target"] as? String).flatMap(Browser.Target.init) else { return }
        await go(target)
    }
}
