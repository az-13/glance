//
//  UpdaterController.swift
//  glance
//
//  Ventura/Intel port: Sparkle auto-updates are disabled. Upstream's update feed ships macOS 15-only builds, so letting
//  Sparkle install them would replace this port with an app that can't launch here. The type keeps its original surface so
//  the rest of the app compiles unchanged; every operation is a no-op and `canCheckForUpdates` stays false.
//

import Foundation
import Combine

@MainActor
final class UpdaterController: ObservableObject {
    /// Always false in the port: there is no compatible update feed to check.
    @Published private(set) var canCheckForUpdates = false

    /// Kept for the About page's toggle; has no effect.
    @Published var automaticallyChecksForUpdates = false

    /// Never presents any UI.
    var isPresentingUpdateUI: Bool { false }

    init() {}

    func start() {}

    func checkForUpdates() {}
}
