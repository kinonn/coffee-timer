import 'package:coffee_timer/brew_settings.dart';
import 'package:coffee_timer/settings_screen.dart';
import 'package:coffee_timer/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _nativeChannel = MethodChannel('coffee_timer/native');
const _voiceChannel = MethodChannel('coffee_timer/voice');

class _Harness {
  _Harness({
    this.available = true,
    this.hasPermission = true,
    this.grant = false,
  });

  final calls = <MethodCall>[];
  final saves = <Map<Object?, Object?>>[];
  bool available;
  bool hasPermission;
  bool grant;

  int count(String method) =>
      calls.where((call) => call.method == method).length;
}

_Harness _installMocks({
  bool available = true,
  bool hasPermission = true,
  bool grant = false,
}) {
  final harness = _Harness(
    available: available,
    hasPermission: hasPermission,
    grant: grant,
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_nativeChannel, (call) async {
    harness.calls.add(call);
    switch (call.method) {
      case 'alarms':
        return const <Object?>[];
      case 'saveSettings':
        harness.saves.add(call.arguments as Map<Object?, Object?>);
        return null;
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
        return harness.grant;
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

Future<void> _pumpSettings(WidgetTester tester, BrewSettings settings) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: SettingsScreen(settings: settings),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('voice option sits below timer duration and above alarm sound', (
    tester,
  ) async {
    _installMocks();
    await _pumpSettings(tester, BrewSettings());

    final timerY = tester.getTopLeft(find.text('TIMER DURATION')).dy;
    final voiceY = tester.getTopLeft(find.text('VOICE')).dy;
    final alarmY = tester.getTopLeft(find.text('ALARM SOUND')).dy;

    expect(timerY, lessThan(voiceY));
    expect(voiceY, lessThan(alarmY));
  });

  testWidgets('unavailable voice shows a disabled switch and helper copy', (
    tester,
  ) async {
    _installMocks(available: false);
    final settings = BrewSettings();

    await _pumpSettings(tester, settings);

    expect(find.text('VOICE'), findsOneWidget);
    expect(
      find.text("Voice commands aren't supported on this device."),
      findsOneWidget,
    );
    final toggle = tester.widget<Switch>(find.byType(Switch));
    expect(toggle.onChanged, isNull);
  });

  testWidgets('enabling with existing permission saves without prompting', (
    tester,
  ) async {
    final harness = _installMocks(available: true, hasPermission: true);
    final settings = BrewSettings();

    await _pumpSettings(tester, settings);

    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.pump();

    expect(harness.count('requestMicrophonePermission'), 0);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    expect(settings.autoListen, isTrue);
    expect(harness.saves.last['autoListen'], isTrue);

    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.pump();

    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    expect(settings.autoListen, isFalse);
    expect(harness.saves.last['autoListen'], isFalse);
  });

  testWidgets('enabling requests permission when missing and granted', (
    tester,
  ) async {
    final harness = _installMocks(
      available: true,
      hasPermission: false,
      grant: true,
    );
    final settings = BrewSettings();

    await _pumpSettings(tester, settings);

    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.pump();

    expect(harness.count('requestMicrophonePermission'), 1);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    expect(settings.autoListen, isTrue);
    expect(harness.saves.last['autoListen'], isTrue);
  });

  testWidgets('denied permission leaves the switch off and shows a message', (
    tester,
  ) async {
    final harness = _installMocks(
      available: true,
      hasPermission: false,
      grant: false,
    );
    final settings = BrewSettings();

    await _pumpSettings(tester, settings);

    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.pump();

    expect(harness.count('requestMicrophonePermission'), 1);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    expect(settings.autoListen, isFalse);
    expect(harness.saves, isEmpty);
    expect(
      find.text('Microphone permission is needed for voice commands.'),
      findsOneWidget,
    );
  });
}
