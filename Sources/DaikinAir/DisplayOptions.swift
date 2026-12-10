import AppKit
import Combine
import SwiftUI

enum MenuReading: String, CaseIterable, Identifiable {
    case co2, tvoc, particulate, climate

    var id: Self { self }
    var title: String {
        switch self {
        case .co2: return "CO₂"
        case .tvoc: return "TVOC"
        case .particulate: return "PM2.5 / PM10"
        case .climate: return L10n.t("温度 / 湿度", "Temp / Humidity")
        }
    }

    var metrics: [Int] {
        switch self {
        case .co2: return [0]
        case .tvoc: return [5]
        case .particulate: return [1, 2]
        case .climate: return [3, 4]
        }
    }

    func lines(_ display: DeviceDisplay) -> [String] {
        metrics.map { index in
            let number = display.readings[index].number
            let value: String
            if let number {
                switch index {
                case 3: value = String(format: "%.1f°", number)
                case 4: value = String(format: "%.0f%%", number)
                default: value = String(format: "%.0f", number)
                }
            } else {
                value = "—"
            }
            return titles[index] + " " + value
        }
    }
}

private struct SkylightMenuBarGlyph: View {
    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let insetRect = rect.insetBy(dx: 1.0, dy: 1.0)
            let framePath = Path(roundedRect: insetRect, cornerRadius: 3.6, style: .continuous)
            context.stroke(framePath, with: .foreground, style: StrokeStyle(lineWidth: 1.25))

            // Iconic Skylight arched top light beam inside the rounded squircle
            let cx = rect.midX
            let topY = insetRect.minY + 0.5
            var dome = Path()
            dome.move(to: CGPoint(x: cx - 4.4, y: topY))
            dome.addQuadCurve(
                to: CGPoint(x: cx + 4.4, y: topY),
                control: CGPoint(x: cx, y: topY + 6.6)
            )
            dome.closeSubpath()
            context.fill(dome, with: .foreground)

            var halo = Path()
            halo.move(to: CGPoint(x: insetRect.minX + 2.2, y: insetRect.maxY - 3.6))
            halo.addQuadCurve(
                to: CGPoint(x: insetRect.maxX - 2.2, y: insetRect.maxY - 3.6),
                control: CGPoint(x: cx, y: insetRect.maxY - 6.8)
            )
            context.stroke(halo, with: .foreground, style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        }
        .frame(width: 15, height: 15)
    }
}

struct MenuReadingLabel: View {
    var choice: MenuReading
    var display: DeviceDisplay
    var showIcon: Bool = false

    var body: some View {
        let lines = choice.lines(display)
        HStack(spacing: 4) {
            if showIcon {
                SkylightMenuBarGlyph()
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(lines.indices, id: \.self) { index in
                    Text(lines[index])
                        .font(.system(size: lines.count == 1 ? 12 : 9, weight: .medium, design: .monospaced))
                        .lineLimit(1)
                }
            }
        }
        .opacity(display.stale ? 0.62 : 1)
        .accessibilityLabel(lines.joined(separator: "，") + (display.stale ? "，离线" : ""))
    }
}

enum NotchStyle: String, CaseIterable, Identifiable {
    case black, gradient, liquid

    var id: Self { self }
    var title: String {
        switch self {
        case .black: return L10n.t("风格 1 · 纯黑", "Style 1 · Pure Black")
        case .gradient: return L10n.t("风格 2 · 渐变", "Style 2 · Gradient")
        case .liquid: return L10n.t("风格 3 · 液态玻璃", "Style 3 · Liquid Glass")
        }
    }
}

struct NotchGeometry {
    static let shoulder: CGFloat = 11
    static let liquidCorner: CGFloat = 28

    let cutout: CGRect
    let surface: CGRect
    let window: CGRect
    let entry: CGRect
    let stay: CGRect
    let style: NotchStyle

    init(screen: CGRect, cutout: ClosedRange<CGFloat>, height: CGFloat, style: NotchStyle = .gradient) {
        self.style = style
        self.cutout = CGRect(x: cutout.lowerBound, y: screen.maxY - height,
                             width: cutout.upperBound - cutout.lowerBound, height: height)
        let extraRim: CGFloat = style == .liquid ? 8 : 0
        let width = max(312, self.cutout.width + 24) + 2 * extraRim
        let extensionHeight: CGFloat = 108 + extraRim
        surface = CGRect(x: self.cutout.midX - width / 2, y: self.cutout.minY - extensionHeight,
                         width: width, height: height + extensionHeight)
        window = CGRect(x: surface.minX - 44, y: surface.minY - 52,
                        width: surface.width + 88, height: surface.height + 52)
        entry = self.cutout.insetBy(dx: -7, dy: -6)
        stay = surface.insetBy(dx: -6, dy: -8)
    }
}

private enum NotchInkHalo {
    static let scale: CGFloat = 2

    @MainActor private static var cachedKey: HaloKey?
    @MainActor private static var cachedImage: CGImage?

    private struct HaloKey: Equatable {
        let width: Int
        let height: Int
        let cutoutW: Int
        let cutoutH: Int
        let quantizedAmount: Int
    }

    @MainActor
    static func cached(size: CGSize, cutout: CGSize, amount: Double) -> CGImage? {
        let clamped = min(1.0, max(0.0, amount))
        guard clamped > 0.002 else { return nil }
        let quantized = Int((clamped * 200).rounded())
        let key = HaloKey(
            width: Int((size.width * scale).rounded(.up)),
            height: Int((size.height * scale).rounded(.up)),
            cutoutW: Int((cutout.width * 10).rounded()),
            cutoutH: Int((cutout.height * 10).rounded()),
            quantizedAmount: quantized
        )
        if key == cachedKey { return cachedImage }
        let built = image(size: size, cutout: cutout, amount: Double(quantized) / 200.0)
        cachedKey = key
        cachedImage = built
        return built
    }

    static func image(size: CGSize, cutout: CGSize, amount: Double) -> CGImage? {
        let clamped = min(1.0, max(0.0, amount))
        guard clamped > 0.002 else { return nil }
        let pixelWidth = Int((size.width * scale).rounded(.up))
        let pixelHeight = Int((size.height * scale).rounded(.up))
        guard pixelWidth > 0, pixelHeight > 0 else { return nil }

        let corner: CGFloat = 10
        let flatHalfWidth = max(0, cutout.width / 2 - corner)
        let baseFeather = max(1, (size.height - cutout.height) * 0.86)
        // Proportional scaling: 50% (0.5) = 1.0x original range; 0%..100% scales X & Y spread in lockstep.
        let proportional = CGFloat(clamped * 2.0)
        let feather = max(0.5, baseFeather * proportional)
        let innerSpan = feather * 0.74
        let outerSpan = feather * 1.20

        let fadeT = CGFloat(min(1.0, clamped / 0.12))
        let masterOpacity = fadeT * fadeT * (3.0 - 2.0 * fadeT)

        // 16-bit RGBA64 (65,536 gray levels per channel) + C2-continuous dual-quintic curve for rich, band-free black-to-gray gradations.
        var pixels = [UInt16](repeating: 0, count: pixelWidth * pixelHeight * 4)
        for row in 0..<pixelHeight {
            let y = (CGFloat(row) + 0.5) / scale
            let down = max(0, y - cutout.height + corner)
            for col in 0..<pixelWidth {
                let x = (CGFloat(col) + 0.5) / scale - size.width / 2
                let out = max(0, abs(x) - flatHalfWidth)
                let rawDist = max(0, hypot(out * 1.16, down) - corner)

                let p1 = min(1.0, rawDist / innerSpan)
                let s1 = 1.0 - p1 * p1 * p1 * (p1 * (6.0 * p1 - 15.0) + 10.0)

                let p2 = min(1.0, rawDist / outerSpan)
                let s2 = 1.0 - p2 * p2 * p2 * (p2 * (6.0 * p2 - 15.0) + 10.0)

                let opacity = masterOpacity * (0.56 * s1 + 0.44 * s2)
                let dither = (CGFloat(((row * 73 + col * 37) & 15)) / 15.0 - 0.5) / 65535.0
                let finalAlpha = min(1.0, max(0.0, opacity + dither))
                pixels[(row * pixelWidth + col) * 4 + 3] = UInt16((finalAlpha * 65535.0).rounded())
            }
        }
        let data = pixels.withUnsafeBufferPointer { Data(buffer: $0) }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        let bitmapInfo = CGBitmapInfo(
            rawValue: CGBitmapInfo.byteOrder16Little.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        )
        return CGImage(width: pixelWidth, height: pixelHeight, bitsPerComponent: 16, bitsPerPixel: 64,
                       bytesPerRow: pixelWidth * 8, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: bitmapInfo, provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }
}

struct NotchHover {
    private static let dwell = 0.13
    private static let leaveDelay = 0.34
    private(set) var expanded = false
    private var transitionAt: TimeInterval?

    mutating func setExpanded(_ value: Bool) {
        expanded = value
        transitionAt = nil
    }

    mutating func update(at time: TimeInterval, point: CGPoint, geometry: NotchGeometry) -> Bool? {
        let inside = (expanded ? geometry.stay : geometry.entry).contains(point)
        guard inside != expanded else {
            transitionAt = nil
            return nil
        }
        guard let start = transitionAt else {
            transitionAt = time
            return nil
        }
        guard time - start >= (expanded ? Self.leaveDelay : Self.dwell) else { return nil }
        expanded = inside
        transitionAt = nil
        return expanded
    }
}

private final class NotchPanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

@MainActor
private final class NotchPresentation: ObservableObject {
    @Published var expanded = false
    @Published var showReadings = false
    @Published var windowNumber: Int?
}

@MainActor
final class NotchDisplay: ObservableObject {
    private weak var meter: Meter?
    private var panel: NotchPanel?
    private var config: AnyCancellable?
    private var editingSub: AnyCancellable?
    private var screens: AnyCancellable?
    private var timer: Timer?
    private var revealTask: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?
    private var geometry: NotchGeometry?
    private var refractionRegion: NotchRefractionRegion?
    private var hover = NotchHover()
    private let presentation = NotchPresentation()

    func connect(_ meter: Meter) {
        self.meter = meter
        config = meter.$notchEnabled.removeDuplicates().combineLatest(meter.$notchStyle.removeDuplicates())
            .sink { [weak self] enabled, style in
                self?.configure(enabled: enabled, style: style)
            }
        editingSub = meter.$editing.removeDuplicates()
            .combineLatest(meter.$settingsCategory.removeDuplicates())
            .sink { [weak self] _, _ in
                Task { @MainActor in self?.syncEditingPreview() }
            }
        screens = NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self, weak meter] _ in
                guard let meter else { return }
                self?.configure(enabled: meter.notchEnabled, style: meter.notchStyle)
            }
    }

    static var screen: NSScreen? {
        NSScreen.screens.first {
            $0.safeAreaInsets.top > 0 && $0.auxiliaryTopLeftArea != nil && $0.auxiliaryTopRightArea != nil
        }
    }

    private var isSettingsPreviewActive: Bool {
        guard let meter, meter.editing else { return false }
        let hasVisibleWindow = NSApp.windows.contains { window in
            window !== panel && window.isVisible && window.canBecomeKey && window.level != .statusBar
        }
        if !hasVisibleWindow {
            meter.editing = false
            return false
        }
        return meter.settingsCategory == .appearance
    }

    private func syncEditingPreview() {
        guard let geometry else { return }
        if isSettingsPreviewActive {
            if !hover.expanded || panel?.isVisible != true {
                hover.setExpanded(true)
                open(in: geometry)
            }
        } else if hover.expanded && !geometry.stay.contains(NSEvent.mouseLocation) {
            hover.setExpanded(false)
            close()
        } else {
            trackPointer()
        }
    }

    private func configure(enabled: Bool, style: NotchStyle) {
        timer?.invalidate()
        timer = nil
        revealTask?.cancel()
        revealTask = nil
        hideTask?.cancel()
        hideTask = nil
        panel?.orderOut(nil)
        panel = nil
        hover = NotchHover()
        presentation.expanded = false
        presentation.showReadings = false
        presentation.windowNumber = nil
        geometry = nil
        refractionRegion = nil
        guard enabled, let screen = Self.screen,
              let left = screen.auxiliaryTopLeftArea?.maxX,
              let right = screen.auxiliaryTopRightArea?.minX, right > left else { return }
        let geometry = NotchGeometry(screen: screen.frame, cutout: left...right, height: screen.safeAreaInsets.top,
                                     style: style)
        self.geometry = geometry
        if style == .liquid { refractionRegion = NotchRefractionRegion(screen: screen, surface: geometry.surface) }
        let timer = Timer(timeInterval: 1.0 / 24, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.trackPointer()
            }
        }
        timer.tolerance = 0.012
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        if isSettingsPreviewActive {
            hover.setExpanded(true)
            open(in: geometry, immediate: true)
        }
    }

    private func trackPointer() {
        guard let geometry else { return }
        if isSettingsPreviewActive {
            if !hover.expanded || panel?.isVisible != true {
                hover.setExpanded(true)
                open(in: geometry)
            }
            return
        }
        guard let opening = hover.update(at: ProcessInfo.processInfo.systemUptime,
                                         point: NSEvent.mouseLocation, geometry: geometry) else { return }
        if opening { open(in: geometry) } else { close() }
    }

    private func open(in geometry: NotchGeometry, immediate: Bool = false) {
        hideTask?.cancel()
        hideTask = nil
        guard let meter else { return }
        let wasVisible = panel?.isVisible == true
        if panel == nil {
            let panel = NotchPanel(contentRect: geometry.window, styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = false
            panel.hidesOnDeactivate = false
            panel.ignoresMouseEvents = true
            panel.contentView = NSHostingView(rootView: NotchContent(
                meter: meter, presentation: presentation, geometry: geometry,
                refractionRegion: refractionRegion
            ))
            panel.setFrame(geometry.window, display: false)
            self.panel = panel
        }
        panel?.orderFrontRegardless()
        if let num = panel?.windowNumber, num > 0 {
            presentation.windowNumber = num
        }
        panel?.contentView?.layoutSubtreeIfNeeded()
        let reduceMotion = immediate || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !wasVisible && !reduceMotion {
            // Let the first collapsed frame reach the window before starting the morph.
            revealTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(18))
                guard !Task.isCancelled else { return }
                self?.reveal(reduceMotion: false)
            }
        } else {
            reveal(reduceMotion: reduceMotion)
        }
    }

    private func reveal(reduceMotion: Bool) {
        withAnimation(reduceMotion ? nil : .timingCurve(0.20, 0.78, 0.28, 1, duration: 0.30)) {
            presentation.expanded = true
        }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.17).delay(0.075)) {
            presentation.showReadings = true
        }
    }

    private func close() {
        revealTask?.cancel()
        revealTask = nil
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(reduceMotion ? nil : .easeIn(duration: 0.10)) {
            presentation.showReadings = false
        }
        withAnimation(reduceMotion ? nil : .timingCurve(0.45, 0, 0.72, 0.32, duration: 0.24)) {
            presentation.expanded = false
        }
        if reduceMotion {
            panel?.orderOut(nil)
        } else {
            hideTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(260))
                guard !Task.isCancelled else { return }
                self?.panel?.orderOut(nil)
            }
        }
    }
}

private struct NotchSilhouette: Shape {
    var shoulder: CGFloat
    var radius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(shoulder, radius) }
        set { shoulder = newValue.first; radius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let shoulder = min(shoulder, rect.width / 6, rect.height / 3)
        let radius = min(radius, rect.height / 2, rect.width / 2 - shoulder)
        let left = rect.minX + shoulder
        let right = rect.maxX - shoulder
        let tangent = radius * 0.5522847498
        let shoulderTangent = shoulder * 0.5522847498
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addCurve(to: CGPoint(x: right, y: rect.minY + shoulder),
                      control1: CGPoint(x: rect.maxX - shoulderTangent, y: rect.minY),
                      control2: CGPoint(x: right, y: rect.minY + shoulder - shoulderTangent))
        path.addLine(to: CGPoint(x: right, y: rect.maxY - radius))
        path.addCurve(to: CGPoint(x: right - radius, y: rect.maxY),
                      control1: CGPoint(x: right, y: rect.maxY - radius + tangent),
                      control2: CGPoint(x: right - radius + tangent, y: rect.maxY))
        path.addLine(to: CGPoint(x: left + radius, y: rect.maxY))
        path.addCurve(to: CGPoint(x: left, y: rect.maxY - radius),
                      control1: CGPoint(x: left + radius - tangent, y: rect.maxY),
                      control2: CGPoint(x: left, y: rect.maxY - radius + tangent))
        path.addLine(to: CGPoint(x: left, y: rect.minY + shoulder))
        path.addCurve(to: CGPoint(x: rect.minX, y: rect.minY),
                      control1: CGPoint(x: left, y: rect.minY + shoulder - shoulderTangent),
                      control2: CGPoint(x: rect.minX + shoulderTangent, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

private struct LiquidUniformBlur: NSViewRepresentable {
    let silhouette: NotchSilhouette

    func makeNSView(context: Context) -> UniformSurfaceBlurView {
        let view = UniformSurfaceBlurView()
        view.blendingMode = .behindWindow
        view.material = .fullScreenUI
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        view.silhouette = silhouette
        return view
    }

    func updateNSView(_ view: UniformSurfaceBlurView, context: Context) {
        view.silhouette = silhouette
    }
}

private final class UniformSurfaceBlurView: NSVisualEffectView {
    var silhouette = NotchSilhouette(shoulder: 0, radius: 5) {
        didSet {
            if oldValue.shoulder != silhouette.shoulder || oldValue.radius != silhouette.radius {
                needsLayout = true
            }
        }
    }
    private var maskSize = CGSize.zero
    private var maskShoulder: CGFloat = -1
    private var maskRadius: CGFloat = -1

    override func layout() {
        super.layout()
        let size = bounds.size
        guard size.width > 0, size.height > 0,
              size != maskSize || silhouette.shoulder != maskShoulder || silhouette.radius != maskRadius else { return }
        maskSize = size
        maskShoulder = silhouette.shoulder
        maskRadius = silhouette.radius
        let shape = silhouette
        maskImage = NSImage(size: size, flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setFillColor(NSColor.white.cgColor)
            context.addPath(shape.path(in: rect).cgPath)
            context.fillPath()
            return true
        }
    }
}

private struct NotchLiquidSurface: View {
    let silhouette: NotchSilhouette
    let geometry: NotchGeometry
    let refractedPicture: CGImage?
    let refractionScale: CGFloat
    let darkening: Double
    let blur: Double
    let haloAmount: Double
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        GeometryReader { viewport in
            ZStack(alignment: .top) {
                if reduceTransparency {
                    Color(red: 0.12, green: 0.15, blue: 0.18)
                } else if let picture = refractedPicture {
                    Image(decorative: picture, scale: refractionScale)
                        .resizable()
                        .frame(width: geometry.surface.width, height: geometry.surface.height)
                        .frame(width: viewport.size.width, height: viewport.size.height, alignment: .top)
                } else {
                    // Uniform fallback (no artificial white border or bottom brightening) when Screen Recording is not yet authorized.
                    if blur > 0.005 {
                        LiquidUniformBlur(silhouette: silhouette)
                            .opacity(min(1.0, pow(blur, 0.75)))
                    }
                    Color.black.opacity(min(1.0, max(0.0, darkening)))
                }
                if !reduceTransparency,
                   let halo = NotchInkHalo.cached(size: geometry.surface.size, cutout: geometry.cutout.size,
                                                  amount: haloAmount) {
                    Image(decorative: halo, scale: NotchInkHalo.scale)
                        .resizable()
                        .frame(width: geometry.surface.width, height: geometry.surface.height)
                        .frame(width: viewport.size.width, height: viewport.size.height, alignment: .top)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct NotchBackdrop: View {
    let style: NotchStyle
    let silhouette: NotchSilhouette
    let geometry: NotchGeometry
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Group {
            if style == .black {
                Color.black
            } else {
                GeometryReader { viewport in
                    let seam = min(1, geometry.cutout.height / max(1, viewport.size.height))
                    let transition = 1 - seam
                    ZStack {
                        if reduceTransparency {
                            Color(red: 0.12, green: 0.15, blue: 0.18)
                        } else {
                            NotchBlur(silhouette: silhouette)
                            RadialGradient(
                                colors: [Color(red: 0.48, green: 0.73, blue: 0.94).opacity(0.21), .clear],
                                center: UnitPoint(x: 0.63, y: 0.80), startRadius: 4, endRadius: 110
                            )
                        }
                        LinearGradient(stops: tintStops(seam: seam, transition: transition),
                                       startPoint: .top, endPoint: .bottom)
                        silhouette.stroke(
                            LinearGradient(stops: [
                                .init(color: .clear, location: seam),
                                .init(color: .white.opacity(0.10), location: seam + transition * 0.65),
                                .init(color: .white.opacity(0.27), location: 1)
                            ], startPoint: .top, endPoint: .bottom),
                            lineWidth: 1
                        )
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func tintStops(seam: CGFloat, transition: CGFloat) -> [Gradient.Stop] {
        return [
            .init(color: .black, location: 0),
            .init(color: .black, location: seam),
            .init(color: .black.opacity(0.73), location: seam + transition * 0.23),
            .init(color: Color(red: 0.035, green: 0.055, blue: 0.077).opacity(0.46),
                  location: seam + transition * 0.66),
            .init(color: Color(red: 0.05, green: 0.08, blue: 0.11).opacity(0.32), location: 1)
        ]
    }
}

private struct NotchBlur: NSViewRepresentable {
    let silhouette: NotchSilhouette

    func makeNSView(context: Context) -> SurfaceBlurView {
        let view = SurfaceBlurView()
        view.blendingMode = .behindWindow
        view.material = .popover
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        view.silhouette = silhouette
        return view
    }

    func updateNSView(_ view: SurfaceBlurView, context: Context) {
        view.silhouette = silhouette
    }
}

private final class SurfaceBlurView: NSVisualEffectView {
    var silhouette = NotchSilhouette(shoulder: 0, radius: 5) {
        didSet {
            if oldValue.shoulder != silhouette.shoulder || oldValue.radius != silhouette.radius {
                needsLayout = true
            }
        }
    }
    private var maskSize = CGSize.zero
    private var maskShoulder: CGFloat = -1
    private var maskRadius: CGFloat = -1

    override func layout() {
        super.layout()
        let size = bounds.size
        guard size.width > 0, size.height > 0,
              size != maskSize || silhouette.shoulder != maskShoulder || silhouette.radius != maskRadius else { return }
        maskSize = size
        maskShoulder = silhouette.shoulder
        maskRadius = silhouette.radius
        let shape = silhouette
        maskImage = NSImage(size: size, flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let colors = [0.94, 0.82, 0.56].map { NSColor.white.withAlphaComponent($0).cgColor }
            guard let mask = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                        colors: colors as CFArray, locations: [0, 0.55, 1]) else { return false }
            context.addPath(shape.path(in: rect).cgPath)
            context.clip()
            context.drawLinearGradient(mask, start: CGPoint(x: rect.midX, y: rect.minY),
                                       end: CGPoint(x: rect.midX, y: rect.maxY), options: [])
            return true
        }
    }
}

private struct NotchDepthShadow: View {
    let silhouette: NotchSilhouette

    var body: some View {
        ZStack {
            silhouette.fill(.black)
                .shadow(color: .black.opacity(0.45), radius: 19, x: 0, y: 13)
            silhouette.fill(.black)
                .shadow(color: .black.opacity(0.33), radius: 6, x: 0, y: 5)
            silhouette.fill(.black)
                .blendMode(.destinationOut)
        }
        .compositingGroup()
        .accessibilityHidden(true)
    }
}

private struct RefractionTaskKey: Equatable {
    let active: Bool
    let windowNumber: Int?
    let retryToken: Int
}

private struct NotchContent: View {
    @ObservedObject var meter: Meter
    @ObservedObject var presentation: NotchPresentation
    let geometry: NotchGeometry
    let refractionRegion: NotchRefractionRegion?
    @StateObject private var refractionFrames = NotchRefractionFrames()
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private let accent = Color(red: 0.50, green: 0.85, blue: 0.74)

    var body: some View {
        let expanded = presentation.expanded
        let radius: CGFloat = geometry.style == .liquid ? NotchGeometry.liquidCorner : 19
        let shape = NotchSilhouette(shoulder: expanded ? NotchGeometry.shoulder : 0,
                                    radius: expanded ? radius : 5)
        let refractionActive = geometry.style == .liquid && !reduceTransparency && presentation.showReadings
        let glassParams = LiquidGlassParameters(darkening: meter.liquidDarkening, blur: meter.liquidBlur)
        let captureKey = RefractionTaskKey(active: refractionActive,
                                           windowNumber: presentation.windowNumber,
                                           retryToken: meter.refractionRetryToken)
        ZStack(alignment: .top) {
            if geometry.style == .liquid {
                NotchLiquidSurface(
                    silhouette: shape,
                    geometry: geometry,
                    refractedPicture: refractionActive ? refractionFrames.picture : nil,
                    refractionScale: refractionRegion?.scale ?? 2,
                    darkening: meter.liquidDarkening,
                    blur: meter.liquidBlur,
                    haloAmount: meter.liquidHalo
                )
            } else {
                NotchBackdrop(style: geometry.style, silhouette: shape, geometry: geometry)
            }
            let display = meter.displayed
            VStack(spacing: 3) {
                shoulders(display)
                readings(display)
            }
                .frame(width: geometry.surface.width, height: geometry.surface.height, alignment: .top)
                .offset(y: presentation.showReadings ? 0 : -5)
                .opacity(presentation.showReadings ? 1 : 0)
        }
        .frame(width: expanded ? geometry.surface.width : max(1, geometry.cutout.width - 4),
               height: expanded ? geometry.surface.height : max(1, geometry.cutout.height - 2),
               alignment: .top)
        .clipShape(shape)
        .background {
            if meter.notchShadow {
                NotchDepthShadow(silhouette: shape)
                    .opacity(expanded ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: glassParams) { newParams in
            refractionFrames.updateParameters(newParams, region: refractionRegion)
        }
        .task(id: captureKey) {
            await refractionFrames.update(
                active: refractionActive,
                region: refractionRegion,
                excludedWindowNumber: presentation.windowNumber,
                parameters: glassParams,
                retryToken: meter.refractionRetryToken
            )
        }
    }

    private func shoulders(_ display: DeviceDisplay) -> some View {
        let onlineGreen = Color(red: 0.28, green: 0.87, blue: 0.50)
        let offlineRed = Color(red: 1.0, green: 0.38, blue: 0.36)
        let badgeColor = display.channel == .offline ? offlineRed : onlineGreen
        return HStack(spacing: 0) {
            Image(systemName: "wind")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(accent)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
            Color.clear.frame(width: geometry.cutout.width)
            Text(display.channel.notchTitle)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(badgeColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(badgeColor.opacity(0.15), in: Capsule())
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, NotchGeometry.shoulder + 4)
        .frame(height: geometry.cutout.height)
    }

    private func readings(_ display: DeviceDisplay) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(display.name.isEmpty ? L10n.t("室内空气", "Indoor Air") : display.name)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                if !display.notchTimestampText.isEmpty {
                    Text(display.notchTimestampText)
                        .font(.system(size: 9, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.50))
                        .lineLimit(1)
                        .layoutPriority(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(.white.opacity(0.12)).frame(height: 1)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 3),
                      alignment: .leading, spacing: 7) {
                ForEach([1, 2, 0, 3, 4, 5], id: \.self) { index in
                    let parts = display.readings[index].text.split(separator: " ", maxSplits: 1)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(titles[index]).font(.system(size: 9)).foregroundStyle(.white.opacity(0.62))
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(String(parts.first ?? "—")).font(.system(size: 14, weight: .semibold, design: .rounded))
                            if parts.count == 2 {
                                Text(String(parts[1])).font(.system(size: 9)).foregroundStyle(.white.opacity(0.66))
                            }
                        }
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .opacity(display.stale ? 0.68 : 1)
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.68), radius: 2, y: 1)
        .padding(.horizontal, geometry.style == .liquid ? 30 : 26)
    }
}

struct MenuReadingImage: View {
    let choice: MenuReading
    let display: DeviceDisplay
    let showIcon: Bool

    @MainActor
    private enum Cache {
        struct Key: Equatable {
            let lines: [String]
            let stale: Bool
            let showIcon: Bool
        }
        static var key: Key?
        static var image: NSImage?
    }

    var body: some View {
        let lines = choice.lines(display)
        let currentKey = Cache.Key(lines: lines, stale: display.stale, showIcon: showIcon)
        Group {
            if let bitmap = cachedBitmap(for: currentKey) {
                Image(nsImage: bitmap)
            } else {
                Text(lines.joined(separator: " · "))
            }
        }
        .accessibilityLabel(lines.joined(separator: "，") + (display.stale ? "，离线" : ""))
    }

    private func cachedBitmap(for key: Cache.Key) -> NSImage? {
        if Cache.key == key, let existing = Cache.image {
            return existing
        }
        let label = MenuReadingLabel(choice: choice, display: display, showIcon: showIcon)
        let renderer = ImageRenderer(content: label.foregroundStyle(.black).fixedSize())
        renderer.scale = 2
        guard let bitmap = renderer.nsImage else { return nil }
        bitmap.isTemplate = true
        Cache.key = key
        Cache.image = bitmap
        return bitmap
    }
}
