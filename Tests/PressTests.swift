// トラックパッドの押し込みが、本物の部品を通ってページに届くか（仕様 6.11）
import AppKit
import Testing
import WebKit
@testable import Komado

/// 合成できない「押し込み」の信号の代わり。WebKit 自身のテストと同じやり方
private nonisolated final class Pressure: NSEvent {
    nonisolated(unsafe) var at = NSPoint.zero, level = 1, owner = 0
    override var type: NSEvent.EventType { .pressure }
    override var locationInWindow: NSPoint { at }
    override var stage: Int { level }
    override var pressure: Float { level == 2 ? 0.6 : 0.4 }
    override var stageTransition: CGFloat { 0 }
    override var phase: NSEvent.Phase { .changed }
    override var associatedEventsMask: NSEvent.EventTypeMask { .pressure }
    override var windowNumber: Int { owner }
    override var timestamp: TimeInterval { ProcessInfo.processInfo.systemUptime }
    override var modifierFlags: NSEvent.ModifierFlags { [] }
    override var clickCount: Int { 1 }
    override var eventNumber: Int { 1 }
    override var cgEvent: CGEvent? { CGEvent(source: nil) }
}

@Suite(.serialized)
struct PressTests {
    @Test func aRealDeepPressReachesThePage() async throws {
        let b = SampleBrowser()
        try await b.open("https://x.com/home", New.page([New.tweet(0)]))
        try await Task.sleep(for: .milliseconds(400))
        let r = try #require(try await b.js("const r = document.querySelector('[data-app-face2] img').getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2]") as? [Double])
        // 長押し（0.5 秒）の時計を止める。届いたら、押し込みのほうで届いたと分かる
        try await b.js("const real = setTimeout; window.setTimeout = (work, wait) => wait === 500 ? 0 : real(work, wait)")
        let window = try #require(b.web.window), point = NSPoint(x: r[0], y: b.web.frame.height - r[1])
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 0.4))
        b.web.mouseDown(with: down)
        for level in [1, 2] {
            let press = Pressure()
            (press.at, press.level, press.owner) = (point, level, window.windowNumber)
            b.web.pressureChange(with: press)
        }
        let arrived = { b.messages.contains { if case .peek(name: "sample_user_1", _) = $0 { true } else { false } } }
        for _ in 0..<100 where !arrived() { try await Task.sleep(for: .milliseconds(100)) }
        #expect(arrived())
    }

    /// リポストのボタンを押し込むと引用（仕様 6.5）
    @Test func aRealDeepPressOnRepostQuotes() async throws {
        let b = SampleBrowser()
        try await b.open("https://x.com/home", New.page([New.tweet(0)]))
        try await Task.sleep(for: .milliseconds(400))
        // ボタンは選んだ投稿にだけ出るが、試験の窓は前に出ていないので選んだことにならない。作り物のアイコンの入れ物は行の幅いっぱいにあり、ボタンにかぶるので下げる
        try await b.js("const s = (q, k, v) => document.querySelectorAll(q).forEach(e => e.style.setProperty(k, v, 'important')); s('[data-app-actions]', 'opacity', '1'); s('[data-app-actions]', 'pointer-events', 'auto'); s('[data-engagement-action] *', 'pointer-events', 'auto'); s('[data-anchor-to-hovered-child]', 'z-index', 'auto')")
        let r = try #require(try await b.js("const r = document.querySelector('[data-engagement-action=retweet] button').getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2]") as? [Double])
        #expect(try await b.js("return !!document.elementFromPoint(x, y)?.closest('[data-engagement-action=retweet]')", ["x": r[0], "y": r[1]]) as? Bool == true)
        try await b.js("const real = setTimeout; window.setTimeout = (work, wait) => wait === 500 ? 0 : real(work, wait)")
        let window = try #require(b.web.window), point = NSPoint(x: r[0], y: b.web.frame.height - r[1])
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 0.4))
        b.web.mouseDown(with: down)
        for level in [1, 2] {
            let press = Pressure()
            (press.at, press.level, press.owner) = (point, level, window.windowNumber)
            b.web.pressureChange(with: press)
        }
        let arrived = { b.messages.contains(.quote("1000000000000000001")) }
        for _ in 0..<100 where !arrived() { try await Task.sleep(for: .milliseconds(100)) }
        #expect(arrived())
    }
}
