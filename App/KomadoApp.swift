// 窓とメニュー（仕様 6.1・6.6）
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationDidFinishLaunching(_ notification: Notification) { NoticeCenter.shared.start() }
    /// 見に来たので、たまった通知を片づける
    func applicationDidBecomeActive(_ notification: Notification) { NoticeCenter.shared.clear() }
}

@main
struct KomadoApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var accounts = Accounts()
    private var browser: Browser { accounts.browser }

    var body: some Scene {
        Window("Seseragi", id: "main") { RootView(accounts: accounts) }
            .defaultSize(width: 460, height: 900)
            .windowToolbarStyle(.unifiedCompact)
            .commands { commands }
        SwiftUI.Settings { SettingsView(accounts: accounts) }
    }

    @CommandsBuilder private var commands: some Commands {
        CommandGroup(replacing: .appInfo) { AboutButton() }
        CommandGroup(replacing: .newItem) {
            Button("新しい投稿") { browser.compose() }.keyboardShortcut("n").disabled(!browser.isReady)
        }
        CommandGroup(before: .toolbar) {
            Button("読み直す") { browser.reload() }.keyboardShortcut("r")
            Divider()
            Button("文字を大きく") { browser.settings.zoom(by: 0.1) }.keyboardShortcut("+")
            Button("文字を小さく") { browser.settings.zoom(by: -0.1) }.keyboardShortcut("-")
            Button("元の大きさ") { browser.settings.pageZoom = 1 }.keyboardShortcut("0")
            Divider()
            Toggle("素の表示", isOn: Binding { browser.settings.plainMode } set: { _ in accounts.deck.togglePlain() })
                .keyboardShortcut("p", modifiers: [.command, .shift])
            Divider()
        }
        CommandMenu("アカウント") { AccountChoices(accounts: accounts) }
        CommandMenu("列") {
            Menu("列を追加") { ColumnChoices(deck: accounts.deck) }
            Divider()
            Button("左へ動かす") { accounts.deck.move(browser, by: -1) }.disabled(!accounts.deck.canMove(browser, by: -1))
            Button("右へ動かす") { accounts.deck.move(browser, by: 1) }.disabled(!accounts.deck.canMove(browser, by: 1))
            Button("この列を閉じる") { accounts.deck.remove(browser) }.disabled(accounts.deck.isPinned(browser))
        }
        CommandMenu("移動") {
            ForEach(Array(SidebarItem.all.enumerated()), id: \.offset) { i, item in
                Button(item.title) { accounts.deck.go(item.target) }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                    .disabled(!item.isReady(browser))
            }
            Divider()
            Button("戻る") { browser.webView.goBack() }.keyboardShortcut("[").disabled(!browser.canGoBack)
            Button("進む") { browser.webView.goForward() }.keyboardShortcut("]")
        }
    }
}

private struct AboutButton: View {
    @AppStorage("settingsTab") private var tab = ""
    @Environment(\.openSettings) private var openSettings
    var body: some View { Button("Seseragi について") { tab = "about"; openSettings() } }
}

/// 窓は渡された中身を握り続ける。ページを直接渡すと、切り替えても前のページが残る
private struct RootView: View {
    let accounts: Accounts
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        MainView(deck: accounts.deck, accounts: accounts).id(ObjectIdentifier(accounts.deck))
            .onAppear { NoticeCenter.shared.open = { openWindow(id: "main"); NSApp.activate(); accounts.deck.go($0) } }
    }
}
