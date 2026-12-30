# Step Logger

A lightweight Flutter iOS app for writing test **Steps**, **Active Energy Burned**, and **Walking & Running Distance** directly to Apple Health via a native Swift HealthKit `MethodChannel`. It uses zero third-party pub.dev or CocoaPods plugins.

## Features

- **Three HealthKit Metrics**: Switch between **Steps** (`stepCount`), **Calories** (`activeEnergyBurned`, kcal), and **Distance** (`distanceWalkingRunning`, `mi` / `km`).
- **Today's Progress & Summary**: Displays your cumulative daily total for the selected metric, progress toward its daily goal (`10,000` steps, `500` kcal, `5.0` mi), and a compact 3-column summary across all metrics.
- **Fill Remaining & Quick-Fill Chips**: One tap populates the remaining goal amount or common test increments.
- **Date, End Time & Duration**: Choose a date (today or earlier), end time, and duration (`15m`, `30m`, `60m`, `90m`).
- **Realistic Device Mode (default)**:
  - Splits entries across contiguous, varied multi-minute intervals with natural ramp-up/cool-down variance while preserving exact totals.
  - Omits `HKMetadataKeyWasUserEntered` (sets `metadata: nil`) and attaches `HKDevice.local()`.
- **Filter-Testing Toggles**:
  - **Split into realistic intervals**: Toggle off to write a single sample spanning the full window.
  - **Flag as user-entered**: Toggle on to set `HKMetadataKeyWasUserEntered = true` and omit `HKDevice`, useful for verifying how your fitness app filters manual entries.
- **Grouped Recent Entries**: Contiguous chunks written by this app are grouped into a single entry showing a `Device` / `Manual` badge and chunk count, with one-tap deletion of all underlying HealthKit samples.

## HealthKit Source Caveat

Apple HealthKit always attaches the writing app as each sample's `HKSource` — third-party apps cannot spoof Apple Watch or iPhone's system `HKSource`. Omitting `HKMetadataKeyWasUserEntered`, attaching `HKDevice.local()`, and chunking samples across realistic intervals ensures the data looks like standard device/sensor-backed HealthKit records rather than manually typed entries, allowing you to test both normal ingestion and manual-entry filtering paths in your fitness app.

## Building Without a Mac (GitHub Actions)

You can compile `StepLogger.ipa` on GitHub's `macos-latest` runner via [`.github/workflows/build-ios.yml`](.github/workflows/build-ios.yml):

1. Push this repository to `https://github.com/TannerNelson16/Steps`:
   ```bash
   cd /home/nelsonserver/projects/step_logger
   git push -u origin main
   ```
2. Open your repository's **Actions** tab, select the **Build iOS IPA** workflow run, and download the **`StepLogger-ipa`** artifact.

### TestFlight Auto-Upload (Paid Apple Developer Account)

Using an **App Store Connect** provisioning profile with the 4 signing secrets below plus these 3 App Store Connect API secrets automatically uploads each build (with auto-incremented `CFBundleVersion` from `github.run_number`) directly to **TestFlight**:

- `APP_STORE_CONNECT_API_KEY_ID` — Key ID from your `.p8` key (`AuthKey_<ID>.p8`)
- `APP_STORE_CONNECT_API_ISSUER_ID` — Issuer ID from **Users and Access → Integrations → App Store Connect API**
- `APP_STORE_CONNECT_API_KEY_BASE64` — base64-encoded `AuthKey_<ID>.p8`

Use **Internal Testing** in App Store Connect (no Beta App Review required) and invite testers under **Users and Access → People** so they can install directly in the TestFlight app with full HealthKit support.

### Ad-Hoc Signed Builds (Safari OTA / USB)

When these 4 GitHub Actions secrets are configured at **Settings > Secrets and variables > Actions** with an **Ad-Hoc** provisioning profile, the workflow automatically builds a signed `StepLogger.ipa` with full `com.apple.developer.healthkit` entitlements plus `ota/manifest.plist` and `ota/index.html`:

- `APPLE_CERTIFICATE_BASE64` — base64-encoded Apple Distribution `.p12`
- `APPLE_CERTIFICATE_PASSWORD` — password for the `.p12`
- `APPLE_PROVISIONING_PROFILE_BASE64` — base64-encoded Ad-Hoc `.mobileprovision`
- `APPLE_TEAM_ID` — 10-character Apple Developer Team ID

Optionally set a repository **variable** named `OTA_BASE_URL` (e.g. `https://example.com/steps`) so `ota/manifest.plist` and `ota/index.html` are pre-filled with your HTTPS host.

**Installing the signed Ad-Hoc IPA:**
- **Direct in Safari (OTA):** Upload `StepLogger.ipa`, `manifest.plist`, and `index.html` to any HTTPS URL and open `index.html` in Safari on a registered iPhone or iPad.
- **From Linux over USB:** Install `pymobiledevice3` and run `pymobiledevice3 apps install StepLogger.ipa`.

If those 4 secrets are not set, the workflow falls back to building an unsigned `StepLogger.ipa` for manual sideloading (Sideloadly, AltStore, or SideStore). Note that free Apple IDs in some sideloaders may strip or reject the `com.apple.developer.healthkit` entitlement.

## Running on iPhone (macOS + Xcode required)

iOS apps using HealthKit must be signed and installed using Xcode on a Mac.

1. Copy this project directory to your Mac (or clone it there).
2. Open the Xcode project:
   ```bash
   open ios/Runner.xcodeproj
   ```
   Or run from the terminal with Flutter installed on macOS:
   ```bash
   flutter run
   ```
3. In Xcode, select the **Runner** target -> **Signing & Capabilities**:
   - Select your Apple Developer **Team** (a free personal Apple ID team works for local installs).
   - If needed, change the **Bundle Identifier** (`net.intellidwell.stepLogger`) to something unique.
   - The **HealthKit** capability is already configured via `ios/Runner/Runner.entitlements`.
4. Build and run on your physical iPhone (HealthKit data is best tested on a real device).
5. On first launch, grant **Steps**, **Active Energy**, and **Walking + Running Distance** Read and Write permissions when prompted by Apple Health.
   - If you decline and want to enable them later, open **Settings > Health > Data Access & Devices > Step Logger**.

## Project Layout

- `lib/main.dart` — App entry point and Material 3 light/dark theme setup.
- `lib/services/sample_chunker.dart` — Metric definitions, realistic interval chunk generator, and contiguous sample grouper.
- `lib/services/health_kit_service.dart` — `HealthKitGateway` interface and `MethodChannel` client.
- `lib/screens/step_logger_home.dart` — Metric selector, progress card, sample options toggles, entry form, and recent entries UI.
- `ios/Runner/AppDelegate.swift` — Native Swift `HealthKitStepPlugin` (`net.intellidwell.step_logger/healthkit`).
- `ios/Runner/Runner.entitlements` — HealthKit entitlement configuration.
- `ios/Runner/Info.plist` — HealthKit usage description strings.
