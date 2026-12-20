// 背景（仕様 6.14）。どの色でも、どの写真でも、文字が読めること
import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Komado

struct BackdropTests {
    @Test func everyTintIsReadable() {
        // 基準の式そのものを、分かっている値で確かめる
        #expect(abs(RGB.white.contrast(.black) - 21) < 0.001 && abs(RGB(lightness: 1, chroma: 0, hue: 0).luminance - 1) < 0.001)
        for item in Backdrop.allCases {
            for dark in [false, true] {
                for step in 1...20 {
                    guard let paper = item.tint(Double(step) / 20, dark: dark) else { #expect(item == .standard || item == .photo); continue }
                    #expect(paper.isReadable(dark: dark), "\(item) \(dark) \(step)")
                    #expect(item.card(Double(step) / 20, dark: dark)?.isReadable(dark: dark) == true, "紙 \(item) \(dark) \(step)")
                }
            }
        }
    }

    /// 1 色だけの写真を、色の立方体のすみずみまで試す。見つけた濃さから上は、いつも読める
    @Test func veilKeepsAnyPhotoReadable() {
        for dark in [false, true] {
            let paper = dark ? RGB.ink : .white
            for r in 0...4 { for g in 0...4 { for b in 0...4 {
                let cell = RGB(red: Double(r) / 4, green: Double(g) / 4, blue: Double(b) / 4), least = Photo.veil(over: [cell], dark: dark)
                for amount in stride(from: least, through: 1, by: 0.05) { #expect(cell.under(paper, amount).isReadable(dark: dark)) }
            } } }
            // 暗い所と明るい所が混ざれば、厳しいほうに合わせる
            #expect(Photo.veil(over: [.black, .white], dark: dark) == max(Photo.veil(over: [.black], dark: dark), Photo.veil(over: [.white], dark: dark)))
        }
        #expect(Photo.veil(over: [.white], dark: false) == 0.3 && Photo.veil(over: [.black], dark: false) > 0.5)
    }

    @MainActor @Test func photoIsCopiedSmallAndWithoutItsPlace() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = folder.appending(path: "a.jpg"), copy = folder.appending(path: "in/b.jpg")
        let context = CGContext(data: nil, width: 4000, height: 1000, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let file = CGImageDestinationCreateWithURL(original as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(file, context.makeImage()!, [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 35.0, kCGImagePropertyGPSLatitudeRef: "N"]] as CFDictionary)
        #expect(CGImageDestinationFinalize(file))
        func info(_ url: URL) -> [CFString: Any] { CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithURL(url as CFURL, nil)!, 0, nil) as! [CFString: Any] }
        #expect(info(original)[kCGImagePropertyGPSDictionary] != nil)

        let store = UserDefaults(suiteName: UUID().uuidString)!, settings = Settings(store: store)
        #expect(settings.backdrop == .standard && settings.photo == nil)
        #expect(await settings.setPhoto(from: original, to: copy))
        #expect(settings.backdrop == .photo && settings.photo != nil && info(copy)[kCGImagePropertyGPSDictionary] == nil && info(copy)[kCGImagePropertyPixelWidth] as? Int == 3200)
        // 写真でないものは断り、前の背景のまま
        let broken = folder.appending(path: "c.jpg")
        try Data("not a photo".utf8).write(to: broken)
        #expect(!(await settings.setPhoto(from: broken, to: copy)) && settings.photo != nil)
        settings.backdrop = .water
        store.set(7, forKey: "backdropDepth")
        let again = Settings(store: store)
        #expect(again.backdrop == .water && again.backdropDepth == 0.6 && again.photo == nil)
        // 色を選んで終えても、前の写真に戻せる
        again.loadPhoto(from: copy)
        #expect(again.photo != nil)
    }
}
