# Test guide: browser first, then Android

This guide puts a throwaway test version of the app online and walks through three tests in order: Google sign-in, saving and restoring records (including the choice between restoring past data and starting fresh), and photo to meal. Each step says what to do, what you should see, and what to send back if it differs.

## What the test version shares with your live app

- **Same Firebase project and database.** The test version signs in against the same project and stores records in the same Firestore database as the live app. Records are kept per Google account.
- **Use a second Google account for testing.** Sign in to the test version with a Google account that is not the one holding your real records. Nothing in the tests then reads or changes your real records, and the restore test runs against that account's own Drive. **Start fresh** deletes every record of the account that is signed in, in the live app too, because the database is shared: try it only while signed in with the second account.
- **Its own server.** In a browser the app calls the server it was loaded from, so the test version talks to the test service and not to the live one.
- **No Gemini key on the test service** unless you add one. Photo analysis then uses the Gemini key you save in the app's Profile, or the offline estimate.

## Setup, once (about 20 minutes, mostly waiting)

These steps are yours, because they use your Google Cloud and Firebase consoles. They work from a phone browser or a PC. Nothing here changes the live service.

1. Open Cloud Shell at <https://shell.cloud.google.com> and choose the project that runs the live app.
2. Fetch the code and place the container recipe and its upload list at the top:

   ```sh
   git clone --depth 1 https://github.com/thewongdirection/the-wong-nutrition-antigravity.git twn-test
   cd twn-test
   cp deploy/test/Dockerfile .
   cp deploy/test/gcloudignore .gcloudignore
   ```

3. Build and start a separate service named `the-wong-nutrition-test`:

   ```sh
   gcloud run deploy the-wong-nutrition-test --source . --region asia-southeast1 --allow-unauthenticated --max-instances 1
   ```

   Answer `y` if it asks to enable an API or create a repository. The build takes about ten minutes. When it ends it prints a **Service URL**: that is the test address. Anyone who has the address can open the app, but records stay behind Google sign-in.
4. Allow sign-in from the test address: Firebase console, **Authentication**, **Settings**, **Authorized domains**, **Add domain**, and paste the test address without `https://`.
5. Allow Drive: Google Cloud console, **APIs & Services**, **Library**, search **Google Drive API**, **Enable**. If your sign-in consent screen is in testing mode, add the second Google account as a test user under **OAuth consent screen**.
6. If the Firebase browser key is restricted to certain websites (**APIs & Services**, **Credentials**), add the test address to its allowed websites.

When you have finished testing, remove the test version:

```sh
gcloud run services delete the-wong-nutrition-test --region asia-southeast1
```

Cost: one container build and a service that sleeps when unused. Both draw on your Google Cloud credit by a small amount.

## What each route can test

| Test | Browser | Android build |
| --- | --- | --- |
| 1. Google sign-in | Yes | Yes |
| 2. Saving, history and restore | Yes | Yes |
| 3. Photo to meal | Yes, by upload or the in-page camera | Yes, with the phone camera |
| Health Connect (writing meals, burned calories) | No | Yes |
| Vibration, notifications, barcode scanning by camera | No | Yes |

## Test 1: Google sign-in

1. Open the test address. **Expect:** the Today screen in the Sunset colours, following your device's light or dark setting.
2. Tap the sync pill at the top of Today, or **Sign In** on Profile, and choose the second Google account. **Expect:** Google asks for permission that includes files the app creates in Drive. Allow it.
3. **Expect:** the pill reads Synced and Profile shows the account's name. For a new account nothing else appears. If the account already holds records, or its Drive holds a backup with records, a sheet titled **Past data found** opens (test 2 uses it); tap **Not now** to close it.
4. Reload the page. **Expect:** still signed in.
5. On Profile tap **Sign Out**. **Expect:** Today is empty and the pill offers Sign In.

**Send back if it differs:** the step number, the exact message on screen (for example "Sign-in could not complete (…)"), and whether it was the phone or the PC.

## Test 2: Saving, history and restore

Sign in again with the second account first. If the **Past data found** sheet opens, tap **Not now**; steps 8 to 11 come back to it.

1. **Save.** On Log, search "chicken rice" and add it to Lunch; add a second food to Dinner; on Today add water twice. **Expect:** both meals under their groups, the calorie ring and the Eaten figure rise, water shows 0.5 L.
2. **History.** Reload the page, then open the app on your other device with the same account. **Expect:** the same meals and water on both. Use the arrows to move to yesterday and back; today's records are still there.
3. **Back up.** On Profile, in **Google Health and backup**, turn on **Back up to Google Drive** and tap **Back up now**. **Expect:** "Backed up to Google Drive." and a status line "Last backed up …". In that account's Google Drive there is a folder **The Wong Nutrition** holding `nutrition-backup.json` and a copy with today's date.
4. **Deleted stays deleted.** On Today remove the Dinner meal, tap **Back up now**, then tap **Restore from Google Drive**. **Expect:** "Your account already has everything in the backup." The removed meal is not offered.
5. **Restore a missing record.** In the Firebase console open **Firestore**, collection `mealEntries`, and delete the Lunch document that belongs to the second account. Back in the app the Lunch meal disappears. Tap **Restore from Google Drive**. **Expect:** a sheet listing 1 meal with its date, and the buttons **Restore** and **Not now**. Tap **Restore**. **Expect:** "Restored 1 record." and the meal is back, once.
6. **Run it twice.** Tap **Restore from Google Drive** again. **Expect:** nothing to restore, and no duplicate meal.
7. **Reconnect.** Reload the page and open Profile. **Expect:** the status reads "Reconnect Google Drive to back up." Tap **Reconnect Google Drive**, pick the same account, then **Back up now** works again. This is normal after every reload, because the Drive permission is kept in memory only.

8. **Past data after sign-in.** With at least one meal in the account, tap **Sign Out**, then sign in again with the second account. **Expect:** a sheet titled **Past data found** with two headings, **In your account** (the meals, days of water and saved foods it holds, and the dates) and **In your Google Drive backup** (when the backup was made and what it holds), and the buttons **Restore past data**, **Not now** and, set apart below in red, **Start fresh**. Tap **Not now**. **Expect:** it closes and nothing changes. Sign out and in once more: the sheet opens again.
9. **Restore past data.** As in step 5, delete one meal document of the second account in the Firebase console, then sign out and in. On the sheet, the Drive part says 1 record is missing from your account. Tap **Restore past data**. **Expect:** "Restored 1 record. Everything your account already had is kept." and the meal is back, once. Sign out and in again. **Expect:** no sheet this time, only the short line saying what was loaded.
10. **Start fresh, on the second (test) account only.** Never try this on the account that holds your real records. On Profile, in **Google Health and backup**, tap **Past data in your Google account**, then **Start fresh**. **Expect:** a second step, **Delete everything and start fresh?**, listing what will be permanently removed from the account and from Google Drive, a note that a safety copy is saved first, and a greyed-out **Delete and start fresh** button. Tap **Go back**: nothing has changed. Open it again, tick **I understand this cannot be undone**, and tap **Delete and start fresh**. **Expect:** progress ("Saving a safety copy…", "Deleting 3 of 9", "Replacing the backup…"), then "Everything was deleted. You are starting fresh." naming the safety copy. Today is empty, Profile's goals are back to the defaults, and in the test account's Drive the folder **The Wong Nutrition** holds a new file `nutrition-backup-before-reset-…json` (your old records) while `nutrition-backup.json` now holds no meals.
11. **Nothing comes back.** Tap **Restore from Google Drive**. **Expect:** "Your account already has everything in the backup." Sign out and in again. **Expect:** no sheet and no notice.
12. **Without Drive (optional).** Add a meal, reload the page (Drive is then not connected), open **Past data in your Google account**, then **Start fresh**. **Expect:** it says Google Drive is not connected so no safety copy can be saved, and offers **Reconnect Google Drive** or a second tick, **Delete without a safety copy**. The delete button stays off until both boxes are ticked. Tap **Reconnect Google Drive** and the note about the safety copy returns.

**Send back if it differs:** the step number, the status line under the backup switch, what the restore sheet or the Past data found sheet listed (both headings), and for step 10 the last progress line and the final message word for word.

## Test 3: Photo to meal

For Gemini to read the photo, either save your own Gemini key in the app (Profile, **AI Meal Photo Vision**, **Configure**, paste it, **Test Gemini Key**, save), or add a key to the test service yourself in the Cloud Run console. Without either, the app gives an offline estimate and says so.

1. On Today tap **Quick Log**, then **Log Meal by Photo**, and take or choose a photo of a meal. **Expect:** a short wait, then a card naming Gemini Vision, the model and its confidence, with a dish name and energy, protein, carbs and fat filled in.
2. Correct the dish name or a number if it is off, choose the portion and meal, and tap **Log … kcal**. **Expect:** the meal appears on Today under that group with its photo, and the ring and Eaten figure rise by that amount.
3. Reload. **Expect:** the meal and its small photo are still there.
4. Try a photo that is not food. **Expect:** a low-confidence result or the offline estimate, clearly labelled, and you can still edit before logging.

**Send back if it differs:** the wording on the analysis card (it names the model, or the error), how far the numbers were from what you expected, and the dish.

## Android build

Every pull request now builds an Android file. On the pull request's **Checks** tab open the latest run and download **the-wong-nutrition-android-apk**; it needs a GitHub sign-in and arrives as a zip holding the APK. Install it on the phone to test Health Connect: turning on **Write meals and water to Health Connect**, and the Burned figure on Today after tapping **Allow activity data**.
