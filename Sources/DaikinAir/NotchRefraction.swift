import AppKit
import CoreImage
import ScreenCaptureKit
import SwiftUI

struct NotchRefractionRegion {
    static let padding: CGFloat = 48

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

struct LiquidGlassParameters: Equatable {
    var darkening: Double
    var blur: Double
}

actor NotchGlassRenderer {
    private let context = CIContext(options: [
        .cacheIntermediates: false,
        .workingColorSpace: CGColorSpaceCreateDeviceRGB()
    ])
    private let kernel = CIKernel(source: """
        float rayOffset(float slope, float sine, float index, float thickness, float maxShift) {
            float transmittedSine = clamp(sine / index, -0.985, 0.985);
            float transmittedTangent = transmittedSine / sqrt(max(0.001, 1.0 - transmittedSine * transmittedSine));
            return clamp(thickness * (slope - transmittedTangent), -maxShift, maxShift);
        }

        kernel vec4 refractGlass(sampler interiorImg, sampler rimImg, float width, float height,
                                 float padding, float shoulder, float radius,
                                 float darkening, float blurAmount) {
            vec2 p = destCoord();
            vec2 fromCenter = p - vec2(width, height) * 0.5;
            float x = fromCenter.x;
            float ax = abs(x);
            float halfInnerW = width * 0.5 - shoulder;
            float fromTop = height - p.y;

            // Signed distance inward from the rounded-bottom body.
            vec2 corner = vec2(ax - (halfInnerW - radius), radius - p.y);
            vec2 outside = max(corner, vec2(0.0));
            float outLen = length(outside);
            float bodyDepth = radius - outLen - min(max(corner.x, corner.y), 0.0);
            vec2 interiorDir = (corner.x > corner.y) ? vec2(sign(x), 0.0) : vec2(0.0, -1.0);
            vec2 bodyDir = (outLen > 0.0001) ? (vec2(outside.x * sign(x), -outside.y) / outLen) : interiorDir;

            // C1-continuous concave top-shoulder SDF so top corners form one seamless silhouette.
            vec2 toShoulder = vec2(width * 0.5 - ax, shoulder - fromTop);
            float scLen = length(toShoulder);
            float shoulderDepth = scLen - shoulder;
            vec2 shoulderDir = vec2(toShoulder.x * sign(x), -toShoulder.y) / max(0.0001, scLen);
            float inShoulder = (fromTop < shoulder && ax > halfInnerW - 44.0) ? 1.0 : 0.0;

            float depth = max(0.0, mix(bodyDepth, shoulderDepth, inShoulder));
            vec2 edgeDir = normalize(mix(bodyDir, shoulderDir, inShoulder));

            // Smoothly fade edge optics into the top screen bezel.
            float topBezelFade = smoothstep(0.0, max(1.0, shoulder * 1.9), fromTop);

            // Sculpted 3D Liquid Glass bevel along the outer 19-25pt lip (calm interior, crisp curved rim).
            float lowerWeight = smoothstep(0.15, 0.85, -edgeDir.y);
            float bevelWidth = mix(19.0, 25.0, lowerWeight);
            float t = clamp(depth / bevelWidth, 0.0, 1.0);
            float u = (1.0 - t) * topBezelFade;
            float uCurved = pow(max(0.0001, u), 1.42);
            float domeSlope = uCurved / sqrt(max(0.065, 1.0 - uCurved * uCurved));

            vec2 broadCurve = (fromCenter / (vec2(width, height) * 0.5)) * vec2(0.05, 0.07) * topBezelFade;
            vec2 surfaceSlope = broadCurve + edgeDir * domeSlope * mix(0.72, 1.02, lowerWeight);
            float slope = length(surfaceSlope);
            vec2 direction = surfaceSlope / max(0.0001, slope);
            float sine = slope / sqrt(1.0 + slope * slope);

            vec2 origin = p + vec2(padding);
            float thickness = mix(24.0, 32.0, lowerWeight);
            float maxShift = padding - 3.0;
            float dispersion = mix(0.036, 0.068, lowerWeight) * pow(max(0.0001, u), 1.55);

            vec2 redPos = origin + direction * rayOffset(slope, sine, 1.52 - dispersion, thickness, maxShift);
            vec2 greenPos = origin + direction * rayOffset(slope, sine, 1.52, thickness, maxShift);
            vec2 bluePos = origin + direction * rayOffset(slope, sine, 1.52 + dispersion, thickness, maxShift);

            vec3 coreDispersed = vec3(
                sample(interiorImg, samplerTransform(interiorImg, redPos)).r,
                sample(interiorImg, samplerTransform(interiorImg, greenPos)).g,
                sample(interiorImg, samplerTransform(interiorImg, bluePos)).b
            );
            vec3 lipDispersed = vec3(
                sample(rimImg, samplerTransform(rimImg, redPos)).r,
                sample(rimImg, samplerTransform(rimImg, greenPos)).g,
                sample(rimImg, samplerTransform(rimImg, bluePos)).b
            );

            // At 50% blur (Apple Liquid Glass), the outer curved bevel retains glossier refracted detail;
            // at 0% blur it uses light subpixel anti-aliasing on steep rim rays; at 100% both are frosted.
            float lipGloss = mix(0.20, 0.80, smoothstep(0.0, 0.35, blurAmount) * (1.0 - 0.55 * blurAmount));
            float lipBlend = smoothstep(0.32, 0.94, u) * lipGloss;
            vec3 transmitted = mix(coreDispersed, lipDispersed, lipBlend);

            // Subtle vibrancy boost on chromatic colors only (leaves neutral white/gray 100% unchanged).
            float luma = dot(transmitted, vec3(0.2126, 0.7152, 0.0722));
            transmitted = clamp(mix(vec3(luma), transmitted, 1.08 + 0.14 * blurAmount), 0.0, 1.0);

            // Strictly uniform background darkening across the entire surface (0% = untouched, 100% = solid black).
            // Ensures uniform backgrounds have 100% identical color from center to bottom edge.
            vec3 color = transmitted * (1.0 - darkening);

            // Scene-driven 3D Fresnel crystal rim: reflects real surrounding light & color only.
            // Never draws an artificial white plastic outline over dark backgrounds.
            vec2 envPos = origin + edgeDir * min(11.0, maxShift);
            vec3 envColor = sample(rimImg, samplerTransform(rimImg, envPos)).rgb;
            float envLuma = max(luma, dot(envColor, vec3(0.2126, 0.7152, 0.0722)));
            float lightPresence = smoothstep(0.08, 0.52, envLuma);

            float diagTopLeft = max(0.0, dot(edgeDir, vec2(-0.74, 0.67)));
            float diagBottomRight = max(0.0, dot(edgeDir, vec2(0.72, -0.69)));
            float rimLight = 0.18 + 0.44 * diagTopLeft + 0.38 * diagBottomRight;
            float outerSpec = (1.0 - smoothstep(0.0, 1.45, depth)) * topBezelFade;
            float innerDepth = smoothstep(1.2, 2.4, depth) * (1.0 - smoothstep(2.6, 5.2, depth)) * topBezelFade;

            color *= (1.0 - 0.035 * innerDepth * lightPresence * (1.0 - darkening));
            vec3 specColor = clamp(mix(envColor, vec3(envLuma), 0.22) * 1.10, 0.0, 1.0);
            float specAlpha = clamp(outerSpec * rimLight * lightPresence * (1.0 - 0.45 * darkening), 0.0, 0.50);
            color = mix(color, specColor, specAlpha);

            return vec4(color, 1.0);
        }
        """)

    func render(_ background: CGImage, size: CGSize, outputScale: CGFloat,
                parameters: LiquidGlassParameters) -> CGImage? {
        let padding = NotchRefractionRegion.padding
        let source = CIImage(cgImage: background).transformed(by: CGAffineTransform(
            scaleX: (size.width + 2 * padding) / CGFloat(background.width),
            y: (size.height + padding) / CGFloat(background.height)
        )).clampedToExtent()
        let bounds = CGRect(origin: .zero, size: size)
        let sampleBounds = CGRect(x: 0, y: 0, width: size.width + 2 * padding, height: size.height + padding)

        let clampedBlur = min(1.0, max(0.0, parameters.blur))
        let clampedDark = min(1.0, max(0.0, parameters.darkening))
        // 0% -> 0pt (sharp), 50% -> ~8.5pt interior / ~2.2pt glossy rim (Image 3), 100% -> 22pt / 12pt frosted (Image 4)
        let interiorSigma = 22.0 * pow(clampedBlur, 1.37)
        let rimSigma = 12.0 * pow(clampedBlur, 2.42)

        let interiorImg = interiorSigma > 0.05 ? source.applyingGaussianBlur(sigma: interiorSigma) : source
        let rimImg = source.applyingGaussianBlur(sigma: max(0.45, rimSigma))

        guard let result = kernel?.apply(
            extent: bounds,
            roiCallback: { _, _ in sampleBounds },
            arguments: [interiorImg, rimImg, size.width, size.height, padding,
                        NotchGeometry.shoulder, NotchGeometry.liquidCorner,
                        clampedDark, clampedBlur]
        ) else { return nil }
        let scaled = result.transformed(by: CGAffineTransform(scaleX: outputScale, y: outputScale))
        return context.createCGImage(scaled, from: scaled.extent)
    }
}

@MainActor
final class NotchRefractionFrames: ObservableObject {
    @Published private(set) var picture: CGImage?
    private let renderer = NotchGlassRenderer()
    private var generation = 0
    private var captureBlocked = false
    private var lastRetryToken = -1
    private var lastCapture: CGImage?
    private var currentParameters = LiquidGlassParameters(darkening: 0.70, blur: 0.10)
    private var rerenderGeneration = 0

    func updateParameters(_ parameters: LiquidGlassParameters, region: NotchRefractionRegion?) {
        guard parameters != currentParameters else { return }
        currentParameters = parameters
        guard let capture = lastCapture, let region else { return }
        rerenderGeneration += 1
        let ticket = rerenderGeneration
        let activeGen = generation
        Task {
            let rendered = await renderer.render(capture, size: region.surface.size,
                                                 outputScale: region.scale, parameters: parameters)
            guard !Task.isCancelled, activeGen == self.generation, ticket == self.rerenderGeneration else { return }
            self.picture = rendered
        }
    }

    func update(active: Bool, region: NotchRefractionRegion?, excludedWindowNumber: Int?,
                parameters: LiquidGlassParameters, retryToken: Int) async {
        if retryToken != lastRetryToken {
            lastRetryToken = retryToken
            captureBlocked = false
        }
        currentParameters = parameters
        generation += 1
        let current = generation
        if !active {
            picture = nil
            lastCapture = nil
            return
        }
        guard #available(macOS 14, *), !captureBlocked, let region, CGPreflightScreenCaptureAccess() else {
            picture = nil
            lastCapture = nil
            return
        }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            guard !Task.isCancelled, current == generation,
                  let display = content.displays.first(where: { $0.displayID == region.displayID })
            else { return }
            let pid = ProcessInfo.processInfo.processIdentifier
            let excludedWindows = content.windows.filter { window in
                if let excludedWindowNumber, Int(window.windowID) == excludedWindowNumber {
                    return true
                }
                return window.owningApplication?.processID == pid && window.windowLayer > 0
            }
            let filter = SCContentFilter(display: display, excludingWindows: excludedWindows)
            let configuration = SCStreamConfiguration()
            configuration.sourceRect = region.sourceRect
            configuration.width = Int((region.sourceRect.width * region.scale).rounded(.up))
            configuration.height = Int((region.sourceRect.height * region.scale).rounded(.up))
            configuration.showsCursor = false
            configuration.capturesAudio = false
            while !Task.isCancelled, current == generation {
                let capture = try await SCScreenshotManager.captureImage(contentFilter: filter,
                                                                         configuration: configuration)
                guard !Task.isCancelled, current == generation else { return }
                lastCapture = capture
                let params = currentParameters
                let rendered = await renderer.render(capture, size: region.surface.size,
                                                     outputScale: region.scale, parameters: params)
                guard !Task.isCancelled, current == generation else { return }
                picture = rendered
                try await Task.sleep(for: .milliseconds(60))
            }
        } catch {
            if current == generation {
                picture = nil
                lastCapture = nil
                captureBlocked = true
            }
        }
    }
}
