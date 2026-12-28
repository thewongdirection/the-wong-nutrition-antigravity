# Architecture — The Wong Nutrition

This document describes the application structure, multi-platform configuration (Android API 36, iOS 17/18, and Web), Cloud Firestore schema, Google Health Connect adaptive goal pipeline, unified food search & proxy architecture, and the hosted MCP JSON-RPC 2.0 server.

## 1. Repository & Application Structure

```text
.
├── lib/
│   ├── main.dart                          # Entrypoint, TheWongNutritionApp, 4-tab AppShell & Quick Log FAB
│   ├── theme/app_theme.dart               # Sunset palette for dark & light (AppColors, read via context.colors), AppTheme.dark()/light()
│   ├── theme/app_motion.dart              # Shared motion tokens (durations, curves, stagger) & reduce-motion helpers
│   ├── theme/app_haptics.dart             # AppHaptics: selection and confirm taps (Android & iOS system haptics)
│   ├── theme/fluid_scale.dart             # FluidScale: sizes that grow continuously with window width (340–1120dp)
│   ├── firebase/firebase_config.dart      # AppFirebaseConfig (web/android/ios) & FirestoreErrorInfo logging
│   ├── models/nutrition_models.dart       # Enums, InputSanitizer, UserProfile, FoodItem, MealEntry, BodyMetric, MacroAlert, MacroTotals
│   ├── data/sg_food_id_catalog.dart       # 55 built-in HPB SG FoodID items + CSV importer (parseSgFoodIdCsv)
│   ├── services/
│   │   ├── nutrition_store.dart           # ChangeNotifier state store & real-time Firestore sync (6 listeners)
│   │   ├── food_database_service.dart     # Local search, Open Food Facts search/barcode lookup & parser
│   │   ├── meal_photo_analyzer.dart       # 3-tier automatic AI meal photo analysis & VisualPlateSignature matcher
│   │   ├── local_key_storage.dart         # LocalSecretStore / SecureLocalSecretStore (Keystore, Keychain, Web Crypto AES-GCM)
│   │   ├── image_thumbnail_compressor.dart # Dual-tier isolate JPEG compressor (<= 550 KB analysis + <= 74 KB EXIF-stripped thumb)
│   │   ├── web_camera_bridge.dart         # Conditional JS-interop bridge (camera viewfinder + Web canvas JPEG compression)
│   │   ├── health_connect_service.dart    # Android Health Connect read sync & FitnessGoalCalculator
│   │   ├── health/                        # Writing meals & water to Health Connect (HealthWriter, HealthWriteService), see section 9; burned calories (ActiveEnergyReader, BurnedCaloriesService, CalorieBudget), see section 10
│   │   ├── backup/                        # Google Drive backup & restore (BackupCodec, BackupService, RestorePlanner, RestoreService, PastDataService, AccountResetService); see section 9
│   │   ├── local_settings_store.dart      # LocalSettingsStore / SecureLocalSettingsStore / MemorySettingsStore (device-only settings)
│   │   ├── device_settings.dart           # DeviceSettings: the two switches, water versions, and per account the restore answer, the past-data choice, deletions, changes waiting for Health Connect, burned calories by day
│   │   └── notification_service.dart      # MacroAlertEvaluator & flutter_local_notifications dispatcher
│   ├── screens/
│   │   ├── today_screen.dart              # Daily/Weekly intake ring, alerts, water, body strip, meal groups
│   │   ├── log_meal_screen.dart           # Unified search, source filter, portion sheet, custom food & CSV import
│   │   ├── insights_screen.dart           # 7D/30D calorie bar chart, KPIs, weekly budget, Health Connect & weight chart
│   │   └── profile_screen.dart            # Google account, fitness mode, daily/weekly goals, alerts, Claude/MCP token copy
│   └── widgets/
│       ├── adaptive_layout.dart           # WindowSizeClass, AdaptiveLayoutInfo (hinge/fold/tabletop), AdaptiveTwoPane
│       ├── motion/                        # SharedAxisSwitcher (tab changes), StaggeredEntrance, AnimatedCount
│       ├── macro_charts.dart              # CalorieRing, MacroProgressRow, CalorieBarChart, WeightSparklineChart
│       ├── ring_painter.dart              # Shared ring painter (calorie ring, macro rings)
│       ├── macro_ring.dart                # MacroRing: springy per-macro ring with a count-up number
│       ├── calorie_figures.dart           # CalorieFigures: Eaten, Burned and Left under the calorie ring, with the burned status line
│       ├── meal_entry_card.dart           # MealEntryCard: photo-led card for one logged food
│       ├── food_result_card.dart          # FoodResultCard: Log result with energy-split bar & springy quick add
│       ├── macro_split_bar.dart           # MacroSplitBar: protein/carbs/fat share of a food's energy
│       ├── barcode_scanner_sheet.dart     # MobileScanner camera + manual EAN/UPC lookup + sample barcodes
│       ├── google_health_backup_card.dart # Profile card: Health Connect write switch, Drive backup switch, status, buttons
│       ├── restore_sheet.dart             # What a Drive backup holds that the account lacks; Restore / Not now
│       ├── past_data_sheet.dart           # "Past data found": what the account and its Drive backup hold; Restore past data / Start fresh / Not now
│       └── meal_photo_sheet.dart          # Direct rear camera capture + automatic AI vision breakdown & SG FoodID match
├── server.js                              # Node.js static web host, Open Food Facts proxy, AI Vision endpoint, MCP & AI REST API
├── firestore.rules                        # Owner-scoped Cloud Firestore security & strict schema validation rules
├── firebase-blueprint.json                # Declarative entity schema for all 6 Firestore collections
├── firebase-applet-config.json            # Firebase projectId & firestoreDatabaseId config loaded by server.js
├── android/                               # Android API 26–36 (compileSdk 37, targetSdk 36, FlutterFragmentActivity, least-privilege manifest)
├── ios/                                   # iOS 17 & 18 (IPHONEOS_DEPLOYMENT_TARGET 17.0, Info.plist privacy keys, GoogleService-Info.plist)
├── web/                                   # Web shell (index.html: localhost redirect, __wongCaptureCameraPhoto & __wongCompressImageToJpeg)
├── tool/mockups/                          # Renders docs/mockups/ from the real app (five devices, dark & light); see docs/STORYBOARD.md
└── test/                                  # Flutter unit/widget/adaptive/vision tests & Node.js server security tests
```

### Multi-Platform Firebase & OS Configuration

- **Firebase Selection (`lib/firebase/firebase_config.dart`)**: `AppFirebaseConfig.currentPlatform` selects `AppFirebaseConfig.web`, `AppFirebaseConfig.android`, or `AppFirebaseConfig.ios` (`iosBundleId: 'com.thewongnutrition.theWongNutrition'`), all targeting project `universal-sunspot-1m2sj` and named Firestore database `the-wong-nutrition-db`.
- **Android (`android/app/build.gradle.kts`, `AndroidManifest.xml`)**: Compiles against API 37 and targets API 36 (`compileSdk = 37`, `targetSdk = 36`, `minSdk = 26`, Java 17, Android 15/16+ compatible) with `android:allowBackup="false"`, `android:usesCleartextTraffic="false"`, `android:resizeableActivity="true"`, `<uses-feature android:name="android.hardware.camera" android:required="false" />`, `<queries>` intent for `android.media.action.IMAGE_CAPTURE`, full `configChanges` for seamless fold/unfold & rotation, and `MainActivity : FlutterFragmentActivity()`.
- **iOS (`ios/Runner.xcodeproj/project.pbxproj`, `ios/Runner/Info.plist`, `ios/Runner/GoogleService-Info.plist`)**: Targets iOS 17 & 18 (`IPHONEOS_DEPLOYMENT_TARGET = 17.0`, `PRODUCT_BUNDLE_IDENTIFIER = com.thewongnutrition.theWongNutrition`) with `UIApplicationSceneManifest` (`SceneDelegate`), `GoogleService-Info.plist`, and required privacy usage strings (`NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription`, `NSHealthShareUsageDescription`).

### Client State & Real-Time Sync

`NutritionStore` (`lib/services/nutrition_store.dart`) is a `ChangeNotifier` injected from `main.dart` into `AppShell` and all four screens.

- Subscribes to `FirebaseAuth.instance.authStateChanges()`. When a user signs in, `_attachFirestoreListeners` opens 6 owner-scoped `.snapshots()` streams and clears local state on sign-out. The five record collections go through `ownerRecords` (`lib/firebase/owner_records.dart`), which has no limit: Firestore answers in document id order, so a limit would hide the newest records and leave them out of backups.
- Supports offline/in-memory execution in tests via `NutritionStore(enableFirebase: false)`.
- Any write action (`logFood`, `addWater`, `saveProfile`, `saveBodyMetric`, `syncHealthConnect`, `saveCustomFood`) invokes `_ensureAuthenticatedForWrite()` when Firebase is enabled, prompting Google Sign-In if signed out.
- After its own write succeeds, each action tells `healthWrite` and `backup` (section 9). Those calls are not awaited and cannot throw, so they never affect the write.

## 2. Adaptive Layout, Orientation & Foldable Architecture

The app implements Material Design 3 canonical adaptive layouts for `20:9` phones, `3:4` tablets, landscape orientations, expanded desktops, and dual-screen/soft-fold foldables (see [docs/STORYBOARD.md](STORYBOARD.md) for visual mockups and full breakpoint table).

### Breakpoints, Hinge Geometry & `AdaptiveTwoPane` (`lib/widgets/adaptive_layout.dart`)

- **`WindowSizeClass`**:
  - `compact`: width `< 600dp` (portrait phones and foldable cover screens)
  - `medium`: `600dp <= width < 840dp` (landscape phones, unfolded foldables, `3:4` portrait tablets)
  - `expanded`: width `>= 840dp` (large unfolded foldables, landscape tablets, desktops)
- **`AdaptiveLayoutInfo.of(context)`**:
  - Inspects `MediaQuery.of(context).displayFeatures` for `DisplayFeatureType.hinge` and `DisplayFeatureType.fold`:
    - **Vertical hinge / fold** (`b.height > b.width && b.left > 0 && b.right < size.width`) is captured as `hingeBounds`.
    - **Tabletop posture** (`b.width > b.height && state == DisplayFeatureState.postureHalfOpened`) sets `isTabletopPosture = true`.
  - **Navigation & Content Width**: `useNavigationRail` activates at `medium` (`>= 600dp`); `useExtendedRail` activates only when `size.width >= 1040 && hingeBounds == null` (`railWidth` is `0dp` on compact, `81dp` collapsed, `256dp` extended; `contentWidth = max(0, width - railWidth)`).
  - **Two-Pane Threshold**: `useTwoPane` is enabled when `(hingeBounds != null && size.width >= 640) || contentWidth >= 640`, preventing cramped two-pane layouts on `660×360` medium landscape phones (`contentWidth = 579dp`).
  - **Crease & Physical Hinge Buffer (`paneGap`)**: When `hingeBounds != null`, reserves `max(hingeBounds.width, 24.0).clamp(24.0, 48.0)` so both wide physical hinges (e.g., `28dp`) and zero-width soft folds (Galaxy Z Fold / Pixel Fold) always receive at least a `24dp` crease buffer. Without a vertical hinge, `paneGap` is `20dp` (`expanded`) or `16dp` (`medium`).
- **`AdaptiveTwoPane`**:
  - When `!info.useTwoPane`, stacks `primary` and `secondary` vertically (centered in a `640dp` max-width column when `useNavigationRail` is active).
  - When `info.useTwoPane` and a vertical `hingeBounds` sits inside the `1120dp` content canvas with at least `200dp` available on each side, computes exact `leftWidth` and `rightWidth` around `hinge.center.dx` so neither pane crosses the physical fold. Otherwise falls back to a proportional `Row` using `primaryFlex` / `secondaryFlex`.
  - Used across all four screens: `TodayScreen` (`11:10`), `LogMealScreen` (`5:6`, `fillHeight: true` with independent scrollable panes), `InsightsScreen` (`1:1`), and `ProfileScreen` (`1:1`).

### Adaptive Navigation Shell & Modal Ergonomics (`lib/main.dart`)

- **Compact (`< 600dp`)**: Bottom M3 `NavigationBar` (`68dp`) with a `FloatingActionButton` on **Today** and **Insights**.
- **Medium / Expanded (`>= 600dp`)**: Transitions seamlessly to a left `NavigationRail`:
  - Wrapped in `LayoutBuilder` → `SingleChildScrollView` → `ConstrainedBox(minHeight)` → `IntrinsicHeight` so short `360dp` landscape viewports remain scrollable without vertical overflow.
  - Collapsed rail renders a top `FloatingActionButton`; extended rail (`>= 1040dp`, no vertical hinge) renders a `FilledButton.icon` (`Quick Log`).
  - **Content-Scoped `Scaffold`**: The `NavigationRail` sits beside an `Expanded(child: Scaffold(...))` hosting the `1120dp` centered canvas so `SnackBar` notifications stay scoped to the content pane and never cover rail destinations.
- **Responsive Modal Bottom Sheets**: `BarcodeScannerSheet`, `MealPhotoSheet`, and the scrollable `Quick Log` menu set `isScrollControlled: true` and `constraints: BoxConstraints(maxWidth: 560)` so modals stay centered and ergonomic on tablets, desktops, and short landscape screens.

### Android Multi-Window & Fold Continuity (`android/app/src/main/AndroidManifest.xml`)

- Declares `android:resizeableActivity="true"` on both `<application>` and `.MainActivity`.
- Handles `orientation|keyboardHidden|keyboard|screenSize|smallestScreenSize|locale|layoutDirection|fontScale|screenLayout|density|uiMode` in `android:configChanges` so live fold/unfold transitions (e.g., `340×800` cover → `720×840` unfolded) and orientation rotations preserve active tab and UI state without restarting the Activity.

## 3. Cloud Firestore Schema (6 Collections)

All six collections are top-level, strictly private per-user documents validated by `firestore.rules` and defined in `firebase-blueprint.json`. Every collection binds document IDs to the authenticated caller's `uid` so cross-user document ID squatting is impossible.

| Collection | Document ID Pattern (Rule Binding) | Immutable Fields (on update) | Purpose |
| --- | --- | --- | --- |
| `/userProfiles/{uid}` | `{uid}` (`isOwner(uid)`) | `ownerId` | Daily/weekly macro targets, fitness goal mode, Health Connect auto-adapt flag, and alert settings |
| `/mealEntries/{entryId}` | `{uid}_meal_<microseconds>` (`hasCallerUidPrefix`) | `ownerId`, `loggedAt` | Logged foods/beverages with macros, source metadata, barcode, and optional compressed `photoDataUrl` |
| `/hydrationLogs/{logId}` | `{uid}_{YYYY-MM-DD}` (exact `uid + '_' + dateKey`) | `ownerId`, `dateKey` | Daily water intake (`waterMl`, integer 0–20000) |
| `/bodyMetrics/{metricId}` | `{uid}_hc_{YYYY-MM-DD}` or `{uid}_bm_<microseconds>` (`hasCallerUidPrefix`) | `ownerId`, `dateKey` (`recordedAt` mutable on same-day upsert) | Weight, body fat %, lean mass, BMI, BMR, height, active calories, and integer steps |
| `/customFoods/{foodId}` | `{uid}_bc_{barcode}` or `{uid}_food_<microseconds>` (`hasCallerUidPrefix`) | `ownerId` (`createdAt` mutable on barcode cache upsert) | User custom foods, cached scanned barcodes, and imported HPB SG FoodID CSV rows |
| `/macroAlerts/{alertId}` | `{uid}_alert_{scope}_{nutrient}_{severity}_{periodKey}` (`hasCallerUidPrefix`) | `ownerId`, `dateKey`, `scope`, `nutrient`, `severity`, `createdAt` | Daily/weekly warning, exceeded, or reminder alert records (`dismissed` is mutable) |

### Key Field Constraints (`firestore.rules`)

- **Strict Integer & Timestamp Types**:
  - `isIntRange(value, minVal, maxVal)` enforces `value is int` on integer targets/counters (`userProfiles` calorie/macro/water/step goals, `warningThresholdPct`, `reminderHour`; `hydrationLogs.waterMl`; `bodyMetrics.steps`).
  - `isIsoTime(value)` enforces ISO-8601 format (`size` 19–64, matching `^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}.*$`).
  - `isDateKey(value)` enforces `^[0-9]{4}-[0-9]{2}-[0-9]{2}$`.
- **`userProfiles`**: `fitnessGoalMode` ∈ `['cut', 'maintain', 'lean_bulk', 'recomp']`; `targetWeightKg` 25–300; `dailyCalorieGoal` int 800–10000; `dailyProteinGoal` int 20–600; `dailyCarbsGoal` int 0–1200; `dailyFatGoal` int 10–400; `dailyWaterMlGoal` int 500–10000; `dailyStepsGoal` int 1000–100000; `weeklyCalorieGoal` int 5600–70000; `weeklyProteinGoal` int 140–4200; `weeklyCarbsGoal` int 0–8400; `weeklyFatGoal` int 70–2800; `warningThresholdPct` int 70–100; `reminderHour` int 0–23.
- **`mealEntries`**: `mealType` ∈ `['breakfast', 'lunch', 'dinner', 'snack']`; `source` ∈ `['sg_food_id', 'open_food_facts', 'custom', 'photo', 'barcode']`; `servings` 0.05–50; `calories` 0–15000; `proteinG`/`fatG` 0–1000; `carbsG` 0–2000; `fiberG` 0–300; `sugarG` 0–500; `sodiumMg` 0–30000; `photoDataUrl` empty or `<= 110,000` chars matching `^data:image/(jpeg|jpg|png|webp);base64,[A-Za-z0-9+/=]+$`.
- **`bodyMetrics`**: `weightKg` 25–300; `bodyFatPct` 0–75; `leanBodyMassKg` 0–200; `bmi` 0–80; `bmrKcal` 0–6000; `heightCm` 0–260; `activeCaloriesKcal` 0–10000; `steps` int 0–150000; `source` ∈ `['health_connect', 'manual']`.
- **`customFoods`**: `source` ∈ `['sg_food_id', 'open_food_facts', 'custom']`; `servingGrams` 0–5000; `calories` 0–10000; macros match `mealEntries` bounds.
- **`macroAlerts`**: `scope` ∈ `['daily', 'weekly', 'reminder']`; `nutrient` ∈ `['calories', 'protein', 'carbs', 'fat', 'water']`; `severity` ∈ `['warning', 'exceeded', 'reminder']`; `message` 1–240 chars; `currentValue`/`targetValue` 0–100000.

## 4. Google Health Connect Data Flow & Adaptive Goal Calculation

### Android Setup & Read Flow (`lib/services/health_connect_service.dart`)

1. **Platform Guard**: `HealthConnectService.isNativeAndroid` restricts native Health Connect calls to Android (`!kIsWeb && defaultTargetPlatform == TargetPlatform.android`). On Web and iOS, users log body metrics via the Insights **+ Log** modal (`source: 'manual'`), which triggers the same adaptive calculator.
2. **Android Host Hooks**:
   - `MainActivity` extends `FlutterFragmentActivity`.
   - `AndroidManifest.xml` declares `<queries><package android:name="com.google.android.apps.healthdata" /></queries>`, the Android 13- rationale filter (`androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE`), and the Android 14+ `ViewPermissionUsageActivity` alias (`android.intent.action.VIEW_PERMISSION_USAGE`).
3. **Least-Privilege Read-Only Permission Request** (the opt-in write path is separate; see section 9): `syncFromGoogleHealth()` calls `_health.configure()`, verifies `isHealthConnectAvailable()`, and requests `HealthDataAccess.READ` exclusively for the 8 types in `HealthConnectService.readTypes` (backed by 7 read-only permissions in `AndroidManifest.xml`):
   - **30-day body composition window (latest sample taken)**: `WEIGHT`, `BODY_FAT_PERCENTAGE`, `LEAN_BODY_MASS`, `BODY_MASS_INDEX`, `BASAL_ENERGY_BURNED`, `HEIGHT`.
   - **Start-of-day to now activity window (summed)**: `ACTIVE_ENERGY_BURNED`, plus `getTotalStepsInInterval` (`STEPS`).
4. **Unit Normalization & Derived Fallbacks**:
   - Fractional body fat (`0 < bodyFatPct <= 1.0`) is scaled `× 100`.
   - Meter-based height (`0 < heightCm < 3.0`) is scaled `× 100`.
   - Missing weight falls back to `lastKnownWeightKg` (and then `currentProfile.targetWeightKg` only if other recent health records exist).
   - Missing `leanBodyMassKg` falls back to `effectiveWeight * (1 - bodyFatPct / 100)`.
   - Missing `bmi` falls back to `effectiveWeight / (heightM ^ 2)`.
5. **Persistence**: Saved as `bodyMetrics/{uid}_hc_{YYYY-MM-DD}` with `source: 'health_connect'`.

### Adaptive Goal Calculation (`FitnessGoalCalculator.adaptProfileFromMetric`)

When `profile.healthConnectAutoAdapt` is `true`, `NutritionStore.saveBodyMetric()` recalculates and persists `UserProfile` targets:

| Metric | Formula & Clamping |
| --- | --- |
| **Lean Body Mass** | Synced `leanBodyMassKg` (> 20), else `weight * (1 - bodyFatPct / 100)` when `3 < bodyFatPct < 60`, else `weight * 0.80` |
| **BMR** | Synced `bmrKcal` (> 800), else Katch-McArdle: `370 + (21.6 * leanMass)` |
| **Active Calories** | Synced `activeCaloriesKcal` (> 50), else `steps * 0.045` (when `steps > 1000`), else `350` |
| **Estimated TDEE** | `(bmr * 1.15) + activeKcal` |
| **Daily Calories** | `clampInt(estimatedTdee + mode.calorieDelta, 1200, 5000)` |
| **Daily Protein** | `proteinBaseKg = leanMass > 30 ? (leanMass * 0.65 + weight * 0.35) : weight`; `clampInt(proteinBaseKg * mode.proteinPerKg, 60, 320)` |
| **Daily Fat** | `max((targetCalories * 0.26) / 9.0, weight * 0.7)`, clamped to `35–180 g` |
| **Daily Carbs** | `clampInt((targetCalories - proteinG * 4 - fatG * 9) / 4.0, 40, 650)` |
| **Daily Water** | `clampInt(weight * 35 + activeKcal * 0.6, 1800, 5000)` ml |
| **Weekly Targets** | `weeklyCalorieGoal`, `weeklyProteinGoal`, `weeklyCarbsGoal`, `weeklyFatGoal` set to `7 ×` respective daily targets |

**`FitnessGoalMode` Parameters (`lib/models/nutrition_models.dart`)**:

| Mode (`id`) | Calorie Delta (kcal/day) | Protein Factor (`g/kg`) |
| --- | --- | --- |
| Fat Loss (`cut`) | `-350` | `2.2` |
| Maintain (`maintain`) | `0` | `1.8` |
| Body Recomp (`recomp`) | `-150` | `2.3` |
| Lean Bulk (`lean_bulk`) | `+250` | `2.0` |

## 5. Daily & Weekly Macro Alert Pipeline

After every `NutritionStore.logFood()` call:

1. Daily totals (`selectedDateKey`) and rolling Monday–Sunday weekly totals (`_weekStart` through `+6 days`) are aggregated via `MacroTotals.fromEntries()`.
2. `MacroAlertEvaluator.evaluate()` checks calories, protein, carbs, and fat for `daily` (and `weekly` when `alertOnWeeklyExceeded` is enabled) against per-nutrient toggles (`alertOnCaloriesExceeded`, `alertOnProteinExceeded`, `alertOnCarbsExceeded`, `alertOnFatExceeded`).
3. **Thresholds**:
   - `ratio > 1.0` → `severity: 'exceeded'`
   - `ratio >= warningThresholdPct / 100.0` (when `< 1.0`) → `severity: 'warning'` (suppressed if an `exceeded` alert already exists)
4. **Deterministic Deduplication**: Alert IDs are `{ownerId}_alert_{scope}_{nutrient}_{severity}_{periodKey}`, where `periodKey` is `dateKey` for daily alerts and the Monday `weekStartKey` for weekly alerts—preventing duplicate alerts within the same day or Monday–Sunday week.
5. **Delivery & Sync**: New alerts are dispatched via `NotificationService.showMacroAlert()` on Android channel `macro_alerts` (`Importance.high`, skipped on Web) and written to `macroAlerts/{alertId}`, surfacing as dismissible banners on `TodayScreen` and a count badge on the **Today** navigation tab.

## 6. Unified Food Database Search & Proxy Architecture

```text
Flutter Client (FoodDatabaseService)
 ├── Local Offline Search (instant, no network)
 │    ├── User's synced customFoods (cached barcodes, custom foods, imported SG FoodID CSV)
 │    └── Built-in SgFoodIdCatalog (55 Singapore dishes across 9 categories)
 │
 └── Live Packaged Food & Barcode Lookup (Open Food Facts)
      ├── Android / iOS    ──► Direct HTTPS to world.openfoodfacts.org
      └── Web Browser      ──► Same-origin Node.js proxy in server.js
                                ├── GET /api/food/barcode/:barcode
                                └── GET /api/food/search?q=<query>&sg=<0|1>
```

- **Local Search (`FoodDatabaseService.searchLocal`)**: Tokenized substring match across name, brand, barcode, and category, deduplicated by `name|barcode`.
- **Live Search (`FoodDatabaseService.searchOpenFoodFacts`)**: Debounced 420 ms in `LogMealScreen` (for queries ≥ 2 chars). Queries Singapore-tagged products first (`countries_tags_en=singapore`); if fewer than 6 items return, merges global Open Food Facts results (deduplicated by barcode, capped at 20 items).
- **Barcode Lookup (`FoodDatabaseService.lookupBarcode`)**:
  1. Validates barcode via `InputSanitizer.sanitizeBarcode()` (`^[0-9A-Za-z-]{4,64}$`).
  2. Checks user's synced `savedFoods` cache first (zero network call on hit).
  3. Queries Open Food Facts v2 product API (direct on mobile; `/api/food/barcode/:barcode` on Web) with an 8 s client timeout (9 s upstream proxy timeout, 300 s public cache header on proxy).
  4. `parseOpenFoodFactsProduct()` prefers `_serving` nutriments when `energy-kcal_serving` is present and falls back to `_100g` (converting kJ via `/ 4.184` and sodium g → mg via `× 1000`).
  5. Logging a scanned item auto-caches it into `customFoods/{uid}_bc_{barcode}` (skipped if already cached).

## 7. Direct Camera Capture, Adaptive JPEG Compression & AI Meal Photo Analysis

```text
MealPhotoSheet ("Take Photo" / "Gallery")
 ├── Web / PWA ──► web_camera_bridge.dart (dart.library.js_interop)
 │                  ├── web/index.html: window.__wongCaptureCameraPhoto()
 │                  │    ├── Live rear getUserMedia viewfinder (1280×960, Flip, Shutter, Esc)
 │                  │    └── Fallback: hidden <input type="file" accept="image/*" capture="environment">
 │                  └── web/index.html: window.__wongCompressImageToJpeg()
 │                       └─► HTML5 <canvas> adaptive JPEG (<= 74 KB raw, EXIF/GPS stripped)
 ├── Android / iOS ──► ImagePicker (CameraDevice.rear, max 1024×1024, quality 80)
 │                      └─► ImageThumbnailCompressor (background isolate, EXIF/GPS-stripped, upright-rotated)
 │                           ├── compressForAnalysis(): 1024px JPEG <= 550 KB raw for AI Vision
 │                           └── compressToJpeg()     : <= 74 KB raw thumbnail for Firestore sync
 │
 └── MealPhotoAnalyzerService.analyzePhoto() (3-Tier Automatic Pipeline)
      ├── Tier 1A: Hosted POST /api/food/analyze-photo (Gemini 2.5 Flash, Bearer token quota gate)
      ├── Tier 1B: Optional encrypted local Gemini key (OpenAPI responseSchema, thought-part filter, model fallback)
      └── Tier 2 : 100% offline VisualPlateSignature (48×48 RGBA pixel cues) + HPB SG FoodID ranker + diagnostics
```

### Web Live Viewfinder & Native Camera Bridge

- **`lib/services/web_camera_bridge.dart` (+ `_web.dart` / `_stub.dart`)**: Uses conditional `dart.library.js_interop` imports so Web calls `window.__wongCaptureCameraPhoto()` and `window.__wongCompressImageToJpeg()` while Android/iOS compile to a zero-overhead stub and use native `ImagePicker` (`preferredCameraDevice: CameraDevice.rear`).
- **`web/index.html` (`window.__wongCaptureCameraPhoto` & `window.__wongCompressImageToJpeg`)**:
  - Live viewfinder renders a dark-mode `role="dialog"` rear camera (`facingMode: { ideal: 'environment' }`, `audio: false`) with plate reticle, Flip toggle, `72×72` emerald shutter button, Escape/Cancel dismissal, monotonic `streamSeq` race-guard + track cleanup, and fallback to `<input type="file" accept="image/*" capture="environment">`.
  - `window.__wongCompressImageToJpeg(base64Input, mimeType, maxBase64Chars)` (bridged by `compressWebImageToJpegThumbnail()`) re-encodes Web Gallery uploads via HTML5 `<canvas>` across 7 adaptive `(maxDim, quality)` steps (`520@0.76` down to `140@0.32`), stripping EXIF/GPS metadata and guaranteeing synced thumbnails stay `<= 74 KB` raw.
- **Android Manifest Camera Support**: `AndroidManifest.xml` declares `<uses-feature android:name="android.hardware.camera" android:required="false" />` and `<intent><action android:name="android.media.action.IMAGE_CAPTURE" /></intent>` under `<queries>`.

### Dual-Tier Isolate JPEG Compressor (`lib/services/image_thumbnail_compressor.dart`)

- Runs pure-Dart `package:image` decoding/encoding in a background isolate (`compute(_compressSync, ...)`), always re-encoding to JPEG so EXIF/GPS metadata is stripped and calling `img.bakeOrientation(decoded)` to bake upright rotation:
  - **`compressForAnalysis(rawBytes, maxRawBytes: 550000)`** (input cap `25 MB`): Steps through `(1024, 84)`, `(896, 78)`, `(768, 72)`, and `(640, 66)` to guarantee crisp `1024px` `<= 550 KB` analysis JPEGs even for large 3–12 MB phone gallery photos.
  - **`compressToJpeg(rawBytes, maxRawBytes: 74000)`** (input cap `20 MB`): Steps through `(520, 76)`, `(440, 68)`, `(360, 60)`, `(280, 52)`, `(220, 44)`, `(180, 38)`, and `(140, 32)` so synced thumbnails remain `<= 74,000` raw bytes (`~98.7 KB` base64 + `23 B` data URI header, safely under Firestore's `110,000`-char `photoDataUrl` ceiling).

### Encrypted Local Key Storage & Key Verification (`lib/services/local_key_storage.dart`)

- `LocalSecretStore` abstracts encrypted local persistence for optional user-owned Gemini Vision keys (`MemorySecretStore` for deterministic unit/widget tests; `SecureLocalSecretStore` in production using `flutter_secure_storage` under key `wong_nutrition_gemini_vision_key`):
  - **Android**: Android Keystore
  - **iOS**: iOS Keychain configured with `IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device)` (excluded from iCloud backups)
  - **Web**: Web Crypto AES-GCM encrypted browser storage
- `NutritionStore.initialize()` loads any saved local key via `photoAnalyzer.loadSavedGeminiKey()`; `ProfileScreen` persists or clears via `photoAnalyzer.saveUserGeminiApiKey()` and offers a 1-tap **Test Gemini Key** action (`MealPhotoAnalyzerService.testGeminiApiKey()`) that verifies connectivity across `geminiModelChain` and reports real HTTP/network diagnostics immediately; explicit `NutritionStore.signOut()` wipes both in-memory and device-stored copies via `photoAnalyzer.clearSavedGeminiKey()`.

### 3-Tier Automatic Meal Photo Analyzer (`lib/services/meal_photo_analyzer.dart`)

1. **Tier 1A — Hosted Cloud Vision (`POST /api/food/analyze-photo`)**: When `base64Image.length <= 1,950,000`, posts image bytes, normalized MIME type, `mealType`, and single-line filename `hint` (with Firebase `Authorization: Bearer <idToken>` when signed in; 18 s client / 22 s upstream timeout). Uses a dish-first registered-dietitian prompt (identifying the actual cuisine—Japanese, Western, Chinese, Korean, desserts, drinks, fruit, or Singapore hawker food—without forcing hawker names unless genuinely shown) and skips `part.thought === true` reasoning blocks before parsing JSON.
2. **Tier 1B — Optional Encrypted Local Gemini Vision Key**: If the hosted endpoint is unconfigured/unavailable and a local Gemini key is saved (`SecureLocalSecretStore`), calls `generativelanguage.googleapis.com/v1beta/models/<model>:generateContent` via the `x-goog-api-key` header (25 s timeout) with:
   - **OpenAPI `responseSchema`** (`_mealResponseSchema`) enforcing `dishName`, `servingLabel`, `confidence`, `calories`, `proteinG`, `carbsG`, `fatG`, and `items[]`.
   - **Dish-first nutritionist prompt** requiring itemized breakdowns whose sum matches total macros.
   - **Thinking-part filtering**: Skips Gemini 2.5 reasoning parts where `part['thought'] == true` so structured JSON in subsequent parts parses reliably.
   - **Multi-model fallback chain (`geminiModelChain`)**: Automatically falls back across `gemini-2.5-flash` → `gemini-3.5-flash-lite` → `gemini-2.5-flash-lite` on `404`/`429`/`503` while failing fast on auth errors (`400`/`401`/`403`).
3. **Tier 2 — Offline Visual + HPB SG FoodID Matcher & Transparent Diagnostics**: Downsamples captured bytes to a `48×48` RGBA frame via `ui.instantiateImageCodec` to compute `VisualPlateSignature` ratios and ranks all 55 built-in HPB SG FoodID dishes. `MealPhotoSheet` transparently badges the exact engine/model (`Gemini Vision · <modelUsed> · <CONFIDENCE>` vs. offline heuristic) and surfaces real `diagnosticMessage` errors (e.g., invalid key HTTP 400) rather than failing silently.

## 8. Hosted MCP JSON-RPC 2.0 & AI REST Server (`server.js`)

`server.js` serves the Flutter Web SPA from `build/web/`, proxies Open Food Facts requests, hosts `/api/food/analyze-photo`, and exposes rate-limited, authenticated AI endpoints backed by `firebase-admin` (`getAuth` + `getFirestore(app, cfg.firestoreDatabaseId)`).

### Endpoints

| Route | Allowed Methods | Auth | Description |
| --- | --- | --- | --- |
| `/healthz` | `GET` (or any) | Public | Liveness check (`{ "ok": true, "app": "The Wong Nutrition" }`) |
| `/api/ai/manifest.json` | `GET`, `HEAD` | Public | Discovery manifest listing MCP endpoint, REST routes, auth scheme, and tool schemas |
| `/api/ai/mcp` | `POST` | Bearer | MCP JSON-RPC 2.0 endpoint (max JSON body: 32 KB) |
| `/api/ai/summary` | `GET` | Bearer | Equivalent to `get_nutrition_summary` (`?days=1..30`) |
| `/api/ai/meals` | `GET` | Bearer | Equivalent to `list_meal_entries` (`?limit=1..50`) |
| `/api/ai/body-metrics` | `GET` | Bearer | Equivalent to `get_body_composition` (`?limit=1..30`) |
| `/api/ai/goals` | `GET` | Bearer | Equivalent to `get_macro_targets` |
| `/api/food/analyze-photo` | `POST` | Bearer (when `GEMINI_API_KEY` set) | Gemini 2.5 Flash meal photo vision & itemized macro breakdown (max body: 2 MB) |
| `/api/food/barcode/:code` | `GET`, `HEAD` | Public | Proxies Open Food Facts v2 product lookup |
| `/api/food/search` | `GET`, `HEAD` | Public | Proxies Open Food Facts search (`?q=...&sg=1`) |

### MCP JSON-RPC 2.0 Protocol (`POST /api/ai/mcp`)

- **`initialize`**: Returns `protocolVersion: "2025-03-26"`, `serverInfo: { name: "the-wong-nutrition", version: "1.0.0" }`, and `capabilities: { tools: {} }`.
- **`tools/list`**: Returns `MCP_TOOLS` array.
- **`tools/call`**: Executes `runMcpTool(uid, params.name, params.arguments)` and returns `{ content: [{ type: "text", text: "<pretty-printed JSON>" }] }`.
- **Error Handling**: Parse/size errors return JSON-RPC code `-32700` (HTTP `400` or `413`); non-object payloads return `-32600` (HTTP `400`); unknown methods or tools return `-32601`.
- **Sorting & Token Efficiency**: `fetchUserNutritionData()` reads bounded owner-scoped snapshots (`mealEntries` 200, `bodyMetrics` 60, `hydrationLogs` 30, `macroAlerts` 40), sorts newest-first, slices to the requested limit, and strips `photoDataUrl` into `hasPhoto: boolean` so base64 images never bloat LLM context windows.

## 9. Health Connect Writing, Google Drive Backup & Restore

Three opt-in features sit beside the store. All three are off by default, none adds a field to any Firestore document, and a failure in any of them never fails or delays logging a meal. `NutritionStore` builds them and calls them after its own writes; each is behind an interface so tests use fakes.

```text
NutritionStore (logFood, deleteMeal, addWater, saveProfile, saveBodyMetric, saveCustomFood)
 ├── healthWrite: HealthWriteService ──► HealthWriter ──► HealthConnectWriter (health plugin, Android)
 ├── backup:      BackupService ──┐
 └── restore:     RestoreService ─┴─► DriveSession ──► DriveAuth (token in memory)
                                         │          └► DriveBackupClient ──► HttpDriveBackupClient (Drive v3 REST)
                                         └── BackupDataSource ◄── StoreBackupSource (the store's records & restore writes)
 DeviceSettings ──► LocalSettingsStore (flutter_secure_storage): the two switches, "Not now", pending deletions
```

### Writing meals and water to Health Connect (`lib/services/health/`)

- **Switch**: "Write meals and water to Health Connect" in Profile. Turning it on calls `HealthWriter.requestWriteAccess()` (write access to `NUTRITION` and `WATER` only); unless both are granted the switch stays off. Not Android: the switch is disabled and says Health Connect is Android only. The setting is stored on the device (`DeviceSettings.healthWriteEnabled`).
- **What is written**: `HealthRecordMapper` turns a `MealEntry` into a nutrition record (name, meal type, time, energy, protein, carbs, fat) and a day's water total into one hydration record. A meal logged for another day is placed at midday of that day. Deleting a meal removes its record; water back at zero removes the day's record.
- **Idempotent by client record id**: every record is written with Health Connect's `clientRecordId` and `clientRecordVersion` (`Health.writeMeal`, `Health.writeHealthData`). Health Connect replaces a record with the same id and a lower version and ignores one whose version is not higher, so a retry or a re-sync never adds a copy. Meals use version `1` (a logged meal never changes). The day's water uses the time of the change in milliseconds, raised to one more than the day's last version whenever the clock has not moved on (`HealthRecordMapper.nextVersion`: two changes in one millisecond, or a clock set back); the last version of each of the newest 60 days is kept on the device (`DeviceSettings.waterVersions`, per device because Health Connect holds one water record a day for the whole phone), so the latest total always wins. Deletes use `Health.deleteByClientRecordId`, so no Health Connect record id is stored anywhere. The id is the app's record id without the account id in front (`twn_meal_<n>`, `twn_water_<date>`), because other apps with read access can see it.
- **A refused write waits and is retried**: when Health Connect refuses or throws on a change, the record it was about (`meal/<id>` or `water/<date>`, never its contents) joins a list kept on the device for that account (`DeviceSettings.healthQueue`, at most 500, oldest dropped). `HealthWriteService.retryWaiting()` writes each listed record again as the account holds it by then (through `HealthRecordSource`, implemented by `StoreHealthSource`; a meal that is gone is removed instead), oldest first, stopping at the first that is still refused. It runs after the next write that works, when the app returns to the foreground (`TodayScreen`), when the account's records have loaded, at app start, and when the switch is turned on. Nothing is retried before the records have loaded, so a meal not yet synced is not taken for a deleted one. The Profile card shows "N changes waiting to sync" (`HealthWriteService.waiting`).
- **No back-fill**: only changes made while the switch is on are written. Turning the switch on does not copy the meals and water logged before.
- The read sync in section 4 is unchanged.

### Backing up to Google Drive (`lib/services/backup/`)

- **Scope and token**: the Google sign-in asks for `https://www.googleapis.com/auth/drive.file` (only files this app creates). `signInWithGoogle` reads the OAuth access token from the returned credential and hands it to `DriveAuth`, which keeps it **in memory only**, with the time it was obtained; it is treated as expired after 55 minutes. After an app restart (the Firebase session persists, the token does not) or a `401`, the status reads "Reconnect Google Drive" and the Profile button runs the provider flow again (`reauthenticateWithProvider`, `reauthenticateWithPopup` on web). Nothing prompts by itself.
- **Files**: folder `The Wong Nutrition`; `nutrition-backup.json` (latest) and one `nutrition-backup-YYYY-MM-DD.json` per day (device-local date), replaced in place on later runs that day; the newest 7 dated copies are kept. Safety copies saved before "Start fresh" (`nutrition-backup-before-reset-….json`, see below) sit beside them and are left alone by backup runs. Two phones that create the same file at the same moment leave it there twice: `BackupFiles` sorts the copies by file id so every phone keeps the same one, a run reads the deletion lists of all copies, writes over the kept one and removes the others. A run that created a file lists the folder once more at its end and, if a name is there twice, does this at once; otherwise the next run does.
- **When**: with the switch on, 20 seconds after the last change (debounced), and on "Back up now". It waits until every collection has arrived from the cloud (`hasAllRecords`), so a partly loaded account never replaces a full backup. A change that arrives during a run triggers one more run, whether or not that run worked. A run that fails for a passing reason (no connection, timeout, `429`, `5xx`, `404`, unreadable answer) is tried again after 1, 5 and 15 minutes (`BackupService.retryDelays`), then waits for the next change or "Back up now"; `401` and `403` need the person and are not retried. Sign-out, an account switch and switching backup off cancel the next try.
- **`DriveBackupClient`**: find-or-create folder, list, download, upload/replace, delete. `HttpDriveBackupClient` takes an injected `http.Client`; a `429` or `5xx` is retried once after 2 s; `401`, `403`, `404`, timeouts, no connection and unreadable answers each come back as a typed `DriveFailure`. Nothing is thrown to the UI and no failure carries a token or file contents.
- **`BackupCodec`**: versioned JSON `{schemaVersion, createdAtUtc, app, counts, profile, meals, hydration, bodyMetrics, savedFoods, deleted, checksum}` built from the models' own `toMap`. `checksum` is a CRC-32 (plain Dart, `crc32.dart`) of every other key in canonical form (`canonical_json.dart`: sorted keys, whole numbers without a fraction, so the web and the Dart VM agree). Writing and reading use the same limits (20 MiB, 100,000 records a list, 2,000 deletions): `tryEncode` measures the records without photos, then adds meal photos (the small synced thumbnails only) newest first while they fit in what is left under 20 MiB, up to 14 MiB of photos. If the records alone do not fit, nothing is written and the status reads "Not backed up: this account holds more than one backup can." (`BackupPhase.tooLarge`); the app never uploads a file it would refuse to read. Decoding rules are in `docs/SECURITY.md`.
- **Deleted records**: a meal deleted in the app is recorded as `{collection, id, deletedAtUtc}`. `TombstoneLog` keeps it on the device, per account: *pending* until a backup holds it (so it survives a restart with no Drive token), and after that still *known* (the newest 2,000, together with every deletion a backup run found in Drive). Every run reads the deletion list in Drive again (`BackupReader`: every copy of the latest file, or, when that is missing, damaged or too large, the newest readable dated copy), joins it with all the device knows, and writes the result (newest 2,000). A file that cannot be downloaded stops the run, so a list in Drive is never replaced by a shorter one. This costs one download of the latest backup per run.
- **Status**: `BackupService.status` is a `ValueListenable<BackupStatus>`: unavailable (cloud sync off), signed out, off, needs reconnect, waiting for records, backing up, last backed up at, failed with a plain reason, or too large.

### Restore (`RestorePlanner`, `RestoreService`, `lib/widgets/restore_sheet.dart`)

- **After a sign-in** made in the app, once the first answer has arrived for the profile, meals, water, body metrics and saved foods (or after 10 s), the store looks for past data (`checkForPastData`, see "Past data found" below). For an account whose choice was already made on this device it sets `signInNotice` ("Loaded 42 meals from 3 Nov to 24 Dec from your account", shown once as a snackbar) and, when a Drive token is available, `RestoreService.checkAfterSignIn()` reads the backup. A session restored at app start has no token and does not check; "Restore from Google Drive" in Profile (`RestoreService.findOffer`) checks on demand, with the same reading, deletion and ownership rules.
- **What the sign-in check takes to be deleted**: a deletion made on a phone that has not backed up since is in no backup and on no other phone, and no Firestore field records it. So when the account already holds a meal, body metric or saved food that is in the backup (`RestorePlanner.continuesFrom`: the account is the one the backup was made from, still in use), the check takes every record the account lacks to have been deleted from it and offers only newer copies of records it still holds. A new, emptied or unrelated account is offered everything. The choice is fixed in the offer (`RestoreOffer.absentMeansDeleted`), so a restore that was started runs to its end. "Restore from Google Drive" in Profile always lists every record the account lacks, which is how an interrupted restore is finished and how a record is brought back on purpose.
- **`RestorePlanner`** (pure): a backup that belongs to another account is refused whole, profile and water included (`belongsTo`: the account id in its profile, or, with no profile or cloud sync off, whether any of its meals, body metrics or saved foods carries this account's id). Otherwise, by record id: a record the account lacks is restored; one both sides have is restored only when the backup's timestamp is strictly later in UTC and not more than a day after the backup's own `createdAtUtc` (`BackupTime.isLater`; a backup cannot hold a change made after it was written, and the day allows for clocks that differ and a time that lost its zone); equal or unreadable times keep the account's copy; anything in the backup's `deleted` list, in another copy of the latest file, or known to this device as deleted is left out; a record whose id does not start with this account's id is left out. A meal's time is its immutable `loggedAt`, so a meal both sides have is never rewritten. Saved foods carry no time and are restored only when missing. Water is matched by day and compared by `updatedAt`. With cloud sync off a saved food is kept under `local_food_<its id>` (or `local_bc_<barcode>`), so it too carries the account.
- **Restoring** writes only the planned records through the store's own write paths (`restoreMeal`, `restoreHydration`, `restoreBodyMetric`, `restoreProfile`, `restoreSavedFood`), so `InputSanitizer` bounds and `firestore.rules` apply. Each record keeps its id and the plan is recomputed from the current account at the start, so an interrupted restore continues without duplicates. The sheet shows progress and ends with "Restored N records" or how many were written before it stopped.
- **"Not now"** stores that backup's checksum for the account the offer was found for, and only while that account is signed in; the sign-in check does not ask again until the backup changes. Each account on the device keeps its own answer.
- **Damaged backup**: the latest file failing any decode check (too large included) shows "The backup could not be read, nothing was changed" and the newest readable dated copy is offered instead. A deletion made after that copy stays deleted on the phone that made it or backed it up, because the device still knows it.
- **Account changes**: `DriveSession` starts a new generation on every sign-in, sign-out or switch, clearing the token and folder. A backup, a look for a backup or a restore in progress checks the generation after every wait and then asks Drive for nothing more and writes nothing more; the pending offer and notice are cleared; an offer is tied to the account it was found for; the "Not now" answer, the deletions and the changes waiting for Health Connect are stored per account, side by side under one key each (`PerAccount`, the 8 accounts written most recently).

### Past data found: restore it or start fresh (`PastDataService`, `AccountResetService`, `lib/widgets/past_data_sheet.dart`)

- **The look** (`PastDataService.look`, changes nothing): the account's cloud records as loaded, and its Drive backup through `RestoreService.findOffer` (the full plan: every record the account lacks or that is newer in the backup). `PastDataSummary.from` (pure, `past_data_check.dart`) counts each place per kind with its first and last day. The backup's count leaves out recorded deletions and is empty for another account's backup (`RestorePlanner.held`). With no Drive token the summary says Drive was not checked (`DriveCheck.notConnected`) and the sheet offers "Reconnect Google Drive". Past data means a meal, a day with water, a body measurement or a saved food; a profile or an alert by itself is not.
- **When the sheet opens by itself**: after each sign-in made in the app, when either place holds past data and no choice is recorded for that account on this device (`DeviceSettings.pastDataChoice`, per account). It takes the place of the notice and the restore sheet for that sign-in. "Not now" records nothing, so the next sign-in asks again. Once "Restore past data" or "Start fresh" has completed, the choice is recorded and later sign-ins behave as before (notice, then the restore check). An account with no past data anywhere sees nothing. "Past data in your Google account" on the Profile card opens the same sheet at any time.
- **Restore past data** (`PastDataService.restorePastData`): runs `RestoreService.restore` with the full plan of the look, so recorded deletions and another account's backup stay out and nothing in the account is replaced by an older copy. With nothing to bring in it only confirms that the account's records are kept. While the account's records have not all arrived (`BackupDataSource.hasAllRecords`), neither it nor `RestoreService.restore` writes anything (`RestoreEnd.notLoaded`): a record that only looks missing would be overwritten by the backup's older copy.
- **Start fresh** (`AccountResetService.startFresh`), after a second step that lists what goes and needs "I understand this cannot be undone" ticked. Nothing is changed before that. In order:
  1. **Safety copy**: everything the account holds, plus whatever its Drive backup holds besides, is written to the app's Drive folder as `nutrition-backup-before-reset-<UTC yyyyMMddTHHmmssZ>.json`, a normal backup file. Of this account's copies the newest 3 are kept: each older copy is read first, and one that cannot be read or was made from another account (`RestorePlanner.isMadeFrom`) is never removed. An account with no records and a profile still at its defaults (`UserProfile.isDefault`) has nothing to copy, so running Start fresh again on an emptied account saves no new copy and cannot push the real one out. They are never read by a backup or a restore, never offered, and not counted among the 7 dated copies (`DriveBackupFile.isBeforeReset`). When Drive is not connected or the copy cannot be saved, nothing is deleted: the sheet says why and offers "Reconnect Google Drive" or a second tick, "Delete without a safety copy".
  2. **Delete**: every deletion is recorded in `TombstoneLog` first (one write; water under `hydrationLogs/<account>_<day>`), then alerts, meals, water, body metrics and saved foods are removed one by one through the store (`eraseMeal`, `eraseHydration`, `eraseBodyMetric`, `eraseSavedFood`, `eraseAlert`: plain Firestore deletes, so `firestore.rules` decide), and the profile is saved back to its defaults (`resetProfile`). With the Health Connect switch on, each meal's and each day's record there is removed right after its own removal, through `HealthWriteService`.
  3. **Replace the backup**: once the removed records have left the store, `BackupService.backUpNow(evenIfOff: true)` writes the latest file and today's dated copy again, when backup is on or Drive already holds a backup. A backup in Drive that was made from another account (`RestorePlanner.belongsTo`) is left alone, and the result says so. With no Drive token this step is skipped and the result says the backup may still hold the old records.
- **Interrupted, failed, run again**: only records the account still holds are removed, so a second run continues. Sign-out or an account switch is checked after every wait (`DriveSession` generation and the account id) and stops the run with nothing more written. A failed removal reports "deleting N of M"; a backup that could not be replaced is reported as such, with the records already gone. The safety copy of a run that has not finished is remembered (`DeviceSettings.resetSafetyCopy`) and kept whatever its age, so later tries cannot push the one full copy out of the newest 3. The choice is recorded only when a run completes. The sheet passes the account its confirmation was shown for (`startFresh(forOwner:)`), so a confirmation for one account never deletes another that signed in meanwhile. If the sheet is closed while a run is under way, the run goes on and its outcome is shown as a snackbar.
- **Older dated copies** in Drive still hold the removed records until they age out. They are read only when the latest file is missing or damaged, and the recorded deletions (the newest 2,000) keep them from being offered.

Setup steps for the Google Cloud project are in [docs/GOOGLE_SETUP.md](GOOGLE_SETUP.md).

## 10. Calories Burned by Activity (`lib/services/health/`)

Today shows three figures under the calorie ring: **Eaten**, **Burned** and **Left**. Burned is the active energy Health Connect holds for the day, brought in automatically. The goal is shown as saved and is never changed by it.

```text
TodayScreen ──► NutritionStore.refreshBurned / allowActivityData
                  └── burned: BurnedCaloriesService ──► ActiveEnergyReader ──► HealthConnectActiveEnergyReader (health plugin, Android)
                        └── DeviceSettings.burnedByDay (last 30 days, per account, device only)
NutritionStore.selectedDayBudget / currentWeekBudget ──► CalorieBudget ──► CalorieRing + CalorieFigures
```

- **What is read**: active energy only (`ACTIVE_ENERGY_BURNED`), never basal or total energy, for the selected day from local midnight to the next midnight, or to now for today. The value is kept within 0 to 10,000 kcal; a value that is not a number counts as nothing.
- **No double counting between apps**: the read is `Health.getHealthIntervalDataFromTypes` with one interval as long as the whole range. On Android the plugin answers it with Health Connect's own aggregate (`ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL` through `aggregateGroupByDuration`), which counts only the apps in the person's Health Connect priority list and, where two apps cover the same time, only the higher one. The app never adds up raw records.
- **The Left rule** (`CalorieBudget`, one pure class): with a plain goal, left = goal - eaten + burned. With auto-adapt on and at least one body measurement saved, the goal was derived by `FitnessGoalCalculator` from basal plus active energy, so it already allows for activity: there left = goal - eaten, burned is shown for information, and a line under the figures says so. Eaten or burned that is negative, infinite or not a number counts as zero, so every figure is always a finite number. The ring's progress and its "left / over" badge follow the same budget. Macro alerts are unchanged: they compare eaten with the goal.
- **When it is read**: when Today comes into view, when the app returns to the foreground, when the selected day changes, on pull to refresh, after sign-in or sign-out, and while Today is on screen once the last read of that day is 15 minutes old (a one-minute timer asks; `BurnedCaloriesService` decides). One read runs at a time: a request for the same day joins it, a request for another day runs after it. A workout that reaches Health Connect late changes the figure at the next read.
- **Permission**: no permission prompt appears on its own. Without the read permission Burned shows a dash with **Allow activity data**, which asks for `READ` on active calories only. When a read finds the permission refused, whether it was never given or was taken back in system settings, the figures read earlier are dropped from memory and from the device, so Burned reads as not available and adds nothing to Left, also after a restart. Not Android, no Health Connect, or a failed read each show one plain line (a failed read keeps the earlier figure); nothing is logged.
- **Where it is kept**: in memory, and for the last 30 days in the device's settings (`DeviceSettings.burnedByDay`, per account). Not in Firestore (the rules and documents are unchanged) and not in the Drive backup: Health Connect is the source and the figure is read again on demand. The existing body-metric sync still saves its own "Active" figure for the day it runs; the two are independent.
- **Weekly view**: burned is the sum over the days of the week that have a figure.
