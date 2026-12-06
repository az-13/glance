//
//  AboutSettingsPage.swift
//  glance
//

import SwiftUI
import AppKit

@MainActor
struct AboutSettingsPage: View {
    @ObservedObject var updater: UpdaterController
    /// Only written (`isDebugSectionRevealed`), never read in `body`, so it needs no observation.
    let environment: AppEnvironment

    /// Secret-tap state for revealing the Debug/Face Lab sidebar section —
    /// see `AppEnvironment.isDebugSectionRevealed`. A pause over a second
    /// resets the count, so this requires 5 *consecutive* taps.
    @State private var iconTapCount = 0
    @State private var lastTapDate: Date?
    private let requiredTapCount = 5
    private let tapResetInterval: TimeInterval = 1.0

    /// Set once "Clear" has been held down — the popup is the second, final ask.
    @State private var isConfirmingClear = false

    private var versionString: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.rowSpacing) {
            header
            updatesGroup
            creditsSection
            SettingsGroup {
                SettingsRowContent(title: "Clear all data") {
                    HoldToConfirmButton(title: "Clear") {
                        withAnimation(SettingsMetrics.popupAnimation) { isConfirmingClear = true }
                    }
                }
            }
        }
        .clearAllDataPopup(isPresented: $isConfirmingClear)
    }

    private var header: some View {
        VStack(spacing: 2) {
            Image("appicon")
                .resizable()
                .frame(width: 80, height: 80)
                .padding(.top, 16)
                .padding(.bottom, 8)
                .contentShape(Rectangle())
                .onTapGesture { handleIconTap() }

            Text("Glance")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(SettingsMetrics.textPrimary)

            Text(versionString)
                .font(.system(size: 12))
                .foregroundStyle(SettingsMetrics.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 16)
    }

    /// Ventura port: Sparkle is removed (upstream's update feed only ships macOS 15 builds), so upstream's "Check for
    /// Updates" button and "Automatically check" switch would do nothing here. They're replaced by a link to this fork,
    /// where new versions are built from source, and feedback goes to the fork's issues rather than upstream's page.
    private static let forkURL = URL(string: "https://github.com/az-13/glance")!
    private static let forkIssuesURL = URL(string: "https://github.com/az-13/glance/issues")!

    private var updatesGroup: some View {
        SettingsGroup {
            SettingsActionRowContent(
                title: "Get the latest version",
                buttonTitle: "GitHub"
            ) {
                NSWorkspace.shared.open(Self.forkURL)
            }

            SettingsGroupDivider()

            SettingsActionRowContent(
                title: "Send Feedback",
                buttonTitle: "Send"
            ) {
                NSWorkspace.shared.open(Self.forkIssuesURL)
            }
        }
    }

    private var creditsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsSectionTitle(text: "Credits")
            SettingsGroup {
                ForEach(Array(Self.credits.enumerated()), id: \.element.name) { index, credit in
                    if index > 0 { SettingsGroupDivider() }
                    CreditRow(credit: credit)
                }
            }
        }
    }

    private static let credits: [Credit] = [
        Credit(name: "The Boring Notch", note: "For the notch window physics.", icon: "CreditBoringNotch",
               url: URL(string: "https://github.com/TheBoredTeam/boring.notch")!),
        Credit(name: "InsightFace", note: "The ArcFace model doing the recognition.", icon: "CreditInsightFace",
               url: URL(string: "https://github.com/deepinsight/insightface")!),
        Credit(name: "Alcove", note: "Big design inspiration.", icon: "CreditAlcove",
               url: URL(string: "https://tryalcove.com")!),
    ]

    private func handleIconTap() {
        let now = Date()
        if let lastTapDate, now.timeIntervalSince(lastTapDate) > tapResetInterval {
            iconTapCount = 0
        }
        lastTapDate = now
        iconTapCount += 1
        guard iconTapCount >= requiredTapCount else { return }
        iconTapCount = 0
        environment.isDebugSectionRevealed = true
    }
}

// MARK: - Credits

private struct Credit {
    let name: String
    let note: String
    /// Asset-catalog image of the project's app icon or logo.
    let icon: String
    let url: URL
}

/// The whole row opens the project's page, with an outbound arrow marking it as a link.
@MainActor
private struct CreditRow: View {
    let credit: Credit

    var body: some View {
        Button {
            NSWorkspace.shared.open(credit.url)
        } label: {
            // `SettingsRowContent`'s layout and metrics, with the project's icon leading.
            HStack(spacing: 10) {
                Image(credit.icon)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 30, height: 30)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(credit.name)
                        .font(SettingsMetrics.rowFont)
                        .foregroundStyle(SettingsMetrics.textPrimary)
                    Text(credit.note)
                        .font(.system(size: 11))
                        .foregroundStyle(SettingsMetrics.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(SettingsMetrics.textSecondary)
            }
            .padding(.horizontal, SettingsMetrics.rowHorizontalInset)
            .frame(minHeight: SettingsMetrics.rowHeight)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            .scrollEdgeBlur()
        }
        .buttonStyle(.plain)
        .help(credit.url.absoluteString)
    }
}

// MARK: - Clear all data popup

extension View {
    /// The "Clear all data" confirmation, shared by About's row and the locked pages' recovery button
    /// (`GlanceOffStateView`), so wiping everything always asks the same way.
    @MainActor
    func clearAllDataPopup(isPresented: Binding<Bool>) -> some View {
        settingsPopup(isPresented: isPresented) {
            ClearAllDataPopup(
                onCancel: { withAnimation(SettingsMetrics.popupAnimation) { isPresented.wrappedValue = false } },
                onConfirm: { GlanceDataReset.clearAllDataAndRelaunch() }
            )
        }
    }
}

/// The final ask after "Clear" has been held: what's about to go — one tile
/// each, wearing the matching tab's icon — then Go back beside a red Clear.
/// Deliberately no default-action shortcut, so Return can't wipe everything
/// by reflex.
@MainActor
private struct ClearAllDataPopup: View {
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 14) {
                DrawOnSymbol(name: "square.stack.3d.up.fill")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(SettingsMetrics.textPrimary)
                // Broken by hand so the lines split evenly rather than
                // leaving "all Glance data?" to wrap wherever it falls.
                Text("Are you sure you want\nto clear all Glance data?")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(SettingsMetrics.textPrimary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 6)

            HStack(spacing: 8) {
                ClearedDataTile(icon: SettingsTab.yourFace.icon, title: "Face data")
                ClearedDataTile(icon: SettingsTab.password.icon, title: "Password")
                ClearedDataTile(icon: SettingsTab.general.icon, title: "Settings")
            }
            // Keeps the tiles one shared height whatever their labels.
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                popupButton("Go back", fill: SettingsMetrics.neutralButtonFill,
                            foreground: SettingsMetrics.textPrimary, action: onCancel)
                popupButton("Clear", fill: SettingsMetrics.destructiveFill,
                            foreground: .white, action: onConfirm)
            }
        }
    }
}

private extension ClearAllDataPopup {
    /// The popup's two equal-width capsule buttons.
    func popupButton(_ title: String, fill: Color, foreground: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(foreground)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(Capsule().fill(fill))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// An SF Symbol that draws itself on (SF Symbols 7's Draw On) once it's on
/// screen. Fresh state each time the popup opens, so it redraws every time.
/// Before macOS 26 it's simply shown.
// Ventura port: the Draw On effect (`.symbolEffect(.drawOn)`, macOS 26) isn't in the macOS 14 SDK this port builds
// against, so the symbol is always simply shown — upstream's own behaviour before macOS 26.
@MainActor
private struct DrawOnSymbol: View {
    let name: String

    var body: some View {
        Image(systemName: name)
    }
}

/// One thing "Clear" removes: its tab's glyph over a short label, on a
/// row-styled tile.
@MainActor
private struct ClearedDataTile: View {
    let icon: SettingsTabIcon
    let title: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(spacing: 8) {
            glyph
                .foregroundStyle(SettingsMetrics.textPrimary)
                .frame(height: 22)
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(SettingsMetrics.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(shape.fill(SettingsMetrics.rowColor))
        .overlay(shape.strokeBorder(SettingsMetrics.rowBorder, lineWidth: SettingsMetrics.rowBorderWidth))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var glyph: some View {
        switch icon {
        case .system(let name):
            Image(systemName: name)
                .font(.system(size: 18, weight: .medium))
        case .asset(let name):
            Image(name)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 20, height: 20)
        }
    }
}
