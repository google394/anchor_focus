import pathlib, shutil
main = pathlib.Path('android/app/src/main')
kt = main / 'kotlin/com/example/anchor_focus'
for f in ('MainActivity.kt', 'BlockService.kt'):
    shutil.copy('native/' + f, kt / f)
(main / 'res/xml').mkdir(parents=True, exist_ok=True)
(main / 'res/xml/block.xml').write_text(
    '<accessibility-service xmlns:android="http://schemas.android.com/apk/res/android" '
    'android:accessibilityEventTypes="typeWindowStateChanged" '
    'android:accessibilityFeedbackType="feedbackGeneric"/>')
m = main / 'AndroidManifest.xml'
service = '''<service android:name=".BlockService" android:label="Anchor Focus"
  android:exported="false" android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE">
  <intent-filter><action android:name="android.accessibilityservice.AccessibilityService"/></intent-filter>
  <meta-data android:name="android.accessibilityservice" android:resource="@xml/block"/>
</service>
</application>'''
m.write_text(m.read_text().replace('</application>', service))
