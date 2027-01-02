# YutaHost app

Flutter user app for YutaHost (Python / Telegram bot hosting).
Version 1.10.0+16 adds in-app notifications (bell on Home) and
optional FCM push notifications.

## Notifications

- In-app: bell with unread badge on the Home header, full list
  with mark-read / mark-all-read / delete / clear-all. Works as
  soon as the backend notification routes are live; on an older
  backend the bell simply shows an empty list and no badge.
- Push (FCM): code is in `lib/push.dart` and is fully optional.
  Without `google-services.json` the app builds and runs
  normally, push stays silently disabled, and Settings shows
  "Not set up on this build yet". Push only starts working
  after the Firebase setup below AND a rebuild/reinstall.

## Push notifications (FCM) setup

Do these in order:

1. Create a Firebase project in the Firebase console.
2. Add an Android app to the project with package name
   `com.yuta.bothosting`.
3. Download `google-services.json` and put it at
   `android/app/google-services.json` in this repo. Commit it
   (it identifies the app; it is not a server secret).
4. Declare the google-services Gradle plugin. This local copy
   only carries `android/app/build.gradle` (which already
   applies the plugin conditionally, only when the json file
   exists); the root Android files live in the GitHub repo.
   In `android/settings.gradle`, inside the `plugins { ... }`
   block, add:

   ```groovy
   id "com.google.gms.google-services" version "4.4.2" apply false
   ```

   If the repo instead uses an old buildscript-style
   `android/build.gradle`, add this to its `dependencies`:

   ```groovy
   classpath 'com.google.gms:google-services:4.4.2'
   ```

   Without this step, a build WITH `google-services.json`
   fails because the plugin cannot be found. A build without
   the json file is unaffected either way.
5. Edit `android/app/src/main/AndroidManifest.xml` in the repo
   (it is not part of this local copy, so it could not be
   edited here). Add the permission next to the other
   `<uses-permission>` lines, before `<application>`:

   ```xml
   <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
   ```

   And inside `<application> ... </application>` add:

   ```xml
   <meta-data
       android:name="com.google.firebase.messaging.default_notification_channel_id"
       android:value="yutahost_default" />
   <meta-data
       android:name="com.google.firebase.messaging.default_notification_icon"
       android:resource="@mipmap/ic_launcher" />
   ```

   `POST_NOTIFICATIONS` is required on Android 13+: without it
   in the manifest, the permission request is denied instantly
   and no push is ever shown. The channel id must stay
   `yutahost_default` (the app creates that channel at start).
6. Rebuild and reinstall the app. On first login after the
   update the app asks for notification permission and
   registers the device token with the backend
   (`POST /api/devices/register`). If the user denies the
   permission, Settings shows the denied state; they can allow
   it later in phone Settings and flip the toggle on.
7. Server side (separate from this app): the Firebase service
   account key goes ONLY on the VPS backend, never in chat and
   never in this repo. Until it is configured there, the
   backend reports `push_configured: false` and no pushes are
   sent, while in-app notifications keep working.
