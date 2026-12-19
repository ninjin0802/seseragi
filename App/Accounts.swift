// アカウントの切り替え（仕様 6.10）。ログインの中身は WebKit に任せ、ここでは読まない
import SwiftUI
import WebKit

struct Account: Codable, Identifiable, Equatable {
    var id = UUID()
    /// 最初のアカウント。WebKit の標準の保存領域を使い続ける
    var isFirst = false
    var ownName = ""
    var lists: [SavedList] = []
    /// 横に並べた列。前の版の保存にはないので、nil のことがある
    var columns: [Column]?
    /// アイコンの小さな画像と、その元の場所（同じなら受け取り直さない）
    var face: Data?
    var faceURL: String?

    var label: String { ownName.isEmpty ? "新しいアカウント" : "@" + ownName }
    var dataStore: WKWebsiteDataStore { isFirst ? .default() : WKWebsiteDataStore(forIdentifier: id) }
}

@Observable
final class Accounts {
    let settings: Settings
    private let mutes = MuteStore()
    /// 動かすのは、今のアカウントの1つだけ
    private(set) var deck: Deck
    /// 最後に触った列
    var browser: Browser { deck.active }

    init(settings: Settings = Settings()) {
        self.settings = settings
        deck = Deck(settings: settings, mutes: mutes)
    }

    func open(_ id: UUID) {
        guard id != settings.accountID else { return }
        leave { self.settings.accountID = id }
    }

    func add() {
        if let empty = settings.accounts.first(where: { $0.ownName.isEmpty && $0.id != settings.accountID }) { return open(empty.id) }
        if settings.ownName.isEmpty && browser.page == .login { browser.notice = "先に、このアカウントでログインしてください"; return }
        leave {
            let new = Account()
            self.settings.accounts.append(new)
            self.settings.accountID = new.id
        }
    }

    /// この Mac の保存領域ごと消す。消せなかったら一覧に残す
    func remove(_ account: Account) async -> Bool {
        guard account.id != settings.accountID else { return false }
        if account.isFirst {
            await account.dataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        } else {
            do { try await WKWebsiteDataStore.remove(forIdentifier: account.id) } catch { return false }
        }
        settings.accounts.removeAll { $0.id == account.id }
        return true
    }

    private func leave(_ change: @escaping () -> Void) {
        let old = deck
        Task {
            if await old.composer?.hasDraft() == true { old.active.notice = "書きかけの投稿があります。先に送るか、消してください"; return }
            // 確かめている間に、もう切り替わっていた
            guard old === deck else { return }
            old.close()
            change()
            deck = Deck(settings: settings, mutes: mutes)
        }
    }
}

struct AccountChoices: View {
    let accounts: Accounts
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        ForEach(accounts.settings.accounts) { account in
            Toggle(account.label, isOn: Binding { account.id == accounts.settings.accountID } set: { _ in accounts.open(account.id) })
        }
        Divider()
        Button("アカウントを追加") { accounts.add() }
        Button("アカウントを整理…") { UserDefaults.standard.set("accounts", forKey: "settingsTab"); openSettings() }
    }
}

/// アイコン。まだ受け取っていなければ頭文字
struct AccountFace: View {
    let account: Account

    var body: some View {
        let letter = account.ownName.first { $0 != "_" }.map { String($0).uppercased() }
        Group {
            if let image = account.face.flatMap(NSImage.init(data:)) {
                Image(nsImage: image).resizable().interpolation(.high)
            } else if let letter {
                Text(letter)
            } else {
                Image(systemName: "person.badge.plus")
            }
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .frame(width: 30, height: 30)
        .background(.tint.opacity(0.18), in: .circle)
        .clipShape(.circle)
        .foregroundStyle(.tint)
    }
}

/// 左端の列の一番下から出す板。メニューや吹き出しだと窓の外へはみ出す
struct AccountPanel: View {
    let accounts: Accounts, close: () -> Void
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(accounts.settings.accounts) { account in
                let on = account.id == accounts.settings.accountID
                row { accounts.open(account.id) } label: {
                    AccountFace(account: account)
                    Text(account.label).lineLimit(1)
                    Spacer()
                    if on { Image(systemName: "checkmark").foregroundStyle(.tint) }
                }
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Divider().padding(.vertical, 4)
            row { accounts.add() } label: { Image(systemName: "plus").frame(width: 28); Text("アカウントを追加") }
            row {
                UserDefaults.standard.set("accounts", forKey: "settingsTab")
                openSettings()
            } label: { Image(systemName: "gearshape").frame(width: 28); Text("アカウントを整理…") }
        }
        .buttonStyle(.plain)
        .padding(10)
        .frame(width: 240)
        .background { Button("閉じる", action: close).keyboardShortcut(.cancelAction).opacity(0) }
    }

    private func row(_ action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button { close(); action() } label: {
            HStack(spacing: 8, content: label).frame(minHeight: 32).padding(.horizontal, 4).contentShape(.rect)
        }
    }
}
