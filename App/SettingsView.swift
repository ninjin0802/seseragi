// 設定の窓（仕様 6.7）
import SwiftUI

struct SettingsView: View {
    let accounts: Accounts
    private var browser: Browser { accounts.browser }
    @AppStorage("settingsTab") private var tab = "general"

    var body: some View {
        TabView(selection: $tab) {
            Tab("一般", systemImage: "gearshape", value: "general") { GeneralTab(browser: browser).id(browser.settings.accountID) }
            Tab("アカウント", systemImage: "person.2", value: "accounts") { AccountsTab(accounts: accounts) }
            Tab("ミュート", systemImage: "speaker.slash", value: "mutes") { MuteTab(store: browser.mutes) }
            Tab("リスト", systemImage: "list.bullet", value: "lists") { ListsTab(settings: browser.settings) }
            Tab("状態", systemImage: "stethoscope", value: "health") { Form { HealthView(browser: browser) }.formStyle(.grouped) }
            Tab("このアプリ", systemImage: "info.circle", value: "about") { AboutTab() }
        }
        .frame(width: 460, height: 470)
    }
}

private struct GeneralTab: View {
    let browser: Browser
    @State private var name = ""
    @State private var isDenied = false

    var body: some View {
        @Bindable var settings = browser.settings
        Form {
            Picker("見た目", selection: $settings.appearance) {
                Text("自動").tag(Look.system)
                Text("ライト").tag(Look.light)
                Text("ダーク").tag(Look.dark)
            }
            .pickerStyle(.segmented)
            BackdropRow(settings: settings)
            LabeledContent("文字の大きさ") {
                Slider(value: $settings.pageZoom, in: Settings.zoomRange, step: 0.1)
                Text(settings.pageZoom, format: .percent.precision(.fractionLength(0))).monospacedDigit()
            }
            Toggle("自動で更新", isOn: $settings.autoRefresh)
            LabeledContent("更新の間隔") {
                Slider(value: $settings.refreshSeconds, in: Settings.refreshRange, step: 5)
                    .accessibilityValue("\(Int(settings.refreshSeconds))秒")
                Text("\(Int(settings.refreshSeconds))秒").monospacedDigit().frame(width: 44, alignment: .trailing)
            }
            .disabled(!settings.autoRefresh)
            if let count = browser.deck?.columns.count, case let pace = Renewal.pace(settings.refreshSeconds, columns: count), pace > settings.refreshSeconds {
                Text("列が \(count) つあるので、いまは \(Int(pace)) 秒おき").font(.caption).foregroundStyle(.secondary)
            }
            Stepper("列の上限：\(settings.columnLimit)", value: $settings.columnLimit, in: Settings.columnRange)
            Toggle("ドックで開いたときに列を増やす", isOn: $settings.dockAddsColumns)
            Toggle("広告を隠す", isOn: $settings.hideAds)
            Toggle("おすすめユーザーとトレンドを隠す", isOn: $settings.hideSuggestions)
            Section("macOS の通知") {
                ForEach(NoticeKind.choices, id: \.self) { kind in
                    Toggle(kind.title, isOn: Binding { settings.notices.contains(kind) } set: { if $0 { settings.notices.insert(kind) } else { settings.notices.remove(kind) } })
                }
                Toggle("音を鳴らす", isOn: $settings.noticeSound).disabled(settings.notices.isEmpty)
                if isDenied {
                    LabeledContent { Button("macOS の設定を開く") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!) } } label: {
                        Label("macOS で通知が許可されていません", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                }
                Text("相手の名前と、種類と件数を出します。文は出しません。DM のほかの種類は、通知の列が出ているときに見分けます。列がなければ「新しい通知」とだけ出ます。").font(.caption).foregroundStyle(.secondary)
            }
            if browser.selfPath == nil {
                TextField("自分の利用者名", text: $name, prompt: Text("ページから分からないときだけ"))
                    .onAppear { name = settings.ownName }
                    .onSubmit { if name.isEmpty || Settings.isName(name) { settings.ownName = name } else { name = settings.ownName } }
            }
        }
        .formStyle(.grouped)
        .task { isDenied = await NoticeCenter.shared.isDenied() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { isDenied = await NoticeCenter.shared.isDenied() } }
    }
}

/// 版と、作った人（仕様 6.13）。番号は Info.plist の1か所だけに書く
private struct AboutTab: View {
    static let home = URL(string: "https://github.com/ninjin0802/seseragi")!

    var body: some View {
        Form {
            Section {
                VStack(spacing: 6) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
                    Text("Seseragi").font(.title2.bold())
                    Text(Bundle.main.versionText).foregroundStyle(.secondary).textSelection(.enabled)
                }
                .frame(maxWidth: .infinity)
            }
            Section("クレジット") {
                LabeledContent("作った人") { Link("ninjin", destination: URL(string: "https://github.com/ninjin0802")!) }
                LabeledContent("ソースコード") { Link("GitHub", destination: Self.home) }
                LabeledContent("記号") {
                    HStack { Link("Lucide", destination: URL(string: "https://lucide.dev")!); Link("ライセンス", destination: Self.home.appending(path: "blob/main/Icons/LICENSE")) }
                }
                LabeledContent("更新の内容") { Link("リリースページ", destination: Self.home.appending(path: "releases")) }
            }
            Section {} footer: {
                Text("個人が作った非公式のアプリです。X Corp. とは関係がなく、承認も受けていません。").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

extension Bundle {
    var versionText: String {
        let info = infoDictionary ?? [:]
        return "バージョン \(info["CFBundleShortVersionString"] as? String ?? "開発版")（\(info["CFBundleVersion"] as? String ?? "0")）"
    }
}

private struct AccountsTab: View {
    let accounts: Accounts
    @State private var leaving: Account?
    @State private var failed = false

    var body: some View {
        Form {
            Section {
                ForEach(accounts.settings.accounts) { account in
                    LabeledContent(account.label) {
                        if account.id == accounts.settings.accountID {
                            Text("使用中")
                        } else {
                            Button("切り替える") { accounts.open(account.id) }
                            Button("外す…") { leaving = account }
                        }
                    }
                }
            } footer: {
                Text(failed ? "まだ使用中のため外せませんでした。少し待ってから、もう一度押してください。" : "使用中のアカウントを外すには、先に別のアカウントへ切り替えてください。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button("アカウントを追加") { accounts.add() }
        }
        .formStyle(.grouped)
        .confirmationDialog("\(leaving?.label ?? "")を外しますか？", isPresented: Binding { leaving != nil } set: { if !$0 { leaving = nil } }, presenting: leaving) { account in
            Button("外す", role: .destructive) { Task { failed = await !accounts.remove(account) } }
        } message: { _ in
            Text("この Mac に残っているログインと、保存したリストを消します。X のアカウントはそのままです。")
        }
    }
}

struct HealthView: View {
    let browser: Browser
    private static let names = [("timeline", "タイムライン"), ("text", "本文とミュート"), ("actions", "投稿のボタン"), ("ads", "広告を隠す"), ("nav", "自分の画面"), ("homeTabs", "ホームの切り替え"), ("chat", "DM")]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Self.names, id: \.0) { key, name in
                let state = browser.health[key] ?? .unknown
                Label(state == .broken ? "\(name)：止めています" : name,
                      systemImage: state == .ok ? "checkmark.circle" : state == .broken ? "exclamationmark.triangle.fill" : "minus.circle")
                    .foregroundStyle(state == .broken ? .orange : state == .ok ? .primary : .secondary)
                    .accessibilityValue(state == .ok ? "正常" : state == .broken ? "停止中" : "まだ分かりません")
            }
            if !browser.missing.isEmpty {
                Text("見つからない目印：\(browser.missing.joined(separator: "、"))").font(.caption).textSelection(.enabled)
            }
            Text("この画面で隠した数：広告 \(browser.hidden.ads) / ミュート \(browser.hidden.mutes)").font(.callout)
            HStack {
                Button(browser.settings.plainMode ? "元の表示に戻す" : "素の表示にする") { browser.deck?.togglePlain() }
                Button("読み直す") { browser.reload() }
            }
        }
    }
}

private struct ListsTab: View {
    @Bindable var settings: Settings

    var body: some View {
        VStack(alignment: .leading) {
            List {
                ForEach($settings.lists) { $list in
                    HStack {
                        TextField("名前", text: $list.name)
                        Button("消す", systemImage: "minus.circle") { settings.lists.removeAll { $0.id == list.id } }
                            .labelStyle(.iconOnly).buttonStyle(.borderless)
                    }
                }
                .onMove { settings.lists.move(fromOffsets: $0, toOffset: $1) }
            }
            Text("リストを開いて、タイトルのメニューから「このリストを追加」を選ぶと増えます。").font(.caption).foregroundStyle(.secondary)
        }
        .padding()
    }
}

private struct MuteTab: View {
    let store: MuteStore
    @State private var selected: Set<MuteRule.ID> = []
    @State private var editing: MuteRule?

    var body: some View {
        VStack(alignment: .leading) {
            if let problem = store.problem { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            Table(store.rules, selection: $selected) {
                TableColumn("種類") { Text($0.kind == .word ? "単語" : "正規表現") }.width(70)
                TableColumn("内容") { rule in
                    Text(rule.pattern).foregroundStyle(rule.isExpired() || rule.stopped != nil ? .tertiary : .primary)
                }
                TableColumn("期限") { Text(limit($0)) }.width(110)
            }
            .contextMenu(forSelectionType: MuteRule.ID.self) { _ in } primaryAction: { edit($0) }
            HStack {
                Button("追加") { editing = MuteRule() }.disabled(store.rules.count >= MuteStore.limit)
                Button("消す") { store.remove(selected); selected = [] }.disabled(selected.isEmpty)
                Button("編集") { edit(selected) }.disabled(selected.count != 1)
            }
        }
        .padding()
        .sheet(item: $editing) { MuteEditor(rule: $0, save: store.save) }
    }

    private func edit(_ ids: Set<MuteRule.ID>) { editing = store.rules.first { ids.contains($0.id) } }

    private func limit(_ rule: MuteRule) -> String {
        if rule.stopped != nil { return "遅いので停止中" }
        guard let end = rule.expiresAt else { return "なし" }
        return rule.isExpired() ? "切れました" : end.formatted(.relative(presentation: .numeric))
    }
}

private struct MuteEditor: View {
    @State var rule: MuteRule
    let save: (MuteRule) -> Void
    @State private var sample = ""
    @State private var tester = MuteTester()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let problem = tester.problem(with: rule)
        Form {
            Picker("種類", selection: $rule.kind) {
                Text("単語").tag(MuteRule.Kind.word)
                Text("正規表現").tag(MuteRule.Kind.regex)
            }
            .pickerStyle(.segmented)
            TextField("内容", text: $rule.pattern)
            LabeledContent("期限") {
                Menu(rule.expiresAt.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "なし") {
                    Button("なし") { rule.expiresAt = nil }
                    ForEach([(1, "1日"), (7, "1週間"), (30, "30日")], id: \.0) { days, name in
                        Button(name) { rule.expiresAt = .now.addingTimeInterval(Double(days) * 86400) }
                    }
                }
            }
            if let end = rule.expiresAt {
                DatePicker("日時", selection: Binding { end } set: { rule.expiresAt = $0 })
            }
            TextField("試す", text: $sample, prompt: Text("ここに文を入れると結果が出る"))
            Text(problem ?? (sample.isEmpty ? " " : tester.matches(unlimited, sample) ? "この文は隠れます" : "この文は隠れません"))
                .font(.callout).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .frame(width: 380)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    rule.stopped = nil
                    save(rule)
                    dismiss()
                }
                .disabled(problem != nil)
            }
        }
    }

    /// 期限切れのルールでも、合うかどうかは試せる
    private var unlimited: MuteRule { var copy = rule; copy.expiresAt = nil; return copy }
}
