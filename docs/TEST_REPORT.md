# Test Cases & Verification Report — The Wong Nutrition

**Date:** 2026-12-22  
**Status:** All Automated Tests Passing (**27 / 27**), Static Analysis Clean (**0 issues**), Firestore Security Rules **5 / 5 (Secure)**, Code/Cybersecurity Review **Approved**, Material 3 UI/UX Review **Approved**.

---

## 1. Executive Summary

| Verification Gate | Tool / Reviewer | Exit Code / Score | Result |
| :--- | :--- | :--- | :--- |
| Static Analysis | `flutter analyze` | `0` | **0 errors, 0 warnings, 0 infos** |
| Dart Unit, Security & Widget Suite | `flutter test --reporter expanded` | `0` | **19 passed, 0 failed** |
| Server Syntax Check | `node --check server.js` | `0` | **Clean** |
| Server, MCP & Cybersecurity Suite | `node --test test/server_security_test.mjs` | `0` | **8 passed, 0 failed** |
| Firestore Security Rules Audit | Independent `Firestore Rules Auditor` | **5 / 5** | **Secure — Released to `the-wong-nutrition-db`** |
| Code & Cybersecurity Review | `Senior Code & Security Reviewer` | **0 Critical / 0 Moderate** | **Approved for build & deployment** |
| Material 3 UI/UX Audit | `Material 3 UI/UX Reviewer` | **All High/Medium Resolved** | **Approved** |
| Flutter Web Production Build | `flutter build web --release` | `0` | **Built `build/web` (Wasm dry-run clean)** |

---

## 2. Detailed Test Case Matrix

### A. Input Sanitization, Validation & Model Bounds (`test/nutrition_models_and_security_test.dart`) — **8 / 8 Passed**

| # | Test Case | Security / Functional Aspect Verified | Result |
| :--- | :--- | :--- | :--- |
| 1 | `strips control characters and enforces maxLength` | Removes ASCII control chars (`\x00`–`\x1F`, `\x7F`) and enforces `maxLength` truncation | PASS |
| 2 | `rejects malicious barcodes (path traversal, injection, oversized)` | Blocks `../../etc/passwd`, SQL-like payloads (`8888;DROP TABLE`), <4 char and >64 char inputs | PASS |
| 3 | `blocks unsafe photoDataUrl payloads (XSS, SVG, HTML, oversized)` | Rejects `javascript:`, `data:image/svg+xml`, `data:text/html`, and >110 KB payloads; allows raster base64 JPEG/PNG/WebP | PASS |
| 4 | `validates dateKey calendar validity and falls back safely on malformed input` | Rejects malformed paths and impossible calendar dates (`2026-02-31`, `2026-99-99`) | PASS |
| 5 | `clamps NaN, Infinity, and out-of-range numbers` | Guards against `NaN`, `Infinity`, negative, and extreme overflow numeric inputs | PASS |
| 6 | `UserProfile clamps extreme targets safely` | Ensures serialized daily/weekly goals, warning %, and reminder hour match `firestore.rules` bounds | PASS |
| 7 | `MealEntry round-trip preserves valid nutrition and strips bad photo URL` | Verifies lossless serialization while stripping invalid `photoDataUrl` payloads | PASS |
| 8 | `MacroTotals accurately sums entries` | Verifies exact calorie, protein, carbs, and fat aggregation | PASS |

### B. HPB SG FoodID Catalog, CSV Security & Open Food Facts Barcode Lookup (`test/sg_food_id_and_food_db_test.dart`) — **6 / 6 Passed**

| # | Test Case | Security / Functional Aspect Verified | Result |
| :--- | :--- | :--- | :--- |
| 9 | `contains local Singapore dishes and proper HPB attribution` | Verifies >= 40 local SG dishes, Nutri-Grade badges, multi-token search, and official HPB SG FoodID attribution | PASS |
| 10 | `CSV importer neutralizes spreadsheet formula injection (=, +, -, @)` | Strips leading formula-execution characters on imported text fields and handles quoted commas | PASS |
| 11 | `CSV importer enforces row cap to prevent DoS` | Enforces `maxRows` bound on bulk CSV imports | PASS |
| 12 | `blocks SSRF/malicious barcode BEFORE making any HTTP request` | Asserts `0` outbound HTTP calls when malicious barcode (`../../admin/keys`) is supplied | PASS |
| 13 | `returns cached barcode item without network call` | Asserts `0` outbound HTTP calls when barcode already exists in synced saved library | PASS |
| 14 | `parses live Open Food Facts v2 barcode JSON accurately` | Verifies kcal, macros, sodium (g -> mg conversion), Nutri-Score grade, and serving size parsing | PASS |

### C. Google Health Connect Goal Engine & Daily/Weekly Macro Alerts (`test/health_connect_and_alerts_test.dart`) — **4 / 4 Passed**

| # | Test Case | Security / Functional Aspect Verified | Result |
| :--- | :--- | :--- | :--- |
| 15 | `adapts daily & weekly targets based on body comp and fitness mode` | Verifies Katch-McArdle BMR/TDEE adaptation for `cut` vs `leanBulk` and 7x weekly sync | PASS |
| 16 | `triggers warning at >= 90% and exceeded above 100% for enabled macros only` | Verifies daily warning, daily exceeded, weekly exceeded alerts, and disabled-macro suppression | PASS |
| 17 | `deduplicates already-emitted alerts for the same day` | Prevents duplicate notifications for identical daily alerts | PASS |
| 18 | `produces owner-scoped alert IDs preventing multi-user collisions and deduplicates weekly alerts across days` | Verifies `{uid}_alert_...` prefix isolation across users and week-start deduplication across days | PASS |

### D. End-to-End Material 3 UI Smoke Test on Narrow 360×800 Viewport (`test/widget_test.dart`) — **1 / 1 Passed**

| # | Test Case | Functional / UX Aspect Verified | Result |
| :--- | :--- | :--- | :--- |
| 19 | `Full UI smoke on 360dp phone viewport: Today, Daily/Weekly, Water, SG FoodID, Exceeded Alert, Insights & Profile` | Zero `RenderFlex` overflows on 360dp phone width; tests Daily/Weekly toggle, Quick Log FAB bottom sheet, water `+250 ml`, SG FoodID search & 1-tap logging, automatic daily calorie exceedance alert banner + SnackBar, Insights charts, and Profile goals | PASS |

### E. Cloud Run Server, MCP AI Connection & Cybersecurity Tests (`test/server_security_test.mjs`) — **8 / 8 Passed**

| # | Test Case | Security / Functional Aspect Verified | Result |
| :--- | :--- | :--- | :--- |
| 20 | `/healthz returns 200 OK JSON with security headers` | Verifies `X-Content-Type-Options: nosniff`, `X-Frame-Options: SAMEORIGIN`, and `Strict-Transport-Security` | PASS |
| 21 | `/api/ai/manifest.json advertises MCP tools for Claude` | Confirms `POST /api/ai/mcp` and all 4 read-only MCP tools are advertised | PASS |
| 22 | `AI / MCP endpoints fail closed (401) across all routes & forged JWTs` | Verifies missing token, forged `alg: none` JWT, and oversized >8 KB bearer tokens return `401` on `/api/ai/mcp`, `/summary`, `/meals`, `/body-metrics`, and `/goals` | PASS |
| 23 | `enforces HTTP methods (405) on read-only endpoints` | Rejects `POST /api/food/search` and `DELETE /` with `405 Method Not Allowed` | PASS |
| 24 | `blocks path traversal & null-byte attempts to server.js, package.json, and config` | Confirms `/%2e%2e/`, `/%252e%252e/`, `/../../server.js`, `/../firebase-applet-config.json`, and `%00` never leak server/config files | PASS |
| 25 | `rejects invalid or SSRF barcodes with 400 before upstream call` | Uses raw `node:http` wire requests (`/api/food/barcode/..`, `/api/food/barcode/%2e%2e`) plus encoded traversal/query injection payloads -> all return `400` | PASS |
| 26 | `handles empty food search cleanly without upstream call` | Empty `?q=` returns `200 { products: [] }` without calling upstream | PASS |
| 27 | Parent test suite aggregation | Full Node.js test harness completes cleanly (`0` failures) | PASS |

---

## 3. Issues Caught & Remediated During Subagent Reviews

1. **Firestore Rules (`2/5 -> 5/5`):** Resolved immutable `createdAt`/`recordedAt` upsert collision on `customFoods` and `bodyMetrics`, enforced UID-prefixed deterministic document IDs (`hasCallerUidPrefix`), separated `isListOwner()` from null-safe `isExistingDocOwner()`, and tightened `isIsoTime()` ISO-8601 regex + `isIntRange()` checks.
2. **Cybersecurity Hardening (`3 Critical, 8 Moderate -> 0 Critical, 0 Moderate`):** Fixed multi-user `macroAlerts` doc ID collision by prefixing `ownerId`; added top-level `try/catch`, `verifyIdToken(token, true)`, `adminDb` 503 guard, rate limiting, HSTS, `Permissions-Policy`, raw dot-segment 400 check, and `stream.on('error')` in `server.js`; removed unused Android permissions and enabled `allowBackup="false"` & `usesCleartextTraffic="false"`; hardened CSV parser (`512 KB` cap + formula stripping on all text columns).
3. **Material 3 UI/UX & 360dp Mobile Ergonomics:** Migrated to `material_ui`, resolved all narrow-screen `RenderFlex` overflows (Today header/Hero toggle, Quick Log bottom sheet, Insights header/avg row, `MacroProgressRow`), raised dark-mode muted/danger text to WCAG AA contrast, anchored FAB inside centered Web shell, and enforced `>= 48dp` touch targets.
