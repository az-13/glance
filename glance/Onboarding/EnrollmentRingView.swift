//
//  EnrollmentRingView.swift
//  glance
//
//  80 ticks tile the circle in 45deg sectors that light up once captured. The ring is
//  hidden until center is captured, then draws in tick by tick clockwise from the top
//  (center has no sector of its own — the ring appearing is its feedback). A wide band
//  also tracks where the head is turned, growing longer and wider the further it goes.
//  It shows over captured sectors too, so it always reflects the real direction.
//  On finish, every tick thickens at once until they overlap into one band, which then
//  hands off to a solid ring drawn on exactly that band.
//

import SwiftUI
import AppKit

@MainActor
struct EnrollmentRingView: View {
    // Ventura port: was a plain `let` read through Observation; an `ObservableObject` has to be
    // observed explicitly for the ring to follow `headTurn` / `capturedPoses` / the finish flags.
    @ObservedObject var controller: OnboardingController

    private var diameter: CGFloat { OnboardingMetrics.tickRingOuterDiameter }
    private var radius: CGFloat { diameter / 2 }
    /// Capture is done — the live indicator stops.
    private var isComplete: Bool { controller.enrollmentComplete }
    /// The finish animation is running (a beat after `isComplete`).
    private var isMerging: Bool { controller.completionRingVisible }
    /// The merged band: from the ring radius outward. Ticks settle to this length as they
    /// merge; the solid ring is centred on the same band, a little thinner.
    private var bandWidth: CGFloat { OnboardingMetrics.completionMergedTickLength }

    var body: some View {
        let turn = controller.headTurn
        ZStack {
            ZStack {
                ForEach(0..<OnboardingMetrics.tickCount, id: \.self) { index in
                    let intensity = turnIntensity(for: index, turn: turn)
                    let length = length(for: index, intensity: intensity)
                    let redness = tipRedness(intensity: intensity, turn: turn)
                    Capsule()
                        .fill(fill(for: index, intensity: intensity, redness: redness))
                        .frame(width: width(for: index, intensity: intensity), height: length)
                        // Finish: every tick thickens at once until neighbours overlap into a band.
                        // Innermost, so it only drives the width/colour/length change.
                        .animation(OnboardingMetrics.completionMerge, value: isMerging)
                        // Reveal grows each tick outward from its inner end, in place on the ring.
                        .scaleEffect(x: 1, y: controller.ticksRevealed ? 1 : 0, anchor: .bottom)
                        // Inner tip anchored at the ring radius; growing `length` extends outward, not inward.
                        .offset(y: -(radius + length / 2))
                        .rotationEffect(.degrees(angle(for: index)))
                        // Hidden until center is captured, then each tick pops in after the
                        // one before it, clockwise from the top (index 0 is 12 o'clock).
                        .opacity(controller.ticksRevealed ? 1 : 0)
                        .animation(
                            .easeOut(duration: OnboardingMetrics.tickRevealDuration)
                                .delay(controller.ticksRevealed ? Double(index) * OnboardingMetrics.tickRevealStagger : 0),
                            value: controller.ticksRevealed
                        )
                        // Once merged, the ticks hand off to the solid ring below.
                        .opacity(isMerging ? 0 : 1)
                        .animation(
                            .easeInOut(duration: OnboardingMetrics.completionRingHandoff)
                                .delay(isMerging ? OnboardingMetrics.completionMergeDuration : 0),
                            value: isMerging
                        )
                        .animation(
                            .easeOut(duration: 0.3).delay(Double(index % OnboardingMetrics.ticksPerSector) * OnboardingMetrics.tickStagger),
                            value: isLit(index)
                        )
                        // Undelayed — tracks a live head, so it has to keep up.
                        .animation(.easeOut(duration: 0.15), value: intensity)
                        .animation(.easeOut(duration: 0.15), value: redness)
                }
            }
            // Finish: the ticks soften as they thicken, blurring together into one band.
            .blur(radius: isMerging ? OnboardingMetrics.completionMergeBlurRadius : 0)
            .animation(OnboardingMetrics.completionMerge, value: isMerging)

            // On the merged ticks' band (path radius = its middle, nudged outward by
            // `completionRingRadiusOffset`), slightly thinner, trading their slightly
            // scalloped capsule edges for clean ones.
            Circle()
                .stroke(GlanceTheme.accent, lineWidth: OnboardingMetrics.completionRingThickness)
                .frame(
                    width: diameter + bandWidth + 2 * OnboardingMetrics.completionRingRadiusOffset,
                    height: diameter + bandWidth + 2 * OnboardingMetrics.completionRingRadiusOffset
                )
                // Arrives at the ticks' blur, then sharpens into the finished ring.
                .blur(radius: isMerging ? 0 : OnboardingMetrics.completionMergeBlurRadius)
                .animation(
                    .easeOut(duration: OnboardingMetrics.completionRingSharpen)
                        .delay(isMerging ? OnboardingMetrics.completionMergeDuration : 0),
                    value: isMerging
                )
                .opacity(isMerging ? 1 : 0)
                .animation(
                    .easeInOut(duration: OnboardingMetrics.completionRingHandoff)
                        .delay(isMerging ? OnboardingMetrics.completionMergeDuration : 0),
                    value: isMerging
                )
        }
        .frame(width: diameter, height: diameter)
    }

    private func angle(for index: Int) -> Double {
        Double(index) * (360.0 / Double(OnboardingMetrics.tickCount))
    }

    /// Which of the 8 directional poses a tick's angle falls under —
    /// buckets each tick into the nearest 45deg sector.
    private func sectorPose(for index: Int) -> EnrollmentPose? {
        let raw = Int((angle(for: index) / 45.0).rounded()) % 8
        let sectorAngle = Double(raw) * 45
        return EnrollmentPose.allCases.first { $0.compassAngle == sectorAngle }
    }

    private func isLit(_ index: Int) -> Bool {
        if isMerging { return true }
        guard let pose = sectorPose(for: index) else { return false }
        return controller.capturedPoses.contains(pose)
    }

    private func length(for index: Int, intensity: Double) -> CGFloat {
        if isMerging { return bandWidth }
        let base = isLit(index) ? OnboardingMetrics.tickLengthLit : OnboardingMetrics.tickLengthUnlit
        // `intensity` runs 0...maxProgress; length grows linearly from unlit to the max.
        let unit = (OnboardingMetrics.turnIndicatorMaxLength - OnboardingMetrics.tickLengthUnlit)
            / CGFloat(OnboardingController.HeadTurn.maxProgress)
        return max(base, OnboardingMetrics.tickLengthUnlit + unit * CGFloat(intensity))
    }

    private func width(for index: Int, intensity: Double) -> CGFloat {
        if isMerging { return OnboardingMetrics.tickWidthComplete }
        let growth = min(intensity / OnboardingController.HeadTurn.maxProgress, 1)
        return OnboardingMetrics.tickWidth + OnboardingMetrics.turnIndicatorWidthBoost * growth
    }

    private func color(for index: Int, intensity: Double) -> Color {
        if isLit(index) || isMerging { return GlanceTheme.accent }
        // Fully accent by the time the turn is far enough to count.
        return GlanceTheme.whiteToAccent(intensity)
    }

    /// Body colour from the inner end, shading into a red tip at the outer end when the
    /// turn has gone too far — the tip sits where the band reaches toward the limit.
    private func fill(for index: Int, intensity: Double, redness: Double) -> LinearGradient {
        let base = color(for: index, intensity: intensity)
        // Ventura port: `Color.mix(with:by:)` is macOS 15+; `mixCompat` is the same perceptual
        // (OKLab) blend, done by hand.
        let tip = base.mixCompat(with: GlanceTheme.statusDenied, by: redness)
        return LinearGradient(
            stops: [
                .init(color: base, location: 0),
                .init(color: base, location: 0.45),
                .init(color: tip, location: 0.8),
                .init(color: tip, location: 1),
            ],
            // `.top` is the outer end: ticks are offset upward before being rotated into place.
            startPoint: .bottom,
            endPoint: .top
        )
    }

    /// 0...1 red for a tick's tip: zero unless the turn is too far, then following the
    /// band's own falloff so the red peaks where the head points.
    private func tipRedness(intensity: Double, turn: OnboardingController.HeadTurn?) -> Double {
        guard let turn, turn.isExcessive, turn.progress > 0 else { return 0 }
        return min(intensity / turn.progress, 1)
    }

    /// Drives a tick's colour and length: peaks where the turn points and eases off
    /// smoothly to either side. Tracks the real angle, not the 45deg sectors. The band
    /// widens with the turn, so a bigger turn lights more of the ring.
    private func turnIntensity(for index: Int, turn: OnboardingController.HeadTurn?) -> Double {
        guard let turn, !isComplete else { return 0 }

        var delta = abs(angle(for: index) - turn.angle)
        if delta > 180 { delta = 360 - delta }

        let degreesPerTick = 360.0 / Double(OnboardingMetrics.tickCount)
        let growth = min(turn.progress / OnboardingController.HeadTurn.maxProgress, 1)
        let span = Double(OnboardingMetrics.turnIndicatorTickSpanMin)
            + Double(OnboardingMetrics.turnIndicatorTickSpanMax - OnboardingMetrics.turnIndicatorTickSpanMin) * growth
        let ticksAway = delta / degreesPerTick
        guard ticksAway < span / 2 else { return 0 }
        // Raised-cosine falloff: a broad, soft peak rather than a sharp triangle.
        let falloff = 0.5 * (1 + cos(.pi * ticksAway / (span / 2)))
        return turn.progress * falloff
    }
}

// MARK: - Ventura port: Color.mix

private extension Color {
    /// Stand-in for macOS 15's `Color.mix(with:by:)` with its default `.perceptual` color space:
    /// interpolates in OKLab, so the white/blue → red tip shades through clean intermediate hues
    /// rather than the muddy middle a straight sRGB lerp gives. `fraction` 0 returns `self`
    /// untouched — the common case here (every tick's tip unless the turn is too far), so the
    /// NSColor round trip only runs for the few ticks actually tinting red.
    func mixCompat(with other: Color, by fraction: Double) -> Color {
        let t = min(max(fraction, 0), 1)
        if t == 0 { return self }
        guard let from = OKLabColor(self), let to = OKLabColor(other) else { return t < 0.5 ? self : other }
        if t == 1 { return other }
        return OKLabColor(
            l: from.l + (to.l - from.l) * t,
            a: from.a + (to.a - from.a) * t,
            b: from.b + (to.b - from.b) * t,
            alpha: from.alpha + (to.alpha - from.alpha) * t
        ).color
    }
}

/// A color in Björn Ottosson's OKLab space (D65, from linear sRGB).
private struct OKLabColor {
    var l: Double
    var a: Double
    var b: Double
    var alpha: Double

    init(l: Double, a: Double, b: Double, alpha: Double) {
        self.l = l
        self.a = a
        self.b = b
        self.alpha = alpha
    }

    init?(_ color: Color) {
        guard let rgb = NSColor(color).usingColorSpace(.extendedSRGB) else { return nil }
        let r = Self.linear(Double(rgb.redComponent))
        let g = Self.linear(Double(rgb.greenComponent))
        let bl = Self.linear(Double(rgb.blueComponent))
        let lms = (
            cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * bl),
            cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * bl),
            cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * bl)
        )
        l = 0.2104542553 * lms.0 + 0.7936177850 * lms.1 - 0.0040720468 * lms.2
        a = 1.9779984951 * lms.0 - 2.4285922050 * lms.1 + 0.4505937099 * lms.2
        b = 0.0259040371 * lms.0 + 0.7827717662 * lms.1 - 0.8086757660 * lms.2
        alpha = Double(rgb.alphaComponent)
    }

    var color: Color {
        let lms = (
            pow(l + 0.3963377774 * a + 0.2158037573 * b, 3),
            pow(l - 0.1055613458 * a - 0.0638541728 * b, 3),
            pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)
        )
        let r = 4.0767416621 * lms.0 - 3.3077115913 * lms.1 + 0.2309699292 * lms.2
        let g = -1.2684380046 * lms.0 + 2.6097574011 * lms.1 - 0.3413193965 * lms.2
        let bl = -0.0041960863 * lms.0 - 0.7034186147 * lms.1 + 1.7076147010 * lms.2
        return Color(
            .sRGB,
            red: Self.encoded(r),
            green: Self.encoded(g),
            blue: Self.encoded(bl),
            opacity: alpha
        )
    }

    /// sRGB transfer function, mirrored for the extended range's negative values.
    private static func linear(_ c: Double) -> Double {
        let v = abs(c)
        let out = v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        return c < 0 ? -out : out
    }

    private static func encoded(_ c: Double) -> Double {
        let v = abs(c)
        let out = v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055
        return c < 0 ? -out : out
    }
}
