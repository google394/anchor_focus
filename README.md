# Anchor Focus (Flutter, Android only)
1. Install Flutter, Android Studio (for the Android SDK) and the Flutter extension in VS Code. Run `flutter doctor`.
2. `flutter create --platforms=android --org com.example anchor_focus`
3. Copy `lib/` and `android/` from this zip into that new folder, replacing files.
4. In the project folder: `flutter pub add shared_preferences`
5. Test on a phone with USB debugging: `flutter run`
6. Build the APK: `flutter build apk --release`
   Output: build/app/outputs/flutter-apk/app-release.apk

On the phone, open the Apps tab and allow "Usage access" and "Display over other apps".
If Android says the setting is restricted (sideloaded APK): Settings > Apps > Anchor Focus > menu > Allow restricted settings.
Limits: blocking does not restart after a reboot until you open the app; some phones need battery optimisation turned off.
