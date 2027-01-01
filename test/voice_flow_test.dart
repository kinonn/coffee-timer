import 'package:coffee_timer/brew_settings.dart';
import 'package:coffee_timer/main.dart';
import 'package:coffee_timer/native_bridge.dart';
import 'package:coffee_timer/voice_bridge.dart';
import 'package:coffee_timer/voice_commands.dart';
import 'package:coffee_timer/voice_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _nativeChannel = MethodChannel('coffee_timer/native');
const _voiceChannel = MethodChannel('coffee_timer/voice');

class _Harness {
  _Harness({
    this.available = true,
    this.hasPermission = true,
    this.requestPermission = false,
    this.startAccepted = true,
    this.startTimerResult = true,
    this.timerState,
  });

  final calls = <MethodCall>[];
  bool available;
  bool hasPermission;
  bool requestPermission;
  bool startAccepted;
  bool startTimerResult;
  Map<String, Object?>? timerState;

  int count(String method) =>
      calls.where((call) => call.method == method).length;
}

_Harness _installMocks({
  bool available = true,
  bool hasPermission = true,
  bool requestPermission = false,
  bool startAccepted = true,
  bool startTimerResult = true,
  Map<String, Object?>? timerState,
}) {
  final harness = _Harness(
    available: available,
    hasPermission: hasPermission,
    requestPermission: requestPermission,
    startAccepted: startAccepted,
    startTimerResult: startTimerResult,
    timerState: timerState,
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_nativeChannel, (call) async {
    harness.calls.add(call);
    switch (call.method) {
      case 'timerState':
        return harness.timerState ?? const <String, Object?>{};
      case 'startTimer':
        return harness.startTimerResult;
      case 'canScheduleExactAlarms':
        return true;
      case 'alarms':
        return const <Object?>[];
      default:
        return null;
    }
  });
  messenger.setMockMethodCallHandler(_voiceChannel, (call) async {
    harness.calls.add(call);
    switch (call.method) {
      case 'isVoiceAvailable':
        return harness.available;
      case 'hasMicrophonePermission':
        return harness.hasPermission;
      case 'requestMicrophonePermission':
        return harness.requestPermission;
      case 'startVoice':
        return harness.startAccepted;
      default:
        return null;
    }
  });
  addTearDown(() {
    messenger.setMockMethodCallHandler(_nativeChannel, null);
    messenger.setMockMethodCallHandler(_voiceChannel, null);
  });
  return harness;
}

Future<void> _pumpApp(WidgetTester tester, CoffeeTimerApp app) async {
  await tester.pumpWidget(app);
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

Future<void> _pumpSheetOpen(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

Future<void> _pumpSheetClosed(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
  await tester.pump();
}

Future<void> _emit(WidgetTester tester, VoiceEvent event) async {
  VoiceBridge.emitForTest(event);
  await tester.pump();
  await tester.pump();
}

void _enterBackground(WidgetTester tester) {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
}

Future<void> _enterForeground(WidgetTester tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

NativeTimerState _runningTimer() => NativeTimerState(
  running: true,
  finished: false,
  endAtMillis: DateTime.now()
      .add(const Duration(seconds: 90))
      .millisecondsSinceEpoch,
  totalMillis: const Duration(minutes: 2).inMilliseconds,
);

void main() {
  setUp(() {
    VoiceBridge.init();
    NativeBridge.notificationActions.value = null;
  });

  tearDown(() {
    NativeBridge.notificationActions.value = null;
  });

  testWidgets('auto-listen launch applies weight then starts timer', (
    tester,
  ) async {
    final harness = _installMocks();
    await _pumpApp(
      tester,
      CoffeeTimerApp(settings: BrewSettings(autoListen: true)),
    );

    expect(find.byType(VoiceSheet), findsOneWidget);
    expect(harness.count('startVoice'), 1);

    await _emit(tester, const VoiceEvent(VoiceEventType.ready));
    await _emit(
      tester,
      const VoiceEvent(VoiceEventType.finalTranscript, '17 grams'),
    );

    expect(find.text('17'), findsOneWidget);
    expect(find.text('272'), findsOneWidget);
    expect(
      find.text('Coffee 17 g, water 272 ml. Say start, or wait.'),
      findsOneWidget,
    );
    expect(find.byType(VoiceSheet), findsOneWidget);
    expect(harness.count('startTimer'), 0);

    await _emit(
      tester,
      const VoiceEvent(VoiceEventType.finalTranscript, 'start'),
    );
    await _pumpSheetClosed(tester);

    expect(find.byType(VoiceSheet), findsNothing);
    expect(harness.count('startTimer'), 1);
    expect(harness.count('playStartSound'), 1);
    expect(find.text('BREWING'), findsOneWidget);
  });

  testWidgets('auto-listen is off by default and shows the mic button', (
    tester,
  ) async {
    final harness = _installMocks();
    await _pumpApp(tester, CoffeeTimerApp(settings: BrewSettings()));

    expect(find.byType(VoiceSheet), findsNothing);
    expect(harness.count('startVoice'), 0);
    expect(find.byTooltip('Voice commands'), findsOneWidget);
  });

  testWidgets('auto-listen needs permission and never prompts', (tester) async {
    final harness = _installMocks(hasPermission: false);
    await _pumpApp(
      tester,
      CoffeeTimerApp(settings: BrewSettings(autoListen: true)),
    );

    expect(harness.count('requestMicrophonePermission'), 0);
    expect(harness.count('startVoice'), 0);
    expect(find.byType(VoiceSheet), findsNothing);
  });

  testWidgets('finished alarm blocks auto-listen and the mic button', (
    tester,
  ) async {
    final harness = _installMocks();
    final timer = NativeTimerState(
      running: true,
      finished: true,
      endAtMillis: DateTime.now()
          .subtract(const Duration(seconds: 5))
          .millisecondsSinceEpoch,
      totalMillis: const Duration(minutes: 1).inMilliseconds,
    );
    await _pumpApp(
      tester,
      CoffeeTimerApp(settings: BrewSettings(autoListen: true), timer: timer),
    );

    expect(find.text("TIME'S UP"), findsOneWidget);
    expect(find.byTooltip('Voice commands'), findsOneWidget);
    expect(harness.count('startVoice'), 0);
    expect(find.byType(VoiceSheet), findsNothing);

    await tester.tap(find.byTooltip('Voice commands'), warnIfMissed: false);
    await _pumpSheetOpen(tester);

    expect(harness.count('startVoice'), 0);
    expect(find.byType(VoiceSheet), findsNothing);
  });

  testWidgets('auto-listen runs once across timeout, resume, and settings', (
    tester,
  ) async {
    final harness = _installMocks();
    await _pumpApp(
      tester,
      CoffeeTimerApp(settings: BrewSettings(autoListen: true)),
    );
    expect(find.byType(VoiceSheet), findsOneWidget);
    expect(harness.count('startVoice'), 1);

    await _emit(tester, const VoiceEvent(VoiceEventType.ready));
    await tester.pump(const Duration(seconds: 10));
    await _pumpSheetClosed(tester);
    expect(find.byType(VoiceSheet), findsNothing);

    _enterBackground(tester);
    await tester.pump();
    await _enterForeground(tester);
    expect(find.byType(VoiceSheet), findsNothing);
    expect(harness.count('startVoice'), 1);

    await tester.tap(find.byTooltip('Settings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Settings'), findsOneWidget);
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(VoiceSheet), findsNothing);
    expect(harness.count('startVoice'), 1);
  });

  testWidgets('manual mic tap asks for permission and reports denial', (
    tester,
  ) async {
    final harness = _installMocks(
      hasPermission: false,
      requestPermission: false,
    );
    await _pumpApp(tester, CoffeeTimerApp(settings: BrewSettings()));
    expect(find.byTooltip('Voice commands'), findsOneWidget);

    await tester.tap(find.byTooltip('Voice commands'));
    await _pumpSheetOpen(tester);

    expect(harness.count('requestMicrophonePermission'), 1);
    expect(find.byType(VoiceSheet), findsNothing);
    expect(
      find.text('Microphone permission is needed for voice commands.'),
      findsOneWidget,
    );
  });

  testWidgets('manual mic tap opens the sheet once permission is granted', (
    tester,
  ) async {
    final harness = _installMocks(
      hasPermission: false,
      requestPermission: true,
    );
    await _pumpApp(tester, CoffeeTimerApp(settings: BrewSettings()));

    await tester.tap(find.byTooltip('Voice commands'));
    await _pumpSheetOpen(tester);

    expect(harness.count('requestMicrophonePermission'), 1);
    expect(harness.count('startVoice'), 1);
    expect(find.byType(VoiceSheet), findsOneWidget);
  });

  testWidgets('combined phrase is applied once and stale start is ignored', (
    tester,
  ) async {
    final harness = _installMocks();
    await _pumpApp(
      tester,
      CoffeeTimerApp(settings: BrewSettings(autoListen: true)),
    );
    await _emit(tester, const VoiceEvent(VoiceEventType.ready));

    await _emit(
      tester,
      const VoiceEvent(VoiceEventType.finalTranscript, '16 grams and start'),
    );
    await _pumpSheetClosed(tester);

    expect(find.text('16'), findsOneWidget);
    expect(find.text('256'), findsOneWidget);
    expect(find.byType(VoiceSheet), findsNothing);
    expect(harness.count('startTimer'), 1);
    expect(find.text('BREWING'), findsOneWidget);

    await _emit(
      tester,
      const VoiceEvent(VoiceEventType.finalTranscript, 'start'),
    );
    await tester.pump(const Duration(milliseconds: 350));

    expect(harness.count('startTimer'), 1);
  });

  testWidgets('invalid adjustment is atomic and keeps the sheet open', (
    tester,
  ) async {
    final harness = _installMocks();
    await _pumpApp(
      tester,
      CoffeeTimerApp(settings: BrewSettings(autoListen: true)),
    );
    expect(find.byType(VoiceSheet), findsOneWidget);

    await _emit(
      tester,
      const VoiceEvent(
        VoiceEventType.finalTranscript,
        'remove 20 grams and start',
      ),
    );

    expect(find.text(kVoiceGramsError), findsOneWidget);
    expect(find.text('14'), findsOneWidget);
    expect(find.text('224'), findsOneWidget);
    expect(harness.count('startTimer'), 0);
    expect(find.byType(VoiceSheet), findsOneWidget);

    await _emit(
      tester,
      const VoiceEvent(VoiceEventType.finalTranscript, 'remove 2 grams'),
    );

    expect(find.text('12'), findsOneWidget);
    expect(find.text('192'), findsOneWidget);
    expect(
      find.text('Coffee 12 g, water 192 ml. Say start, or wait.'),
      findsOneWidget,
    );
    expect(find.byType(VoiceSheet), findsOneWidget);
  });

  testWidgets('voice adjustment notice water matches displayed water', (
    tester,
  ) async {
    final harness = _installMocks();
    await _pumpApp(tester, CoffeeTimerApp(settings: BrewSettings()));
    final field = tester.widget<TextField>(find.byType(TextField));
    field.controller!.text = '14.25';
    await tester.pump();

    await tester.tap(find.byTooltip('Voice commands'));
    await _pumpSheetOpen(tester);
    await _emit(tester, const VoiceEvent(VoiceEventType.ready));
    await _emit(
      tester,
      const VoiceEvent(VoiceEventType.finalTranscript, 'add 1 gram'),
    );

    expect(find.text('15.3'), findsOneWidget);
    expect(find.text('245'), findsOneWidget);
    expect(
      find.text('Coffee 15.3 g, water 245 ml. Say start, or wait.'),
      findsOneWidget,
    );
    expect(harness.count('startTimer'), 0);
  });

  testWidgets('start while already running shows Already brewing', (
    tester,
  ) async {
    final harness = _installMocks();
    await _pumpApp(
      tester,
      CoffeeTimerApp(settings: BrewSettings(), timer: _runningTimer()),
    );
    expect(find.text('BREWING'), findsOneWidget);
    expect(harness.count('startTimer'), 1);
    harness.calls.clear();

    await tester.tap(find.byTooltip('Voice commands'));
    await _pumpSheetOpen(tester);
    await _emit(tester, const VoiceEvent(VoiceEventType.ready));
    await _emit(
      tester,
      const VoiceEvent(VoiceEventType.finalTranscript, 'start'),
    );
    await _pumpSheetClosed(tester);

    expect(find.byType(VoiceSheet), findsNothing);
    expect(harness.count('startTimer'), 0);
    expect(find.text('Already brewing.'), findsOneWidget);
  });

  testWidgets('combined phrase while running applies coffee and notice', (
    tester,
  ) async {
    final harness = _installMocks();
    await _pumpApp(
      tester,
      CoffeeTimerApp(settings: BrewSettings(), timer: _runningTimer()),
    );
    expect(harness.count('startTimer'), 1);
    harness.calls.clear();

    await tester.tap(find.byTooltip('Voice commands'));
    await _pumpSheetOpen(tester);
    await _emit(
      tester,
      const VoiceEvent(VoiceEventType.finalTranscript, '16 grams and start'),
    );
    await _pumpSheetClosed(tester);

    expect(find.text('16'), findsOneWidget);
    expect(find.text('256'), findsOneWidget);
    expect(find.byType(VoiceSheet), findsNothing);
    expect(harness.count('startTimer'), 0);
    expect(find.text('Coffee 16 g. Already brewing.'), findsOneWidget);
  });

  testWidgets('leaving foreground dismisses sheet and releases the bridge', (
    tester,
  ) async {
    final harness = _installMocks();
    await _pumpApp(
      tester,
      CoffeeTimerApp(settings: BrewSettings(autoListen: true)),
    );
    expect(find.byType(VoiceSheet), findsOneWidget);
    expect(harness.count('startVoice'), 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await _pumpSheetClosed(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    expect(find.byType(VoiceSheet), findsNothing);
    expect(harness.count('stopVoice'), greaterThanOrEqualTo(1));
    expect(harness.count('releaseVoice'), greaterThanOrEqualTo(1));

    await _enterForeground(tester);

    expect(find.byType(VoiceSheet), findsNothing);
    expect(harness.count('startVoice'), 1);
  });

  testWidgets('timer finish dismisses sheet and stops listening', (
    tester,
  ) async {
    final harness = _installMocks();
    final timer = NativeTimerState(
      running: true,
      finished: false,
      endAtMillis: DateTime.now()
          .add(const Duration(milliseconds: 900))
          .millisecondsSinceEpoch,
      totalMillis: const Duration(minutes: 2).inMilliseconds,
    );
    await _pumpApp(
      tester,
      CoffeeTimerApp(settings: BrewSettings(), timer: timer),
    );
    harness.calls.clear();

    await tester.tap(find.byTooltip('Voice commands'));
    await _pumpSheetOpen(tester);
    expect(find.byType(VoiceSheet), findsOneWidget);
    await _emit(tester, const VoiceEvent(VoiceEventType.ready));

    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1100)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await _pumpSheetClosed(tester);

    expect(find.byType(VoiceSheet), findsNothing);
    expect(harness.count('stopVoice'), greaterThanOrEqualTo(1));
    expect(find.text("TIME'S UP"), findsOneWidget);
    expect(find.text('Stop'), findsOneWidget);
  });

  testWidgets('notification launch skips auto-listen but still applies', (
    tester,
  ) async {
    final harness = _installMocks();
    NativeBridge.notificationActions.value = 'add15';
    await _pumpApp(
      tester,
      CoffeeTimerApp(settings: BrewSettings(autoListen: true)),
    );

    expect(harness.count('startVoice'), 0);
    expect(find.byType(VoiceSheet), findsNothing);
    expect(find.text('BREWING'), findsOneWidget);
    final starts = harness.calls
        .where((call) => call.method == 'startTimer')
        .toList();
    expect(starts, hasLength(1));
    final args = starts.single.arguments as Map<Object?, Object?>;
    expect(args['totalMs'], 15000);
  });
}
