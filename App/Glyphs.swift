// 記号（仕様 6.18）。絵は Icons/ の Lucide
import SwiftUI

enum Glyph {
    /// X が記号に付けている名前（先頭の `icon-` を除く）と、代わりに出す Lucide の名前。`*` は塗りつぶし。
    /// ここにない名前は X の絵のまま出る
    static let names = [
        // 投稿
        "reply": "message-circle", "repost": "repeat-2", "repost-fill": "repeat-2", "heart": "heart", "heart-fill": "heart*",
        "bookmark": "bookmark", "bookmark-fill": "bookmark*", "share-ios": "share", "bar-chart": "chart-no-axes-column",
        "more-dots-hor": "ellipsis", "more-dots-hor-circle": "circle-ellipsis", "pin-fill": "pin*", "player-play": "play*",
        // 通知
        "person": "user", "person-fill": "user", "bell": "bell", "bell-fill": "bell", "bell-plus": "bell-plus",
        "notifications-recommendation-color": "sparkles", "logo-grok": "sparkles",
        // 「…」の中
        "person-remove": "user-minus", "lists": "list", "lists-fill": "list", "lists-plus": "list-plus", "sound-off": "volume-x",
        "reply-off": "message-circle-off", "block": "ban", "feather-scatter-plot": "chart-scatter", "code": "code", "flag": "flag",
        "megaphone": "megaphone", "emoji-sad": "frown",
        // 向きと操作
        "close-md": "x", "close-sm": "x", "checkmark": "check", "plus": "plus", "search": "search", "search-stroke": "search", "search-fill": "search",
        "settings": "settings", "settings-slider": "sliders-horizontal", "chevron-down": "chevron-down", "chevron-down-md": "chevron-down",
        "chevron-down-sm": "chevron-down", "chevron-left-md": "chevron-left", "chevron-right-md": "chevron-right",
        "chevron-right-sm": "chevron-right", "double-chevron-right": "chevrons-right",
        // 書き込み欄と DM
        "photo": "image", "gif": "image-play", "emoji-smile": "smile", "poll": "chart-bar", "calendar-schedule": "calendar-clock",
        "tag-tilt-right": "tag", "lock-unlocked": "lock-open", "lock-locked": "lock", "edit-plus": "square-pen",
        "new-chat": "message-circle-plus", "chat": "mail", "chat-fill": "mail",
        // プロフィール、トレンド、設定
        "location-pin": "map-pin", "link": "link", "balloon": "cake", "calendar": "calendar-days", "trending": "trending-up",
        "news": "newspaper", "basketball": "trophy", "american-football": "trophy", "shield-check": "shield-check", "spaces": "mic",
        "accessibility-circle": "accessibility", "globe": "globe", "database": "database", "communities-fill": "users",
    ]

    /// X の絵の中身を消し、Lucide の絵を型にして、元の文字の色で塗る
    static let css = {
        let keys = names.keys.sorted()
        func shapes(_ name: String) -> String { ##"svg[data-icon="icon-\##(name)"], svg:has(> use[href="#icon-\##(name)"])"## }
        let every = ":is(\(keys.map(shapes).joined(separator: ", ")))"
        return """

        \(every) { background: currentColor !important; mask: var(--app-glyph) center / contain no-repeat !important }
        \(every) > * { display: none !important }
        /* 通知の種類の札は、地も同じ色で薄く残す */
        \(every)[data-app-tile] { mask: var(--app-glyph) center / 16px no-repeat, linear-gradient(rgb(0 0 0 / .13) 0 0) !important }

        """ + keys.map { "\(shapes($0)) { --app-glyph: url(data:image/svg+xml;base64,\(Data(svg(names[$0]!).utf8).base64EncodedString())) }" }.joined(separator: "\n")
    }()

    static func svg(_ name: String) -> String {
        let text = bundled("Icons", name.replacing("*", with: ""), "svg")
        return name.hasSuffix("*") ? text.replacing(#"fill="none""#, with: #"fill="currentColor""#) : text
    }

    /// アプリの部品に出す絵。色は foregroundStyle に従う
    static func image(_ name: String, size: Double) -> Image {
        let image = NSImage(data: Data(svg(name).utf8))!
        image.size = NSSize(width: size, height: size)
        image.isTemplate = true
        return Image(nsImage: image)
    }
}
