# Phase 1 — Manual Xcode Setup

This doc lists everything that can only be configured inside the Xcode GUI for Phase 1 (Welcome → Auth → App entry → Tests). Everything else is automated via `project.pbxproj` and source changes.

Do these steps **in order**, top to bottom. You only need to do them once per machine / one time for the repo.

> **Deployment target:** iOS 18.2 (Xcode 16+). Swift 5.9+.
> **Bundle ID:** `com.andreidev.Coffee` (already set).
> **Firebase project:** `geolocoffee` (GoogleService-Info.plist already committed).

---

## 1. Swift Package Manager dependencies

Firebase iOS SDK is already integrated. We need to:

- add **two new product dependencies** from the existing `firebase-ios-sdk` package,
- add **Google Sign-In** as a new package,
- add **SnapshotTesting** to the test target (created in step 5).

### 1.1 Add products from existing firebase-ios-sdk

1. Open `Coffee.xcodeproj` in Xcode.
2. Select the **Coffee** project (blue icon) in the navigator.
3. Select the **Coffee** app target.
4. Open the **General** tab.
5. Scroll to **Frameworks, Libraries, and Embedded Content**.
6. Click **+** → **Add Other** → **Add Package Dependency…** is not needed (package already added). Instead click **+** directly under the existing frameworks, then in the "Choose frameworks and libraries to add" dialog filter by package name `firebase-ios-sdk` and pick:
   - `FirebaseCrashlytics`
   - `FirebaseRemoteConfig`

   Click **Add**.

> If the dialog does not list those, use **File → Add Package Dependencies…**, search for the already-added `firebase-ios-sdk`, and tick the two new products.

### 1.2 Configure Crashlytics run script

Crashlytics requires a build phase to upload dSYMs.

1. Still on the **Coffee** target, open **Build Phases**.
2. Click **+** → **New Run Script Phase**.
3. Rename the phase to **Crashlytics**.
4. Paste the following script:
   ```bash
   "${BUILD_DIR%/Build/*}/SourcePackages/checkouts/firebase-ios-sdk/Crashlytics/run"
   ```
5. In **Input Files** add:
   ```
   ${DWARF_DSYM_FOLDER_PATH}/${DWARF_DSYM_FILE_NAME}/Contents/Resources/DWARF/${TARGET_NAME}
   $(SRCROOT)/$(BUILT_PRODUCTS_DIR)/$(INFOPLIST_PATH)
   ```
6. Drag the new phase so it runs **after** "Embed Foundation Extensions" (i.e., last).
7. Uncheck **Based on dependency analysis** so it always runs on release builds.

### 1.3 Add Google Sign-In package

1. **File → Add Package Dependencies…**
2. URL: `https://github.com/google/GoogleSignIn-iOS`
3. Dependency Rule: **Up to Next Major Version** → `8.0.0`.
4. Add these products to the **Coffee** target:
   - `GoogleSignIn`
   - `GoogleSignInSwift`

### 1.4 Add SnapshotTesting (test target only)

This is done **after** the test target is created in step 5. Flow:

1. **File → Add Package Dependencies…**
2. URL: `https://github.com/pointfreeco/swift-snapshot-testing`
3. Dependency Rule: **Up to Next Major Version** → `1.17.0`.
4. Add `SnapshotTesting` to the **CoffeeTests** target (not the app target).

---

## 2. Signing & Capabilities

### 2.1 Apple Developer team

1. **Coffee** target → **Signing & Capabilities**.
2. Pick your **Team**.
3. Leave **Automatically manage signing** on.

### 2.2 Sign in with Apple

1. **Signing & Capabilities** → click **+ Capability**.
2. Find **Sign in with Apple** and double-click it.
3. Xcode creates `Coffee.entitlements` and adds `com.apple.developer.applesignin = Default`.

> This is the only capability required for Phase 1. Push Notifications, Background Modes, Associated Domains will be added in later phases.

### 2.3 Verify entitlements

After step 2.2 the file `Coffee.entitlements` will appear in the project. It should contain:

```xml
<key>com.apple.developer.applesignin</key>
<array>
    <string>Default</string>
</array>
```

Do **not** commit any provisioning profile data — only the `.entitlements` file.

---

## 3. GoogleService-Info.plist & URL scheme

Google Sign-In needs an **iOS OAuth client ID** registered in Firebase. The current `GoogleService-Info.plist` in the repo does **not** include a Google Sign-In client yet.

### 3.1 Enable Google Sign-In in Firebase

1. Open <https://console.firebase.google.com/project/geolocoffee/authentication/providers>.
2. Click **Google** → **Enable**.
3. Set a public-facing name (e.g., "GeoLoCoffee") and a support email.
4. **Save**.

### 3.2 Download updated GoogleService-Info.plist

1. Firebase Console → **Project Settings** (gear icon) → **Your apps** → iOS app.
2. Click **GoogleService-Info.plist** to download.
3. Replace the file at repo root: `/GoogleService-Info.plist`.

   The new file must include **both** `CLIENT_ID` and `REVERSED_CLIENT_ID`. Verify:
   ```bash
   grep -E "CLIENT_ID|REVERSED_CLIENT_ID" GoogleService-Info.plist
   ```

### 3.3 Add the REVERSED_CLIENT_ID URL scheme

1. **Coffee** target → **Info** tab → expand **URL Types**.
2. Click **+** to add a new URL type.
3. **Identifier:** `com.googleusercontent.apps` (optional, informational).
4. **URL Schemes:** paste the value of `REVERSED_CLIENT_ID` from `GoogleService-Info.plist`.
5. Leave **Role** = Editor and **Icon** empty.

---

## 4. Privacy Manifest (`PrivacyInfo.xcprivacy`)

App Store now requires a privacy manifest. We create it now, and extend it as we add APIs in later phases.

### 4.1 Create the file

1. Right-click the root Coffee group → **New File from Template…**
2. Filter **App Privacy**. Select **App Privacy File**.
3. Name it `PrivacyInfo.xcprivacy`. Save to project root.
4. Ensure **Target Membership** includes **Coffee**.

### 4.2 Baseline content (Phase 1)

Right-click the file → **Open As → Source Code** and paste:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>NSPrivacyTracking</key>
    <false/>
    <key>NSPrivacyTrackingDomains</key>
    <array/>
    <key>NSPrivacyCollectedDataTypes</key>
    <array>
        <dict>
            <key>NSPrivacyCollectedDataType</key>
            <string>NSPrivacyCollectedDataTypeEmailAddress</string>
            <key>NSPrivacyCollectedDataTypeLinked</key>
            <true/>
            <key>NSPrivacyCollectedDataTypeTracking</key>
            <false/>
            <key>NSPrivacyCollectedDataTypePurposes</key>
            <array>
                <string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
            </array>
        </dict>
        <dict>
            <key>NSPrivacyCollectedDataType</key>
            <string>NSPrivacyCollectedDataTypeName</string>
            <key>NSPrivacyCollectedDataTypeLinked</key>
            <true/>
            <key>NSPrivacyCollectedDataTypeTracking</key>
            <false/>
            <key>NSPrivacyCollectedDataTypePurposes</key>
            <array>
                <string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
            </array>
        </dict>
        <dict>
            <key>NSPrivacyCollectedDataType</key>
            <string>NSPrivacyCollectedDataTypeUserID</string>
            <key>NSPrivacyCollectedDataTypeLinked</key>
            <true/>
            <key>NSPrivacyCollectedDataTypeTracking</key>
            <false/>
            <key>NSPrivacyCollectedDataTypePurposes</key>
            <array>
                <string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
            </array>
        </dict>
    </array>
    <key>NSPrivacyAccessedAPITypes</key>
    <array>
        <dict>
            <key>NSPrivacyAccessedAPIType</key>
            <string>NSPrivacyAccessedAPICategoryUserDefaults</string>
            <key>NSPrivacyAccessedAPITypeReasons</key>
            <array>
                <string>CA92.1</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
```

This baseline will be extended in later phases as we add location (Phase 5), photos (Phase 8), notifications (Phase 1 for permission, declaration here later), etc.

---

## 5. Test target

The repo does not have a test target yet. We need one for unit tests (`C17`) and SnapshotTesting.

### 5.1 Create the target

1. **File → New → Target…**
2. iOS → **Unit Testing Bundle**.
3. **Product Name:** `CoffeeTests`.
4. **Target to be Tested:** `Coffee`.
5. **Team:** same as app.
6. **Language:** Swift.
7. **Testing System:** **XCTest** (Swift Testing will be introduced later when we migrate).
8. Click **Finish**.

### 5.2 Attach SnapshotTesting

Follow step **1.4** above now that the target exists.

### 5.3 Folder structure

Xcode will create a folder `CoffeeTests/` at repo root with a stub. We will organize tests under:
```
CoffeeTests/
├── Unit/
│   └── Auth/
├── Snapshots/
│   └── DesignSystem/
└── Support/
    └── TestHelpers.swift
```

Populated over Phase 1 commits.

---

## 6. Firebase Emulator Suite (local development)

This is **optional for daily work** but recommended before C11 (FirebaseAuthService) so we do not touch production while iterating.

### 6.1 Install Firebase CLI

```bash
curl -sL https://firebase.tools | bash
firebase login
firebase use geolocoffee
```

### 6.2 Initialize emulator config

From repo root:

```bash
firebase init emulators
```

Select:
- **Auth Emulator** (default port 9099)
- **Firestore Emulator** (default port 8080)
- **Storage Emulator** (default port 9199)
- **Emulator UI** on port 4000

Commit the generated `firebase.json` and `.firebaserc`.

### 6.3 Starting emulators

```bash
firebase emulators:start
```

Attaching the app to the emulators is done in code (C11, in a `#if DEBUG` branch inside `FirebaseConfigurator`).

---

## 7. Verification checklist

Run this checklist after completing steps 1–5:

- [ ] `xcodebuild -scheme Coffee -destination 'generic/platform=iOS Simulator' build` succeeds.
- [ ] Project navigator shows `Coffee.entitlements` with `com.apple.developer.applesignin = Default`.
- [ ] **Coffee** target → **Frameworks, Libraries, and Embedded Content** lists `FirebaseCrashlytics`, `FirebaseRemoteConfig`, `GoogleSignIn`, `GoogleSignInSwift`.
- [ ] `GoogleService-Info.plist` contains non-empty `CLIENT_ID` and `REVERSED_CLIENT_ID`.
- [ ] URL schemes list includes the `REVERSED_CLIENT_ID` value.
- [ ] `CoffeeTests` target exists and builds empty.
- [ ] `CoffeeTests` links `SnapshotTesting`.
- [ ] `PrivacyInfo.xcprivacy` is in the project with the content from step 4.2.

Once all boxes are checked, tell the agent "manual Xcode setup done" and we proceed with C8.

---

## 8. What we are **not** doing yet

For reference, so we do not forget — these come in later phases:

- **Push Notifications** capability — C14 or Phase 3 (reminders).
- **Background Modes** — Phase 5 (background location if we add geofences).
- **Associated Domains** — Phase 10 (deep links / universal links).
- **HealthKit** — no plans.
- **App Groups** — Phase 12 (widgets).
- **In-App Purchase** — Phase 9 (Premium / RevenueCat).
- **Camera / Photo Library usage descriptions** — Phase 8 (photo attachments on records).
