# The Wong Nutrition

Minimalist dark-mode Material 3 nutrition, hydration, body composition, and Google Health Connect tracker built with Flutter (Android, iOS & Web), Firebase Auth, Cloud Firestore, HPB SG FoodID, Open Food Facts, and a hosted Claude/MCP server.

## Features

- **Dark Mode Material 3 UI**: Deep obsidian palette (`#0B0D10` background, `#151921` surface, `#34D399` emerald accent) with Plus Jakarta Sans typography, animated calorie ring, macro progress bars, 7D/30D calorie bar chart, and weight sparkline across four tabs (**Today**, **Log**, **Insights**, **Profile**) plus a quick-log FAB.
- **Foldable, Orientation & Tablet Support**: Canonical Material Design 3 adaptive layouts (`lib/widgets/adaptive_layout.dart`) supporting `20:9` phones (portrait & landscape), `3:4` and expanded tablets/desktops, physical-hinge foldables (`28dp` hinge alignment), soft-fold devices (Galaxy Z Fold / Pixel Fold `24dp` crease buffer), half-opened tabletop posture detection, and seamless live fold/unfold state preservation (`NavigationBar` → scrollable `NavigationRail` → extended `NavigationRail` + `AdaptiveTwoPane`).
- **Cross-Platform Mobile & Web**:
  - **Android (API 26–36, Android 15/16+ compatible)**: Native Health Connect sync, camera barcode scanning, meal photo capture, local notifications, `resizeableActivity="true"` fold/rotation continuity, and least-privilege manifest permissions (`allowBackup="false"`, `usesCleartextTraffic="false"`).
  - **iOS (iOS 17 & 18)**: Configured with `IPHONEOS_DEPLOYMENT_TARGET = 17.0`, `GoogleService-Info.plist`, `AppFirebaseConfig.ios`, and `Info.plist` privacy usage strings (`NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription`, `NSHealthShareUsageDescription`).
  - **Web Companion**: Flutter Web SPA served by `server.js` alongside the Open Food Facts CORS proxy and Claude/MCP API.
- **Google Account Cloud Sync**: Sign in with Google via Firebase Auth (`signInWithPopup` on Web, `signInWithProvider` on mobile) with real-time owner-scoped Cloud Firestore sync across devices (`the-wong-nutrition-db`).
- **Google Health Connect Integration**: Native Android (API 26+) strictly read-only sync for weight, body fat %, lean body mass, BMI, BMR, height, active calories, and steps. Automatically adapts daily & weekly calorie, macro, and hydration targets via `FitnessGoalCalculator` when enabled, with manual body metric logging on Web, iOS, and Android.
- **HPB SG FoodID + Open Food Facts + Meal Photos**:
  - **55 built-in HPB SG FoodID** Singapore hawker, kopitiam, and staple dishes across 9 categories, searchable offline, plus a CSV importer for HPB SG FoodID exports.
  - **Live Open Food Facts** search (Singapore-prioritized with global fallback) and **EAN/UPC barcode scanning** (`mobile_scanner` on mobile + manual input & quick test barcodes), automatically cached per user in Firestore.
  - **Direct Camera Capture & Automatic AI Meal Vision**: 1-tap rear camera capture (in-app live `getUserMedia` viewfinder with plate reticle & Flip/Shutter on Web/PWA; native rear shutter on Android/iOS) with automatic 3-tier dish identification & itemized macro breakdown (`POST /api/food/analyze-photo` → optional encrypted local Gemini Vision key via `flutter_secure_storage` → 100% offline pixel + HPB SG FoodID matcher), portion multipliers, and automatic EXIF/GPS-stripped adaptive JPEG thumbnails (`<= 74 KB`).
- **Daily & Weekly Macro Targets and Exceeded Alerts**: Independently configurable daily and weekly calorie/protein/carb/fat targets (or linked `7 × daily`), early warning thresholds (70–100%), daily check-in reminders, per-day/per-week deduplicated alert banners with a Today tab badge, and Android local notifications (`flutter_local_notifications`).
- **Hosted AI & MCP Server for Claude**: Built-in Node.js companion (`server.js`) exposing a Model Context Protocol (JSON-RPC 2.0) endpoint (`POST /api/ai/mcp`), discovery manifest (`GET /api/ai/manifest.json`), and read-only REST endpoints protected by Firebase Admin `verifyIdToken(token, true)` (with revoked-token checks) and per-IP rate limiting.

## Prerequisites

- **Flutter & Dart**: Dart SDK `^3.14.0` (Flutter matching `pubspec.yaml`)
- **Node.js**: `>=22.0.0` (for `server.js` and server security tests)
- **Android Build**: Android SDK `compileSdk = 37`, `targetSdk = 36`, `minSdk = 26` (Android 15/16+ & Health Connect), Java 17
- **iOS Build (macOS)**: Xcode supporting iOS 17 & 18 (`IPHONEOS_DEPLOYMENT_TARGET = 17.0`), CocoaPods

## Local Development

Install dependencies:

```bash
flutter pub get
npm install
```

Run the Flutter app on Web, Android, or iOS:

```bash
# Flutter Web dev server
flutter run -d chrome

# Android device / emulator (API 26–36)
flutter run -d android

# iOS 17/18 simulator or device (macOS)
flutter run -d ios
```

> **Note:** On Web, `web/index.html` automatically redirects `127.0.0.1` to `localhost` so Firebase Auth Google Sign-In works smoothly.

Run the production Node.js web companion, Open Food Facts proxy, and Claude/MCP server locally:

```bash
flutter build web --release
npm start
# Serves http://localhost:8080 (binds to 127.0.0.1 locally, 0.0.0.0 on Cloud Run when K_SERVICE is set)
```

Verify the server is running:

```bash
curl http://localhost:8080/healthz
```

## Build Commands

### Web Bundle

```bash
flutter build web --release
```

Static output is written to `build/web/` and served by `server.js`.

### Android APK (API 26–36)

```bash
# Release APK (note: android/app/build.gradle.kts uses the debug signing config by default)
flutter build apk --release

# Debug APK
flutter build apk --debug
```

Output APKs are written under `build/app/outputs/flutter-apk/`.

> **Android Platform Details:** Compiles against API 37 and targets API 36 (`compileSdk = 37`, `targetSdk = 36`, `minSdk = 26`), extends `FlutterFragmentActivity` in `MainActivity`, sets `android:allowBackup="false"`, `android:usesCleartextTraffic="false"`, `android:resizeableActivity="true"`, optional `android.hardware.camera` feature + `IMAGE_CAPTURE` query, declares only 7 read-only Health Connect permissions, and wires both Android 13- (`androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE`) and Android 14+ (`ViewPermissionUsageActivity` / `android.intent.action.VIEW_PERMISSION_USAGE`) rationale hooks.

### iOS (iOS 17 & 18, macOS)

```bash
# Build iOS app bundle (requires macOS + Xcode)
flutter build ios --release --no-codesign
```

> **iOS Platform Details:** Configured with `IPHONEOS_DEPLOYMENT_TARGET = 17.0`, bundle ID `com.thewongnutrition.theWongNutrition`, `ios/Runner/GoogleService-Info.plist`, `AppFirebaseConfig.ios` (`lib/firebase/firebase_config.dart`), and `ios/Runner/Info.plist` usage descriptions (`NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription`, `NSHealthShareUsageDescription`).

## Testing & Analysis

CI runs the full Flutter and Node.js suites and the analyzer on every pull request and push to `main`. [docs/TEST_PLAN.md](docs/TEST_PLAN.md) lists what is covered; [docs/TEST_REPORT.md](docs/TEST_REPORT.md) is the v1 report.

Run static analysis and all Flutter unit/widget/adaptive/vision tests:

```bash
flutter analyze
flutter test --reporter expanded
```

Test suites under `test/`:

- `test/nutrition_models_and_security_test.dart` (8 tests) — `InputSanitizer` validation, bounds clamping, photo URL allowlist, and model serialization matching `firestore.rules`
- `test/health_connect_and_alerts_test.dart` (4 tests) — `FitnessGoalCalculator` adaptive goal math and `MacroAlertEvaluator` warning/exceeded alert generation & deduplication
- `test/sg_food_id_and_food_db_test.dart` (6 tests) — HPB SG FoodID catalog, CSV formula-injection & row-cap safety, SSRF barcode blocking, cache hit, and Open Food Facts v2 parsing
- `test/widget_test.dart` (1 test) — End-to-end 360dp UI smoke test covering Today, Daily/Weekly toggle, Water, SG FoodID logging, Exceeded Alert banner, Insights, and Profile
- `test/adaptive_foldable_test.dart` (8 tests) — Foldable cover (`340×800`), medium & wide landscape (`660×360`, `800×360`), physical 28dp hinge (`720×840`), soft-fold 24dp crease (`840×880`), live fold/unfold state preservation, tabletop posture (`760×720`), and expanded tablet/desktop (`1280×800`)
- `test/meal_photo_analyzer_test.dart` (11 tests) — `VisualPlateSignature` pixel cues, LLM sanitization/clamping & stringified number coercion, encrypted local key persistence & sign-out wipe, `x-goog-api-key` header transport, Tier 1A/1B/2 fallback, dual-tier `<= 550 KB` analysis / `<= 74 KB` EXIF-stripped JPEG compression, Gemini thought-part skipping, model fallback chain, HTTP error diagnostics, `testGeminiApiKey`, and `MealPhotoSheet` camera + auto-analysis widget flow

Run the Node.js syntax check and server security/MCP/vision test suite (9 tests):

```bash
node --check server.js
node --test test/server_security_test.mjs
```

## Connecting Claude (MCP)

`server.js` hosts an authenticated Model Context Protocol server (`protocolVersion: "2025-03-26"`) that exposes read-only tools scoped strictly to your signed-in Google account:

| MCP Tool | Description | REST Equivalent |
| --- | --- | --- |
| `get_nutrition_summary` | Daily/weekly macro totals, targets, latest body metric, hydration, and active alerts (`days`: 1–30, default 7) | `GET /api/ai/summary?days=7` |
| `list_meal_entries` | Recent meal logs with macros and source metadata (`limit`: 1–50, default 20; base64 photos stripped to `hasPhoto`) | `GET /api/ai/meals?limit=20` |
| `get_body_composition` | Recent weight, body fat %, lean mass, BMI, BMR, active calories, and steps (`limit`: 1–30, default 14) | `GET /api/ai/body-metrics?limit=14` |
| `get_macro_targets` | Daily & weekly macro goals, fitness goal mode, and alert preferences | `GET /api/ai/goals` |

### Setup Steps

1. Sign in with Google inside the app and open the **Profile** tab.
2. Under **AI Connection (Claude & MCP)**, tap **Copy Claude / MCP Config (Short-Lived Token)**. This calls `user.getIdToken(true)` and copies a ready-to-use JSON snippet containing a short-lived (~1 hour) Firebase ID token.
3. Replace `<YOUR_APP_URL>` with your deployed origin (or `http://localhost:8080` for local testing) and add it to your Claude / MCP client config:

```json
{
  "mcpServers": {
    "the-wong-nutrition": {
      "type": "http",
      "url": "<YOUR_APP_URL>/api/ai/mcp",
      "headers": {
        "Authorization": "Bearer <FIREBASE_ID_TOKEN>"
      }
    }
  }
}
```

4. You can also inspect the public discovery document at `GET <YOUR_APP_URL>/api/ai/manifest.json`. Because Firebase ID tokens expire after ~1 hour and revoked tokens are rejected via `verifyIdToken(token, true)`, re-copy a fresh token from the Profile tab when needed.

## Documentation

- [Multi-Device UI Storyboard](docs/STORYBOARD.md) — Regenerated screen mockups (`docs/mockups/`) across `20:9` phones, foldables (cover, physical hinge, soft fold), and `3:4` tablets, including [Slide 5: Direct Rear Camera Viewfinder & Automatic AI Meal Vision](docs/STORYBOARD.md#slide-5-direct-rear-camera-viewfinder--automatic-ai-meal-vision-mealphotosheet--web_camera_bridge), plus the canonical M3 adaptive breakpoint matrix.
- [Architecture Guide](docs/ARCHITECTURE.md) — App structure, adaptive foldable/orientation architecture, multi-platform configuration (Android `compileSdk 37` / `targetSdk 36`, iOS 17/18, Web), Firestore schema (6 collections), Health Connect data flow, unified food search/proxy, 3-tier AI meal vision & WebRTC camera bridge, and MCP JSON-RPC spec.
- [Security Guide](docs/SECURITY.md) — Auth & hardened `firestore.rules`, Android/iOS hardening, `/api/food/analyze-photo` vision controls, encrypted local Gemini key storage (`flutter_secure_storage`), EXIF/GPS-stripped `<= 74 KB` JPEG thumbnails, server-side `verifyIdToken(token, true)`, rate limiting, HSTS & `Permissions-Policy`, `InputSanitizer`, CSV formula-injection defense, SSRF & raw dot-segment validation, and Health Connect read-only consent.
- [Test Cases & Verification Report](docs/TEST_REPORT.md) — Full 47/47 automated test matrix, release APK verification, and independent subagent review approvals.

> **Standing UI Storyboard Update Policy:** Whenever the UI is updated in a significant way, regenerate the multi-device screen mockups (`docs/mockups/`) and update `docs/STORYBOARD.md` (and storyboard artifacts) as part of the same PR before merging.

## Data Attribution

- Contains information from **Singapore Food Insights Database (SG FoodID)** from the Health Promotion Board (<https://pphtpc.hpb.gov.sg/web/sgfoodid>).
- Packaged food and barcode lookups use **Open Food Facts** (ODbL).
- Android body composition and activity sync uses **Google Health Connect**.
