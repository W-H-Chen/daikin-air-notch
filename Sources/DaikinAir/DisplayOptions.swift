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
        case .climate: return "温度 / 湿度"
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

struct MenuReadingLabel: View {
    var choice: MenuReading
    var display: DeviceDisplay

    var body: some View {
        let lines = choice.lines(display)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(lines.indices, id: \.self) { index in
                Text(lines[index])
                    .font(.system(size: lines.count == 1 ? 12 : 9, weight: .medium, design: .monospaced))
                    .lineLimit(1)
            }
        }
        .opacity(display.stale ? 0.62 : 1)
        .accessibilityLabel(lines.joined(separator: "，") + (display.stale ? "，未更新" : ""))
    }
}

enum NotchStyle: String, CaseIterable, Identifiable {
    case black, gradient, liquid

    var id: Self { self }
    var title: String {
        switch self {
        case .black: return "风格 1 · 纯黑"
        case .gradient: return "风格 2 · 渐变"
        case .liquid: return "风格 3 · 液态玻璃"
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
    let inkHalo: CGImage?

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
        inkHalo = style == .liquid ? NotchInkHalo.image(size: surface.size, cutout: self.cutout.size) : nil
    }
}

private enum NotchInkHalo {
    static func image(size: CGSize, cutout: CGSize) -> CGImage? {
        let width = Int(size.width.rounded(.up))
        let height = Int(size.height.rounded(.up))
        guard width > 0, height > 0 else { return nil }
        let corner: CGFloat = 10
        let flatHalfWidth = max(0, cutout.width / 2 - corner)
        let feather = max(1, (size.height - cutout.height) * 0.86)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for row in 0..<height {
            let y = CGFloat(row) + 0.5
            let down = max(0, y - cutout.height + corner)
            for col in 0..<width {
                let x = CGFloat(col) + 0.5 - size.width / 2
                let out = max(0, abs(x) - flatHalfWidth)
                let distance = hypot(out * 1.16, down) - corner
                let phase = min(1, max(0, distance / feather))
                let opacity = 1 - phase * phase * (3 - 2 * phase)
                pixels[(row * width + col) * 4 + 3] = UInt8((opacity * 255).rounded())
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

struct NotchHover {
    private static let dwell = 0.13
    private static let leaveDelay = 0.34
    private(set) var expanded = false
    private var transitionAt: TimeInterval?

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
}

@MainActor
final class NotchDisplay: ObservableObject {
    private weak var meter: Meter?
    private var panel: NotchPanel?
    private var config: AnyCancellable?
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
        geometry = nil
        refractionRegion = nil
        guard enabled, let screen = Self.screen,
              let left = screen.auxiliaryTopLeftArea?.maxX,
              let right = screen.auxiliaryTopRightArea?.minX, right > left else { return }
        let geometry = NotchGeometry(screen: screen.frame, cutout: left...right, height: screen.safeAreaInsets.top,
                                     style: style)
        self.geometry = geometry
        if style == .liquid { refractionRegion = NotchRefractionRegion(screen: screen, surface: geometry.surface) }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.trackPointer() }
        }
        timer.tolerance = 0.005
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func trackPointer() {
        guard let geometry,
              let opening = hover.update(at: ProcessInfo.processInfo.systemUptime,
                                         point: NSEvent.mouseLocation, geometry: geometry) else { return }
        if opening { open(in: geometry) } else { close() }
    }

    private func open(in geometry: NotchGeometry) {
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
        panel?.contentView?.layoutSubtreeIfNeeded()
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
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
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: right, y: rect.minY + shoulder),
                          control: CGPoint(x: right, y: rect.minY))
        path.addLine(to: CGPoint(x: right, y: rect.maxY - radius))
        path.addCurve(to: CGPoint(x: right - radius, y: rect.maxY),
                      control1: CGPoint(x: right, y: rect.maxY - radius + tangent),
                      control2: CGPoint(x: right - radius + tangent, y: rect.maxY))
        path.addLine(to: CGPoint(x: left + radius, y: rect.maxY))
        path.addCurve(to: CGPoint(x: left, y: rect.maxY - radius),
                      control1: CGPoint(x: left + radius - tangent, y: rect.maxY),
                      control2: CGPoint(x: left, y: rect.maxY - radius + tangent))
        path.addLine(to: CGPoint(x: left, y: rect.minY + shoulder))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY),
                          control: CGPoint(x: left, y: rect.minY))
        path.closeSubpath()
        return path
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
                    let liquid = style == .liquid
                    ZStack {
                        if reduceTransparency {
                            Color(red: 0.12, green: 0.15, blue: 0.18)
                        } else if liquid {
                            Color.black.opacity(0.46)
                        } else {
                            NotchBlur(silhouette: silhouette)
                            RadialGradient(
                                colors: [Color(red: 0.48, green: 0.73, blue: 0.94).opacity(0.21), .clear],
                                center: UnitPoint(x: 0.63, y: 0.80), startRadius: 4, endRadius: 110
                            )
                        }
                        if liquid, let halo = geometry.inkHalo {
                            Image(decorative: halo, scale: 1)
                                .resizable()
                                .frame(width: geometry.surface.width, height: geometry.surface.height)
                                .frame(width: viewport.size.width, height: viewport.size.height, alignment: .top)
                        } else {
                            LinearGradient(stops: tintStops(seam: seam, transition: transition),
                                           startPoint: .top, endPoint: .bottom)
                        }
                        if !liquid {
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

private struct NotchContent: View {
    @ObservedObject var meter: Meter
    @ObservedObject var presentation: NotchPresentation
    let geometry: NotchGeometry
    let refractionRegion: NotchRefractionRegion?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private let accent = Color(red: 0.50, green: 0.85, blue: 0.74)

    var body: some View {
        let expanded = presentation.expanded
        let radius: CGFloat = geometry.style == .liquid ? NotchGeometry.liquidCorner : 19
        let shape = NotchSilhouette(shoulder: expanded ? NotchGeometry.shoulder : 0,
                                    radius: expanded ? radius : 5)
        ZStack(alignment: .top) {
            if let refractionRegion, !reduceTransparency {
                NotchRefractionView(enabled: presentation.showReadings && meter.notchRefractionEnabled,
                                    region: refractionRegion)
                    .frame(width: geometry.surface.width, height: geometry.surface.height, alignment: .top)
                    .opacity(presentation.showReadings ? 1 : 0)
            }
            NotchBackdrop(style: geometry.style, silhouette: shape, geometry: geometry)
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
    }

    private func shoulders(_ display: DeviceDisplay) -> some View {
        HStack(spacing: 0) {
            Image(systemName: "wind")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(accent)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
            Color.clear.frame(width: geometry.cutout.width)
            Text(display.stale ? "未更新" : "实时")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(display.stale ? Color.white.opacity(0.65) : accent)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(.white.opacity(0.09), in: Capsule())
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, NotchGeometry.shoulder + 4)
        .frame(height: geometry.cutout.height)
    }

    private func readings(_ display: DeviceDisplay) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(display.name.isEmpty ? "室内空气" : display.name)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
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

    var body: some View {
        let label = MenuReadingLabel(choice: choice, display: display)
        if let bitmap = bitmap(for: label) {
            Image(nsImage: bitmap)
                .accessibilityLabel(choice.lines(display).joined(separator: "，") + (display.stale ? "，未更新" : ""))
        } else {
            Text(choice.lines(display).joined(separator: " · "))
        }
    }

    private func bitmap(for label: MenuReadingLabel) -> NSImage? {
        let renderer = ImageRenderer(content: label.foregroundStyle(.black).fixedSize())
        renderer.scale = 2
        guard let bitmap = renderer.nsImage else { return nil }
        bitmap.isTemplate = true
        return bitmap
    }
}
