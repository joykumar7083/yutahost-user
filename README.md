# YutaHost — User App

Flutter Android app for YutaHost Python/Telegram bot hosting.

- Backend API: https://yutahost.duckdns.org (default, changeable in app Settings)
- Backend repo: https://github.com/joykumar7083/Backend
- Features: auth, dashboard, bot upload (.py/.zip/GitHub), file manager,
  bulk actions, live logs (WebSocket), plans, renew/upgrade, wallet,
  SupportKori in-app payment, coupon, referral, tickets, app update system.

## Build APK

`android.yml` at repo root must be committed to
`.github/workflows/android.yml` by the repo owner. The workflow runs
`flutter analyze`, `flutter test`, then builds a release APK and uploads
it as the `yutahost-release-apk` artifact.

Signing currently uses the debug key — set one fixed release keystore in
GitHub Secrets before giving the APK to customers, otherwise updates may
not install over the old version. No secrets belong in this repo or chat.
