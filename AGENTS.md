# AGENTS.md

Instructions for agents working in this repository. For user-facing docs, build instructions, and screenshots, see [README.md](README.md).

## What this is

A small Flutter app for French press coffee: a water calculator and a brew timer, plus offline English voice commands for setting coffee weight and starting the timer. The UI is Dart; native functionality (the timer service, alarm tones, notifications, settings storage, and voice recognition) lives in small Android method-channel bridges backed by a foreground service and a bundled tinyasr model. There are no Flutter plugins in `pubspec.yaml`.

## Layout

- `lib/home_screen.dart` — main screen: calculator card, circular timer dial, start/pause/reset controls, mic button and auto-listen trigger. Applies voice weight/start actions atomically; starts and restores the native timer; does not own the alarm.
- `lib/settings_screen.dart` — coffee ratio slider, single timer duration row, alarm-sound picker, Voice card with the **Listen when app opens** switch and microphone permission request.
- `lib/brew_math.dart` — water/ratio math plus `formatClock` / `formatTimer`.
- `lib/brew_settings.dart` — persisted settings model; one timer duration, default 2:25; `autoListen` defaults to `false`.
- `lib/native_bridge.dart` — Dart side of the `coffee_timer/native` method channel.
- `lib/voice_commands.dart` — pure voice action/result types and the English command parser (whole grams 1-200; set, adjust, start, combined phrases).
- `lib/voice_bridge.dart` — Dart side of the `coffee_timer/voice` method channel: availability, microphone permission, start/stop/release, and the native event stream.
- `lib/voice_sheet.dart` — modal listening sheet: shows readiness/partials, runs the 10 s idle timeout, parses transcripts, and displays feedback while listening.
- `lib/theme.dart` — palette, label style, background gradient, `ThemeData`.
- `lib/main.dart` — initializes `NativeBridge` and `VoiceBridge` before `runApp`.
- `android/app/src/main/kotlin/com/kinonn/coffee_timer/MainActivity.kt` — Android side of both channels: alarm list/preview, notification permission, settings (including `autoListen`), timer commands, voice channel registration, microphone permission, lifecycle release.
- `android/app/src/main/kotlin/com/kinonn/coffee_timer/VoiceController.kt` — owns the bundled tinyasr model and Silero VAD, extracts assets to app-private storage once, captures `AudioRecord` on a worker thread, streams recognition, and emits voice events.
- `android/app/src/main/kotlin/com/kinonn/coffee_timer/TimerService.kt` — foreground service that owns the running timer, countdown notification, and alarm playback.
- `android/app/src/main/kotlin/com/kinonn/coffee_timer/TimerStore.kt` — persisted timer state (`endAt`, total, alarm).
- `android/app/src/main/kotlin/com/kinonn/coffee_timer/AlarmScheduler.kt` / `AlarmReceiver.kt` — exact-alarm backstop that restarts the service after process death.
- `android/app/src/main/kotlin/com/kinonn/coffee_timer/ExactAlarmPermissionReceiver.kt` — reschedules the backstop when exact-alarm access is granted or revoked.
- `android/app/src/main/kotlin/com/kinonn/coffee_timer/BootReceiver.kt` — clears persisted timer state after a reboot.
- `android/app/src/main/kotlin/com/kinonn/coffee_timer/BrewNotifications.kt` — notification channel and Brewing/Enjoy notifications.
- `android/app/src/main/kotlin/com/kinonn/coffee_timer/AlarmAudio.kt` — `MediaPlayer` setup for the bundled or system alarm.
- `android/app/src/main/kotlin/com/kinonn/coffee_timer/StartSound.kt` — `SoundPool` playback of the short bell-like start confirmation with a brief tail (`res/raw/timer_start.wav`).
- `android/app/libs/tinyasr-0.3.0.aar` — vendored TinyASRAndroid AAR (Apache-2.0); no Rust toolchain needed to build.
- `android/app/src/main/assets/tinyasr/en-es-it-pt.tzf`, `silero_vad.onnx` — bundled tinyasr model and Silero VAD assets (see `THIRD_PARTY_NOTICES.md`).
- `assets/branding/` — master launcher icon (`app_icon.svg`, `app_icon.png`).
- `docs/screenshots/` — user-facing screenshots, cropped to remove the Android status bar.
- `docs/preview/` — static HTML mockups for reviewing UI changes before coding.
- `test/app_test.dart` — core unit and widget tests.
- `test/brew_settings_test.dart`, `test/voice_commands_test.dart`, `test/voice_bridge_test.dart`, `test/voice_sheet_test.dart`, `test/voice_flow_test.dart`, `test/voice_settings_test.dart` — voice parser, bridge, sheet, Home flow, and Settings tests.
- `THIRD_PARTY_NOTICES.md` — attribution for the timer sound, TinyASR/TinyASRAndroid, the bundled model, and Silero VAD.

## Commands

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --release
flutter install -d <your-device-id>
```

With a single USB device connected, `adb -d install -r build/app/outputs/flutter-apk/app-release.apk` avoids needing a serial. On Windows, `adb` is usually at `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe`.

## Native channel (`coffee_timer/native`)

- The channel controls a foreground `TimerService`; the service, not the Flutter isolate, owns a running timer.
- `startTimer` persists the end timestamp, total duration, and chosen alarm, starts the service, acquires a partial wake lock, and schedules an exact `AlarmManager` backstop when exact alarms are allowed.
- Lists the phone's alarm tones via `RingtoneManager` (`TYPE_ALARM`); Settings can preview any sound.
- Default alarm is the AOSP DeskClock timer sound, bundled as `timer_event.ogg` under Apache 2.0.
- Plays the chosen tone on the alarm audio stream, looping until stopped by Stop or Reset.
- `playStartSound` plays a bright bell-like confirmation with a short trail-off (`res/raw/timer_start.wav`) through `SoundPool` (`StartSound.kt`, assistance-sonification usage). Dart calls it when the timer starts or resumes and when +15 s restarts it, but not when a running timer is merely restored/re-armed.
- Updates an ongoing **Brewing** notification once a second from the end timestamp; the notification timestamp is hidden.
- Posts an **Enjoy!** completion notification with **Stop** and **+15 s** actions. **Stop** stops the service directly, so it works without unlocking; **+15 s** opens `MainActivity` so Dart can restart the timer.
- `cancelTimer` cancels the alarm, stops the service, and clears persisted timer state and notifications.
- `timerState` lets the UI restore a running or finished timer after the Activity is recreated.
- On Android 12+, `canScheduleExactAlarms`/`requestExactAlarms` drive a one-time prompt that opens the system's exact-alarm access screen. `ExactAlarmPermissionReceiver` reschedules the backstop when the user grants or revokes access.
- Stores the ratio, timer duration, chosen alarm, `autoListen`, and timer state in native `SharedPreferences`.
- Permissions: `POST_NOTIFICATIONS` (requested when the timer starts), `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, `WAKE_LOCK`, `SCHEDULE_EXACT_ALARM`, `RECEIVE_BOOT_COMPLETED`, and `RECORD_AUDIO` (requested only when turning on the Settings switch or tapping the mic). The microphone feature is declared optional (`required="false"`). There is no `INTERNET` permission.

## Native channel (`coffee_timer/voice`)

- `VoiceController` lazily loads tinyasr on first listening session; the bundled model (`en-es-it-pt.tzf`, language `en`) and `silero_vad.onnx` are copied from assets to app-private storage once on first use. Recognition is fully offline: audio is never stored or sent anywhere, and the app has no `INTERNET` permission.
- Dart calls (`VoiceBridge`): `isVoiceAvailable` (supported ABI + assets + native library), `hasMicrophonePermission`, `requestMicrophonePermission` (requests `RECORD_AUDIO`), `startVoice` (returns false without permission or when unavailable), `stopVoice`, and `releaseVoice` (stops any session and closes the cached model).
- Native-to-Dart events: `voiceReady`, `voicePartial`, `voiceFinal`, `voiceStopped`, `voiceError` (with a user-facing message). Worker thread owns model, recognizer, and `AudioRecord`; the main thread never blocks.
- The listening sheet stays open after a weight command so `17 grams` then `start` works in one session. It closes on `start`, after 10 s with no speech, on Done/outside tap, when the app leaves the foreground, or when the timer finishes/alarm starts. `start` while running closes with a SnackBar notice (`Already brewing.`).
- Auto-listen: the **Listen when app opens** switch (`autoListen`, default `false`) opens the sheet at most once per fresh launch. It requires the setting, an available recognizer, already-granted microphone permission, and not being in the finished/alarm-ringing state; it never prompts for permission. It does not reopen on resume, after returning from Settings, after a timeout, or after a finished session, and is skipped when launched from a notification action. Turning the switch on requests microphone permission.
- `MainActivity.onStop` and `HomeScreen.dispose` call `releaseVoice`, so the model and mic are released when leaving the foreground. The mic button is hidden when voice is unavailable and disabled while the timer is finished.
- Voice rule: do not add background/always-on listening or start the microphone while the Activity is hidden; the mic is active only while the listening sheet is visible in the foreground. Do not add text-to-speech (it would feed back into the mic). `RECORD_AUDIO` must only be requested from the Settings switch or mic tap, never from auto-listen.
- Validation is atomic across combined phrases: decimal, zero, negative, or over-200 g weights (or adjustments leaving 1-200 g) produce `Coffee must be 1-200 whole grams.` and apply neither weight nor start. An adjustment applies to the current coffee weight; weight changes are allowed while idle, paused, or running.

## Behavior to preserve

- Timer default 2:25; one editable duration in Settings; ±5 s controls only while idle.
- Ring starts full and drains to empty. Past zero the value counts into negative time (e.g. `-00:05`) and the ticker keeps running.
- The ±5 s buttons sit inside the ring and are hidden while running; they are absolutely positioned so the timer card never changes size.
- The main screen never scrolls; content is fitted with `LayoutBuilder` + `FittedBox`.
- WATER label on the left, droplet icon on the right, vertically aligned with the value.
- The timer keeps running through backgrounding, Back, screen lock, and task removal. It stops only on Pause, Reset, Stop, force-stop, or reboot.
- On launch, a running or finished native timer is restored instead of resetting to the default preset.
- Notifications: ongoing **Brewing** whenever a timer runs, **Enjoy!** at completion, both without a timestamp.
- Voice commands: mic hidden when unavailable, disabled while the timer is finished/alarm ringing. Microphone active only while the listening sheet is open in the foreground; 10 s silence closes it. Auto-listen runs at most once per fresh launch, requires the setting and already-granted permission, and never prompts.
- Voice commands accept English whole grams 1-200 (digits or number words, unit `gram`/`grams` required): set (`17 grams`, `set to 17 grams`, `set coffee to 17 grams`, `change it to 17 grams`, `make it 17 grams`, `use 17 grams`), adjust (`add 2 grams`, `remove two grams`), start (`start`, `start timer`), and combined weight-then-start phrases (`16 grams and start`, `16 grams, start`, `change to 16 grams and start`, `start with 16 grams`); `please` is ignored.
- Voice feedback is visual only (no text-to-speech). Weight-only commands keep listening and show `Coffee {grams} g, water {water} ml. Say start, or wait.`; unrecognized speech shows `Didn't catch a command. Try "16 grams and start" or "start timer".` and keeps listening.

## Conventions and gotchas

- Prefer the standard library, Flutter widgets, and native platform features over new dependencies.
- For UI work, review a static HTML mockup in `docs/preview/` first when the user asks for a preview. Verify rendered output with a temporary golden test (`flutter test --update-goldens test/preview_test.dart`), then delete the temporary test and its PNGs.
- Screenshots in `docs/screenshots/` must have the status bar cropped; it contains personal identifiers.
- Never commit device serial numbers, tokens, or other personal identifiers to the repository. Use `<your-device-id>` or `adb -d` in examples.
- Release builds currently use debug signing. Replace with a real keystore before publishing.
- `android/local.properties`, IDE folders (`.idea/`, `.vscode/`, `.opencode/`), build output, and signing material (`key.properties`, `*.jks`, `*.keystore`) must remain gitignored.
- iOS has no native bridge: the alarm, notifications, settings persistence, and voice commands will not work there without adding one in `AppDelegate.swift`.
- Do not add background listening, wake words, or start the microphone while the Activity is hidden. The listening sheet owns the mic session; closing it, backgrounding, or timer completion must stop recognition. Stale native events after the sheet closes must not apply actions twice.
- `autoListen` defaults to `false`; auto-listen must never request `RECORD_AUDIO`, must not open when the alarm is ringing or on a notification-action launch, and must not reopen on resume/return from Settings.
- Do not change the accepted voice grammar to work around recognition misses; tune hotwords in `VoiceController.kt` if needed.
- Do not fire the alarm from Dart. `_finishTimer` only updates the UI; `TimerService` owns playback and the completion notification.
- Do not call `TimerService.stop` from `MainActivity.onDestroy` or `HomeScreen.dispose`; leaving the screen must not kill the timer.
- Exact alarms are a special access on Android 12+. The first timer start offers to open the system grant screen; without the grant the `AlarmManager` backstop is inexact. The foreground service plus partial wake lock is the primary mechanism either way.
- Aggressive OEM battery savers can still kill a foreground service. If a device drops the alarm, ask the user to exempt the app from battery optimization.
- Android 14 requires the `mediaPlayback` foreground service type; changing the service type means updating the manifest and the matching permission.
- `BootReceiver` clears persisted timer state on reboot. Force-stop does not clear it; reopening the app can restore a running timer from the saved deadline.
- Keep architecture and implementation detail here; keep README user-facing.
