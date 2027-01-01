# Coffee's Ready!

A small, friendly Flutter app for making French press coffee. Two things, done well:

- **Water calculator** — enter the coffee weight and it shows how much water to add. Defaults: 14 g coffee, 1:16 ratio (224 ml).
- **Brew timer** — starts at 2:25 (editable under Settings → Timer Duration), with −5 s / +5 s fine tuning. The value sits centered in a circular ring that starts full and drains as the timer runs. Past zero it keeps counting into negative time (e.g. `-00:05`), so you can see how long ago it finished. Start it and leave the app — the timer runs in an Android foreground service, so locking the screen, switching apps, or pressing Back won't stop it. An ongoing **Brewing** notification shows the countdown; at zero the alarm rings and an **Enjoy!** notification offers **Stop** and **+15 s** actions. The app ships with the Android Clock timer sound as its default; tap any sound in Settings to preview it. A subtle bell-like tone confirms when the timer starts.

Voice commands are built in: tap the mic button and say something like `16 grams and start`, `16 grams, start`, `17 grams` followed by `start`, `change to 18 grams`, or `start timer`. Turn on **Listen when app opens** in Settings to open the listening sheet automatically on launch. Commands are recognized fully on-device in English — the app has no internet permission — and the bundled model adds roughly 30 MB to the APK and requires an arm64 device. The microphone is active only while the listening sheet is open, and the mic is disabled while the alarm is ringing.

The coffee-to-water ratio, timer duration, alarm sound, and voice-command setting are saved on the device.

## Screenshots

| Main screen | Settings |
|:---:|:---:|
| <img src="docs/screenshots/main.jpg" alt="Coffee's Ready! main screen" width="320"> | <img src="docs/screenshots/settings.jpg" alt="Coffee's Ready! settings screen" width="320"> |

## Android

Built and tested with Flutter 3.50.1 and Android SDK 36/37.

```sh
flutter pub get
flutter run
flutter build apk --release
```

The APK lands at `build/app/outputs/flutter-apk/app-release.apk`.

Release builds are currently signed with the debug key. Replace the signing config with your own keystore before publishing.

### Copy the APK to your phone with ADB

Android Platform Tools (`adb`) is the quickest way to get the build onto a phone. On the phone, enable **Developer options → USB debugging**, connect it over USB, and allow the debugging prompt.

Check that the phone is connected:

```sh
adb devices
```

You should see your phone's serial number followed by `device`.

Copy the APK to the phone's Downloads folder:

```sh
adb push build/app/outputs/flutter-apk/app-release.apk /sdcard/Download/CoffeeReady.apk
```

Then open `CoffeeReady.apk` on the phone with a file manager and allow installs from that app. Alternatively, install it directly over USB:

```sh
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

Launch the app:

```sh
adb shell am start -n com.kinonn.coffee_timer/.MainActivity
```

`adb install -r` keeps existing settings. If `adb` is not on your `PATH`, use the copy from the Android SDK; on Windows the command is usually:

```powershell
& "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" devices
```

### Local configuration

`android/local.properties`, signing material, and build output are gitignored and must not be committed. See [AGENTS.md](AGENTS.md) for the full list and for repository conventions. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for the bundled timer sound attribution.

### Native bridge

Alarms, notifications, and settings storage are handled by a small Android method-channel bridge in `MainActivity.kt`, backed by a foreground `TimerService`; there are no Flutter plugins. The timer survives backgrounding, screen lock, and closing the task. Android 13's notification permission is requested when you start the timer; on Android 12+ the first start also offers exact-alarm access so the alarm stays on time under power saving. The service declares foreground-service, wake-lock, exact-alarm, and boot permissions. Implementation details are in [AGENTS.md](AGENTS.md).

The bundled timer sound is `timer_expire.ogg` from the AOSP DeskClock app, used under the Apache License 2.0.

## iOS

The project is generated for Android only. On a Mac with Xcode:

1. Install Flutter, Xcode, and CocoaPods, then run `flutter doctor`.
2. From the project root: `flutter create --platforms=ios .`
3. `cd ios && pod install`
4. `open ios/Runner.xcworkspace`, then choose your team and bundle identifier under Runner → Signing & Capabilities.
5. `flutter run` (or build with `flutter build ios`).

The Dart UI runs on iOS as-is, but the `coffee_timer/native` and `coffee_timer/voice` bridges are Android-only. For matching behaviour, add the same channel in `AppDelegate.swift` using `AVAudioPlayer` and iOS system sounds, and keep the settings in `UserDefaults`. Without it, the app uses the defaults, settings won't persist, the timer alarm stays silent, and voice commands are unavailable.

## Notes

The timer runs in an Android foreground service, backed by an `AlarmManager` alarm that is exact when you grant exact-alarm access. Force-stopping the app cancels its alarm; reopening the app can restore a running timer from its saved deadline. Rebooting clears the timer state. See [AGENTS.md](AGENTS.md) for details.

## Branding

The launcher icon is a custom vector French press, with the master SVG and PNG in `assets/branding/`.
