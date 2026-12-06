//
//  ScrollEdgeEffect.swift
//  glance
//
//  How rows leave the page as they scroll beneath the header at the top or
//  the tab bar at the bottom: the same dissolve-and-soften as the incoming
//  page of a tab swipe (see SettingsPager), rather than frosted glass laid
//  over the content.
//
//  Two halves, because SwiftUI has no per-pixel variable blur that works
//  over AppKit-backed controls:
//  • `ScrollEdgeFeatherMask` fades the page's content out toward both edges,
//    pixel-precise and fixed to the viewport, so whatever is there — rows,
//    cards, previews — dissolves into the window's own material.
//  • `scrollEdgeBlur()` blurs each row by how far it has travelled into
//    either zone. Applied per row in the shared Settings components, so the
//    step between rows is hidden inside the fade.
//
//  Neither tints anything, so there's no visible band when nothing is
//  scrolled beneath the header or tab bar.
//

import SwiftUI

/// Mask for a page's scroll view: fully clear at the window's top and
/// bottom edges, easing to fully opaque by the bottom of the header and a
/// little above the tab bar — exactly where the first and last rows rest,
/// so content is only ever faded once it has actually scrolled under either.
@MainActor
struct ScrollEdgeFeatherMask: View {
    var body: some View {
        VStack(spacing: 0) {
            Color.clear
                .frame(height: SettingsMetrics.headerFadeClearHeight)
            LinearGradient(stops: Self.easedStops, startPoint: .top, endPoint: .bottom)
                .frame(height: SettingsMetrics.headerFadeHeight - SettingsMetrics.headerFadeClearHeight)
            Rectangle()
            LinearGradient(stops: Self.easedStops, startPoint: .bottom, endPoint: .top)
                .frame(height: SettingsMetrics.footerFadeHeight - SettingsMetrics.footerFadeClearHeight)
            Color.clear
                .frame(height: SettingsMetrics.footerFadeClearHeight)
        }
    }

    /// Clear → opaque, eased rather than linear so content holds on a little
    /// longer before thinning out — the same curve shape as the swipe's
    /// feathered edge.
    private static let easedStops: [Gradient.Stop] = [
        .init(color: .black.opacity(0), location: 0),
        .init(color: .black.opacity(0.12), location: 0.3),
        .init(color: .black.opacity(0.45), location: 0.6),
        .init(color: .black.opacity(0.85), location: 0.85),
        .init(color: .black, location: 1),
    ]
}

extension View {
    /// Blurs this view as it scrolls into the header zone at the top, or the
    /// tab bar zone at the bottom, of the enclosing Settings page. A no-op
    /// anywhere between the two.
    @MainActor
    func scrollEdgeBlur() -> some View {
        modifier(ScrollEdgeBlur())
    }

    /// Ventura port: marks the scroll view whose rows `scrollEdgeBlur()` measures against. macOS 14's
    /// `.scrollView` coordinate space and `GeometryProxy.bounds(of:)` find the enclosing scroll view on their own; macOS 13
    /// has neither, so the page's scroll view names its own coordinate space here and hands its viewport height down.
    /// A no-op on macOS 14+.
    @MainActor
    func scrollEdgeBlurViewport() -> some View {
        modifier(ScrollEdgeBlurViewport())
    }
}

@MainActor
private struct ScrollEdgeBlur: ViewModifier {
    func body(content: Content) -> some View {
        // Captured up front: `visualEffect`'s closure runs off the main actor.
        let topZone = SettingsMetrics.headerFadeHeight
        let topRadius = SettingsMetrics.headerScrollBlurRadius
        let bottomZone = SettingsMetrics.footerFadeHeight
        let bottomRadius = SettingsMetrics.footerScrollBlurRadius

        if #available(macOS 14.0, *) {
            // One expression: Swift 5.9 can't infer this closure's opaque result type across multiple statements.
            content.visualEffect { effect, proxy in
                effect.blur(radius: scrollEdgeBlurRadius(
                    midY: proxy.frame(in: NamedCoordinateSpace.scrollView(axis: .vertical)).midY,
                    viewportHeight: proxy.bounds(of: NamedCoordinateSpace.scrollView(axis: .vertical))?.height,
                    topZone: topZone, topRadius: topRadius,
                    bottomZone: bottomZone, bottomRadius: bottomRadius
                ))
            }
        } else {
            content.modifier(ScrollEdgeBlurFallback(
                topZone: topZone, topRadius: topRadius,
                bottomZone: bottomZone, bottomRadius: bottomRadius
            ))
        }
    }
}

/// The blur for a row whose center sits at `midY` in its scroll view's viewport (`nil` height: not in one, so no
/// bottom zone). A free function, so it's nonisolated and `visualEffect`'s off-main closure can call it.
private func scrollEdgeBlurRadius(
    midY: CGFloat,
    viewportHeight: CGFloat?,
    topZone: CGFloat, topRadius: CGFloat,
    bottomZone: CGFloat, bottomRadius: CGFloat
) -> CGFloat {
    // Distance into each zone as 0…1, measured from the row's center.
    let topT = min(max((topZone - midY) / topZone, 0), 1)
    var bottomT: CGFloat = 0
    if let viewportHeight {
        let distanceFromBottom = viewportHeight - midY
        bottomT = min(max((bottomZone - distanceFromBottom) / bottomZone, 0), 1)
    }

    // Smoothstep, so the blur eases in rather than kicking on.
    func eased(_ t: CGFloat) -> CGFloat { t * t * (3 - 2 * t) }
    return max(topRadius * eased(topT), bottomRadius * eased(bottomT))
}

// MARK: - Ventura fallback

/// Ventura port: `visualEffect` (a per-frame, geometry-driven effect that never touches view state) is macOS 14+.
/// On 13 each row measures its center in the page scroll view's named coordinate space with a background
/// `GeometryReader`, and keeps the resulting radius in `@State`. Only a change of radius re-renders the row, so rows
/// resting between the two zones (radius 0) stay idle while the page scrolls; rows inside a zone re-blur each frame,
/// as upstream's do.
@MainActor
private struct ScrollEdgeBlurFallback: ViewModifier {
    let topZone: CGFloat
    let topRadius: CGFloat
    let bottomZone: CGFloat
    let bottomRadius: CGFloat

    @Environment(\.scrollEdgeViewportHeight) private var viewportHeight
    @State private var midY: CGFloat?

    func body(content: Content) -> some View {
        let radius = midY.map {
            scrollEdgeBlurRadius(
                midY: $0, viewportHeight: viewportHeight,
                topZone: topZone, topRadius: topRadius,
                bottomZone: bottomZone, bottomRadius: bottomRadius
            )
        } ?? 0
        content
            // A nested `scrollEdgeBlur()` inside this content measures (and blurs) itself; keep its reading from
            // reaching this row's `onPreferenceChange`.
            .transformPreference(ScrollEdgeRowMidYKey.self) { $0 = nil }
            .blur(radius: radius)
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: ScrollEdgeRowMidYKey.self,
                        value: proxy.frame(in: .named(ScrollEdgeBlurSpace.name)).midY
                    )
                }
            }
            .onPreferenceChange(ScrollEdgeRowMidYKey.self) { newMidY in
                guard let newMidY else { return }
                // Re-render only when the blur this produces actually changes.
                let old = midY.map {
                    scrollEdgeBlurRadius(
                        midY: $0, viewportHeight: viewportHeight,
                        topZone: topZone, topRadius: topRadius,
                        bottomZone: bottomZone, bottomRadius: bottomRadius
                    )
                }
                let new = scrollEdgeBlurRadius(
                    midY: newMidY, viewportHeight: viewportHeight,
                    topZone: topZone, topRadius: topRadius,
                    bottomZone: bottomZone, bottomRadius: bottomRadius
                )
                if old != new { midY = newMidY }
            }
    }
}

/// Ventura port: see `scrollEdgeBlurViewport()`.
@MainActor
private struct ScrollEdgeBlurViewport: ViewModifier {
    @State private var height: CGFloat?

    func body(content: Content) -> some View {
        if #available(macOS 14.0, *) {
            content
        } else {
            content
                .environment(\.scrollEdgeViewportHeight, height)
                // Applied to the scroll view itself, so its origin stays at the top of the visible viewport while
                // the rows inside scroll — the same frame `.scrollView(axis:)` reports on macOS 14.
                .coordinateSpace(name: ScrollEdgeBlurSpace.name)
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(key: ScrollEdgeViewportHeightKey.self, value: proxy.size.height)
                    }
                }
                .onPreferenceChange(ScrollEdgeViewportHeightKey.self) { height = $0 }
        }
    }
}

private enum ScrollEdgeBlurSpace {
    static let name = "glance.settings.scrollEdgeBlur"
}

private struct ScrollEdgeRowMidYKey: PreferenceKey {
    static var defaultValue: CGFloat? { nil }
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        value = value ?? nextValue()
    }
}

private struct ScrollEdgeViewportHeightKey: PreferenceKey {
    static var defaultValue: CGFloat? { nil }
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        value = value ?? nextValue()
    }
}

private struct ScrollEdgeViewportHeightEnvironmentKey: EnvironmentKey {
    static var defaultValue: CGFloat? { nil }
}

private extension EnvironmentValues {
    /// The enclosing page scroll view's viewport height (Ventura fallback only); `nil` outside one.
    var scrollEdgeViewportHeight: CGFloat? {
        get { self[ScrollEdgeViewportHeightEnvironmentKey.self] }
        set { self[ScrollEdgeViewportHeightEnvironmentKey.self] = newValue }
    }
}
