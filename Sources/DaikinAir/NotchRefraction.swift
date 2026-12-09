import AppKit
import CoreImage
import ScreenCaptureKit
import SwiftUI

struct NotchRefractionRegion {
    static let padding: CGFloat = 22

    let screenFrame: CGRect
    let displayID: CGDirectDisplayID
    let surface: CGRect
    let scale: CGFloat

    var sourceRect: CGRect {
        let padding = Self.padding
        return CGRect(x: surface.minX - screenFrame.minX - padding,
                      y: screenFrame.maxY - surface.maxY,
                      width: surface.width + 2 * padding, height: surface.height + padding)
    }

    init?(screen: NSScreen, surface: CGRect) {
        guard let display = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        screenFrame = screen.frame
        displayID = display.uint32Value
        scale = screen.backingScaleFactor
        self.surface = surface
        guard CGRect(origin: .zero, size: screenFrame.size).contains(sourceRect) else { return nil }
    }
}

actor NotchGlassRenderer {
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let kernel = CIKernel(source: """
        float rayOffset(float slope, float sine, float index) {
            float transmittedSine = sine / index;
            float transmittedTangent = transmittedSine / sqrt(1.0 - transmittedSine * transmittedSine);
            return 16.0 * (slope - transmittedTangent);
        }

        kernel vec4 refractGlass(sampler background, sampler softened, float width, float height,
                                 float padding, float shoulder, float radius) {
            vec2 p = destCoord();
            vec2 fromCenter = p - vec2(width, height) * 0.5;
            float x = fromCenter.x;
            vec2 corner = vec2(abs(x) - (width * 0.5 - shoulder - radius), radius - p.y);
            vec2 outside = max(corner, vec2(0.0));
            float depth = radius - length(outside) - min(max(corner.x, corner.y), 0.0);
            float bevel = 1.0 - smoothstep(0.0, 31.0, depth);
            vec2 edge = vec2(outside.x * sign(x), -outside.y);
            vec2 edgeDirection = edge / max(0.0001, length(edge));
            float topBevel = 1.0 - smoothstep(0.0, 20.0, height - p.y);
            vec2 broadCurve = fromCenter / (vec2(width, height) * 0.5) * vec2(0.29, 0.32);
            float lowerEdge = smoothstep(0.20, 0.90, -edgeDirection.y);
            float bevelSlope = mix(0.70, 1.17, lowerEdge);
            vec2 surfaceSlope = broadCurve + bevelSlope * bevel * edgeDirection + vec2(0.0, topBevel * 0.27);
            float slope = length(surfaceSlope);
            vec2 direction = surfaceSlope / max(0.0001, slope);
            float sine = slope / sqrt(1.0 + slope * slope);
            vec2 origin = p + vec2(padding);
            float dispersion = mix(0.030, 0.062, lowerEdge) * bevel;
            vec2 redPosition = origin + direction * rayOffset(slope, sine, 1.52 - dispersion);
            vec2 greenPosition = origin + direction * rayOffset(slope, sine, 1.52);
            vec2 bluePosition = origin + direction * rayOffset(slope, sine, 1.52 + dispersion);
            vec3 dispersed = vec3(
                sample(background, samplerTransform(background, redPosition)).r,
                sample(background, samplerTransform(background, greenPosition)).g,
                sample(background, samplerTransform(background, bluePosition)).b
            );
            vec3 scattered = sample(softened, samplerTransform(softened, greenPosition)).rgb;
            float scatter = 0.04 + 0.075 * max(bevel, topBevel);
            vec3 transmitted = mix(dispersed, scattered, scatter);

            // A polished bevel reflects more light at grazing angles. Its color
            // comes from the surrounding scene, so it cannot draw a white rim on its own.
            float cosine = 1.0 / sqrt(1.0 + slope * slope);
            float fresnel = 0.04 + 0.96 * pow(1.0 - cosine, 5.0);
            float lip = 1.0 - smoothstep(0.75, 4.2, depth);
            float innerWall = smoothstep(1.2, 4.0, depth) * (1.0 - smoothstep(6.0, 15.0, depth));
            float keyLight = max(0.0, dot(edgeDirection, vec2(-0.80, 0.60)));
            float bounce = max(0.0, dot(edgeDirection, vec2(0.48, -0.877)));
            vec2 reflectedPosition = origin + edgeDirection * 13.0;
            vec3 reflected = sample(softened, samplerTransform(softened, reflectedPosition)).rgb;
            float reflection = fresnel * bevel + lip * (0.25 * keyLight + 0.18 * bounce);
            vec3 throughWall = transmitted * (1.0 - innerWall * (0.22 - 0.06 * keyLight));
            vec3 color = mix(throughWall, reflected * (1.12 + 0.20 * keyLight + 0.12 * bounce), reflection);
            return vec4(color, 1.0);
        }
        """)

    func render(_ background: CGImage, size: CGSize, outputScale: CGFloat) -> CGImage? {
        let padding = NotchRefractionRegion.padding
        let source = CIImage(cgImage: background).transformed(by: CGAffineTransform(
            scaleX: (size.width + 2 * padding) / CGFloat(background.width),
            y: (size.height + padding) / CGFloat(background.height)
        )).clampedToExtent()
        let bounds = CGRect(origin: .zero, size: size)
        let sampleBounds = CGRect(x: 0, y: 0, width: size.width + 2 * padding, height: size.height + padding)
        let softened = source.applyingGaussianBlur(sigma: 1.15)
        guard let result = kernel?.apply(extent: bounds, roiCallback: { _, _ in sampleBounds },
                                         arguments: [source, softened, size.width, size.height, padding,
                                                     NotchGeometry.shoulder, NotchGeometry.liquidCorner]) else { return nil }
        let scaled = result.transformed(by: CGAffineTransform(scaleX: outputScale, y: outputScale))
        return context.createCGImage(scaled, from: scaled.extent)
    }
}

@MainActor
private final class NotchRefractionFrames: ObservableObject {
    @Published private(set) var picture: CGImage?
    private let renderer = NotchGlassRenderer()
    private var generation = 0

    func update(active: Bool, region: NotchRefractionRegion) async {
        generation += 1
        let current = generation
        picture = nil
        guard #available(macOS 14, *), active, CGPreflightScreenCaptureAccess() else { return }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard !Task.isCancelled, current == generation,
                  let display = content.displays.first(where: { $0.displayID == region.displayID }),
                  let ownApp = content.applications.first(where: { $0.processID == ProcessInfo.processInfo.processIdentifier })
            else { return }
            let filter = SCContentFilter(display: display, excludingApplications: [ownApp], exceptingWindows: [])
            let configuration = SCStreamConfiguration()
            configuration.sourceRect = region.sourceRect
            configuration.width = Int((region.sourceRect.width * region.scale).rounded(.up))
            configuration.height = Int((region.sourceRect.height * region.scale).rounded(.up))
            configuration.showsCursor = false
            configuration.capturesAudio = false
            while !Task.isCancelled, current == generation {
                let capture = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
                let rendered = await renderer.render(capture, size: region.surface.size, outputScale: region.scale)
                guard !Task.isCancelled, current == generation else { return }
                picture = rendered
                try await Task.sleep(for: .milliseconds(45))
            }
        } catch {
            if current == generation { picture = nil }
        }
    }
}

struct NotchRefractionView: View {
    let enabled: Bool
    let region: NotchRefractionRegion
    @StateObject private var frames = NotchRefractionFrames()

    var body: some View {
        ZStack {
            if enabled, let picture = frames.picture {
                Image(decorative: picture, scale: region.scale)
                    .resizable()
                    .frame(width: region.surface.width, height: region.surface.height)
            } else {
                Color.clear
            }
        }
        .frame(width: region.surface.width, height: region.surface.height)
        .accessibilityHidden(true)
        .task(id: enabled) { await frames.update(active: enabled, region: region) }
    }
}
