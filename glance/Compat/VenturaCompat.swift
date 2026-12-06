//
//  VenturaCompat.swift
//  glance
//
//  Shared back-ports for the macOS 13 (Ventura) / Xcode 15 port. Upstream targets macOS 15+ and builds with Xcode 26;
//  everything here stands in for an API that is newer than macOS 13 or missing from the macOS 14 SDK, keeping the original
//  call sites as close to unchanged as possible. On macOS 14+ each shim defers to the system API where one exists.
//

import SwiftUI
import AppKit
import Combine

// MARK: - MainActor.assumeIsolated (macOS 14)

extension MainActor {
    /// Back-port of `MainActor.assumeIsolated(_:)`: runs `operation` synchronously, trapping if not on the main thread.
    /// A `@MainActor` closure and a nonisolated one share a calling convention, so the cast below is the same thing the
    /// standard library does internally once the isolation check has passed.
    @_unavailableFromAsync
    static func assumeIsolatedCompat<T>(
        _ operation: @MainActor () throws -> T,
        file: StaticString = #fileID,
        line: UInt = #line
    ) rethrows -> T {
        if #available(macOS 14.0, *) {
            return try MainActor.assumeIsolated(operation, file: file, line: line)
        }
        dispatchPrecondition(condition: .onQueue(.main))
        return try withoutActuallyEscaping(operation) { escapable in
            try unsafeBitCast(escapable, to: (() throws -> T).self)()
        }
    }
}

// MARK: - onChange(of:initial:_:) (macOS 14)

extension View {
    /// Back-port of the two-parameter `onChange(of:initial:_:)`: `action` receives the old and new values.
    @ViewBuilder
    func onChangeCompat<V: Equatable>(
        of value: V,
        initial: Bool = false,
        _ action: @escaping (_ oldValue: V, _ newValue: V) -> Void
    ) -> some View {
        if #available(macOS 14.0, *) {
            onChange(of: value, initial: initial, action)
        } else {
            modifier(OnChangeCompatModifier(value: value, initial: initial, action: action))
        }
    }

    /// Back-port of the zero-parameter `onChange(of:initial:_:)`.
    func onChangeCompat<V: Equatable>(
        of value: V,
        initial: Bool = false,
        _ action: @escaping () -> Void
    ) -> some View {
        onChangeCompat(of: value, initial: initial) { _, _ in action() }
    }
}

private struct OnChangeCompatModifier<V: Equatable>: ViewModifier {
    let value: V
    let initial: Bool
    let action: (V, V) -> Void

    func body(content: Content) -> some View {
        content
            // The capture list snapshots the value from the render that installed this closure — SwiftUI invokes the
            // previous render's closure on change, so `old` is the pre-change value (Apple's documented pattern).
            .onChange(of: value) { [value] newValue in
                action(value, newValue)
            }
            .onAppear {
                if initial { action(value, value) }
            }
    }
}

// MARK: - NSApplication.activate() (macOS 14)

extension NSApplication {
    /// `activate()` is macOS 14+; Ventura only has the (later deprecated) `activate(ignoringOtherApps:)`.
    func activateCompat() {
        if #available(macOS 14.0, *) {
            activate()
        } else {
            activate(ignoringOtherApps: true)
        }
    }
}

// MARK: - Display link (NSView.displayLink(target:selector:), macOS 14)

/// Minimal stand-in for `CADisplayLink` on macOS 13: a `CVDisplayLink` that calls `onFrame` on the main thread once per
/// display refresh. `timestamp` / `targetTimestamp` / `duration` mirror `CADisplayLink`'s (seconds, `CACurrentMediaTime`
/// timebase). Call `invalidate()` to stop; it is also stopped on deinit.
@MainActor
final class DisplayLinkCompat {
    private(set) var timestamp: CFTimeInterval = CACurrentMediaTime()
    private(set) var targetTimestamp: CFTimeInterval = CACurrentMediaTime()
    private(set) var duration: CFTimeInterval = 1.0 / 60.0

    private var link: CVDisplayLink?
    private let onFrame: (DisplayLinkCompat) -> Void
    /// Coalesces callbacks: the CVDisplayLink thread never queues a second main-thread hop while one is pending.
    private let pending = PendingFlag()

    init(onFrame: @escaping (DisplayLinkCompat) -> Void) {
        self.onFrame = onFrame
        var newLink: CVDisplayLink?
        CVDisplayLinkCreateWithActiveCGDisplays(&newLink)
        guard let newLink else { return }
        link = newLink
        let refresh = CVDisplayLinkGetNominalOutputVideoRefreshPeriod(newLink)
        if refresh.timeScale > 0, refresh.timeValue > 0 {
            duration = Double(refresh.timeValue) / Double(refresh.timeScale)
        }
        let box = Unmanaged.passUnretained(self).toOpaque()
        CVDisplayLinkSetOutputCallback(newLink, { _, _, _, _, _, context -> CVReturn in
            guard let context else { return kCVReturnSuccess }
            let target = Unmanaged<DisplayLinkCompat>.fromOpaque(context).takeUnretainedValue()
            guard target.pending.trySet() else { return kCVReturnSuccess }
            DispatchQueue.main.async {
                target.pending.clear()
                target.fire()
            }
            return kCVReturnSuccess
        }, box)
        CVDisplayLinkStart(newLink)
    }

    deinit {
        if let link { CVDisplayLinkStop(link) }
    }

    private func fire() {
        guard link != nil else { return }
        let now = CACurrentMediaTime()
        timestamp = now
        targetTimestamp = now + duration
        onFrame(self)
    }

    func invalidate() {
        if let link { CVDisplayLinkStop(link) }
        link = nil
    }
}

private final class PendingFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var isSet = false
    func trySet() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if isSet { return false }
        isSet = true
        return true
    }
    func clear() {
        lock.lock(); isSet = false; lock.unlock()
    }
}
