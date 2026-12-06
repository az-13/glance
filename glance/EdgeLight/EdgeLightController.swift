//
//  EdgeLightController.swift
//  glance
//
//  Glance's own "edge light": a soft white glow around the screen's edges that lights the user's face when the room is too
//  dark for the camera.
//
//  HDR: on displays with EDR headroom (e.g. a MacBook Pro's XDR panel) the glow is drawn brighter than SDR white, so macOS
//  drives those pixels above normal brightness — even when the display itself is dimmed. Plain SDR white elsewhere.
//
//  Shown on the lock screen the same way the notch overlay is: SkyLight delegation while actually locked (see NotchSkyLight).
//

import AppKit
import QuartzCore
import Metal
import CoreImage
import os

@MainActor
final class EdgeLightController {
    static let shared = EdgeLightController()

    private var window: NSPanel?
    private let glowView = EdgeGlowView()
    private var isSkyLightDelegated = false
    /// Distinguishes "asked to show" from the window still fading out, so a hide's completion can't order out a re-show.
    private(set) var isShown = false

    private let fadeDuration: TimeInterval = 0.35

    static let log = Logger(subsystem: "com.jonathan.glance", category: "edgelight")

    private init() {}

    /// Settings' eye button: shows the light for a few seconds. HDR headroom still gets logged by `show()`.
    func preview() async {
        guard !isShown else { return }
        show()
        try? await Task.sleep(for: .seconds(4))
        hide()
    }

    func show() {
        guard !isShown, let screen = NotchGeometry.preferredScreen() else { return }
        isShown = true

        let window = windowIfNeeded()
        window.setFrame(screen.frame, display: false)
        glowView.render(for: screen)
        if !window.isVisible { window.alphaValue = 0 }
        window.orderFrontRegardless()

        if !isSkyLightDelegated, LockMonitor.isScreenActuallyLocked(), let skyLight = NotchSkyLight.shared {
            skyLight.delegate(window)
            isSkyLightDelegated = true
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = fadeDuration
            window.animator().alphaValue = 1
        }

        // Logged so a lock-screen run can be checked afterwards (`log show --predicate 'category == "edgelight"'`) — there's
        // no other way to tell whether HDR engages behind the lock screen.
        let locked = isSkyLightDelegated
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            Self.log.info("edge light shown (locked=\(locked, privacy: .public)); screen HDR headroom now \(screen.maximumExtendedDynamicRangeColorComponentValue, privacy: .public)x")
        }
    }

    func hide() {
        guard isShown, let window else { return }
        isShown = false
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = fadeDuration
            window.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolatedCompat {
                guard let self, !self.isShown else { return }
                if self.isSkyLightDelegated, let skyLight = NotchSkyLight.shared {
                    skyLight.undelegate(window)
                    self.isSkyLightDelegated = false
                }
                window.orderOut(nil)
            }
        })
    }

    private func windowIfNeeded() -> NSPanel {
        if let window { return window }
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .none
        // One below `NotchWindow`'s level, so the notch overlay always draws on top of the glow.
        panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = glowView
        window = panel
        return panel
    }

    // MARK: - Brightness

    /// Mean luma of `image`, 0 (black) to 1 (white). Averages a tiny downsample, so it's cheap enough to run per frame.
    nonisolated static func averageLuma(of image: CGImage) -> Double {
        let width = 32, height = 18
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drew = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .low
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drew else { return 1 } // Unmeasurable counts as bright: never light the screen on a guess.
        return Double(pixels.reduce(0) { $0 + Int($1) }) / Double(pixels.count * 255)
    }
}

/// Decides, frame by frame within one scan cycle, whether it's dark enough to turn the edge light on.
///
/// Latches on: once lit, the glow itself brightens the camera image, so re-measuring would just switch it straight back off
/// and flicker. It stays on until the cycle ends and the coordinator hides it.
struct EdgeLightDecider {
    /// Camera auto-exposure starts dark and takes a moment to settle; judging those first frames would light up every room.
    private let warmUp: Duration = .milliseconds(800)
    private let sampleInterval: Duration = .milliseconds(250)
    /// Consecutive dark samples required, so one dark frame (a hand passing the lens) doesn't trigger it.
    private let requiredDarkSamples = 3

    private let startedAt = ContinuousClock.now
    private var lastSampleAt: ContinuousClock.Instant?
    private var darkSamples = 0
    private(set) var isLatchedOn: Bool

    /// `alreadyOn`: a cycle that supersedes one which lit the light keeps it — this cycle would measure a lit (bright) room.
    init(alreadyOn: Bool) {
        isLatchedOn = alreadyOn
    }

    /// Whether a new luma sample is wanted right now — sampling is throttled, and skipped entirely once decided.
    var wantsSample: Bool {
        guard !isLatchedOn, ContinuousClock.now - startedAt >= warmUp else { return false }
        guard let lastSampleAt else { return true }
        return ContinuousClock.now - lastSampleAt >= sampleInterval
    }

    /// Returns true exactly once: the moment the light should turn on.
    mutating func record(luma: Double, threshold: Double) -> Bool {
        lastSampleAt = .now
        darkSamples = luma < threshold ? darkSamples + 1 : 0
        guard darkSamples >= requiredDarkSamples else { return false }
        isLatchedOn = true
        return true
    }
}

/// Draws the glow as a layer bitmap rather than SwiftUI
@MainActor
private final class EdgeGlowView: NSView {
    /// Solid out to roughly `bandWidth - falloff`, then fades to nothing by `bandWidth + falloff` (points from the edge).
    private let bandWidth: CGFloat = 75
    private let falloff: CGFloat = 50
    /// Warm white (~4500K), in linear light. Straight white read as clinical next to a dark lock screen.
    private let warmth: (r: Float, g: Float, b: Float) = (1.0, 0.80, 0.60)
    /// Cap on how far past SDR white to go. Enough to light a face; the full headroom (up to 16x on XDR) is harsh up close
    /// and would also clip the fade into a hard edge once the panel runs out of brightness.
    private let maxHeadroom: CGFloat = 4
    /// Points per bitmap pixel. The glow is a smooth gradient, so a coarse bitmap stretched to fill the screen looks identical.
    private let pointsPerPixel: CGFloat = 4

    private var renderedKey: (size: CGSize, headroom: CGFloat)?
    /// Ventura port: macOS 13's HDR path — see `VenturaEDRGlowLayer`. Created on first HDR render; nil on SDR displays.
    private var venturaEDRLayer: VenturaEDRGlowLayer?

    init() {
        super.init(frame: .zero)
        // Layer-hosting (our own layer, set before `wantsLayer`), not AppKit layer-backed. Measured on an XDR panel: a
        // layer-backed view took ~2s to ramp up to full HDR headroom, a hosting one engaged instantly — and the light is only
        // up for the few seconds of a scan.
        layer = CALayer()
        wantsLayer = true
        layer?.contentsGravity = .resize
        layer?.magnificationFilter = .linear
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Ventura port: keeps the EDR sublayer (if any) covering the whole view — a sublayer of a hosting layer gets no layout.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        venturaEDRLayer?.layer.frame = CGRect(origin: .zero, size: newSize)
    }

    func render(for screen: NSScreen) {
        let size = screen.frame.size
        let headroom = min(max(screen.maximumPotentialExtendedDynamicRangeColorComponentValue, 1), maxHeadroom)
        if let key = renderedKey, key.size == size, key.headroom == headroom { return }
        guard let layer, let image = makeImage(size: size, headroom: headroom) else { return }
        renderedKey = (size, headroom)

        layer.contents = image
        if headroom > 1 {
            // Ventura port: upstream used `preferredDynamicRange = .high` + `contentsHeadroom` on macOS 26 — not in the
            // macOS 14 SDK this port builds with — and `wantsExtendedDynamicRangeContent` below 26, which is what macOS 14+
            // gets here (it still works on 26). A plain `CALayer` can't show EDR content at all before macOS 14, so Ventura
            // presents the very same bitmap through a `CAMetalLayer` instead, the one layer type that could already do EDR.
            if #available(macOS 14.0, *) {
                layer.wantsExtendedDynamicRangeContent = true
            } else {
                presentVenturaEDR(image, in: layer)
            }
        } else if #unavailable(macOS 14.0) {
            // Back to SDR (headroom gone, e.g. moved to a different display): the plain `contents` set above takes over.
            venturaEDRLayer?.layer.isHidden = true
        }
    }

    /// Ventura port: shows `image` through the EDR-capable Metal layer above the host layer's `contents`. If Metal is
    /// unavailable or presenting fails, the plain `contents` set by `render(for:)` stays visible — the glow is then capped at
    /// SDR white (what a plain `CALayer` gives on macOS 13), never missing.
    private func presentVenturaEDR(_ image: CGImage, in hostLayer: CALayer) {
        if venturaEDRLayer == nil, let edr = VenturaEDRGlowLayer() {
            hostLayer.addSublayer(edr.layer)
            venturaEDRLayer = edr
        }
        guard let edr = venturaEDRLayer else { return }
        // The view's own bounds, not the host layer's: AppKit may only sync a hosting layer's geometry on the next display
        // pass, and `show()` resizes the window just before rendering. `setFrameSize` keeps it in step afterwards.
        edr.layer.frame = bounds
        let presented = edr.present(image)
        edr.layer.isHidden = !presented
        if presented {
            // The Metal layer now shows the glow; drop the clamped SDR copy beneath it so the two never stack.
            hostLayer.contents = nil
        } else {
            EdgeLightController.log.error("Ventura EDR edge light: Metal present failed; falling back to SDR")
        }
    }

    /// Premultiplied RGBA floats in extended linear sRGB: colour channels reach `headroom` where the glow is solid.
    private func makeImage(size: CGSize, headroom: CGFloat) -> CGImage? {
        let width = max(Int((size.width / pointsPerPixel).rounded(.up)), 2)
        let height = max(Int((size.height / pointsPerPixel).rounded(.up)), 2)
        guard let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB),
              let context = CGContext(
                  data: nil, width: width, height: height,
                  bitsPerComponent: 32, bytesPerRow: width * 16, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                      | CGBitmapInfo.floatComponents.rawValue
                      | CGBitmapInfo.byteOrder32Little.rawValue
              ),
              let data = context.data
        else { return nil }

        let pixels = data.bindMemory(to: Float.self, capacity: width * height * 4)
        let gain = Float(headroom)
        let fadeStart = bandWidth - falloff, fadeEnd = bandWidth + falloff

        /// 1 at the edge, easing to 0 by `fadeEnd` points in.
        func coverage(_ distance: CGFloat) -> Float {
            let t = min(max((distance - fadeStart) / (fadeEnd - fadeStart), 0), 1)
            return Float(1 - t * t * (3 - 2 * t))
        }

        for y in 0..<height {
            let py = (CGFloat(y) + 0.5) * pointsPerPixel
            let cy = coverage(min(py, size.height - py))
            for x in 0..<width {
                let px = (CGFloat(x) + 0.5) * pointsPerPixel
                let cx = coverage(min(px, size.width - px))
                // Soft union of the two axes, so corners round off instead of meeting in a diagonal crease.
                let alpha = 1 - (1 - cx) * (1 - cy)
                let i = (y * width + x) * 4
                pixels[i] = warmth.r * gain * alpha
                pixels[i + 1] = warmth.g * gain * alpha
                pixels[i + 2] = warmth.b * gain * alpha
                pixels[i + 3] = alpha
            }
        }
        return context.makeImage()
    }
}

/// Ventura port: macOS 13 stand-in for an EDR-enabled `CALayer` (`wantsExtendedDynamicRangeContent` on `CALayer` is
/// macOS 14+). A `CAMetalLayer` has supported EDR since macOS 10.11, so the glow bitmap — premultiplied float RGBA in
/// extended linear sRGB, colour channels up to `headroom` — is drawn into one of its drawables once per render, keeping
/// values above 1.0, and presented. The layer keeps showing the last presented drawable, so nothing redraws per frame. Like
/// the host layer's `contents`, the drawable is stretched to the screen (`contentsGravity = .resize`, linear filtering).
@MainActor
private final class VenturaEDRGlowLayer {
    let layer = CAMetalLayer()
    private let commandQueue: MTLCommandQueue
    private let ciContext: CIContext
    private let colorSpace: CGColorSpace

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let commandQueue = device.makeCommandQueue(),
              let colorSpace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
        else { return nil }
        self.commandQueue = commandQueue
        self.colorSpace = colorSpace
        // Half-float working format and an extended linear working space, so nothing clamps the >1.0 values on the way.
        ciContext = CIContext(mtlCommandQueue: commandQueue, options: [
            .workingColorSpace: colorSpace,
            .workingFormat: CIFormat.RGBAh,
            .cacheIntermediates: false,
        ])
        layer.device = device
        layer.pixelFormat = .rgba16Float
        layer.colorspace = colorSpace
        layer.wantsExtendedDynamicRangeContent = true
        layer.framebufferOnly = false // Core Image writes into the drawable's texture.
        layer.isOpaque = false
        layer.contentsGravity = .resize
        layer.magnificationFilter = .linear
        layer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "hidden": NSNull()]
    }

    /// Draws `image` into a fresh drawable at the image's own pixel size and presents it. Returns false if no drawable or
    /// command buffer could be had.
    func present(_ image: CGImage) -> Bool {
        let size = CGSize(width: image.width, height: image.height)
        layer.drawableSize = size
        guard let drawable = layer.nextDrawable(), let commandBuffer = commandQueue.makeCommandBuffer() else { return false }
        // Core Image's origin is bottom-left, a Metal texture's top-left: flip so row 0 lands at the top, as `contents` has it.
        let flipped = CIImage(cgImage: image)
            .transformed(by: CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: 0, y: -size.height))
        ciContext.render(
            flipped,
            to: drawable.texture,
            commandBuffer: commandBuffer,
            bounds: CGRect(origin: .zero, size: size),
            colorSpace: colorSpace
        )
        commandBuffer.present(drawable)
        commandBuffer.commit()
        return true
    }
}

/// How dark it must be before the edge light turns on — named stops rather than a raw luma value.
enum EdgeLightSensitivity: Int, CaseIterable {
    case onlyVeryDark, standard, dimRooms

    var title: String {
        switch self {
        case .onlyVeryDark: return "Very dark"
        case .standard: return "Default"
        case .dimRooms: return "Dim"
        }
    }

    /// Mean camera luma (0–1) below which it counts as dark.
    var lumaThreshold: Double {
        switch self {
        case .onlyVeryDark: return 0.07
        case .standard: return 0.13
        case .dimRooms: return 0.22
        }
    }

    var sliderIndex: Double { Double(Self.allCases.firstIndex(of: self) ?? 1) }

    static func from(sliderIndex: Double) -> Self {
        let clamped = Int(sliderIndex.rounded())
        return allCases.indices.contains(clamped) ? allCases[clamped] : .standard
    }
}
