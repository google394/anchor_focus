# Anchor Focus — Flutter + Android

A privacy-conscious focus timer with a task checklist, app blocking, optional daily app limits, and a simple focus history. The Flutter interface is built with Material 3. Android Studio is not required to edit the project or build its APK through GitHub Actions.

## Project layout

- `lib/main.dart` — all Flutter screens, timer, tasks, progress, preferences, and permission guidance.
- `native/MainActivity.kt` — Android/Flutter bridge and launchable-app list.
- `native/BlockService.kt` — local foreground-app checks and the focus overlay.
- `native/patch.py` — adds the native files, permissions, and service declaration to the Android project generated in CI.
- `.github/workflows/build.yml` — builds the release APK on GitHub Actions.

## Build an APK without Android Studio

1. Put the **contents of this folder** at the root of your GitHub repository. The `.github` folder must be at the repository root, not inside another `anchor_focus` folder.
2. Commit and push to the `main` or `master` branch, or open **Actions → Build Anchor Focus APK → Run workflow**.
3. Open the completed workflow run and download the `anchor-focus-apk` artifact.
4. Extract the APK and install it on your Android phone. Android may ask you to allow installation from the browser or file manager you used.
5. Open Anchor Focus → **Apps** → **Review Android permissions**. Android will ask for Usage access first, then Display over other apps. Return to Anchor Focus after granting each permission. On some Android 13+ phones, you may first need **Settings → Apps → Anchor Focus → ⋮ → Allow restricted settings** before Android permits overlay access.

The project uses Flutter 3.41+ and Dart 3.11+. The workflow generates the Android wrapper, resolves the dependencies in `pubspec.yaml`, applies the native patch, runs `dart format` and `flutter analyze`, and builds `app-release.apk`.

## Make changes in GitHub

Open the repository and select the file you want to edit. Use the pencil icon to edit it, then commit the change. The key paths are listed above. For larger changes, edit locally in VS Code and push the updated files.

## Privacy and permission notes

- Focus settings, tasks, and focus totals are stored locally with `shared_preferences`.
- The app uses Android Usage access to identify the foreground app package name, and Display over other apps to show the block screen. It does not inspect screen text, messages, contacts, or typed content. It queries launchable apps and a few core Android intent handlers rather than requesting broad `QUERY_ALL_PACKAGES` access.
- This repository does not request the Android `INTERNET` permission and contains no analytics or advertising SDK.
- You can revoke either Android permission in system settings. If you revoke permissions, the timer and tasks still work, but app blocking will not.
- Android Settings, the home screen, and the default dialer are protected from app blocking so that essential phone controls remain reachable.
- Daily app limits are approximate. Usage events and background execution can be delayed or restricted by individual Android manufacturers.

## Important limitations

Strict mode only disables the in-app stop and app-rule controls. It is a self-control aid, not a tamper-proof security lock. A user who force-stops the app, revokes permissions, or changes Android settings can interrupt blocking. Some phones also apply aggressive battery restrictions; test on your own device.

The GitHub Actions APK is intended for personal testing and sideloading. For a Play Store release, configure your own release signing key and review current Google Play foreground-service and overlay policies. Never commit signing keys, passwords, or API secrets to the repository.
