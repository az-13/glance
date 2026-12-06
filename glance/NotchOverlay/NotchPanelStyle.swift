//
//  NotchPanelStyle.swift
//  glance
//
//  Which silhouette the overlay panel wears on a given screen — passed down
//  through the environment so onboarding's step views can adapt without a parameter.
//

import SwiftUI

enum NotchPanelStyle {
    /// Inverted top corners, flush with the screen's top edge.
    case notch
    /// Fully-rounded pill / floating rounded rectangle, detached from the edge.
    case pill
}

// Ventura port: a hand-written `EnvironmentKey` — the `@Entry` macro this replaces needs the macOS 15 SDK. Same key, same
// `.notch` default, same `\.notchPanelStyle` key path.
private struct NotchPanelStyleKey: EnvironmentKey {
    static let defaultValue: NotchPanelStyle = .notch
}

extension EnvironmentValues {
    var notchPanelStyle: NotchPanelStyle {
        get { self[NotchPanelStyleKey.self] }
        set { self[NotchPanelStyleKey.self] = newValue }
    }
}
