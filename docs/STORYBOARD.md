# Multi-Device UI Storyboard — The Wong Nutrition

This storyboard documents the Material Design 3 adaptive layouts in the Sunset palette (orange accent, teal protein, gold carbs, orchid fat), in both the dark and the light theme. The mockups cover a standard phone, a foldable folded and unfolded, and a tablet in portrait and landscape.

---

## Standing UI Change Policy

> **Mandatory PR Gate:** Whenever the UI is updated in a significant way (navigation chrome, screen layout, adaptive breakpoints, theme tokens, charts, or modal sheets), **regenerate the multi-device screen mockups in `docs/mockups/` and update `docs/STORYBOARD.md` (and storyboard artifacts) in the same PR before merging.**
>
> To regenerate the mockups, run this from the repository root:
>
> ```
> flutter test tool/mockups/render_mockups_test.dart --update-goldens
> ```
>
> The same sizes, plus rotation and split-screen windows, are exercised live in `test/live_resize_test.dart`, which fails on any overflow or lost screen state.
>
> The pictures are rendered from the real app with sample data and a drawn stand-in meal photo, not a real photograph.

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

Each screen below is shown in the dark theme and then the light theme, on five devices: phone (`412 x 915` dp), foldable folded (`340 x 800` dp), foldable unfolded (`720 x 840` dp with a `28` dp physical hinge), tablet portrait (`768 x 1024` dp) and tablet landscape (`1024 x 768` dp). Text on some filled buttons, and the token sample in the AI Connection card, appears as solid blocks because the mockup render has no font loaded for that text style.

### Today Dashboard (`TodayScreen`)

> **What it shows:** A header with the app name, the Sign In button and a date stepper. The Daily Intake card has a Daily/Weekly switch, a large calorie ring (calories eaten, the daily goal and the calories left) and three smaller macro rings for protein (teal), carbs (gold) and fat (orchid), each with grams eaten and the target. Below it are three quick-action buttons (Barcode, Meal Photo, SG FoodID) and the Water Intake card with the amount drunk against the goal, minus and plus buttons, and a single row of eight drops that fill as water is logged. On one-column screens (the phone and the folded foldable) the minus and plus buttons sit at the start of the card, clear of the floating add button in the bottom corner; on two-pane screens they sit at the end of the card. Today's Meals lists Breakfast, Lunch, Dinner and Snacks, each with its calorie total and an add button. A meal logged with a photo is shown as a card led by the photo, with the name, calories and protein/carbs/fat grams underneath; a meal without a photo shows an icon tile instead; an empty group shows "Nothing logged yet. Tap to add."  
> **Two-pane pairing (`11:10` flex):** On the unfolded foldable and the tablets, the primary pane holds the Daily Intake card, the quick-action buttons and the Water Intake card; the secondary pane holds Today's Meals. On the phone and the folded foldable everything is one column, so the meal cards sit below the first screenful; a second picture of each shows the screen scrolled to the meals.

**Dark theme**

<table>
  <tr>
    <td align="center" valign="top">
      <img src="mockups/today_phone_dark.png" width="220" alt="Today, phone, dark theme"><br>
      <sub>Phone (412 x 915 dp)</sub>
    </td>
    <td align="center" valign="top">
      <img src="mockups/today_foldable_folded_dark.png" width="220" alt="Today, foldable, folded, dark theme"><br>
      <sub>Foldable, folded (340 x 800 dp)</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top">
      <img src="mockups/today_meals_phone_dark.png" width="220" alt="Today scrolled to the meals, phone, dark theme"><br>
      <sub>Phone, scrolled to the meals</sub>
    </td>
    <td align="center" valign="top">
      <img src="mockups/today_meals_foldable_folded_dark.png" width="220" alt="Today scrolled to the meals, foldable, folded, dark theme"><br>
      <sub>Foldable, folded, scrolled to the meals</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top">
      <img src="mockups/today_foldable_unfolded_dark.png" width="360" alt="Today, foldable, unfolded, dark theme"><br>
      <sub>Foldable, unfolded (720 x 840 dp, 28 dp hinge)</sub>
    </td>
    <td align="center" valign="top">
      <img src="mockups/today_tablet_portrait_dark.png" width="360" alt="Today, tablet, portrait, dark theme"><br>
      <sub>Tablet, portrait (768 x 1024 dp)</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top" colspan="2">
      <img src="mockups/today_tablet_landscape_dark.png" width="520" alt="Today, tablet, landscape, dark theme"><br>
      <sub>Tablet, landscape (1024 x 768 dp)</sub>
    </td>
  </tr>
</table>

**Light theme**

<table>
  <tr>
    <td align="center" valign="top">
      <img src="mockups/today_phone_light.png" width="220" alt="Today, phone, light theme"><br>
      <sub>Phone (412 x 915 dp)</sub>
    </td>
    <td align="center" valign="top">
      <img src="mockups/today_foldable_folded_light.png" width="220" alt="Today, foldable, folded, light theme"><br>
      <sub>Foldable, folded (340 x 800 dp)</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top">
      <img src="mockups/today_meals_phone_light.png" width="220" alt="Today scrolled to the meals, phone, light theme"><br>
      <sub>Phone, scrolled to the meals</sub>
    </td>
    <td align="center" valign="top">
      <img src="mockups/today_meals_foldable_folded_light.png" width="220" alt="Today scrolled to the meals, foldable, folded, light theme"><br>
      <sub>Foldable, folded, scrolled to the meals</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top">
      <img src="mockups/today_foldable_unfolded_light.png" width="360" alt="Today, foldable, unfolded, light theme"><br>
      <sub>Foldable, unfolded (720 x 840 dp, 28 dp hinge)</sub>
    </td>
    <td align="center" valign="top">
      <img src="mockups/today_tablet_portrait_light.png" width="360" alt="Today, tablet, portrait, light theme"><br>
      <sub>Tablet, portrait (768 x 1024 dp)</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top" colspan="2">
      <img src="mockups/today_tablet_landscape_light.png" width="520" alt="Today, tablet, landscape, light theme"><br>
      <sub>Tablet, landscape (1024 x 768 dp)</sub>
    </td>
  </tr>
</table>

---

### Log Meal, HPB SG FoodID & 560dp Barcode Modal (`LogMealScreen` + `BarcodeScannerSheet`)

> **Two-pane pairing (`5:6` flex, `fillHeight: true`):** Primary scrollable controls pane houses meal-type chips, unified search bar (camera photo + barcode triggers), source filters (`All Sources`, `HPB SG FoodID`, `Global / Barcode`, `My Saved`), `Import CSV`, and `+ Custom Food`; secondary scrollable pane lists search results as cards. Each card shows the food name, a thin energy-split bar for the share of energy from protein (teal), carbs (gold) and fat (orchid), the calories in the accent colour, the protein/carbs/fat grams, a line with the serving size and source, and a round quick-add button at the end of the card. Barcode, meal photo, and Quick Log bottom sheets are capped at `maxWidth: 560dp` (the sheets are not pictured here).

**Dark theme**

<table>
  <tr>
    <td align="center" valign="top">
      <img src="mockups/log_phone_dark.png" width="220" alt="Log Meal, phone, dark theme"><br>
      <sub>Phone (412 x 915 dp)</sub>
    </td>
    <td align="center" valign="top">
      <img src="mockups/log_foldable_folded_dark.png" width="220" alt="Log Meal, foldable, folded, dark theme"><br>
      <sub>Foldable, folded (340 x 800 dp)</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top">
      <img src="mockups/log_foldable_unfolded_dark.png" width="360" alt="Log Meal, foldable, unfolded, dark theme"><br>
      <sub>Foldable, unfolded (720 x 840 dp, 28 dp hinge)</sub>
    </td>
    <td align="center" valign="top">
      <img src="mockups/log_tablet_portrait_dark.png" width="360" alt="Log Meal, tablet, portrait, dark theme"><br>
      <sub>Tablet, portrait (768 x 1024 dp)</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top" colspan="2">
      <img src="mockups/log_tablet_landscape_dark.png" width="520" alt="Log Meal, tablet, landscape, dark theme"><br>
      <sub>Tablet, landscape (1024 x 768 dp)</sub>
    </td>
  </tr>
</table>

**Light theme**

<table>
  <tr>
    <td align="center" valign="top">
      <img src="mockups/log_phone_light.png" width="220" alt="Log Meal, phone, light theme"><br>
      <sub>Phone (412 x 915 dp)</sub>
    </td>
    <td align="center" valign="top">
      <img src="mockups/log_foldable_folded_light.png" width="220" alt="Log Meal, foldable, folded, light theme"><br>
      <sub>Foldable, folded (340 x 800 dp)</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top">
      <img src="mockups/log_foldable_unfolded_light.png" width="360" alt="Log Meal, foldable, unfolded, light theme"><br>
      <sub>Foldable, unfolded (720 x 840 dp, 28 dp hinge)</sub>
    </td>
    <td align="center" valign="top">
      <img src="mockups/log_tablet_portrait_light.png" width="360" alt="Log Meal, tablet, portrait, light theme"><br>
      <sub>Tablet, portrait (768 x 1024 dp)</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top" colspan="2">
      <img src="mockups/log_tablet_landscape_light.png" width="520" alt="Log Meal, tablet, landscape, light theme"><br>
      <sub>Tablet, landscape (1024 x 768 dp)</sub>
    </td>
  </tr>
</table>

---

### Insights, Weekly Macro Targets & Google Health Connect (`InsightsScreen`)

> **Two-pane pairing (`1:1` flex):** Primary pane displays the `7D`/`30D` Daily Calories bar chart, Daily Avg & Protein Hit KPIs, and Weekly Macro Targets budget card; secondary pane displays the Weight & Body Composition card with manual `+ Log` and the Sync Google Health Connect button, followed by the sign-in prompt for cloud sync. The sample data has no weight entries, so the card is pictured in its empty state (no weight, the target pill, and a prompt to sync or log a weight). Only the colours have changed on this screen so far.

**Dark theme**

<table>
  <tr>
    <td align="center" valign="top">
      <img src="mockups/insights_phone_dark.png" width="220" alt="Insights, phone, dark theme"><br>
      <sub>Phone (412 x 915 dp)</sub>
    </td>
    <td align="center" valign="top">
      <img src="mockups/insights_foldable_folded_dark.png" width="220" alt="Insights, foldable, folded, dark theme"><br>
      <sub>Foldable, folded (340 x 800 dp)</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top">
      <img src="mockups/insights_foldable_unfolded_dark.png" width="360" alt="Insights, foldable, unfolded, dark theme"><br>
      <sub>Foldable, unfolded (720 x 840 dp, 28 dp hinge)</sub>
    </td>
    <td align="center" valign="top">
      <img src="mockups/insights_tablet_portrait_dark.png" width="360" alt="Insights, tablet, portrait, dark theme"><br>
      <sub>Tablet, portrait (768 x 1024 dp)</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top" colspan="2">
      <img src="mockups/insights_tablet_landscape_dark.png" width="520" alt="Insights, tablet, landscape, dark theme"><br>
      <sub>Tablet, landscape (1024 x 768 dp)</sub>
    </td>
  </tr>
</table>

**Light theme**

<table>
  <tr>
    <td align="center" valign="top">
      <img src="mockups/insights_phone_light.png" width="220" alt="Insights, phone, light theme"><br>
      <sub>Phone (412 x 915 dp)</sub>
    </td>
    <td align="center" valign="top">
      <img src="mockups/insights_foldable_folded_light.png" width="220" alt="Insights, foldable, folded, light theme"><br>
      <sub>Foldable, folded (340 x 800 dp)</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top">
      <img src="mockups/insights_foldable_unfolded_light.png" width="360" alt="Insights, foldable, unfolded, light theme"><br>
      <sub>Foldable, unfolded (720 x 840 dp, 28 dp hinge)</sub>
    </td>
    <td align="center" valign="top">
      <img src="mockups/insights_tablet_portrait_light.png" width="360" alt="Insights, tablet, portrait, light theme"><br>
      <sub>Tablet, portrait (768 x 1024 dp)</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top" colspan="2">
      <img src="mockups/insights_tablet_landscape_light.png" width="520" alt="Insights, tablet, landscape, light theme"><br>
      <sub>Tablet, landscape (1024 x 768 dp)</sub>
    </td>
  </tr>
</table>

---

### Profile, Daily/Weekly Targets, Exceeded Alerts & Claude MCP (`ProfileScreen`)

> **Two-pane pairing (`1:1` flex):** Primary pane contains Google Account Cloud Sync, Fitness Goal Mode + Health Connect Auto-Adapt, and Daily/Weekly Macro Target grids; secondary pane contains Notifications & Exceeded Alerts, AI Connection (Claude & MCP) short-lived token export, and HPB SG FoodID / Open Food Facts attribution. Only the colours have changed on this screen so far.

**Dark theme**

<table>
  <tr>
    <td align="center" valign="top">
      <img src="mockups/profile_phone_dark.png" width="220" alt="Profile, phone, dark theme"><br>
      <sub>Phone (412 x 915 dp)</sub>
    </td>
    <td align="center" valign="top">
      <img src="mockups/profile_foldable_folded_dark.png" width="220" alt="Profile, foldable, folded, dark theme"><br>
      <sub>Foldable, folded (340 x 800 dp)</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top">
      <img src="mockups/profile_foldable_unfolded_dark.png" width="360" alt="Profile, foldable, unfolded, dark theme"><br>
      <sub>Foldable, unfolded (720 x 840 dp, 28 dp hinge)</sub>
    </td>
    <td align="center" valign="top">
      <img src="mockups/profile_tablet_portrait_dark.png" width="360" alt="Profile, tablet, portrait, dark theme"><br>
      <sub>Tablet, portrait (768 x 1024 dp)</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top" colspan="2">
      <img src="mockups/profile_tablet_landscape_dark.png" width="520" alt="Profile, tablet, landscape, dark theme"><br>
      <sub>Tablet, landscape (1024 x 768 dp)</sub>
    </td>
  </tr>
</table>

**Light theme**

<table>
  <tr>
    <td align="center" valign="top">
      <img src="mockups/profile_phone_light.png" width="220" alt="Profile, phone, light theme"><br>
      <sub>Phone (412 x 915 dp)</sub>
    </td>
    <td align="center" valign="top">
      <img src="mockups/profile_foldable_folded_light.png" width="220" alt="Profile, foldable, folded, light theme"><br>
      <sub>Foldable, folded (340 x 800 dp)</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top">
      <img src="mockups/profile_foldable_unfolded_light.png" width="360" alt="Profile, foldable, unfolded, light theme"><br>
      <sub>Foldable, unfolded (720 x 840 dp, 28 dp hinge)</sub>
    </td>
    <td align="center" valign="top">
      <img src="mockups/profile_tablet_portrait_light.png" width="360" alt="Profile, tablet, portrait, light theme"><br>
      <sub>Tablet, portrait (768 x 1024 dp)</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top" colspan="2">
      <img src="mockups/profile_tablet_landscape_light.png" width="520" alt="Profile, tablet, landscape, light theme"><br>
      <sub>Tablet, landscape (1024 x 768 dp)</sub>
    </td>
  </tr>
</table>

---

### Past Data Found Sheet (`PastDataSheet`)

Opened after a sign-in that finds past data in the Google account, and from "Past data in your Google account" on the Profile card. Sample data. The first picture of each pair is the sheet, the second the confirmation step of "Start fresh". (The label of a filled button draws as blocks in these renders, as on the other screens; on a device it reads "Restore past data" and "Delete and start fresh".)

<table>
  <tr>
    <td align="center">
      <img src="mockups/past_data_sheet_phone_dark.png" width="220" alt="Past data found sheet, phone, dark theme"><br>
      <sub>Phone, dark</sub>
    </td>
    <td align="center">
      <img src="mockups/past_data_sheet_confirm_phone_dark.png" width="220" alt="Start fresh confirmation, phone, dark theme"><br>
      <sub>Confirmation, phone, dark</sub>
    </td>
    <td align="center">
      <img src="mockups/past_data_sheet_phone_light.png" width="220" alt="Past data found sheet, phone, light theme"><br>
      <sub>Phone, light</sub>
    </td>
    <td align="center">
      <img src="mockups/past_data_sheet_confirm_phone_light.png" width="220" alt="Start fresh confirmation, phone, light theme"><br>
      <sub>Confirmation, phone, light</sub>
    </td>
  </tr>
  <tr>
    <td align="center">
      <img src="mockups/past_data_sheet_foldable_folded_dark.png" width="220" alt="Past data found sheet, foldable, folded, dark theme"><br>
      <sub>Foldable folded, dark</sub>
    </td>
    <td align="center">
      <img src="mockups/past_data_sheet_confirm_foldable_folded_dark.png" width="220" alt="Start fresh confirmation, foldable, folded, dark theme"><br>
      <sub>Confirmation, foldable folded, dark</sub>
    </td>
  </tr>
</table>

### Slide 5: Direct Rear Camera Viewfinder & Automatic AI Meal Vision (`MealPhotoSheet` + `web_camera_bridge`)

> **Devices shown:** 20:9 Phone (`360×800`), Unfolded Foldable (`720×840`), and 3:4 Tablet (`768×1024`).  
> **Capture & Vision flow:** Launches a full-screen dark-mode rear camera viewfinder (`getUserMedia` with `facingMode: environment`, plate reticle, Flip toggle, `72dp` emerald shutter on Web/PWA; native rear shutter via `ImagePicker` on Android/iOS), then automatically runs 3-tier AI meal identification (`POST /api/food/analyze-photo` → optional encrypted local Gemini Vision key → offline pixel + HPB SG FoodID visual matcher) to display confidence badge, itemized dish/ingredient calorie breakdown, editable macros, and 1-tap meal logging inside the `560dp`-constrained sheet.

![Direct Rear Camera Viewfinder & Automatic AI Meal Vision across 20:9 Phone, Unfolded Foldable, and 3:4 Tablet](mockups/mockup_adaptive_meal_vision.png)

This picture predates the Sunset palette and still shows the old colours. It will be re-rendered when this screen is reworked.
