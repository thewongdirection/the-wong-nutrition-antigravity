# Test Plan — The Wong Nutrition

This plan lists every feature and documented rule of the app against the automated tests that cover it, and names what can only be checked on a real device.

The regression suite lives in `test/regression/`. It was written from the requirements in `README.md`, `docs/ARCHITECTURE.md`, `docs/SECURITY.md` and `docs/STORYBOARD.md`, independently of the code. The earlier tests in `test/` are still part of the suite and are listed where they cover a feature.

## How to run

```bash
flutter analyze
flutter test                      # everything
flutter test test/regression      # the regression suite only
```

The date tests are written to hold in any time zone. To check a device east and west of UTC, run the suite under two zones:

```bash
TZ=Asia/Singapore  flutter test test/regression   # UTC+8
TZ=Pacific/Honolulu flutter test test/regression  # UTC-10
```

## Conventions

- **Sample data only.** No real names, e-mail addresses, health data or photos. Images are generated in code. Every key is an obvious fake (`test-key-not-real`).
- **No network.** Every HTTP client is a fake (`MockClient`); a test that reaches for the network fails.
- **Cloud sync is off** (`NutritionStore(enableFirebase: false)`), so the suite covers signed-out behaviour.
- **`// BUG:`** marks a test that was written against a defect in the app. Each comment says what was wrong. The defects have since been fixed in the app, without skipping these tests or weakening their assertions, so the comments now record what each test guards against.
- **Tests that can break the widget tree** (duplicate keys, a build that throws) sit in files of their own, so one failure cannot make unrelated tests fail: `log_screen_repeated_result_test.dart`, `log_screen_unrepresentable_numbers_test.dart`, `navigation_quick_tab_return_test.dart`.
- `test/regression/support.dart` holds shared helpers (sample foods, fake clients, window and phone settings).
- In widget tests the platform is Android unless a test sets another; iPhone behaviour is checked by setting the platform to iOS where it matters.
- The accessibility tests load the app's own font from `tool/mockups/fonts`, because the default test font draws every character as a full square and would make large-text checks fail for no real reason.

## Features against tests

Paths are relative to `test/`. "Existing" means a test that was already in the repository.

### Data rules and security

| Feature or rule | Covered by |
| --- | --- |
| Text cleaning: control characters, trimming, length limits, unicode, emoji, right-to-left text | `regression/input_sanitizer_test.dart`; existing `nutrition_models_and_security_test.dart` |
| Barcode validation: 4 to 64 letters, digits or hyphen; spaces removed; hostile input refused | `regression/input_sanitizer_test.dart`, `regression/food_database_service_test.dart`, `regression/barcode_sheet_test.dart`; existing `nutrition_models_and_security_test.dart`, `sg_food_id_and_food_db_test.dart` |
| Date keys: shape, real calendar dates, leap years, fallback | `regression/input_sanitizer_test.dart`, `regression/date_boundaries_test.dart` |
| ISO time validation | `regression/input_sanitizer_test.dart` |
| Photo data URL allowlist and 110,000 character cap | `regression/input_sanitizer_test.dart`, `regression/photo_sheet_test.dart`; existing `nutrition_models_and_security_test.dart` |
| Number clamping: null, NaN, infinity, negative, huge | `regression/input_sanitizer_test.dart`, `regression/model_serialisation_test.dart` |
| Enum ids (meal type, food source, fitness goal) and fallbacks | `regression/input_sanitizer_test.dart` |
| Profile bounds, defaults, field allowlist, round trip | `regression/model_serialisation_test.dart`; existing `nutrition_models_and_security_test.dart` |
| Meal entry bounds (servings 0.05 to 50, calories 0 to 15,000 and so on), field allowlist, round trip | `regression/model_serialisation_test.dart`, `regression/nutrition_store_test.dart` |
| Body metric bounds and source values | `regression/model_serialisation_test.dart` |
| Alert record bounds, allowed values, message length | `regression/model_serialisation_test.dart` |
| Saved food bounds and allowed sources | `regression/model_serialisation_test.dart` |
| Macro totals: empty, fractional, 5,000 entries | `regression/model_serialisation_test.dart` |
| CSV import: columns, quoting, caps (200 rows, 512 KB, 25 saved per import), formula injection | `regression/sg_food_catalog_csv_test.dart`, `regression/log_screen_test.dart`; existing `sg_food_id_and_food_db_test.dart` |
| Gemini key: format rules, device-only storage, storage name, iOS option, wipe on sign-out, never synced | `regression/local_key_storage_test.dart`, `regression/photo_analyzer_test.dart`, `regression/nutrition_store_test.dart`, `regression/profile_screen_test.dart`; existing `meal_photo_analyzer_test.dart` |
| Key sent only in the `x-goog-api-key` header; echoed keys redacted from error text | `regression/photo_analyzer_test.dart`; existing `meal_photo_analyzer_test.dart` |
| Server hardening (`server.js`) | existing `server_security_test.mjs` (Node) |

### Calculations

| Feature or rule | Covered by |
| --- | --- |
| Adaptive goals from body data: lean mass, BMR, active calories, TDEE, calories, protein, fat, carbs, water, weekly = 7 × daily, every clamp, every fitness goal | `regression/goal_calculator_test.dart`; existing `health_connect_and_alerts_test.dart` |
| Adaptive goals with bad readings (NaN, infinity, negative, huge) | `regression/goal_calculator_test.dart` |
| Alerts: warning and exceeded thresholds, per-nutrient switches, weekly switch, messages, ids, de-duplication, week keys across year end and leap day | `regression/macro_alerts_test.dart`; existing `health_connect_and_alerts_test.dart` |
| Alerts raised by logging, dismissing, badge count | `regression/nutrition_store_test.dart`, `regression/today_screen_test.dart` |
| Day totals, Monday-to-Sunday week totals, 7 and 30 day series | `regression/date_boundaries_test.dart`, `regression/nutrition_store_test.dart` |
| Date boundaries: midnight, month end, year end, 29 February, local day versus UTC day, UTC+8 and UTC-10 | `regression/date_boundaries_test.dart` (run under two `TZ` values) |
| Energy split of a food (4/4/9 kcal per gram) | existing `logging_redesign_test.dart`; `regression/chart_widgets_test.dart`, `regression/accessibility_test.dart` |

### Store behaviour (cloud sync off)

| Feature or rule | Covered by |
| --- | --- |
| Fresh store, signed-out behaviour, sign-in and sign-out with sync off | `regression/nutrition_store_test.dart` |
| Logging a food: scaling, servings limits, ids, order, source rules, timestamps, unicode names | `regression/nutrition_store_test.dart` |
| Deleting: one of many, the last meal, twice, never logged | `regression/nutrition_store_test.dart`, `regression/today_screen_test.dart`; existing `today_redesign_test.dart` |
| Many meals in a day (500 entries): totals, speed, deleting from the middle, building and scrolling the screen | `regression/nutrition_store_test.dart`, `regression/today_screen_test.dart` |
| Saved foods: save, replace, search | `regression/nutrition_store_test.dart`, `regression/log_screen_test.dart` |
| Body metrics: latest, ids, same-day replace, auto-adapt on and off | `regression/nutrition_store_test.dart`, `regression/insights_screen_test.dart` |
| Profile save | `regression/nutrition_store_test.dart`, `regression/profile_screen_test.dart` |
| Hydration: add, remove, 0 to 20,000 ml, per day | `regression/hydration_test.dart`, `regression/date_boundaries_test.dart` |
| Late writes after the store is disposed | `regression/nutrition_store_test.dart` |

### Food data

| Feature or rule | Covered by |
| --- | --- |
| Built-in Singapore catalog: 55 dishes, 9 categories, unique ids and names, sane numbers, attribution | `regression/sg_food_catalog_csv_test.dart`; existing `sg_food_id_and_food_db_test.dart` |
| Catalog and saved-food search: case, word order, unicode, odd queries, speed | `regression/sg_food_catalog_csv_test.dart`, `regression/food_database_service_test.dart` |
| Open Food Facts product parsing: per serving and per 100 g, kJ to kcal, sodium g to mg, strings as numbers, Nutri-Score, malformed and hostile values | `regression/food_database_service_test.dart`; existing `sg_food_id_and_food_db_test.dart` |
| Barcode lookup: validation before any request, cache hit, found, not found, every HTTP error, malformed bodies, network error, 8 second timeout | `regression/food_database_service_test.dart`, `regression/barcode_sheet_test.dart`; existing `sg_food_id_and_food_db_test.dart` |
| Live search: minimum length, Singapore first, global top-up, de-duplication, 20 result cap, query cleaning, errors, timeout | `regression/food_database_service_test.dart`, `regression/log_screen_test.dart`, `regression/log_screen_repeated_result_test.dart` |

### Meal photo analysis

| Feature or rule | Covered by |
| --- | --- |
| Parsing the model's answer: empty, partial, wrong types, clamps, ten item cap, text limits, unicode | `regression/photo_analyzer_test.dart`; existing `meal_photo_analyzer_test.dart` |
| Reading JSON from text: plain, fenced, wrapped in prose, truncated, not an object | `regression/photo_analyzer_test.dart` |
| Reading a Gemini answer: thought parts, several parts, every malformed shape | `regression/photo_analyzer_test.dart`; existing `meal_photo_analyzer_test.dart` |
| Tier 1A hosted endpoint: request shape, sign-in token header, image type, hint cleaning, unusable answers, size limit, 18 second timeout | `regression/photo_analyzer_test.dart`; existing `meal_photo_analyzer_test.dart` |
| Tier 1B personal key: header-only key, request shape, model chain and fallback, auth errors, empty and blocked answers, network errors, redaction, 25 second timeouts | `regression/photo_analyzer_test.dart`; existing `meal_photo_analyzer_test.dart` |
| Key test button: format check, success, auth error, rate limit, later model, network failure | `regression/photo_analyzer_test.dart`, `regression/profile_screen_test.dart` |
| Tier 2 offline estimate: always an answer, file name hints, bad bytes, every meal type, colour signature | `regression/photo_analyzer_test.dart`; existing `meal_photo_analyzer_test.dart` |
| Thumbnail and analysis image: byte and pixel caps, no enlarging, odd shapes, upright rotation, metadata stripping, bad and oversized input | `regression/thumbnail_compressor_test.dart`; existing `meal_photo_analyzer_test.dart` |
| Photo sheet: manual entry, clamping, suggestions, portions, meal choice, the label for each tier, saving the photo with the entry | `regression/photo_sheet_test.dart`, `regression/log_screen_unrepresentable_numbers_test.dart`; existing `meal_photo_analyzer_test.dart` |

### Screens

| Feature or rule | Covered by |
| --- | --- |
| Today: empty day, calorie ring, macro rings, at goal, over goal, zero goal | `regression/today_screen_test.dart`, `regression/chart_widgets_test.dart`; existing `today_redesign_test.dart`, `widget_test.dart` |
| Today: daily and weekly switch | `regression/today_screen_test.dart`; existing `widget_test.dart` |
| Today: day navigation, return to today, year end, rapid taps | `regression/today_screen_test.dart` |
| Today: meal sections, section totals, removing a meal, add shortcuts, long and unicode names | `regression/today_screen_test.dart`; existing `today_redesign_test.dart` |
| Today: collapsible meal groups: closed by default, header toggle, chevron, one-line preview of the first two foods, "0 kcal" on an empty meal, state kept when a meal is added, across tabs and layouts, reduce motion, spoken expanded or collapsed state, 48 dp header, 320 dp wide at text scale 2.0 | `regression/today_meal_groups_test.dart` |
| Today: alert banners (two at most), dismiss, badge | `regression/today_screen_test.dart` |
| Today: water card, drops, add and remove, rapid taps, Quick Log water | `regression/hydration_test.dart`; existing `widget_test.dart`, `adaptive_foldable_test.dart` |
| Today: body strip, quick action tiles, sign-in pill, pull-to-sync on Android only | `regression/today_screen_test.dart` |
| Log: first view, row content, saved foods first | `regression/log_screen_test.dart`; existing `logging_redesign_test.dart` |
| Log: local search, empty state, odd queries | `regression/log_screen_test.dart` |
| Log: source filters | `regression/log_screen_test.dart` |
| Log: live results, pause after typing, failures, timeout, stale answers | `regression/log_screen_test.dart`, `regression/log_screen_repeated_result_test.dart` |
| Log: quick add, rapid taps, running total, Done, meal choice, goal overrun message | `regression/log_screen_test.dart`; existing `logging_redesign_test.dart`, `widget_test.dart` |
| Log: portion sheet and multipliers | `regression/log_screen_test.dart` |
| Log: custom food form, including bad numbers | `regression/log_screen_test.dart`, `regression/log_screen_unrepresentable_numbers_test.dart` |
| Log: CSV import sheet | `regression/log_screen_test.dart` |
| Barcode sheet: manual entry, sample barcodes, results, errors, portions, meal choice, logging, double tap | `regression/barcode_sheet_test.dart` |
| Insights: empty state, daily average, comparison with goal, 7 and 30 days, protein consistency | `regression/insights_screen_test.dart` |
| Insights: calorie chart, weekly budget rows, weight trend | `regression/insights_screen_test.dart`, `regression/chart_widgets_test.dart` |
| Insights: body metric form, derived values, goal adaptation, Health Connect button on iPhone and Android | `regression/insights_screen_test.dart` |
| Profile: account card, current goals, data source credits | `regression/profile_screen_test.dart` |
| Profile: saving goals, weekly link, custom weekly budget, fitness goal, double tap on Save | `regression/profile_screen_test.dart` |
| Profile: alert switches, warning threshold, reminder and hour, test alert | `regression/profile_screen_test.dart` |
| Profile: Gemini key sheet (hidden entry, save, refuse, clear, test) and AI connection card when signed out | `regression/profile_screen_test.dart` |

### Layout, theme, motion and accessibility

| Feature or rule | Covered by |
| --- | --- |
| Window size classes, rail and extended rail thresholds, content width, two-pane rule, page padding | `regression/navigation_adaptive_test.dart`; existing `adaptive_foldable_test.dart` |
| Hinges and folds: vertical hinge, edge features, cutouts, tabletop posture, gap of 24 to 48 dp | `regression/navigation_adaptive_test.dart`; existing `adaptive_foldable_test.dart` |
| Two-pane widget: stacked, capped at 640 dp, shared by flex, hinge fallback | `regression/navigation_adaptive_test.dart`; existing `adaptive_foldable_test.dart` |
| Navigation: bottom bar, rail, add button, Quick Log sheet, tab changes, badge, 1120 dp content cap | `regression/navigation_adaptive_test.dart`, `regression/navigation_quick_tab_return_test.dart`; existing `adaptive_foldable_test.dart`, `live_resize_test.dart` |
| Smallest (320 dp) and largest (1920 dp and wider) windows, light and dark, live resize | `regression/navigation_adaptive_test.dart`; existing `live_resize_test.dart` |
| Theme: palette wiring, opacity, light and dark, sheets follow the phone setting | `regression/theme_motion_test.dart`; existing `app_theme_test.dart` |
| Text contrast of the palette | existing `app_theme_test.dart` |
| Motion tokens, curves, reduce-motion helpers, reduce motion in the running app | `regression/theme_motion_test.dart`; existing `motion_foundation_test.dart` |
| Sizes that grow with the window (`FluidScale`) | `regression/theme_motion_test.dart`; existing `motion_foundation_test.dart` |
| Screen-reader labels: macro rings, photos, split bar, icon buttons | `regression/accessibility_test.dart`; existing `today_redesign_test.dart`, `logging_redesign_test.dart`, `motion_foundation_test.dart` |
| Touch targets of at least 48 dp; every tappable control has a name | `regression/accessibility_test.dart` |
| Large text: scale 1.3 on a 360 dp phone, scale 2.0 on a 412 dp phone, with reduce motion | `regression/accessibility_test.dart` |
| Chart and card widgets at the edges of their inputs | `regression/chart_widgets_test.dart` |

## Defects found by the suite (`// BUG:`), now fixed

These tests failed when the suite was written because the app did not meet a requirement. The app has been fixed and they pass. Search the suite for `// BUG:` to find each one with its explanation.

| Area | Test file | What was wrong |
| --- | --- | --- |
| Privacy | `thumbnail_compressor_test.dart` | Photo metadata (GPS position, camera make) survives compression; undecodable files are passed through unchanged |
| Navigation | `navigation_quick_tab_return_test.dart` | Returning to a tab within the 280 ms transition puts the same GlobalKey in the tree twice |
| Logging | `barcode_sheet_test.dart` | A second tap on Log while the first is saving logs the food twice |
| Log search | `log_screen_test.dart` | Stale live results replace newer ones or appear after the box is cleared; live results stay under the SG FoodID and My Saved filters |
| Log search | `log_screen_repeated_result_test.dart`, `food_database_service_test.dart` | A product repeated in one live answer breaks the result list |
| Forms | `log_screen_test.dart`, `log_screen_unrepresentable_numbers_test.dart`, `macro_alerts_test.dart` | The custom food form accepts negative, oversized, infinite and not-a-number values; the meal photo form breaks on "NaN" |
| Profile | `profile_screen_test.dart` | Saving overwrites a custom weekly budget; a decimal goal is replaced by a default; out-of-range goals are kept with sync off |
| Bounds with sync off | `nutrition_store_test.dart`, `insights_screen_test.dart` | Entries and body metrics are kept outside their documented bounds |
| CSV import | `sg_food_catalog_csv_test.dart` | A control character in front of `=` lets a formula through |
| Text | `input_sanitizer_test.dart` | Cutting text at the length limit can leave half an emoji |
| Photo analysis | `photo_analyzer_test.dart` | Colour alone can raise an offline estimate to medium confidence |
| Barcode | `food_database_service_test.dart` | An unusable code in the answer is not replaced by the barcode that was looked up |
| Accessibility | `accessibility_test.dart` | Daily/Weekly and 7D/30D switches are 40 dp tall; the calorie ring overflows at double-size text |
| Charts | `chart_widgets_test.dart` | 30-day chart columns overflow on a phone when a labelled day is over the goal |

## Only testable on a real device

These cannot be exercised by `flutter test` and need a manual pass (or an integration test on a device or emulator) before a release.

| Area | What to check on the device |
| --- | --- |
| Camera capture | Rear camera opens from the photo sheet; shutter, retake and cancel; permission granted, denied and "ask every time"; the web viewfinder (`getUserMedia`), Flip, Escape, and that the camera light goes off on every exit |
| Gallery | Picking a photo, cancelling, very large photos (12 MB and more), HEIC and other formats the decoder may not know |
| Barcode camera scanning | Live detection of EAN-8, EAN-13, UPC-A and ITF-14; poor light and the torch; a damaged or partial barcode; scanning the same code twice; camera permission denied (manual entry must still work) |
| Haptics | A selection tick on tab and chip changes and a light tap on add; silent when system touch feedback is off; both Android and iPhone |
| Health Connect permission dialogs | First-time rationale, grant, partial grant, deny, revoke in system settings; Health Connect not installed; Android 13 and Android 14+ entry points; that only read permissions are requested |
| Health Connect data | Real weight, body fat, lean mass, BMR, height, active energy and steps; unit handling (fractions and metres); the 30-day window; same-day replace |
| Google sign-in | Sign-in and sign-out on Android, iPhone and web; popup blocked on web; account picker; a second device signing in; token expiry; that signing out wipes the saved Gemini key |
| Cloud sync | Live updates between two devices; offline then online; Firestore rules rejecting out-of-range or foreign documents; rapid water taps and double taps with real network delay; alert de-duplication across devices |
| Secure storage on the device | The Gemini key survives a restart, is not in a cloud or device backup, is not readable by another app, and is gone after sign-out or app data reset (Android Keystore, iOS Keychain, web encrypted storage) |
| Real network to Gemini and Open Food Facts | Real answers, real error bodies, rate limits, slow and dropped connections, captive portals, flight mode; that the key never appears in a URL, proxy log or crash report |
| Hosted endpoints | `/api/food/analyze-photo`, the barcode and search proxies and the MCP endpoint against a deployed server |
| Notifications | Permission prompt, delivery of warning and exceeded alerts, the daily reminder at its hour, notification channels, behaviour in Do Not Disturb |
| iOS behaviour | Safe areas and the home indicator, the keyboard over sheets, back-swipe, Dynamic Type, VoiceOver order and labels, iPad split view and Stage Manager, system dark mode switch |
| Android behaviour | TalkBack order and labels, system font and display size, gesture and three-button navigation, predictive back, split screen, real foldables (fold, unfold, tabletop) |
| Performance and jank | Frame times while rings and bars animate, scrolling a long day, typing in search with live results, cold start, memory with many photos, battery use |
| Real fonts and rendering | Plus Jakarta Sans loading through Google Fonts with and without a connection; text clipping at the largest system text size on the smallest supported phone |
| App lifecycle | App left open past midnight, time zone or clock change while open, process death and restore, low storage |
