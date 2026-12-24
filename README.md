<p align="center">
  <img src="appicon.png" width="128" height="128" alt="MacFanControl icon">
</p>

<h1 align="center">MacFanControl</h1>

<p align="center">
  A native macOS menu bar app for monitoring temperatures and controlling fan speeds on Apple Silicon Macs.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B-blue" alt="macOS 14+">
  <img src="https://img.shields.io/badge/chip-Apple%20Silicon-orange" alt="Apple Silicon">
  <img src="https://img.shields.io/badge/swift-6.0-F05138" alt="Swift 6.0">
  <img src="https://img.shields.io/badge/license-MIT-green" alt="MIT License">
</p>

---

## Features

- **Real-time monitoring** — Reads 400+ SMC temperature sensors and fan RPM directly, no kernel extensions required
- **Menu bar integration** — Lives in the menu bar with a compact status dropdown; Dock icon only appears when the dashboard is open
- **Manual fan control** — Set custom RPM, full speed, or auto per fan via a privileged helper daemon
- **Temperature-based profiles** — Create named profiles with rules like "if sensor X reaches Y degrees, set fan Z to W rpm"
  - Hysteresis with 3°C deadband prevents rapid toggling
  - Highest RPM wins when multiple rules target the same fan
  - Fans return to auto when no rules trigger
- **Safe by design**
  - Read-only monitoring requires no privileges
  - Fan writes go through a separate privileged helper with a 10-second watchdog — if the app crashes, fans revert to auto
  - RPM values are double-clamped (evaluator + helper)
  - Taking fan control is an explicit, acknowledged action

## Requirements

- macOS 14.0 (Sonoma) or later
- Apple Silicon Mac (M1 / M2 / M3 / M4 / M5 series)

## Installation

1. In [Releases](https://github.com/sak0a/MacFanControl/releases), select a release with a `MacFanControl-…-arm64.dmg` asset. The older v0.1.2 and earlier ZIPs are **not** Developer ID distribution builds.
2. Open the signed DMG and drag **MacFanControl** to **Applications**. Eject the disk image, then open the installed copy.
3. Monitoring needs no administrator privileges. Installing the optional fan-control helper still needs explicit macOS administrator approval. Signing is not a substitute for this prompt. If macOS cannot verify the app, stop rather than disabling Gatekeeper.

### Maintainers: release a Developer ID DMG

**Release hold:** the workflow produces `release_ready=false`; both credentialed signing and publication are skipped, including on manual runs. No secret setup is needed during this hold. Keep signing and publication off until the privileged helper installer and the helper’s caller identity checks have been hardened and validated on a disposable Mac. A valid Gatekeeper assessment verifies distribution, not authorization for privileged changes. Do not test by disabling macOS protections.

The **macOS build and release** workflow runs tests and builds an ad-hoc app (never a public download) for pull requests. Only a manual run on `main` can request a signed build. Use a protected GitHub environment named `macos-release`, limited to `main` and approved by a release maintainer. After a separately reviewed change lifts the hold, set the environment variable `APPLE_TEAM_ID` (Apple Developer membership’s Team ID) to verify the signer, and give only that environment the following secrets; never upload key material to issues, chat, logs, or the repository:

| Secret | Source |
| --- | --- |
| `CSC_LINK` | Base64 of the password-protected Developer ID **Application** `.p12` containing its private key (not an App Store distribution certificate) |
| `CSC_KEY_PASSWORD` | Password for that `.p12` |
| `APPLE_API_KEY` | Full contents of the Apple team’s App Store Connect API private key (`.p8`) authorized for notarization |
| `APPLE_API_KEY_ID`, `APPLE_API_ISSUER` | The corresponding key ID and issuer ID from App Store Connect |

Use the original protected inputs, not values retrieved from another repository; GitHub does not expose saved secret values. For each new release bump `CFBundleShortVersionString` and `CFBundleVersion` in `Sources/MacFanControlApp/Resources/Info.plist`. From **Actions → macOS build and release → Run workflow**, select `main`. The default only builds and verifies the signed candidate and retains it as a workflow artifact. Select **publish** only for an explicitly reviewed release after checking the packaged app and privileged-helper installation on a disposable Mac. The workflow never installs the helper or changes fan settings. Publishing uses a new version/tag only and does not replace older assets. The release includes the `.dmg` and its SHA-256 checksum. Plain local `scripts/build.sh` is still ad-hoc for development.

## Signed helper qualification (in progress)

This draft ([qualification #3](https://github.com/sak0a/MacFanControl/issues/3)) deliberately enables monitoring only. No installation, privileged writes or release distribution should be attempted until the signed, OS-managed helper lifecycle is qualified. Existing fan-control logic is retained for later integration; this is not a proposed removal of fan control from the product. See [Apple's ServiceManagement migration guide](https://developer.apple.com/documentation/servicemanagement/updating-helper-executables-from-earlier-versions-of-macos) and [code-signing requirements](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements).

## Building from Source

Requires the Swift toolchain (`/usr/bin/swift`), no Xcode needed.

```bash
bash scripts/build.sh
```

The app bundle is assembled at `build/MacFanControl.app`.

Do not install or remove the helper during this qualification draft. Native helper lifecycle testing will be performed on a separately approved disposable Mac.

## Usage

1. **Monitor** — The dashboard shows all detected temperature sensors and fan speeds. No privileges needed.
2. **Take fan control** — Click "Take fan control..." in the dashboard or menu bar. This activates the privileged helper.
3. **Manual control** — Use the slider to set a custom RPM, or click "Full speed" / "Auto" per fan.
4. **Profiles** — Create temperature-based profiles that automatically adjust fan speeds:
   - Select a profile from the dropdown in the Fans panel or the menu bar "Profiles" submenu
   - Each rule maps a sensor threshold to a target RPM for a specific fan
   - Profiles are persisted to `~/Library/Application Support/MacFanControl/profiles.json`

## Architecture

```
┌─────────────────────┐     ┌──────────────────────────┐
│  MacFanControlApp   │     │  MacFanControlHelper     │
│  (SwiftUI GUI)      │────▶│  (launchd root daemon)   │
│                     │ XPC │                          │
│  • SMC reads (user) │     │  • SMC writes (root)     │
│  • Profile engine   │     │  • 300ms reconciliation   │
│  • Menu bar extra   │     │  • 10s watchdog           │
└─────────────────────┘     └──────────────────────────┘
         │                              │
         └──────────┬───────────────────┘
                    ▼
            ┌──────────────┐
            │  AppleSMC    │
            │  (IOKit)     │
            └──────────────┘
```

- **MacFanControlCore** — Shared library: SMC access (via C shim), fan/sensor readers, protocol definitions, profile evaluator
- **MacFanControlApp** — SwiftUI app with menu bar extra, dashboard, profile editor
- **MacFanControlHelper** — Privileged launchd daemon for fan writes, communicates via `NSXPCConnection`
- **SMCShim** — Minimal C target wrapping IOKit's `SMCKeyData_t` struct

## Apple Silicon SMC Notes

On M-series Macs, the SMC driver has specific behaviors:

- Fan RPM keys use `flt` type (IEEE 754 float), not the `fpe2` format from Intel Macs
- Writing `F0md=1` (manual mode) triggers a **session-scoped latch** — auto-mode reads become degraded until reboot
- `thermalmonitord` clobbers `F0Tg` every ~1.4 seconds, so the helper uses a 300ms reconciliation loop to maintain custom targets
- Reads work as a normal user; writes require root

## License

MIT
