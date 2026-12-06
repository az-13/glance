//
//  OnboardingStepViews.swift
//  glance
//
//  The screens of the notch-hosted onboarding flow. Each fills whatever panel size
//  OnboardingController reports for its step — sizing itself is the notch window's job.
//

import SwiftUI
import AppKit

// MARK: - 1. Intro

@MainActor
struct IntroStepView: View {
    let controller: OnboardingController

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Glance")
                    .font(GlanceTheme.Font.title)
                    .foregroundStyle(GlanceTheme.textPrimary)
                Text("Face Unlock for Mac")
                    .font(GlanceTheme.Font.button)
                    .foregroundStyle(GlanceTheme.textSecondary)

                Spacer(minLength: 12)

                PillButton(title: "Next") {
                    controller.advance()
                }
            }
            .padding(.leading, 4)
            Spacer(minLength: 4)
            GlanceLogoView()
                .frame(width: 106, height: 106)
                .padding(.top, 4)
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(GlanceTheme.panel)
        .onAppear {
            controller.playIntroSweepIfNeeded()
        }
    }
}

@MainActor
private struct GlanceLogoView: View {
    var body: some View {
        // Video already bakes in its own white rounded-card background — no extra chrome needed.
        LoopingVideoView(resourceName: "logoanimation")
    }
}

// MARK: - 2. Permissions

@MainActor
struct PermissionsStepView: View {
    // Ventura port: observed explicitly (plain `let` under Observation) — reads the live
    // permission state the controller polls.
    @ObservedObject var controller: OnboardingController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Permissions")
                .font(GlanceTheme.Font.title)
                .foregroundStyle(GlanceTheme.textPrimary)
                .padding(.leading, 4)

            // Spacer(minLength: 0)

            PermissionRow(
                title: "Accessibility",
                detail: "Allow Glance to unlock your Mac",
                granted: controller.accessibilityGranted
            ) { controller.grantAccessibility() }

            PermissionRow(
                title: "Camera",
                detail: "Allow Glance to recognize your face",
                granted: controller.cameraPermission == .granted
            ) { controller.grantCamera() }

            // Spacer(minLength: 0)

            HStack(spacing: 10) {
                PillButton(title: "Back", style: .secondary) {
                    controller.back()
                }
                PillButton(title: "Next", isEnabled: controller.bothPermissionsGranted) {
                    controller.advance()
                }
            }
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(GlanceTheme.panel)
    }
}

// MARK: - 3. Security notice

@MainActor
struct SecurityNoticeStepView: View {
    let controller: OnboardingController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(GlanceTheme.textPrimary)
                .padding(.top, 25)
                .padding(.leading, 4)

            Text("Glance is not as secure as Apple's FaceID or TouchID.")
                .font(GlanceTheme.Font.title)
                .foregroundStyle(GlanceTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 4)

            Text("It uses your Mac's standard webcam and is designed for convenience, not high-security authentication.")
                .font(GlanceTheme.Font.passwordCaption)
                .foregroundStyle(GlanceTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 4)
                .padding(.bottom, 10)

            HStack(spacing: 10) {
                if controller.isPostUpdateNotice {
                    // Declining isn't a real option here — see `declinePostUpdateNotice()`.
                    PillButton(title: "No thanks", style: .secondary) {
                        controller.declinePostUpdateNotice()
                    }
                } else {
                    PillButton(title: "Back", style: .secondary) {
                        controller.back()
                    }
                }
                PillButton(title: "I understand", isDefault: true) {
                    controller.advance()
                }
            }
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(GlanceTheme.panel)
    }
}

// MARK: - 4. Pre set-up

@MainActor
struct PreSetupStepView: View {
    let controller: OnboardingController

    var body: some View {
        VStack(spacing: 2) {
            HStack(alignment: .top, spacing: 2) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Set up Face\nRecognition")
                        .font(GlanceTheme.Font.title)
                        .foregroundStyle(GlanceTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("Follow the directions\nshown on the screen")
                        .font(GlanceTheme.Font.button)
                        .foregroundStyle(GlanceTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 10)
                .padding(.leading, 4)
                Spacer(minLength: 0)
                UnlockGlyphView()
                    .frame(width: 120, height: 120)
            }
            Spacer(minLength: 4)

            HStack(spacing: 10) {
                PillButton(title: "Back", style: .secondary) {
                    controller.back()
                }
                PillButton(title: "Next") {
                    controller.advance()
                }
            }
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(GlanceTheme.panel)
    }
}

@MainActor
private struct UnlockGlyphView: View {
    var body: some View {
        LoopingVideoView(resourceName: "idleanimation")
    }
}

// MARK: - 5. Select camera

@MainActor
struct SelectCameraStepView: View {
    // Ventura port: observed explicitly (plain `let` under Observation) — reads `cameraDevices`.
    @ObservedObject var controller: OnboardingController
    /// Ventura port: `controller.cameraSelectionLabel` reads `GlanceSettings.shared.defaultCameraID`,
    /// which Observation tracked through the computed property. Observing the settings object here
    /// keeps the pill's label following a pick (`selectCamera(id:)` writes only that setting).
    @ObservedObject private var settings = GlanceSettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Select camera")
                .font(GlanceTheme.Font.title)
                .foregroundStyle(GlanceTheme.textPrimary)
                .padding(.leading, 4)
                .padding(.top, 14)

            Text("Used for Face enrollment and for unlocking your Mac")
                .font(GlanceTheme.Font.passwordCaption)
                .foregroundStyle(GlanceTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 4)

            Spacer(minLength: 2)

            CameraSelectionPill(
                label: controller.cameraSelectionLabel,
                devices: controller.cameraDevices
            ) { id in
                controller.selectCamera(id: id)
            }

            Spacer(minLength: 4)

            HStack(spacing: 10) {
                PillButton(title: "Back", style: .secondary) {
                    controller.back()
                }
                PillButton(title: "Next") {
                    controller.advance()
                }
            }
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(GlanceTheme.panel)
        .onAppear {
            controller.refreshCameraDevices()
            controller.applyDisplayPinForCameraSelection()
        }
    }
}

// MARK: - 6-8. Guided enrollment (camera + tick ring + camera-complete)

@MainActor
struct EnrollStepView: View {
    // Ventura port: observed explicitly (plain `let` under Observation) — reads the reveal,
    // instruction, too-far and finish state.
    @ObservedObject var controller: OnboardingController
    @Environment(\.notchPanelStyle) private var style
    @State private var hasAppeared = false

    /// Text and grey ring are on screen (and sharp).
    private var introShown: Bool { hasAppeared && controller.guideVisible }

    /// The idle animation fills the ring until the camera is ready to take its place.
    private var showsIdleAnimation: Bool { introShown && !controller.cameraRevealed }

    var body: some View {
        ZStack(alignment: .top) {
            cameraCluster
                .padding(.top, cameraTopPadding)

            instructionLabel
                .padding(.horizontal, OnboardingMetrics.enrollInstructionHorizontalPadding)
                .padding(.bottom, OnboardingMetrics.enrollInstructionBottomPadding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { hasAppeared = true }
        .overlay(alignment: .topTrailing) {
            if showsCloseButton {
                EnrollmentCloseButton {
                    controller.back()
                }
                .padding(OnboardingMetrics.enrollCloseButtonEdgePadding)
            }
        }
        .background(GlanceTheme.panel)
    }

    private var showsCloseButton: Bool {
        !controller.enrollmentComplete && !controller.showCheckmark
    }

    private var cameraTopPadding: CGFloat {
        style == .pill
            ? OnboardingMetrics.enrollCameraTopPaddingPill
            : OnboardingMetrics.enrollCameraTopPaddingNotch
    }

    private var cameraCluster: some View {
        ZStack {
            EnrollmentRingView(controller: controller)

            // Fills the ring while the camera starts up in the background, then blurs away
            // as the camera blurs in to take its place. Layered under the grey ring, so the
            // ring always reads on top of the video's edges.
            ZStack {
                if showsIdleAnimation {
                    LoopingVideoView(resourceName: "idleanimation2")
                        .frame(
                            width: OnboardingMetrics.enrollIdleAnimationSize,
                            height: OnboardingMetrics.enrollIdleAnimationSize
                        )
                        // Round, so nothing pokes out past the ring that sits over its edge.
                        .clipShape(Circle())
                        .transition(.modifier(
                            active: BlurFade(radius: OnboardingMetrics.enrollIdleAnimationBlurOut, opacity: 0),
                            identity: BlurFade(radius: 0, opacity: 1)
                        ))
                }
            }
            .animation(
                .easeOut(
                    duration: showsIdleAnimation
                        ? OnboardingMetrics.enrollIntroBlurIn
                        : OnboardingMetrics.enrollIdleAnimationFadeOut
                ),
                value: showsIdleAnimation
            )

            // Marks where the camera sits from the very first frame (around the idle
            // animation), then blurs away as the ticks take over once center is captured.
            Circle()
                .stroke(GlanceTheme.surfaceRaised, lineWidth: OnboardingMetrics.enrollPlaceholderRingWidth)
                .frame(
                    width: OnboardingMetrics.enrollPlaceholderRingDiameter,
                    height: OnboardingMetrics.enrollPlaceholderRingDiameter
                )
                .blur(radius: introShown && !controller.ticksRevealed ? 0 : OnboardingMetrics.enrollPlaceholderRingBlurOut)
                .opacity(introShown && !controller.ticksRevealed ? 1 : 0)
                .animation(
                    .easeOut(duration: OnboardingMetrics.enrollPlaceholderRingFadeOut),
                    value: controller.ticksRevealed
                )
                .animation(.easeOut(duration: OnboardingMetrics.enrollIntroBlurIn), value: introShown)

            CameraPreviewView(session: controller.camera.session, faces: [])
                .frame(
                    width: OnboardingMetrics.cameraCircleDiameter,
                    height: OnboardingMetrics.cameraCircleDiameter
                )
                .clipShape(Circle())
                // Fades in out of a blur as the idle animation blurs away.
                .blur(radius: controller.cameraRevealed ? 0 : OnboardingMetrics.enrollRevealBlurRadius)
                .scaleEffect(controller.cameraRevealed ? 1 : OnboardingMetrics.enrollRevealStartScale)
                .opacity(controller.cameraRevealed ? 1 : 0)
                .animation(
                    .easeOut(duration: OnboardingMetrics.enrollRevealCameraFadeIn)
                        .delay(OnboardingMetrics.enrollRevealCameraDelay),
                    value: controller.cameraRevealed
                )
                // Finish: blurs away as it fades, mirroring how it arrived.
                .blur(radius: controller.cameraPreviewVisible ? 0 : OnboardingMetrics.enrollRevealBlurRadius)
                .opacity(controller.cameraPreviewVisible ? 1 : 0)
                .animation(
                    .easeInOut(duration: OnboardingMetrics.previewFadeOut),
                    value: controller.cameraPreviewVisible
                )
                .overlay {
                    if controller.isTooFar && controller.cameraRevealed && controller.cameraPreviewVisible && !controller.showCheckmark {
                        EnrollmentTooFarChevron()
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: controller.isTooFar)

            if controller.showCheckmark {
                AnimatedCheckmark(color: GlanceTheme.accent, lineWidth: OnboardingMetrics.completionCheckmarkLineWidth)
                    .frame(
                        width: OnboardingMetrics.completionCheckmarkSize.width,
                        height: OnboardingMetrics.completionCheckmarkSize.height
                    )
                    .transition(.opacity)
                    .padding(.top, 4)
            }
        }
        .frame(
            width: OnboardingMetrics.enrollCameraClusterDiameter,
            height: OnboardingMetrics.enrollCameraClusterDiameter
        )
    }

    private var instructionLabel: some View {
        Text(controller.enrollmentInstruction)
            .font(GlanceTheme.Font.instruction)
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
            .id(controller.enrollmentInstruction)
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.2), value: controller.enrollmentInstruction)
            .blur(radius: introShown ? 0 : OnboardingMetrics.enrollIntroBlurRadius)
            .opacity(introShown ? 1 : 0)
            .animation(
                .easeOut(
                    duration: introShown
                        ? OnboardingMetrics.enrollIntroBlurIn
                        : OnboardingMetrics.enrollInstructionFadeOut
                ),
                value: introShown
            )
    }
}

/// Blur + fade as one transition state, for views that should arrive and leave soft.
@MainActor
private struct BlurFade: ViewModifier {
    let radius: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content.blur(radius: radius).opacity(opacity)
    }
}

@MainActor
private struct EnrollmentCloseButton: View {
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(isHovering ? 1 : 0.8))
                .frame(
                    width: OnboardingMetrics.enrollCloseButtonSize,
                    height: OnboardingMetrics.enrollCloseButtonSize
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel("Close")
    }
}

@MainActor
private struct EnrollmentTooFarChevron: View {
    /// Ventura port: upstream used `.symbolEffect(.bounce.up.byLayer, options: .repeating)`;
    /// symbol effects are macOS 14+, and an indefinitely repeating bounce macOS 15+. This is a
    /// hand-made stand-in: the whole glyph hops up and springs back about once a second. It
    /// can't stagger the two chevrons layer by layer the way `.byLayer` does.
    @State private var isLifted = false

    /// Ventura port: `chevron.up.2` is an SF Symbols 5 (macOS 14+) glyph; on macOS 13
    /// `Image(systemName:)` resolves it to an empty image and nothing is drawn. Below 14,
    /// stack two `chevron.up` glyphs (which do exist) overlapped into the same double chevron.
    /// `.font` / `.foregroundStyle` in `body` apply to the container, so both match.
    @ViewBuilder private var glyph: some View {
        if #available(macOS 14.0, *) {
            Image(systemName: "chevron.up.2")
        } else {
            VStack(spacing: -OnboardingMetrics.enrollTooFarChevronSize * 0.45) {
                Image(systemName: "chevron.up")
                Image(systemName: "chevron.up")
            }
        }
    }

    var body: some View {
        glyph
            .font(.system(size: OnboardingMetrics.enrollTooFarChevronSize, weight: .semibold))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.45), radius: 6, y: 1)
            .scaleEffect(isLifted ? 1.06 : 1, anchor: .bottom)
            .offset(y: isLifted ? -5 : 0)
            .task {
                // Cancelled automatically when the chevron leaves the hierarchy.
                while !Task.isCancelled {
                    withAnimation(.easeOut(duration: 0.16)) { isLifted = true }
                    try? await Task.sleep(for: .milliseconds(160))
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.5)) { isLifted = false }
                    try? await Task.sleep(for: .milliseconds(840))
                }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - 9. Name

/// Asks who was just captured — for a recapture, pre-filled with the existing name so
/// this doubles as rename.
@MainActor
struct NameStepView: View {
    // Ventura port: `@Bindable` → `@ObservedObject`; `$controller.pendingName` still binds.
    @ObservedObject var controller: OnboardingController

    private var trimmedName: String {
        controller.pendingName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Name this face")
                .font(GlanceTheme.Font.title)
                .foregroundStyle(GlanceTheme.textPrimary)
                .padding(.leading, 4)

            Text("Used to tell enrolled faces apart when more than one person is set up on this Mac.")
                .font(GlanceTheme.Font.passwordCaption)
                .foregroundStyle(GlanceTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 4)

            Spacer(minLength: 2)

            PillTextField(placeholder: "Enter a name...", text: $controller.pendingName, autofocus: true) {
                controller.confirmName()
            }

            if let error = controller.nameError {
                Text(error)
                    .font(GlanceTheme.Font.rowDetail)
                    .foregroundStyle(GlanceTheme.statusDenied)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                PillButton(title: "Back", style: .secondary) {
                    controller.back()
                }
                PillButton(title: controller.nameStepPrimaryTitle, isEnabled: !trimmedName.isEmpty, isDefault: true) {
                    controller.confirmName()
                }
            }
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(GlanceTheme.panel)
    }
}

// MARK: - 10. Password

@MainActor
struct PasswordStepView: View {
    // Ventura port: observed explicitly (plain `let` under Observation) — reads
    // `isSavingPassword` / `passwordError`.
    @ObservedObject var controller: OnboardingController

    @State private var password = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Enter your password")
                .font(GlanceTheme.Font.title)
                .foregroundStyle(GlanceTheme.textPrimary)
                .padding(.leading, 4)

            Text("Your password is required to unlock your Mac. It is encrypted and securely stored on your device. Glance works entirely offline, so your password never leaves your Mac.")
                .font(GlanceTheme.Font.passwordCaption)
                .foregroundStyle(GlanceTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 4)

            Spacer(minLength: 2)

            PillSecureField(placeholder: "Enter password...", text: $password, autofocus: true) {
                guard !password.isEmpty, !controller.isSavingPassword else { return }
                Task { _ = await controller.finish(password: password) }
            }

            if let error = controller.passwordError {
                Text(error)
                    .font(GlanceTheme.Font.rowDetail)
                    .foregroundStyle(GlanceTheme.statusDenied)
            }

            // Spacer(minLength: 0)

            HStack(spacing: 10) {
                PillButton(title: "Back", style: .secondary) {
                    controller.back()
                }
                PillButton(
                    title: controller.isSavingPassword ? "Saving…" : "Confirm",
                    isEnabled: !password.isEmpty && !controller.isSavingPassword,
                    isDefault: true
                ) {
                    Task { _ = await controller.finish(password: password) }
                }
            }
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(GlanceTheme.panel)
    }
}

// MARK: - 11. Liveness

/// Picks the liveness strength right after setup is saved. Writes straight through to
/// `GlanceSettings`, so whatever is selected when the user continues (or quits) is the
/// setting.
@MainActor
struct LivenessStepView: View {
    let controller: OnboardingController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Liveness detection")
                .font(GlanceTheme.Font.title)
                .foregroundStyle(GlanceTheme.textPrimary)
                .padding(.leading, 4)

            Text("Checks that you're a live person, not a photo. May increase unlock time. Light includes basic protection. Heavy requires you to blink or slightly move your head.")
                .font(GlanceTheme.Font.passwordCaption)
                .foregroundStyle(GlanceTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 4)

            Spacer(minLength: 2)

            OnboardingLivenessPicker()
                .padding(.horizontal, 4)

            Spacer(minLength: 4)

            HStack(spacing: 10) {
                PillButton(title: "Back", style: .secondary) {
                    controller.back()
                }
                PillButton(title: "Continue", isDefault: true) {
                    controller.advance()
                }
            }
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(GlanceTheme.panel)
    }
}

/// Settings' `LivenessModePicker` tiles plus an "Off" tile. Off is the same switch as
/// Settings' "Liveness detection" toggle; Light/Heavy also turn that switch back on.
@MainActor
private struct OnboardingLivenessPicker: View {
    // Ventura port: `@Bindable` → `@ObservedObject` (GlanceSettings is an ObservableObject).
    @ObservedObject private var settings = GlanceSettings.shared

    private enum Option: CaseIterable, Identifiable {
        case off, light, heavy

        var id: Self { self }

        var title: String {
            switch self {
            case .off: return "Off"
            case .light: return LivenessMode.light.title
            case .heavy: return LivenessMode.heavy.title
            }
        }

        /// Light/Heavy match `LivenessModePicker`'s icons.
        var iconName: String {
            switch self {
            case .off: return "xmark.circle.fill"
            case .light: return "sun.min.fill"
            case .heavy: return "sun.max.fill"
            }
        }
    }

    private var selection: Option {
        guard settings.livenessChecksEnabled else { return .off }
        switch settings.livenessMode {
        case .light: return .light
        case .heavy: return .heavy
        }
    }

    private func select(_ option: Option) {
        switch option {
        case .off:
            // Leaves `livenessMode` alone, so turning it back on in Settings
            // restores the last strength — same as the Settings toggle.
            settings.livenessChecksEnabled = false
        case .light:
            settings.livenessChecksEnabled = true
            settings.livenessMode = .light
        case .heavy:
            settings.livenessChecksEnabled = true
            settings.livenessMode = .heavy
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: SettingsMetrics.optionItemSpacing) {
            ForEach(Option.allCases) { option in
                let isSelected = selection == option
                SettingsOptionTile(
                    title: option.title,
                    isSelected: isSelected,
                    action: { select(option) },
                    previewHeight: SettingsMetrics.triggerOptionPreviewSize.height
                ) {
                    Image(systemName: option.iconName)
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(SettingsOptionTile<EmptyView>.previewTint(isSelected: isSelected))
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .onboardingOptionTileColors()
    }
}

// MARK: - 12. Animation style

/// Picks the unlock animation. Each tap saves the setting and plays that style's real
/// scan → unlock cycle in the notch, which then hands the panel back to this step.
@MainActor
struct AnimationStyleStepView: View {
    let controller: OnboardingController
    // Ventura port: `@Bindable` → `@ObservedObject` (GlanceSettings is an ObservableObject).
    @ObservedObject private var settings = GlanceSettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Animation style")
                .font(GlanceTheme.Font.title)
                .foregroundStyle(GlanceTheme.textPrimary)
                .padding(.leading, 4)

            Spacer(minLength: 2)

            HStack(alignment: .top, spacing: SettingsMetrics.optionItemSpacing) {
                ForEach(UnlockAnimationStyle.allCases) { style in
                    let isSelected = settings.effectiveUnlockAnimationStyle == style
                    SettingsOptionTile(
                        title: style.title,
                        isSelected: isSelected,
                        action: { selectAndPreview(style) },
                        previewHeight: SettingsMetrics.unlockAnimationOptionPreviewSize.height
                    ) {
                        if style == .none {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16, weight: .regular))
                                .foregroundStyle(SettingsOptionTile<EmptyView>.previewTint(isSelected: isSelected))
                        } else {
                            UnlockAnimationStylePreview(style: style)
                        }
                    }
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 4)
            .onboardingOptionTileColors()

            Spacer(minLength: 4)

            HStack(spacing: 10) {
                PillButton(title: "Back", style: .secondary) {
                    controller.back()
                }
                PillButton(title: "Continue", isDefault: true) {
                    controller.advance()
                }
            }
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(GlanceTheme.panel)
    }

    /// None is Settings' "Show animation" toggle switched off. It keeps the last
    /// Minimal/Original pick so switching back on restores it.
    private func selectAndPreview(_ style: UnlockAnimationStyle) {
        guard style != .none else {
            settings.showUnlockAnimation = false
            return
        }
        settings.showUnlockAnimation = true
        settings.unlockAnimationStyle = style
        NotchOverlayController.shared.previewUnlockAnimationDuringOnboarding(style)
    }
}

// MARK: - 13. Triggers

@MainActor
struct TriggersStepView: View {
    let controller: OnboardingController
    // Ventura port: `@Bindable` → `@ObservedObject`; `$settings.unlockTriggers` still binds.
    @ObservedObject private var settings = GlanceSettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Triggers")
                .font(GlanceTheme.Font.title)
                .foregroundStyle(GlanceTheme.textPrimary)
                .padding(.leading, 4)

            Text("Select multiple options to trigger Glance.")
                .font(GlanceTheme.Font.passwordCaption)
                .foregroundStyle(GlanceTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 4)

            Spacer(minLength: 2)

            HStack(alignment: .top, spacing: SettingsMetrics.optionItemSpacing) {
                UnlockTriggerTiles(selection: $settings.unlockTriggers)
            }
            .padding(.horizontal, 4)
            .onboardingOptionTileColors()

            Spacer(minLength: 4)

            HStack(spacing: 10) {
                PillButton(title: "Back", style: .secondary) {
                    controller.back()
                }
                PillButton(title: "Continue", isDefault: true) {
                    controller.advance()
                }
            }
        }
        .onboardingContentPadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(GlanceTheme.panel)
        // Ventura port: the old/new-value `onChange` is macOS 14+; `onChangeCompat` back-ports it.
        .onChangeCompat(of: settings.unlockTriggers) { oldValue, newValue in
            // Same request Settings makes on first picking "On space". Onboarding already
            // required Accessibility, which covers it, so this is normally a no-op.
            if newValue.contains(.onSpace), !oldValue.contains(.onSpace),
               SpaceKeyMonitor.inputMonitoringAccess != .granted {
                SpaceKeyMonitor.requestInputMonitoringAccess()
            }
        }
    }
}

// Ventura port: `@MainActor` restores upstream's default isolation; every caller is a view body.
@MainActor
extension View {
    /// The notch panel is always black, but the Settings option tiles' colors adapt to
    /// the system appearance — pin them to their dark variants.
    func onboardingOptionTileColors() -> some View {
        environment(\.colorScheme, .dark)
    }
}

// MARK: - 14. Complete

@MainActor
struct CompleteStepView: View {
    var body: some View {
        HStack(spacing: 12) {
            Text("You're all set")
                .font(GlanceTheme.Font.title)
                .foregroundStyle(GlanceTheme.textPrimary)
            Spacer(minLength: 4)
            AnimatedCheckmark(color: .white, lineWidth: 5)
                .frame(width: 20, height: 15)
        }
        .onboardingContentHorizontalPadding()
        .padding(.top, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .background(GlanceTheme.panel)
    }
}
