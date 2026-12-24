# Google setup for Health Connect, Drive backup and restore

These are the steps only the project owner can do, in the Google Cloud project that sits behind the app's Firebase project. No key or secret needs to be copied anywhere for any of them.

## 1. Turn on the Google Drive API

Without this, every backup fails with "Google Drive did not allow it".

1. Open the Google Cloud console and pick the project that the Firebase app belongs to (the same project name shown in the Firebase console).
2. Go to **APIs & Services > Library**.
3. Search for **Google Drive API**, open it and press **Enable**.

## 2. Add the Drive scope to the OAuth consent screen

1. In the same project, go to **APIs & Services > OAuth consent screen** (shown as **Google Auth Platform > Data access** in the newer console).
2. Choose **Add or remove scopes**.
3. Tick `.../auth/drive.file` ("See, edit, create, and delete only the specific Google Drive files you use with this app") and save.

Notes:

- `drive.file` is a non-sensitive scope, so it needs no Google verification review.
- While the consent screen is in **Testing**, only the test users listed there can sign in. Add your own Google account as a test user, or publish the consent screen.
- The next time you sign in, Google shows one extra line asking to let the app manage its own Drive files. If you untick it, sign-in still works but backup will say "Google Drive did not allow it".

## 3. Check Google sign-in is still set up

Nothing new is needed if sign-in already works. Drive access uses the same Google sign-in:

- **Firebase console > Authentication > Sign-in method**: Google is enabled.
- **Android**: the app's SHA-1 and SHA-256 fingerprints are listed under **Project settings > Your apps** for the Android app. (A build signed with a new key needs its fingerprints added.)
- **Web**: the site's address is under **Authentication > Settings > Authorized domains**.

## 4. Health Connect (Android)

- **On your own phone**: nothing to set up. Install the build, open **Profile**, turn on **Write meals and water to Health Connect** and allow nutrition and hydration when Android asks. On Android 13 or earlier, install the Health Connect app from Google Play first; from Android 14 it is part of the system.
- **Before publishing on Google Play**: Play requires two things for any app that uses Health Connect, and will reject the release without them:
  1. A **health apps declaration** in Play Console (**App content > Health apps**, shown as **Health Connect** in older consoles), listing the data types used: read weight, body fat, lean body mass, height, basal metabolic rate, active calories and steps; write nutrition and hydration.
  2. A **privacy policy** at a public address, linked in Play Console, that says what health data is read and written and why. Google also expects the app to show it when Android asks why the app wants health access; the app does not have that screen yet.
- To check what was written, open **Health Connect > Data and access > Nutrition** (or **Hydration**) on the phone.
- **Burned calories on Today**: tap **Allow activity data** under the calorie ring and allow active calories. After that the figure updates by itself. It is Health Connect's own total of active calories, so the watch or fitness app has to be saving **active calories burned** to Health Connect (check under **Health Connect > Data and access > Activity**), and where two apps record the same workout Health Connect counts the one that is higher under **Data sources and priority**. An app that only saves total calories gives no burned figure.

## 5. iPhone

There is no Health Connect on iPhone, so the Health Connect switch is shown disabled there with a line saying it is Android only. Drive backup and restore use the same Google sign-in on iPhone as on Android, so steps 1 to 3 cover it; this has not yet been tried on an iPhone.

## 6. Using it

1. Sign in with Google in **Profile**.
2. Turn on **Back up to Google Drive**. A folder named **The Wong Nutrition** appears in your Drive with `nutrition-backup.json` and one dated copy per day (the newest seven are kept).
3. After the app has been closed and reopened, the status reads **Reconnect Google Drive**. Press the button and pick the same account; Google only gives the app Drive access for about an hour at a time, and the app does not store it.
4. On a new phone, sign in. If your Drive backup holds records the account does not, the app offers to restore them. **Restore from Google Drive** in Profile does the same check at any time.

## If something does not work

| What you see | Likely cause |
| --- | --- |
| "Google Drive did not allow it" | The Drive API is not enabled (step 1), the scope is not on the consent screen (step 2), or the Drive line was unticked at sign-in |
| "Reconnect Google Drive" every time the app starts | Expected: the access is kept in memory only |
| Sign-in fails after adding the scope | Your account is not a test user while the consent screen is in Testing (step 2) |
| "Health Connect is not available on this phone" | Health Connect is not installed (Android 13 or earlier) |
| The Health Connect switch goes back to off | Nutrition or hydration was not allowed in the permission screen |
| Burned shows a dash with "Allow activity data" | Reading active calories has not been allowed yet |
| Burned stays at 0 after a workout | The fitness app has not synced to Health Connect yet, does not save active calories there, or is missing from **Data sources and priority** for Activity |
| Burned shows but Left does not grow | **Auto-adapt targets from Health Connect** is on and has built the goal from your activity already; turn it off in Profile for a fixed goal that burned adds to |
