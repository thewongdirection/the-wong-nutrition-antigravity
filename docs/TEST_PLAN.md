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

## Health, Drive, restore and burned calories

An acceptance suite for the four features added on `claude/health-drive-restore`, written from the stated requirements by a tester who did not write the features. It lives in `test/acceptance/` and uses fakes only (no network, no plugin, sample data, plainly fake tokens). Run it in the default zone and in the two zones the date tests name:

```sh
flutter test test/acceptance
TZ=Asia/Singapore flutter test test/acceptance
TZ=Pacific/Honolulu flutter test test/acceptance
```

Four tests are skipped in any one zone: they check exact calendar days in UTC+8 or UTC-10 and run only under that `TZ`.

A test marked `// BUG:` was written against a defect: it failed because the app did not meet a requirement. Each comment gives the cause (file and line at the time) and what was expected against what happened. The 20 defects and 3 gaps the suite found (26 failing tests) are fixed in the app and every test passes; the comments are kept as the record of what each test guards against. No acceptance test was skipped or loosened. One was reworded: "a figure tampered with in device storage is clamped when loaded" used a refused permission only to keep a read from replacing the saved figures, which contradicted the fix for "revoked later" (a refused permission now drops them); it uses "Health Connect not available" for that instead.

What was fixed, by area:

| Area | Fixed |
| --- | --- |
| Deleted records | The sign-in check no longer offers back what an account in use lacks; deletions are kept per account, kept after they are backed up, read from Drive again on every backup, never shortened by a missing, damaged or oversize file, and no longer capped at 500 between backups |
| Backup files | Another account's backup is refused whole; a record stamped later than its backup is not believed; the app never writes a file it would refuse (same limits both ways, photos give way first, "too large" said plainly); an oversize latest file falls back to a dated copy; two files of one name become one |
| Accounts and logs | "Not now" is saved per account and for the offer's own account; a look for a backup stops at once on an account switch; the debug line for a failed cloud write holds no email, account id or record id |
| Health and figures | Water versions always rise; a refused write waits and is retried; burned reads as not available once the permission is gone; figures stay finite numbers |
| Backup runs | A change made during a failing run is backed up; a failed run is retried after 1, 5 and 15 minutes |
| Saved foods with cloud sync off | Kept under an id that carries the account, so they are restored |

Unit tests for the logic added by these fixes: `backup/per_account_settings_test.dart`, `backup/backup_reader_test.dart`, `backup/backup_limits_test.dart`, `backup/restore_rules_test.dart`, `backup/backup_retry_and_duplicates_test.dart`, `health/health_write_retry_test.dart`, `firebase/firestore_log_line_test.dart`.

| Feature | Test file |
| --- | --- |
| A. Health Connect switch: off by default, permission asked only on switching on, declined or unavailable goes back off, remembered across a restart, not on other platforms | `acceptance/health_write_acceptance_test.dart`; `acceptance/ui_acceptance_test.dart` |
| A. Every logged meal and water change written; deletions and water back to zero remove the record; record ids without the account id | `acceptance/health_write_acceptance_test.dart` |
| A. Retries and re-syncs never duplicate; failures, a silent Health Connect and a revoked permission never block logging; sign-out, switch-off and dispose in the middle of a write | `acceptance/health_write_acceptance_test.dart` |
| B. What a backup holds (profile, meals, water, body metrics, saved foods); never a token or the Gemini key in the backup bytes or in device storage; only the app's own file names touched | `acceptance/drive_backup_acceptance_test.dart` |
| B. Latest file plus one dated copy a day, newest 7 kept, across month and year ends and 29 Feb | `acceptance/drive_backup_acceptance_test.dart`; `acceptance/http_drive_acceptance_test.dart` |
| B. Debounce: rapid changes coalesced, a change during a run, switch off, sign-out, no token, "Back up now" | `acceptance/drive_backup_acceptance_test.dart` |
| B. Every failure class (401, 403, 404, 429, 5xx, timeout, offline, unreadable answer) at every Drive call of a run: plain status, never a throw, never an automatic prompt, recovery on the next run | `acceptance/drive_backup_acceptance_test.dart` (fake Drive); `acceptance/http_drive_acceptance_test.dart` (real HTTP client against an in-memory Drive API) |
| B. Token: in the Authorization header only, to Google over https, `drive.file` scope only; expiry at 55 minutes at every point of a run; reconnect | `acceptance/http_drive_acceptance_test.dart`; `acceptance/drive_backup_acceptance_test.dart` |
| B, C. Sign-out or account switch after every Drive call, settings read and settings write of a backup, a look and a restore | `acceptance/drive_backup_acceptance_test.dart`; `acceptance/restore_acceptance_test.dart` |
| B, C. Backup files: corrupt, truncated at every length, empty, wrong version, wrong checksum, oversize, wrong type in every field, counts mismatch; crafted files (another account's ids, huge and negative numbers, NaN, formula text, very long strings, bad photo fields, duplicate ids, future dates, extra fields, deeply nested JSON); the photo budget; that the app can read back what it writes | `acceptance/backup_file_acceptance_test.dart` |
| C. The notice after sign-in; the one-time check; the offer; "Not now" per account and per checksum | `acceptance/restore_acceptance_test.dart` |
| C. Restore of 0, 1 and 2,000 records; run twice; interrupted half-way and run again; never overwriting a newer record; deleted records staying deleted; damaged backups refused whole and the next valid dated copy offered | `acceptance/restore_acceptance_test.dart` |
| B, C. Two phones on one Drive: both editing the same day, deleting on one and restoring on the other, both making the first backup, one backing up while the other restores | `acceptance/two_devices_acceptance_test.dart` |
| D. Left = Goal - Eaten + Burned for a plain goal, Goal - Eaten when the goal already allows for activity; burned above the goal, nothing eaten, NaN, negative and huge inputs; auto-adapt with and without a body measurement; weekly sums with missing days; never saved or backed up | `acceptance/burned_calories_acceptance_test.dart` |
| D. Refresh policy with a clock the test controls: on open, exactly 15 minutes, forced reads, coalescing, a queued day, late workouts, the range read, clamping to 0..10,000, permission never asked for automatically, revoked later, account change during a read | `acceptance/burned_calories_acceptance_test.dart` |
| A to D. Dates and zones: UTC instants either side of local midnight in UTC+8 and UTC-10, month and year ends, 29 Feb | `acceptance/time_zone_acceptance_test.dart` |
| A to D. The Profile card, the restore sheet and Today's calorie figures at 320 dp with text scale 2.0 (and 1.0), light and dark, touch targets of at least 48 dp, screen-reader labels | `acceptance/ui_acceptance_test.dart` |
| A to D. Nothing prints record contents, the email, the Gemini key or a token | `acceptance/no_logging_acceptance_test.dart` |
| Shared fakes: a Drive with hooks after every call, device storage with hooks, a Health Connect writer and an active-energy reader that behave like Health Connect, a two-phone rig | `acceptance/support.dart` |

### Past data found: restore or start fresh

Added on `claude/past-data-choice`. Fakes only, sample data, cloud sync off.

| Feature | Test file |
| --- | --- |
| The summary: counts per kind and date range for the account and for the backup; recorded deletions and another account's backup left out; every way the look at Drive can end; what counts as past data; a deleted day of water not restored; safety copy file names | `backup/past_data_check_test.dart` |
| The check after sign-in: nothing shown for an empty account, asked when the account or the backup holds records, Drive marked not checked without a token, the look changing nothing, stopping on sign-out or a switch | `backup/past_data_service_test.dart` |
| The choice kept per account on the device: "Not now" not remembered, no sheet after Restore or Start fresh, kept across a restart and apart for two accounts, the later restore check still working | `backup/past_data_service_test.dart` |
| Restore past data: the full plan, the account's own copies kept, deletions and another account's backup left out, nothing to bring in, a failed run and its second run, never into another account; the store wiring (sheet in place of the notice and the offer) | `backup/past_data_service_test.dart` |
| Start fresh: the order (safety copy, removals, backup replaced), what the copy holds, the newest 3 copies kept and exempt from dated-copy pruning and from every read, no copy possible (not connected, each Drive call failing, refused token) deleting nothing, "Delete without a safety copy", a failure at each of the 8 removals and the second run, the full copy outliving repeated tries, sign-out and account switch during the copy, the removals and the backup, a backup that cannot be replaced, Health Connect on, off and failing | `backup/account_reset_service_test.dart` |
| The sheet: what it lists, the destructive button set apart in the danger colours and never primary, both paths to the end, "Not now", the confirmation gate and the second tick, a failed safety copy, reconnect, reduced motion, screen-reader headings, 320 dp at text scale 2.0 in light and dark with 48 dp targets, opening after a sign-in check and from Profile, the wording of every way Start fresh can end | `backup/past_data_sheet_test.dart` |
| Shared rig and the removable fake account | `backup/past_data_support.dart`, `backup/support.dart` (`FakeAccount`) |
| Acceptance, from the requirement: records removed only once a full safety copy is saved (every Drive request failing in every way), the copy compared record for record, no token or key in any Drive file; a sign-out or account switch after every Drive request, settings write and account change of Start fresh and of Restore; accounts kept apart (question, summary, choice, deletions, another account's backup and safety copies in the same Drive, a confirmation shown for another account); restore never over a newer record or a half-loaded account; nothing offered back afterwards on this device, a second device or two phones sharing a Drive; a failure at every step and the second run, repeated runs, the newest-three rule; when the sheet appears; 0, 1 and 2,500 records, odd dates and text, time zones (run under `TZ=Pacific/Honolulu` and `TZ=Asia/Singapore`); every step of the sheet at 320 dp and text scale 2.0, the gate, touch targets, semantics, progress, closing it mid-run; nothing printed | `acceptance/past_data_acceptance_test.dart`, `acceptance/past_data_support.dart` |

Additions to "Only testable on a real device" for these features:

| Area | What to check on the device |
| --- | --- |
| Health Connect write permission | The system dialog on first switch-on; allow both, allow only one of nutrition and hydration, deny, deny twice ("don't ask again"); revoke in system settings while the app is open and closed; Health Connect not installed or out of date; Android 13 and Android 14+ |
| Health Connect records | That a logged meal and each water change appear in Health Connect (and in Google Health or Fit) once, with the right day, time, energy and macros; that deleting removes them; that a second phone or a reinstall does not add copies; behaviour when the phone clock or time zone is changed |
| Active calories from Health Connect | The read permission dialog from "Allow activity data"; that the figure matches Health Connect's own total for the day; a watch and a phone recording the same walk counted once; a workout synced hours late; a day with no data; midnight passing with the app open; resume from the background |
| Google sign-in with the Drive scope | The consent screen showing only "files this app creates"; declining the Drive box but finishing sign-in; the account picker; reconnect after the token lapses (55 minutes, and after every restart); the web popup blocked or closed |
| Real Google Drive | The folder and files appearing in the signed-in account's Drive and nowhere else; the newest seven dated copies; a file edited, renamed, moved to the bin or deleted by hand in Drive; two folders with the app's name; quota exceeded; the Drive API switched off in the Google Cloud project; real 401, 403, 404, 429 and 5xx answers and their wording on screen |
| Restore with cloud sync on | The notice and the restore sheet after a real sign-in once the first sync has settled; restore into an empty account and into one that already has records; Firestore rules refusing a restored record; killing the app half-way through a restore and running it again; signing out or switching account while the sheet is open |
| Past data and Start fresh with cloud sync on | The sheet after a real sign-in for an account with records, with a Drive backup only, and with neither; that it does not return after a choice and does return after "Not now"; Start fresh against real Firestore (every document of the six collections gone for that account and no other, the profile back to defaults, a water document with an older id form); the safety copy in the real Drive folder and only the newest three kept; the backup replaced; a second device signing in afterwards and being offered nothing; killing the app or losing the connection half-way and running it again; signing out while it runs; an account with several thousand records (time taken, and the 2,000 recorded deletions); Health Connect records removed on Android |
| Two real devices on one account | Both backing up at the same moment (one file of each name afterwards); deleting on one phone and signing in on the other; one phone offline for days; a deletion on a phone that never backs up, then "Restore from Google Drive" on another |
| Health Connect retries | A write refused while the permission is off, then written after it is given back, on resume and after a restart; "N changes waiting to sync" on the Profile card |
| Network conditions | Flight mode, a captive portal, a slow or dropped connection during upload and download, and that logging a meal is never held up by any of them |
| Storage on the device | The two switches, the "Not now" answer, the deletions and the changes waiting for Health Connect surviving a restart and an app update, for two accounts on one phone; what happens after "Clear data"; that no token is in device storage or in a device backup |
| Logs | `adb logcat` and the browser console during sign-in, backup, restore and a failed write, in a debug and a release build: no token, email, key or record contents |
