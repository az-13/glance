//
//  MinimalUnlockView.swift
//  glance
//
//  Layout: [ lock ][ gap ][ video ]. For `.notch` the gap is the physical
//  cutout (nothing may be drawn there); for `.pill` it's just negative space.

import SwiftUI

@MainActor
struct MinimalUnlockView: View {
    let media: ScanMedia
    /// Owned by the caller (not derived from `media`) so the glyph and video can be offset from each other.
    let isUnlocked: Bool
    /// Inset from the silhouette's left/right edges. The caller adds the
    /// notch's flare allowance into this where it applies.
    let edgeInset: CGFloat
    var lockIconSize: CGFloat = NotchGeometry.minimalLockIconSize
    var mediaWidth: CGFloat = NotchGeometry.minimalMediaWidth
    var mediaVerticalInset: CGFloat = NotchGeometry.minimalMediaVerticalInset
    /// Applied to the video only; defaults to identity so most callers can ignore it.
    var pulseScale: CGFloat = 1
    var pulseOpacity: Double = 1

    var body: some View {
        HStack(spacing: 0) {
            // Ventura port: `NotchSymbolReplaceImage` stands in for the magic-replace symbol content transition (see it below).
            NotchSymbolReplaceImage(systemName: isUnlocked ? "lock.open.fill" : "lock.fill", size: lockIconSize)
                .foregroundStyle(GlanceTheme.textPrimary)
                // The explicit `.animation` below is required: the phase change that flips
                // `isUnlocked` isn't itself wrapped in an animation transaction.
                .animation(
                    NotchSymbolReplaceImage.smooth(duration: NotchGeometry.minimalLockAnimationDuration),
                    value: isUnlocked
                )
                .frame(width: mediaWidth)

            Spacer(minLength: 0)

            ScanAnimationView(media: media)
                .padding(.vertical, mediaVerticalInset)
                .frame(width: mediaWidth)
                // Scoped to the video alone — the lock icon on the left
                // must stay steady while this breathes.
                .scaleEffect(pulseScale)
                .opacity(pulseOpacity)
                .padding(.trailing, 4)
        }
        .padding(.horizontal, edgeInset)
    }
}

/// Ventura port: stands in for `Image(systemName:)` + `.contentTransition(.symbolEffect(.replace.magic(fallback: .replace)))`,
/// shared by `MinimalUnlockView`'s lock and `PlacesNoticeView`'s location arrow. Magic replace — morphing only the parts two
/// symbols don't share (the shackle swings open while the lock body stays; the slash draws across the arrow) — needs
/// macOS 15, and symbol content transitions at all need macOS 14. On macOS 14 this uses the plain `.replace` symbol
/// transition (magic's own fallback). On Ventura it cross-fades the two symbols in place: both are drawn at the same size in
/// the same frame and share their body, so what visibly changes is the shackle / the slash, without SF Symbols' morph.
/// Like the original content transition, it only animates when the change carries an animation — the callers'
/// `.animation(_:value:)` provides it.
struct NotchSymbolReplaceImage: View {
    let systemName: String
    let size: CGFloat

    var body: some View {
        if #available(macOS 14.0, *) {
            symbol
                .contentTransition(.symbolEffect(.replace))
        } else {
            ZStack {
                symbol
                    .id(systemName)
                    .transition(.opacity)
            }
        }
    }

    private var symbol: some View {
        Image(systemName: systemName)
            .font(.system(size: size, weight: .semibold))
    }

    /// `Animation.smooth(duration:)` is macOS 14. It is a spring with no bounce whose response is `duration`, which is
    /// exactly this older spring — so one implementation serves every OS, identical to upstream's curve.
    static func smooth(duration: Double) -> Animation {
        .spring(response: duration, dampingFraction: 1)
    }
}
