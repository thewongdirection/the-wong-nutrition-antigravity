# Test Cases & Verification Report — The Wong Nutrition

**Date:** 2026-12-23  
**Status:** **100% PASS — All 35 Automated Tests Passing (35 / 35)**, Static Analysis Clean (**0 issues**), Firestore Security Rules **5 / 5 (Secure, deployed)**, Code & Security Review **Approved**, Material 3 UI/UX Review **Approved**.

---

## 1. Executive Summary & Release Approvals

| Verification Gate | Tool / Reviewer | Exit Code / Score | Result |
| :--- | :--- | :--- | :--- |
| Static Analysis | `flutter analyze` | `0` | **0 errors, 0 warnings, 0 infos** |
| Dart Unit, Security, Widget & Adaptive Foldable Suite | `flutter test --reporter expanded` | `0` | **27 passed, 0 failed** |
| Server Syntax Check | `node --check server.js` | `0` | **Clean** |
| Server, MCP & Cybersecurity Suite | `node --test test/server_security_test.mjs` | `0` | **8 passed, 0 failed** (7 subtests + parent suite) |
| QA Test Runner | `QA Test Runner` | **35 / 35 (100% PASS)** | **Approved** |
| Material 3 UI/UX Audit | `Material 3 UI/UX Reviewer` | **Adaptive Hinge & Breakpoints Verified** | **Approved** |
| Code & Cybersecurity Review | `Senior Code & Security Reviewer` | **0 Critical / 0 Moderate** | **Approved** |
| Firestore Security Rules Audit | `Firestore Rules Auditor` | **5 / 5 (Secure)** | **Deployed to `the-wong-nutrition-db`** |

---

## 2. Detailed Test Case Matrix (35 / 35 Passed)

### A. Input Sanitization, Validation & Model Bounds (`test/nutrition_models_and_security_test.dart`) — **8 / 8 Passed**

| # | Test Case | Security / Functional Aspect Verified | Result |
| :--- | :--- | :--- | :--- |
| 1 | `strips control characters and enforces maxLength` | Removes ASCII control chars (`\x00`–`\x1F`, `\x7F`) and enforces `maxLength` truncation | PASS |
| 2 | `rejects malicious barcodes (path traversal, injection, oversized)` | Blocks `../../etc/passwd`, SQL-like payloads (`8888;DROP TABLE`), `<4` char and `>64` char inputs | PASS |
| 3 | `blocks unsafe photoDataUrl payloads (XSS, SVG, HTML, oversized)` | Rejects `javascript:`, `data:image/svg+xml`, `data:text/html`, and `>110 KB` payloads; allows raster base64 JPEG/PNG/WebP | PASS |
| 4 | `validates dateKey calendar validity and falls back safely on malformed input` | Rejects malformed paths and impossible calendar dates (`2026-02-31`, `2026-99-99`) | PASS |
| 5 | `clamps NaN, Infinity, and out-of-range numbers` | Guards against `NaN`, `Infinity`, negative, and extreme overflow numeric inputs | PASS |
| 6 | `UserProfile clamps extreme targets safely` | Ensures serialized daily/weekly goals, warning %, and reminder hour match `firestore.rules` bounds | PASS |
| 7 | `MealEntry round-trip preserves valid nutrition and strips bad photo URL` | Verifies lossless serialization while stripping invalid `photoDataUrl` payloads | PASS |
| 8 | `MacroTotals accurately sums entries` | Verifies exact calorie, protein, carbs, and fat aggregation | PASS |

### B. HPB SG FoodID Catalog, CSV Security & Open Food Facts Barcode Lookup (`test/sg_food_id_and_food_db_test.dart`) — **6 / 6 Passed**

| # | Test Case | Security / Functional Aspect Verified | Result |
| :--- | :--- | :--- | :--- |
| 9 | `contains local Singapore dishes and proper HPB attribution` | Verifies `>= 40` local SG dishes (55 built-in), Nutri-Grade badges, multi-token search, and official HPB SG FoodID attribution | PASS |
| 10 | `CSV importer neutralizes spreadsheet formula injection (=, +, -, @)` | Strips leading formula-execution characters on imported text fields and handles quoted commas | PASS |
| 11 | `CSV importer enforces row cap to prevent DoS` | Enforces `maxRows` bound on bulk CSV imports | PASS |
| 12 | `blocks SSRF/malicious barcode BEFORE making any HTTP request` | Asserts `0` outbound HTTP calls when malicious barcode (`../../admin/keys`) is supplied | PASS |
| 13 | `returns cached barcode item without network call` | Asserts `0` outbound HTTP calls when barcode already exists in synced saved library | PASS |
| 14 | `parses live Open Food Facts v2 barcode JSON accurately` | Verifies kcal, macros, sodium (`g -> mg` conversion), Nutri-Score grade, and serving size parsing | PASS |

### C. Google Health Connect Goal Engine & Daily/Weekly Macro Alerts (`test/health_connect_and_alerts_test.dart`) — **4 / 4 Passed**

| # | Test Case | Security / Functional Aspect Verified | Result |
| :--- | :--- | :--- | :--- |
| 15 | `adapts daily & weekly targets based on body comp and fitness mode` | Verifies Katch-McArdle BMR/TDEE adaptation for `cut` vs `leanBulk` and `7×` weekly sync | PASS |
| 16 | `triggers warning at >= 90% and exceeded above 100% for enabled macros only` | Verifies daily warning, daily exceeded, weekly exceeded alerts, and disabled-macro suppression | PASS |
| 17 | `deduplicates already-emitted alerts for the same day` | Prevents duplicate notifications for identical daily alerts | PASS |
| 18 | `produces owner-scoped alert IDs preventing multi-user collisions and deduplicates weekly alerts across days` | Verifies `{uid}_alert_...` prefix isolation across users and Monday week-start deduplication across days | PASS |

### D. End-to-End Material 3 UI Smoke Test on 360dp Phone Viewport (`test/widget_test.dart`) — **1 / 1 Passed**

| # | Test Case | Functional / UX Aspect Verified | Result |
| :--- | :--- | :--- | :--- |
| 19 | `Full UI smoke on 360dp phone viewport: Today, Daily/Weekly, Water, SG FoodID, Exceeded Alert, Insights & Profile` | Zero `RenderFlex` overflows on `360dp` width; verifies Daily/Weekly toggle, Quick Log FAB bottom sheet, water `+250 ml`, SG FoodID search & 1-tap logging, automatic daily calorie exceedance alert banner + SnackBar, Insights charts, and Profile goals | PASS |

### E. Adaptive Foldable, Orientation & Multi-Device Suite (`test/adaptive_foldable_test.dart`) — **8 / 8 Passed**

| # | Test Case | Viewport / Posture Verified | Result |
| :--- | :--- | :--- | :--- |
| 20 | `Foldable cover screen portrait (340x800) uses NavigationBar and renders all tabs cleanly` | `340×800` compact cover display renders bottom `NavigationBar` and visits all 4 tabs cleanly | PASS |
| 21 | `Medium landscape phone (660x360) uses NavigationRail with spacious single-column content` | `660×360` medium landscape activates collapsed `NavigationRail`, keeps `useTwoPane == false` (`contentWidth < 640dp`), zero overflow across all tabs | PASS |
| 22 | `Wide phone landscape (800x360) adapts to NavigationRail, scrollable Quick Log sheet, and 2-pane layout` | `800×360` wide landscape activates collapsed `NavigationRail` + 2-pane layout and verifies scrollable Quick Log modal logs `+250 ml` water | PASS |
| 23 | `Unfolded foldable with vertical hinge (720x840) aligns panes around physical hinge` | `720×840` with `DisplayFeatureType.hinge` (`346..374`, width `28dp`) sets `paneGap == 28.0`, keeps collapsed rail, and aligns `AdaptiveTwoPane` around the hinge | PASS |
| 24 | `Soft-fold Galaxy Z Fold / Pixel Fold (840x880, width=0 fold) reserves 24dp crease buffer and keeps collapsed rail` | `840×880` with zero-width `DisplayFeatureType.fold` reserves `paneGap == 24.0`, enables 2-pane, and keeps `useExtendedRail == false` | PASS |
| 25 | `Live fold/unfold resize transition (340x800 -> 720x840) preserves active state` | Live resize from `340×800` cover to `720×840` hinged unfolded layout transitions `NavigationBar -> NavigationRail` while preserving the active **Insights** tab | PASS |
| 26 | `Half-opened foldable tabletop posture renders cleanly and is detected by AdaptiveLayoutInfo` | `760×720` horizontal `DisplayFeatureType.fold` in `postureHalfOpened` sets `isTabletopPosture == true` and renders cleanly | PASS |
| 27 | `Tablet / Desktop expanded viewport (1280x800) uses extended NavigationRail and 2-pane layouts` | `1280×800` activates extended `NavigationRail` (`Quick Log` CTA button) + 2-pane layouts across all 4 tabs | PASS |

### F. Cloud Run Server, MCP AI Connection & Cybersecurity Tests (`test/server_security_test.mjs`) — **8 / 8 Passed**

| # | Test Case | Security / Functional Aspect Verified | Result |
| :--- | :--- | :--- | :--- |
| 28 | `/healthz returns 200 OK JSON with security headers` | Verifies `X-Content-Type-Options: nosniff`, `X-Frame-Options: SAMEORIGIN`, and `Strict-Transport-Security` | PASS |
| 29 | `/api/ai/manifest.json advertises MCP tools for Claude` | Confirms `POST /api/ai/mcp` and all 4 read-only MCP tools are advertised | PASS |
| 30 | `AI / MCP endpoints fail closed (401) across all routes & forged JWTs` | Verifies missing token, forged `alg: none` JWT, and oversized `>8 KB` bearer tokens return `401` on `/api/ai/mcp`, `/summary`, `/meals`, `/body-metrics`, and `/goals` | PASS |
| 31 | `enforces HTTP methods (405) on read-only endpoints` | Rejects `POST /api/food/search` and `DELETE /` with `405 Method Not Allowed` | PASS |
| 32 | `blocks path traversal & null-byte attempts to server.js, package.json, and config` | Confirms `/%2e%2e/`, `/%252e%252e/`, `/../../server.js`, `/../firebase-applet-config.json`, and `%00` never leak server/config files | PASS |
| 33 | `rejects invalid or SSRF barcodes with 400 before upstream call` | Rejects raw/encoded dot-segment traversal (`..`, `%2e%2e`, `../../etc/passwd`) and query injection payloads with `400` | PASS |
| 34 | `handles empty food search cleanly without upstream call` | Empty `?q=` returns `200 { products: [] }` without calling upstream | PASS |
| 35 | Parent test suite aggregation | Full Node.js test harness completes cleanly (`0` failures) | PASS |

---

## 3. Issues Caught & Remediated During Subagent Reviews

1. **Firestore Rules (`2/5 -> 5/5`):** Resolved immutable `createdAt`/`recordedAt` upsert collision on `customFoods` and `bodyMetrics`, enforced UID-prefixed deterministic document IDs (`hasCallerUidPrefix`), separated `isListOwner()` from null-safe `isExistingDocOwner()`, and tightened `isIsoTime()` ISO-8601 regex + `isIntRange()` checks.
2. **Cybersecurity Hardening (`3 Critical, 8 Moderate -> 0 Critical, 0 Moderate`):** Fixed multi-user `macroAlerts` doc ID collision by prefixing `ownerId`; added top-level `try/catch`, `verifyIdToken(token, true)`, `adminDb` 503 guard, rate limiting, HSTS, `Permissions-Policy`, raw dot-segment 400 check, and `stream.on('error')` in `server.js`; removed unused Android permissions and enabled `allowBackup="false"` & `usesCleartextTraffic="false"`; hardened CSV parser with formula stripping and row caps.
3. **Material 3 UI/UX & Adaptive Foldable Refinements:** Implemented `AdaptiveLayoutInfo` & `AdaptiveTwoPane` with physical hinge alignment, `24dp` soft-fold crease buffer, tabletop posture detection, scrollable collapsed `NavigationRail` on short `360dp` landscape screens, content-scoped `Scaffold` (preventing SnackBars from covering rail destinations), `560dp`-constrained scrollable modal sheets, `android:resizeableActivity="true"`, and full `configChanges` state preservation across live fold/unfold transitions.
