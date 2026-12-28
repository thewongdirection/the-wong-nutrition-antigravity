# Feature parity: reference app against the redesign

This checklist compares `main` (the reference app) with the redesign branches. It was made on 24 Dec 2026 against `main` at pull request 6, by reading both versions side by side. The redesign has `main` merged in, so services, models, the server, the web shell and the Android and iOS projects are identical; only screens, widgets and the theme differ.

Status key: **Same** means unchanged. **Restyled** means same function, new look. **Changed** means the function behaves differently. **Planned** means not in either version yet.

Each feature has regression tests under `test/regression/`; see `docs/TEST_PLAN.md` for which file covers what.

## Sign-in and sync

| Feature | Status |
| --- | --- |
| Google sign-in (popup on web, provider flow on phones, account chooser) | Same |
| Sign-out clears local data and the saved Gemini key | Same |
| Live Firestore sync of profile, meals, water, body metrics, saved foods and alerts | Same |
| Writing while signed out asks for sign-in first | Same |
| Sync pill, blocked-popup notice, account card, sync status bar | Restyled |
| Save all records to the signed-in account's Google Drive | Added: Profile switch (off by default), backs up after changes and on "Back up now"; needs "Reconnect Google Drive" after an app restart (see `docs/GOOGLE_SETUP.md`) |
| On sign-in, find existing records and offer to restore them | Added: after a sign-in the app looks in the account and in its Drive backup; if either holds past data, one "Past data found" sheet offers **Restore past data**, **Start fresh** (delete everything, after a safety copy and a second confirmation) or **Not now**. Once a choice is made on a device, later sign-ins show the one-line notice and the restore sheet when the Drive backup has more. "Restore from Google Drive" and "Past data in your Google account" in Profile open them on demand |

## Navigation

| Feature | Status |
| --- | --- |
| Four tabs: Today, Log, Insights, Profile | Restyled (slide and fade, haptic tap) |
| Alert count badge on the Today tab | Restyled |
| Quick Log menu: barcode, meal photo, food search, add 250 ml water | Restyled |
| Confirmation message after logging | Restyled |
| Theme | Changed: follows the phone's light or dark setting (reference is dark only) |
| Open tab and on-screen choices survive a resize, fold or rotation | Changed: now kept |

## Today

| Feature | Status |
| --- | --- |
| Default meal type by time of day | Same |
| Previous day, next day, tap the date for today | Restyled |
| Daily and weekly view | Restyled |
| Calorie ring with eaten, goal and left or over | Restyled (spring sweep, count-up) |
| Protein, carbs and fat against goal | Changed look: three rings instead of three bars |
| Quick actions: barcode, meal photo, food search | Restyled |
| Alert banners with dismiss | Restyled |
| Body strip: weight, body fat, active energy, steps | Restyled |
| Meals grouped by breakfast, lunch, dinner, snacks, with add and remove | Changed look: photo-led cards |
| Collapse and expand a meal group, with a one-line preview | Restyled (closed by default as before; rotating chevron, animated size, photo-led cards when open; open groups are remembered while the app is open) |
| "0 kcal" on an empty meal | Restyled |
| Pull to refresh runs Health Connect sync (Android) | Restyled; also reads burned calories again |
| Eaten, Burned and Left as three figures under the calorie ring, goal unchanged | Added |
| Water: add or remove 250 ml, litres against goal, eight markers | Restyled (drops, haptic) |

## Logging

| Feature | Status |
| --- | --- |
| Meal-type chips | Restyled |
| Instant offline search of saved foods and the built-in Singapore catalogue | Same |
| Live Open Food Facts search, Singapore first | Same |
| Source filter: all, HPB SG FoodID, global and barcode, my saved | Restyled |
| Result list with name, grade, energy, macros, serving, source, portion sheet and quick add | Restyled (energy-split bar, pop on add) |
| Portion sheet from half to double | Restyled |
| Session total bar with Done | Restyled |
| Create a custom food; import SG FoodID rows by pasting CSV | Restyled |
| Scanned products are saved to the library | Same |

## Barcode

| Feature | Status |
| --- | --- |
| Live camera scan with guide frame, torch and manual switch (phones) | Restyled |
| Manual code entry, lookup and quick test codes | Restyled |
| Result card with grade, servings, meal type, scan again, log | Restyled |
| Lookup order: saved foods, then Open Food Facts; code validation | Same |

## Meal photo and Gemini Vision

| Feature | Status |
| --- | --- |
| Take a photo or pick from the gallery, retake, re-analyse | Restyled |
| Editable dish name, suggestions, energy and macro fields, portion, meal type | Restyled |
| Analysis card naming the model and confidence, or the error, or the offline estimate | Restyled |
| Hosted Gemini Vision through the server, using a server-side key | Same |
| The user's own Gemini key, with model fallbacks and a Test Key button | Same (sheet restyled) |
| Offline colour estimate when no Gemini route is available | Same |
| Key stored encrypted on the device, cleared on sign-out | Same |
| Photos resized and re-encoded before analysis and before sync | Same |
| Saved photo on Today | Changed look: wide photo card instead of a small thumbnail |

## Body metrics, goals and alerts

| Feature | Status |
| --- | --- |
| Read weight, body fat, lean mass, BMI, BMR, height, active energy and steps from Health Connect (Android only) | Same |
| Manual body metric entry with derived values | Restyled |
| Goal calculator (cut, maintain, recomp, lean bulk), auto-adapt after a new metric | Same |
| Daily and weekly approaching and exceeded alerts, with Android notifications | Same |
| Write meals and water back to Google's health data | Added: Profile switch (off by default), Android Health Connect only |
| Calories burned by activity brought in from Health Connect and counted towards what is left | Added: automatic once activity data is allowed, Android Health Connect only; not added a second time when auto-adapt has already built the goal from activity |
| Health data on iPhone | Planned (the reference has no iPhone health code) |

## Insights and Profile

| Feature | Status |
| --- | --- |
| 7 and 30 day energy chart, daily average, protein hit days | Restyled |
| Weekly macro targets | Restyled |
| Weight card with sparkline and body pills | Restyled |
| Goal mode, target weight, steps goal, auto-adapt switch | Restyled |
| Daily targets and weekly budget, linked or custom | Restyled |
| Alert switches and warning threshold | Restyled |
| Daily check-in reminder switch, hour and Test Alert | Restyled |
| AI connection card with config copy | Restyled |

## Layouts, web shell, server, platforms

| Feature | Status |
| --- | --- |
| Compact, medium and expanded layouts; bar, rail, two panes; hinge handling | Same |
| Web shell: camera screen, gallery compressor, caching rules | Same (still in the old dark colours) |
| Server endpoints and their protections | Same |
| Android and iOS permissions and capabilities | Same |

## Limits that exist in the reference too

These behave the same in both versions and are listed so nobody takes them for redesign regressions.

- The daily check-in reminder is saved but never scheduled; only Test Alert sends one.
- Notifications are set up for Android only.
- Health sync is Android only. Reading is unchanged; writing meals and water is new and off by default.
- If sign-in is cancelled while logging, the screen still says the food was added.
- A saved custom food loses its Nutri-Grade.
