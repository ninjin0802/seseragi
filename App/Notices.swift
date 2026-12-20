// macOS の通知（仕様 6.16）。種類と件数だけを出し、名前と文は扱わない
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

/// 「返信・メンション 1 件、リポスト 2 件」。選んでいない種類は入れない。何も残らなければ nil
func noticeText(_ kinds: [NoticeKind], chosen: Set<NoticeKind>) -> String? {
    let parts = NoticeKind.choices.filter(chosen.contains).compactMap { kind in
        let count = kinds.count { $0 == kind }
        return count == 0 ? nil : "\(kind.title) \(count) 件"
    }
    return parts.isEmpty ? nil : parts.joined(separator: "、")
}

/// X のメニューにある未読の数。最初に届いた数は、開く前からあったものなので数えない
struct Unread {
    private var last: (notices: Int, chats: Int)?
    /// 増えたのに、まだ知らせていない通知の数。読まれて減ったら、その分は知らせない
    private(set) var waiting = 0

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

    func post(_ text: String, opens target: Browser.Target, sounds: Bool) {
        Task {
            do {
                // 聞かれるのは、はじめの 1 回だけ
                guard try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) else { return }
                let content = UNMutableNotificationContent()
                content.title = text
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
