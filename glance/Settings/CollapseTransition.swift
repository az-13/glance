//
//  CollapseTransition.swift
//  glance
//
//  A list row leaving (or arriving): it blurs and fades while its height
//  closes to nothing, so the rows below glide up into the space instead of
//  jumping. Driven by whatever animation the removal runs in — use
//  `SettingsMetrics.rowTransitionAnimation`. Arriving rows play it in reverse.
//

import SwiftUI

extension AnyTransition {
    /// Blur + fade + height collapse. See `CollapseTransition`.
    @MainActor
    static var collapseBlur: AnyTransition {
        if #available(macOS 14.0, *) {
            return AnyTransition(CollapseTransition())
        }
        // Ventura port: the `Transition` protocol is macOS 14+. The same three effects as an animatable modifier pair,
        // interpolated by one `progress` value (0 hidden … 1 shown), look and time identically.
        return .modifier(
            active: CollapseBlurModifier(progress: 0),
            identity: CollapseBlurModifier(progress: 1)
        )
    }
}

@available(macOS 14.0, *)
// Ventura port: not `@MainActor` — Swift 5.9 has no isolated conformances, and this value type touches no main-actor
// state, so it stays nonisolated to satisfy `Transition`'s nonisolated requirements (SwiftUI only calls it on main).
struct CollapseTransition: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        let isShown = phase.isIdentity
        HeightFractionLayout(fraction: isShown ? 1 : 0) {
            content
                .blur(radius: isShown ? 0 : SettingsMetrics.rowTransitionBlur)
                .opacity(isShown ? 1 : 0)
        }
        // The row keeps its full height inside; only the slot it occupies
        // shrinks, so it's cut off from the bottom up rather than squashed.
        .clipped()
    }
}

/// Ventura port: `CollapseTransition` for macOS 13, as an `AnyTransition.modifier` pair. `progress` is the modifier's
/// `animatableData`, so the removal's animation drives blur, fade and slot height together, frame by frame.
// Ventura port: not `@MainActor` — Swift 5.9 has no isolated conformances, and this value type touches no main-actor
// state, so it stays nonisolated to satisfy `Animatable`'s nonisolated requirements (SwiftUI only calls it on main).
private struct CollapseBlurModifier: ViewModifier, Animatable {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let shown = min(max(progress, 0), 1)
        HeightFractionLayout(fraction: shown) {
            content
                .blur(radius: (1 - shown) * SettingsMetrics.rowTransitionBlur)
                .opacity(Double(shown))
        }
        // The row keeps its full height inside; only the slot it occupies
        // shrinks, so it's cut off from the bottom up rather than squashed.
        .clipped()
    }
}

/// Reports `fraction` of its child's natural height while laying the child
/// out at full height, pinned to the top. Animatable, so the slot closes
/// smoothly and everything after it follows frame by frame.
// Ventura port: not `@MainActor` — Swift 5.9 has no isolated conformances, and this value type touches no main-actor
// state, so it stays nonisolated to satisfy `Layout`'s nonisolated requirements (SwiftUI only calls it on main).
private struct HeightFractionLayout: Layout {
    var fraction: CGFloat

    var animatableData: CGFloat {
        get { fraction }
        set { fraction = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let size = child.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: size.width, height: size.height * min(max(fraction, 0), 1))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first else { return }
        let size = child.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
        child.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: size.height)
        )
    }
}
