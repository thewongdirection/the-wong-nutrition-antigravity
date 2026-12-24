# Multi-Device UI Storyboard — The Wong Nutrition

This storyboard documents the canonical Material Design 3 dark-mode adaptive layouts across portrait phones (`20:9`), foldable cover & unfolded screens (physical hinge and zero-width soft fold), landscape orientations, `3:4` tablets, and expanded tablet/desktop viewports.

---

## Standing UI Change Policy

> **Mandatory PR Gate:** Whenever the UI is updated in a significant way (navigation chrome, screen layout, adaptive breakpoints, theme tokens, charts, or modal sheets), **regenerate the multi-device screen mockups in `docs/mockups/` and update `docs/STORYBOARD.md` (and storyboard artifacts) in the same PR before merging.**

---

## 1. Adaptive Breakpoints & Foldable Hinge Matrix

Implemented in `lib/widgets/adaptive_layout.dart` (`WindowSizeClass`, `AdaptiveLayoutInfo`, `AdaptiveTwoPane`) and `lib/main.dart`:

| Form Factor / Scenario | Viewport (dp) | `WindowSizeClass` | Navigation Chrome | Content Layout | Hinge / Crease & Modal Behavior |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Foldable Cover (Portrait)** | `340 × 800` | `compact` (`< 600`) | Bottom `NavigationBar` + FAB (Today/Insights) | Single-column (`16dp` horizontal padding) | Zero overflow on ultra-narrow cover displays; full-width stacked cards |
| **20:9 Phone (Portrait)** | `360 × 800` | `compact` (`< 600`) | Bottom `NavigationBar` + FAB (Today/Insights) | Single-column (`16dp` horizontal padding) | Compact hero ring, 2×2 macro inputs, `>= 48dp` touch targets |
| **Medium Phone (Landscape)** | `660 × 360` | `medium` (`600–839`) | Collapsed `NavigationRail` (`81dp`, scrollable) | Single-column centered (`maxWidth: 640dp`, since `contentWidth = 579dp < 640dp`) | Scrollable `NavigationRail` prevents vertical overflow on `360dp` height |
| **Wide Phone (Landscape)** | `800 × 360` | `medium` (`600–839`) | Collapsed `NavigationRail` (`81dp`, scrollable) | Two-pane (`contentWidth = 719dp >= 640dp`, `16dp` gap) | Scrollable Quick Log / Barcode / Photo modal sheets (`maxWidth: 560dp`) |
| **Unfolded Foldable (Physical Hinge)** | `720 × 840` | `medium` (`600–839`) | Collapsed `NavigationRail` (`81dp`) | Two-pane (`AdaptiveTwoPane`) | Inter-pane gap (`28dp`) aligns directly over physical hinge (`Rect.fromLTWH(346, 0, 28, 840)`) |
| **Soft-Fold Foldable (Galaxy Z Fold / Pixel Fold)** | `840 × 880` | `expanded` (`>= 840`) | Collapsed `NavigationRail` (`81dp`; stays collapsed when `hingeBounds != null`) | Two-pane (`AdaptiveTwoPane`) | Zero-width `DisplayFeatureType.fold` reserves a `24dp` minimum crease buffer (`max(width, 24).clamp(24, 48)`) |
| **Half-Opened Foldable (Tabletop Posture)** | `760 × 720` | `medium` (`600–839`) | Collapsed `NavigationRail` (`81dp`) | Two-pane (`contentWidth = 679dp >= 640dp`) | Horizontal fold with `DisplayFeatureState.postureHalfOpened` sets `isTabletopPosture = true` |
| **3:4 Tablet (Portrait)** | `768 × 1024` | `medium` (`600–839`) | Collapsed `NavigationRail` (`81dp`) | Two-pane (`contentWidth = 687dp >= 640dp`, `16dp` gap) | Side-by-side cards with `20dp` page padding; modals capped at `560dp` |
| **Expanded Tablet / Desktop** | `1280 × 800` | `expanded` (`>= 840`) | Extended `NavigationRail` (`256dp`, active when `width >= 1040` and no vertical hinge) + `Quick Log` button | Two-pane inside `1120dp` centered canvas (`20dp` gap, `28dp` padding) | Content-scoped `Scaffold` ensures SnackBars never overlap the rail |

---

## 2. Regenerated Multi-Device Screen Storyboards

### Today Dashboard (`TodayScreen`)

> **Devices shown:** 20:9 Phone (`360×800`), Unfolded Foldable with 28dp Physical Hinge (`720×840`), and 3:4 Tablet (`768×1024`).  
> **Two-pane pairing (`11:10` flex):** Primary pane holds the Daily/Weekly Hero Calorie Ring, macro bars, quick-action tiles, and Water Intake card; secondary pane holds the Health Connect body-comp strip and expandable meal groups (Breakfast, Lunch, Dinner, Snacks).

![Today Dashboard — 20:9 Phone, Unfolded Foldable 28dp Hinge, and 3:4 Tablet](mockups/mockup_adaptive_today.png)

---

### Log Meal, HPB SG FoodID & 560dp Barcode Modal (`LogMealScreen` + `BarcodeScannerSheet`)

> **Two-pane pairing (`5:6` flex, `fillHeight: true`):** Primary scrollable controls pane houses meal-type chips, unified search bar (camera photo + barcode triggers), source filters (`All Sources`, `HPB SG FoodID`, `Global / Barcode`, `My Saved`), CSV import, and `+ Custom`; secondary scrollable pane lists search results with Nutri-Grade pills and 1-tap quick add. Barcode, meal photo, and Quick Log bottom sheets are capped at `maxWidth: 560dp`.

![Log Meal, HPB SG FoodID & 560dp Barcode Modal](mockups/mockup_adaptive_log.png)

---

### Insights, Weekly Macro Targets & Google Health Connect (`InsightsScreen`)

> **Two-pane pairing (`1:1` flex):** Primary pane displays the `7D`/`30D` Daily Calories bar chart, Daily Avg & Protein Hit KPIs, and Weekly Macro Targets budget card; secondary pane displays the Google Health Connect Weight & Body Composition sparkline, Body Fat/Lean Mass/BMI/BMR pills, manual `+ Log`, and Sync button.

![Insights, Weekly Macro Targets & Google Health Connect](mockups/mockup_adaptive_insights.png)

---

### Profile, Daily/Weekly Targets, Exceeded Alerts & Claude MCP (`ProfileScreen`)

> **Devices shown:** Foldable Cover (`340×800`), Unfolded Foldable (`720×840`), and 3:4 Tablet (`768×1024`).  
> **Two-pane pairing (`1:1` flex):** Primary pane contains Google Account Cloud Sync, Fitness Goal Mode + Health Connect Auto-Adapt, and Daily/Weekly Macro Target grids; secondary pane contains Notifications & Exceeded Alerts, AI Connection (Claude & MCP) short-lived token export, and HPB SG FoodID / Open Food Facts attribution.

![Profile, Daily/Weekly Targets, Exceeded Alerts & Claude MCP across Foldable Cover, Unfolded Foldable & 3:4 Tablet](mockups/mockup_adaptive_profile.png)

---

### Slide 5: Direct Rear Camera Viewfinder & Automatic AI Meal Vision (`MealPhotoSheet` + `web_camera_bridge`)

> **Devices shown:** 20:9 Phone (`360×800`), Unfolded Foldable (`720×840`), and 3:4 Tablet (`768×1024`).  
> **Capture & Vision flow:** Launches a full-screen dark-mode rear camera viewfinder (`getUserMedia` with `facingMode: environment`, plate reticle, Flip toggle, `72dp` emerald shutter on Web/PWA; native rear shutter via `ImagePicker` on Android/iOS), then automatically runs 3-tier AI meal identification (`POST /api/food/analyze-photo` → optional encrypted local Gemini Vision key → offline pixel + HPB SG FoodID visual matcher) to display confidence badge, itemized dish/ingredient calorie breakdown, editable macros, and 1-tap meal logging inside the `560dp`-constrained sheet.

![Direct Rear Camera Viewfinder & Automatic AI Meal Vision across 20:9 Phone, Unfolded Foldable, and 3:4 Tablet](mockups/mockup_adaptive_meal_vision.png)
