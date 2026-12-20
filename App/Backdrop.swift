// 背景（仕様 6.14）。色も写真も、文字が読める範囲に計算で収める
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

enum Backdrop: String, CaseIterable {
    case standard, water, leaf, sand, sakura, wisteria, photo

    var title: String {
        switch self {
        case .standard: "標準"
        case .water: "水"
        case .leaf: "若葉"
        case .sand: "砂"
        case .sakura: "桜"
        case .wisteria: "藤"
        case .photo: "写真"
        }
    }

    /// OKLCH の色相
    private var hue: Double? {
        switch self {
        case .standard, .photo: nil
        case .water: 225
        case .leaf: 145
        case .sand: 80
        case .sakura: 5
        case .wisteria: 300
        }
    }

    /// 地の色。明るさはほとんど動かさず、色だけを足す。色を付けないなら nil
    func tint(_ depth: Double, dark: Bool) -> RGB? {
        hue.map { RGB(lightness: dark ? 0.235 : 1 - 0.06 * depth, chroma: (dark ? 0.045 : 0.055) * depth, hue: $0) }
    }

    /// 地の上に重なる紙（書き込み欄）の色。地より少し明るい。style.css の --app-card と同じ割合
    func card(_ depth: Double, dark: Bool) -> RGB? { tint(depth, dark: dark)?.under(.white, dark ? 0.08 : 0.55) }
}

struct RGB: Equatable {
    var red, green, blue: Double
    static let white = RGB(red: 1, green: 1, blue: 1), black = RGB(red: 0, green: 0, blue: 0), ink = RGB(red: 0.118, green: 0.118, blue: 0.118)

    init(red: Double, green: Double, blue: Double) { (self.red, self.green, self.blue) = (red, green, blue) }

    /// OKLCH から。sRGB で出せない分は切り詰める
    init(lightness: Double, chroma: Double, hue: Double) {
        let a = chroma * cos(hue * .pi / 180), b = chroma * sin(hue * .pi / 180)
        let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3), m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3), s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
        func encode(_ x: Double) -> Double { min(max(x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055, 0), 1) }
        red = encode(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s)
        green = encode(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s)
        blue = encode(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
    }

    /// WCAG の明るさ
    var luminance: Double {
        func decode(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * decode(red) + 0.7152 * decode(green) + 0.0722 * decode(blue)
    }
    var css: String { String(format: "rgb(%.1f %.1f %.1f)", red * 255, green * 255, blue * 255) }
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

    /// other を amount だけ重ねる
    func under(_ other: RGB, _ amount: Double) -> RGB {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * amount }
        return RGB(red: mix(red, other.red), green: mix(green, other.green), blue: mix(blue, other.blue))
    }

    func contrast(_ other: RGB) -> Double { (max(luminance, other.luminance) + 0.05) / (min(luminance, other.luminance) + 0.05) }

    /// この地の上で、本文が 4.5 以上、添え書き（本文の色を 55% 重ねたもの。style.css の --app-sub）が 3 以上か
    func isReadable(dark: Bool) -> Bool {
        let text = dark ? RGB.white : .black
        return contrast(text) >= 4.5 && contrast(under(text, 0.55)) >= 3
    }
}

/// 背景の写真。読めるだけの覆いの濃さも、一緒に持つ
struct Photo {
    let image: NSImage
    private let light, dark: Double
    static let url = URL.applicationSupportDirectory.appending(path: "backdrop.jpg")

    nonisolated enum Failure: Error { case unreadable }

    init?(url: URL = Self.url) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        self.image = NSImage(cgImage: image, size: .zero)
        let cells = Self.cells(image)
        (light, dark) = (Self.veil(over: cells, dark: false), Self.veil(over: cells, dark: true))
    }

    /// 写真の上に重ねる、地の色の濃さ。depth が 1 でも、読める所で止まる
    func veil(_ depth: Double, dark: Bool) -> Double { 1 - depth * (1 - (dark ? self.dark : light)) }

    /// どの場所でも文字が読める、いちばん薄い覆い。濃くするほど地の色に近づくので、初めに読めた濃さより上は、全部読める
    static func veil(over cells: [RGB], dark: Bool) -> Double {
        let paper = dark ? RGB.ink : .white
        return stride(from: 0.3, to: 1, by: 0.01).first { amount in cells.allSatisfy { $0.under(paper, amount).isReadable(dark: dark) } } ?? 1
    }

    /// 写真を 48×48 に縮めた色
    private static func cells(_ image: CGImage) -> [RGB] {
        let side = 48
        var bytes = [UInt8](repeating: 255, count: side * side * 4)
        guard let context = CGContext(data: &bytes, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return [.black, .white] }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return stride(from: 0, to: bytes.count, by: 4).map { RGB(red: Double(bytes[$0]) / 255, green: Double(bytes[$0 + 1]) / 255, blue: Double(bytes[$0 + 2]) / 255) }
    }

    /// 選んだ写真を、窓に足りる大きさに縮めて写す。場所や機種の記録は写さない
    nonisolated static func save(_ original: URL, to url: URL) throws {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 3200] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(original as CFURL, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { throw Failure.unreadable }
        let data = NSMutableData()
        guard let file = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { throw Failure.unreadable }
        CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(file) else { throw Failure.unreadable }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}

/// 背景の面。透けない。写真は窓に合わせて置くので、どこに敷いても続きに見える
struct Paper: View {
    /// 文字の乗らない所（左のドックの後ろ）では、写真をそのまま見せる
    var isBare = false
    @Environment(Settings.self) private var settings: Settings?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.room) private var room

    var body: some View {
        let dark = scheme == .dark
        if let settings, let photo = settings.photo, settings.backdrop == .photo {
            GeometryReader { space in
                // 窓の中身（ウィンドウバーの後ろも含む）に合わせる
                let frame = space.frame(in: .global)
                Image(nsImage: photo.image).resizable().scaledToFill()
                    .frame(width: room.width, height: room.height).clipped()
                    .offset(x: -frame.minX, y: -frame.minY)
                    .frame(width: space.size.width, height: space.size.height, alignment: .topLeading)
                    .clipped()
                    .overlay(Color(nsColor: .textBackgroundColor).opacity(isBare ? 0 : photo.veil(settings.backdropDepth, dark: dark)))
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else {
            settings?.backdrop.tint(settings?.backdropDepth ?? 0, dark: dark)?.color ?? Color(nsColor: .textBackgroundColor)
        }
    }
}

extension EnvironmentValues {
    /// 窓の中身の大きさ。ウィンドウバーの後ろも含む
    @Entry var room = CGSize.zero
}

/// 設定の「背景」
struct BackdropRow: View {
    @Bindable var settings: Settings
    @State private var picks = false
    @State private var failed = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        LabeledContent("背景") {
            HStack(spacing: 8) {
                ForEach(Backdrop.allCases, id: \.self) { item in
                    let isOn = settings.backdrop == item
                    Button { if item == .photo, settings.photo == nil { picks = true } else { settings.backdrop = item } } label: {
                        face(item)
                            .frame(width: 24, height: 24).clipShape(.circle)
                            .overlay { Circle().strokeBorder(.primary.opacity(0.15)) }
                            .padding(3)
                            .overlay { Circle().strokeBorder(isOn ? Color.accentColor : .clear, lineWidth: 2) }
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain).help(item.title).accessibilityLabel(item.title).accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
        .onAppear { settings.loadPhoto() }
        .fileImporter(isPresented: $picks, allowedContentTypes: [.image]) { result in
            guard let url = try? result.get() else { return }
            Task { failed = !(await settings.setPhoto(from: url)) }
        }
        if settings.backdrop != .standard {
            LabeledContent(settings.backdrop == .photo ? "写真の見え方" : "色の濃さ") {
                Slider(value: $settings.backdropDepth, in: 0.1...1).accessibilityLabel("背景の濃さ")
                if settings.backdrop == .photo { Button("写真を選ぶ…") { picks = true } }
            }
        }
        if failed { Text("この写真は開けませんでした").font(.callout).foregroundStyle(.secondary) }
    }

    @ViewBuilder private func face(_ item: Backdrop) -> some View {
        if item != .photo { item.tint(1, dark: scheme == .dark)?.color ?? Color(nsColor: .textBackgroundColor) }
        else if let photo = settings.photo { Image(nsImage: photo.image).resizable().scaledToFill() }
        else { Image(systemName: "photo").font(.system(size: 11)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity).background(.quaternary) }
    }
}
