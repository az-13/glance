<h1 align="center">
  <br>
  <a href="https://tryglance.app"><img src="glance/Assets.xcassets/appicon.imageset/appicon.png" alt="Glance" width="150"></a>
  <br>
  Glance
  <br>
</h1>

<h3 align="center">Face unlock for your Mac, now supporting macOS 13 and later instead of macOS 15 and later</h3>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-black.svg" alt="MIT License"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-black.svg" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Swift-SwiftUI-black.svg" alt="Swift">
</p>

> [!NOTE]
>
> **This is an unofficial fork.** It ports [jonnyoo/glance](https://github.com/jonnyoo/glance) to macOS 13 Ventura
> (developed and tested on an Intel Mac). It is maintained by [az-13](https://github.com/az-13) and is not affiliated with
> or endorsed by Glance's original author. On macOS 15 or later, use the official app from the upstream repository instead.
> Report problems with this port in this fork's [issues](https://github.com/az-13/glance/issues), not to upstream.

Glance brings the FaceID-like experience of your iPhone to a Mac near you. Unlock your Mac with a glance — no typing, no reaching for the TouchID key. Everything runs on-device using Apple's Vision
and Core ML frameworks, so your face data and your Mac password never touch the internet. The UI is built into your Macbook's notch with fluid dynamic island like animations.

https://github.com/user-attachments/assets/e12a840d-4e03-4295-8bb9-c85986caa1b5

---

> [!WARNING]
>
> ## Read before downloading
>
> ## Glance is not as secure as Apple's FaceID or TouchID
>
> MacBooks don't come equipped with the depth sensors that make iPhone FaceID trustworthy and secure. An
> iPhone builds a 3D map of your face; a MacBook webcam sees a flat 2D image. That means:
>
> - Glance defeats, with reasonable confidence, a printed photo and a photo on a phone screen (heavy liveness detection must be turned on)
> - Glance does not reliably defeat a video of you
> - macOS has no API that lets a third-party app authorize a login, so Glance unlocks by typing
> your stored password on the lock screen
>
> Glance is a convenience feature, not a security upgrade. Only continue if you accept the tradeoff.

## macOS 13 Ventura / Intel port

This fork builds with **Xcode 15.2** and runs on **macOS 13 Ventura or later**. It was ported for, and tested on, an Intel
Early-2015 MacBook Pro running Ventura through OpenCore Legacy Patcher (no Touch ID, no notch).

**Build and install**

Building needs Xcode 15.2, which itself needs macOS 13.5 or later (Xcode 15.3 and newer need macOS 14). The app you build
runs on macOS 13.0 or later. The build is for your own Mac's architecture only (Intel or Apple Silicon), not universal.

```bash
git clone https://github.com/az-13/glance.git
cd glance
scripts/build-ventura.sh
```

This writes `build/Glance.app` and `build/Glance.dmg`. It signs with your first "Apple Development" certificate if you have
one, or ad-hoc otherwise (`SIGN_IDENTITY="-"` forces ad-hoc). A stable certificate keeps Camera/Accessibility permission
and Glance's access to its own keychain items across rebuilds; with ad-hoc signing you grant Camera and Accessibility
again after every rebuild. Note that an "Apple Development" signature contains your certificate's name, so don't share a
build signed with it if you'd rather stay anonymous. The Xcode project is generated from `project.yml` by [XcodeGen](https://github.com/yonaskolb/XcodeGen);
the generated `glance.xcodeproj` is included, so XcodeGen is only needed if you add or remove files.

**What's different from upstream**

- **Credential storage**: the session key lives in your login keychain instead of a Touch ID–bound data-protection keychain
  item, because that needs a provisioning profile from a paid developer account. Glance still asks for Touch ID or your Mac
  password (`LAContext`) before using it, and the password and face data are still AES-GCM encrypted under it.
- **No automatic updates**: Sparkle is removed. Upstream's update feed ships macOS 15-only builds that can't run here. The
  About page links to this fork instead, and Send Feedback opens this fork's issues.
- **Face model**: `ArcFace.mlpackage` was re-exported as Core ML spec 7 (macOS 13) — same network and weights, outputs
  match InsightFace's reference model to a cosine similarity of 0.9998 or better.
- **Code**: `@Observable` became `ObservableObject`, Swift 6.2 default-MainActor isolation became explicit `@MainActor`, and
  newer SwiftUI/AppKit APIs have Ventura fallbacks in `glance/Compat/VenturaCompat.swift` and at each call site (marked
  `// Ventura port:`). A few SF Symbol animations are simple cross-fades on Ventura.
- **Menu bar**: if you use a menu bar manager (Bartender, Barbee, Ice…), Glance's icon may start in its hidden section.
- **Gatekeeper**: builds are signed with your Apple Development certificate (or ad-hoc), not notarized. A build you make
  yourself runs normally. The prebuilt DMG on this fork's [Releases](https://github.com/az-13/glance/releases) page is
  ad-hoc signed, so macOS blocks its first launch until you allow it (see the release notes).
- **Same app identity as upstream**: the bundle ID (`com.jonathan.glance`), keychain items and data folder are upstream's.
  Don't install this fork next to the official Glance on the same Mac: they would share permissions and settings, and
  each would find the other's encrypted data unreadable.

Where the rest of this README describes upstream behavior (Touch ID, macOS 15, Xcode 26), the differences above apply.

## Installation (upstream)

**Requirements:**

- macOS 15 Sequoia or later
- Apple Silicon or Intel Mac

<a href="https://github.com/jonnyoo/glance/releases/latest/download/Glance.dmg" target="_self"><img width="200" src="https://github.com/user-attachments/assets/cdb8af97-1ee2-4669-b7cb-dcfb56c9dd61" alt="Download for Mac" /></a>

Open the `.dmg` file and drag Glance to `/Applications`, then open it.

## Permissions

| Permission | Why |
|---|---|
| **Camera** | To see your face. Frames are processed in memory and never written to disk. |
| **Accessibility** | To type your password into the lock screen. |
| **Touch ID** | Gates the key that encrypts your face data and password. |
| **Location** | Optional. Only used by Trusted places to check where you are and which Wi-Fi you're on. |

## How it works

1. Launch the app and follow the onboarding to enroll your face. Glance guides you through capturing your face, turning your head in nine directions. Each frame becomes a 512-number *embedding* — a mathematical fingerprint — and the image is thrown away.
2. Enter your Mac password once, encrypted behind Touch ID.
3. When your Mac locks or wakes from sleep, the animation appears in the notch and starts searching for a face.
4. If it's you — and the liveness checks agree you're a real person — Glance types the

   password and you're in.

## Features

| Feature | Description |
|---|---|
| **Face unlock** | Triggers on wake, on lock, or on pressing space at the lock screen. Pick any combination. |
| **Trusted places** | Only use Glance at locations or on Wi-Fi networks you trust. Everywhere else it stays paused. |
| **Multiple identities** | Enroll several people, or several versions of yourself — with glasses, a beard, different lighting. Toggle any of them off without deleting. |
| **Liveness checks** | Watches for the motion and reflections that separate a real face from a photo. *Light* or *Heavy* strictness, or off. |
| **Notch UI** | A closed pill that expands into a scan animation with success and failure states. Hover to retry — or turn animations off entirely and Glance stays invisible. |
| **Camera & display** | Choose which camera to use, including external webcams, or different cameras for the built-in display vs. an external monitor. |
| **Auto-locking sessions** | The Touch ID session re-locks itself after an idle period you choose, so an unattended Mac doesn't stay authorized forever. |
| **Trackpad haptics** | Hovering over the notch will trigger haptics |
| **Edge light** | Lights up the edges of your screen when it's too dark for the camera to see your face. |
| **Notchless Mac support** | Macs without a notch will be replaced with a pill-shape, dynamic island style design. |
| **Your data, your call** | Edit or delete your enrolment or stored password at any time, or clear all Glance data at once. The encrypted files are removed immediately. |

---

# Privacy and Security

Glance is designed to keep biometric data and credentials on-device.

### Face data

Glance never stores camera images. During enrollment, each captured face is converted into a **512-dimensional embedding** using an ArcFace-based Core ML model. The original frame is then discarded.

Embeddings are stored locally and encrypted with **AES-GCM**.

### Credentials

Your Mac password is stored as encrypted data and is never written to disk in plaintext. The encryption key is a **256-bit AES key stored in the macOS Keychain**, protected by `userPresence` — requiring Touch ID or your device password.

The key is only held in memory while an authorized Glance session is active.

*In this Ventura/Intel fork* the key is a login-keychain item that only Glance can read without a keychain prompt; any
other app would have to ask, and you would have to approve it. Glance asks for Touch ID or your Mac password
(`LAContext`) before using the key, but that check is Glance's own, not a keychain access control. Glance only adopts a
stored key if it opens the data already encrypted under it, so another app can't substitute its own key.

### Unlock pipeline

Glance won't type your password simply because a face matches. An unlock requires all of the following:

1. A valid Glance session is authorized.
2. The Mac is actually at the lock screen.
3. An enabled identity matches above the configured similarity threshold.
4. Liveness checks accept the detected face.
5. Accessibility permission is available to enter the password.

Face recognition and liveness detection run independently and must both succeed before the password is entered. 

### Local by design

Face recognition, face enrollment, and liveness detection run entirely on-device using Vision and Core ML. Glance does not send face data, camera frames, or credentials to a server.

### How it tells a face from a photo

Five independent cues over a rolling ~2s window, in two roles:

- **Deny cues** are evidence of a spoof — screen glare, or a device-shaped rectangle framing the
face. Either one fails the scan outright and overrides anything else.
- **Confirm cues** are evidence of a real face — flat-vs-3D landmark geometry, nose parallax
across head turns, blinks. Any one is enough, and their absence is never a failure, since a
live person can sit still and not blink.

Light detection only include deny cues. Heavy detection includes both deny and confirm cues.

### Face Lab

Face Lab is a hidden debug console to test face recognition and liveness detection with real values.

**To open it:** Settings → About, then click the app icon 5 times. A
debug section should appear in the sidebar.

---

## Building from source (upstream)

To build this fork on macOS 13, see [macOS 13 Ventura / Intel port](#macos-13-ventura--intel-port) above. Upstream's
own instructions:

### Prerequisites

- macOS 15+
- Xcode 26+

### Installation

1. Clone repository:
   ```bash
     git clone https://github.com/jonnyoo/glance.git
     cd glance
   ```
2. Open in Xcode:
   ```bash
     open glance.xcodeproj
   ```
3. Run the project:
   - Click `run` or press `Cmd + R`.

## Contributing

Upstream is not currently accepting PRs. Upstream app feedback goes to
[tryglance.app/feedback](https://tryglance.app/feedback).

For this Ventura/Intel port, open an issue on [az-13/glance](https://github.com/az-13/glance/issues) instead.

## Acknowledgements

- **[The Boring Notch](https://github.com/TheBoredTeam/boring.notch)** — for the notch window
physics.
- **[InsightFace](https://github.com/deepinsight/insightface)** — the ArcFace model doing the
recognition.
- **[Alcove](https://tryalcove.com)** — big design inspiration.

## License

[MIT](LICENSE) © Jonathan Zhou. The Ventura/Intel port's code changes by az-13 are released under the same license.
`glance/Models/ArcFace.mlpackage` is a conversion of InsightFace's `w600k_mbf` model, as upstream's is, and remains
subject to InsightFace's own terms.
