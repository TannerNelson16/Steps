# Step Logger

A lightweight Flutter iOS app for manually entering step counts and saving them directly to Apple Health via a native Swift HealthKit `MethodChannel`. It uses zero third-party pub.dev or CocoaPods plugins.

## Features

- **Today's Progress**: Displays your cumulative daily step total from Apple Health and progress toward the 10,000-step goal.
- **Fill Remaining**: One tap fills the step input with the exact number of steps needed to reach 10,000.
- **Quick-Fill Chips**: Quickly populate `1,000`, `2,500`, `5,000`, or `10,000` steps.
- **Date, End Time & Duration**: Choose a date (today or earlier), end time, and duration (`15m`, `30m`, `60m`, `90m`).
- **Recent Entries**: Lists step samples written by this app and lets you delete any entry from Apple Health.

## Building Without a Mac (GitHub Actions)

You can compile `StepLogger.ipa` on GitHub's `macos-latest` runner via [`.github/workflows/build-ios.yml`](.github/workflows/build-ios.yml):

1. Create an empty GitHub repository named `step_logger` under `TannerNelson16` (https://github.com/new).
2. Push this repository:
   ```bash
   cd /home/nelsonserver/projects/step_logger
   git push -u origin main
   ```
3. Open your repository's **Actions** tab, select the **Build iOS IPA** workflow run, and download the **`StepLogger-ipa`** artifact containing `StepLogger.ipa`.
4. Sideload `StepLogger.ipa` onto your iPhone using Sideloadly, AltStore, or SideStore.
   - **HealthKit entitlement caveat:** Free Apple IDs in some sideloaders may strip or reject the `com.apple.developer.healthkit` entitlement, which prevents HealthKit access from working. A paid Apple Developer account (or building/signing locally with Xcode) preserves the HealthKit capability.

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
5. On first launch, grant **Steps** Read and Write permissions when prompted by Apple Health.
   - If you decline and want to enable it later, open **Settings > Health > Data Access & Devices > Step Logger**.

## Project Layout

- `lib/main.dart` — App entry point and Material 3 light/dark theme setup.
- `lib/services/health_kit_service.dart` — `HealthKitGateway` interface, `StepEntry` model, and `MethodChannel` client.
- `lib/screens/step_logger_home.dart` — Progress card, manual entry form, and recent entries UI.
- `ios/Runner/AppDelegate.swift` — Native Swift `HealthKitStepPlugin` (`net.intellidwell.step_logger/healthkit`).
- `ios/Runner/Runner.entitlements` — HealthKit entitlement configuration.
- `ios/Runner/Info.plist` — HealthKit usage description strings.

## Notes & Caveats

- **Built-in Apple Health option**: If you prefer not to build/sideload an app, Apple Health already supports manual entry directly at **Health app > Browse > Activity > Steps > Add Data**.
- **Apple Watch competitions**: Official Apple Watch Activity Sharing competitions score **Move / Exercise / Stand** ring points rather than step counts. Third-party step competitions vary — some count manually entered (`HKMetadataKeyWasUserEntered`) HealthKit samples and some filter them out.
