// ミュートのルールと保存（仕様 10章）。合うかどうかの判定は Web/mute.js
import Foundation
import JavaScriptCore

struct MuteRule: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case word, regex }
    var id = UUID()
    var kind = Kind.word
    var pattern = ""
    var stopped: String?
    var createdAt = Date()
    var expiresAt: Date?

    func isExpired(at now: Date = .now) -> Bool { expiresAt.map { $0 <= now } ?? false }
}

@Observable
final class MuteStore {
    static let limit = 500
    private struct File: Codable { var version = 1; var rules: [MuteRule] }

    private(set) var rules: [MuteRule] = []
    /// 利用者に知らせること。nil なら問題なし
    private(set) var problem: String?
    @ObservationIgnored var changed: () -> Void = {}
    private let url: URL
    /// 新しい版のファイルには書かない
    private var readOnly = false

    init(url: URL = .applicationSupportDirectory.appending(path: "mutes.json")) {
        self.url = url
        load()
    }

    /// 同じ id があれば置き換える
    func save(_ rule: MuteRule) {
        var next = rules
        if let i = next.firstIndex(where: { $0.id == rule.id }) { next[i] = rule } else { next.append(rule) }
        write(next)
    }
    func remove(_ ids: Set<MuteRule.ID>) { write(rules.filter { !ids.contains($0.id) }) }
    func stop(_ id: String) {
        guard var rule = rules.first(where: { $0.id.uuidString == id }) else { return }
        rule.stopped = "slow"
        save(rule)
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        struct Version: Codable { var version: Int }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            let data = try Data(contentsOf: url)
            if try decoder.decode(Version.self, from: data).version > 1 {
                readOnly = true
                problem = "ミュートのファイルが新しい版のものです。読まずに残しました"
                return
            }
            rules = try decoder.decode(File.self, from: data).rules
        } catch {
            let name = "mutes.broken-\(Int(Date.now.timeIntervalSince1970)).json"
            do {
                try FileManager.default.moveItem(at: url, to: url.deletingLastPathComponent().appending(path: name))
                problem = "ミュートのファイルが壊れていました。\(name) として残し、空で始めます"
            } catch {
                readOnly = true
                problem = "ミュートのファイルを読めません。書き換えずに残しました"
            }
        }
    }

    private func write(_ next: [MuteRule]) {
        guard !readOnly else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(File(rules: next)).write(to: url, options: .atomic)
            rules = next
            problem = nil
            changed()
        } catch { problem = "ミュートを保存できませんでした" }
    }
}

/// 設定画面での確かめ。ページと同じ mute.js を使う
struct MuteTester {
    private let context = JSContext()!

    init() { context.evaluateScript(webFile("mute", "js")) }

    /// 保存できない理由。問題なければ nil
    func problem(with rule: MuteRule) -> String? {
        if rule.pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "内容を入れてください" }
        if rule.pattern.count > 200 { return "200文字までです" }
        return call("rules => compileMutes(rules).length", [[rule.payload]])?.toInt32() == 1 ? nil : "書き方が正しくないか、使えない形（かっこのまとまりの繰り返し）が入っています"
    }

    func matches(_ rule: MuteRule, _ text: String) -> Bool {
        call("(rules, text) => isMuted(text, compileMutes(rules))", [[rule.payload], text])?.toBool() ?? false
    }

    private func call(_ function: String, _ arguments: [Any]) -> JSValue? {
        context.evaluateScript("(\(function))").call(withArguments: arguments)
    }
}

extension MuteRule {
    /// ページに渡す形（仕様 5.4）
    var payload: [String: Any] {
        ["id": id.uuidString, "kind": kind.rawValue, "pattern": pattern, "expiresAt": expiresAt.map { $0.ISO8601Format() as Any } ?? NSNull()]
    }
}

/// 一覧のほかの WebView（書き込み欄、最近の投稿）に入れるもの
func pageScript(_ name: String) -> String {
    let css = String(decoding: try! JSONEncoder().encode(webFile(name, "css") + Glyph.css), as: UTF8.self)
    return "(() => {\nconst CSS_TEXT = \(css);\n" + webFile("markers", "js") + "\n" + webFile(name, "js") + "\n})();"
}

func webFile(_ name: String, _ type: String) -> String { bundled("Web", name, type) }

/// 同梱したファイル。アプリの外（テスト）では、リポジトリから読む
func bundled(_ folder: String, _ name: String, _ type: String) -> String {
    let url = Bundle.main.url(forResource: name, withExtension: type, subdirectory: folder)
        ?? URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "\(folder)/\(name).\(type)")
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { fatalError("\(name).\(type) がありません") }
    return text
}
