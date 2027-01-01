import 'package:coffee_timer/voice_bridge.dart';
import 'package:coffee_timer/voice_commands.dart';
import 'package:coffee_timer/voice_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _channel = MethodChannel('coffee_timer/voice');

Future<void> _mountHost(
  WidgetTester tester,
  VoiceCommandHandler handler, {
  GlobalKey<VoiceSheetState>? sheetKey,
  double textScale = 1.0,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: FilledButton(
              onPressed: () {
                showModalBottomSheet<String>(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (_) =>
                      VoiceSheet(key: sheetKey, onCommands: handler),
                );
              },
              child: const Text('Open voice'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open voice'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

void _setViewSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

const _longNotice =
    'Coffee 17 g, water 272 ml. Say start, or wait. '
    'Coffee 17 g, water 272 ml. Say start, or wait. '
    'Coffee 17 g, water 272 ml. Say start, or wait.';
const _longError =
    'Microphone unavailable. Close other apps that are using the '
    'microphone, then try again. Microphone unavailable. Close other apps '
    'that are using the microphone, then try again.';

Future<void> _expectReachableAndDismiss(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.pump();
  expect(find.text(text), findsOneWidget);
  await tester.ensureVisible(find.text('Done'));
  await tester.pump();
  expect(find.text('Done').hitTestable(), findsOneWidget);
  await tester.tap(find.text('Done'));
  await _pumpSheetClosed(tester);
  expect(find.byType(VoiceSheet), findsNothing);
}

Future<void> _emit(WidgetTester tester, VoiceEvent event) async {
  VoiceBridge.emitForTest(event);
  await tester.pump();
  await tester.pump();
}

Future<void> _pumpSheetClosed(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late List<String> calls;
  late bool startResult;
  late int startFailures;

  setUp(() {
    VoiceBridge.init();
    calls = [];
    startResult = true;
    startFailures = 0;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call.method);
      if (call.method == 'startVoice') {
        if (startFailures > 0) {
          startFailures--;
          return false;
        }
        return startResult;
      }
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(_channel, null);
  });

  testWidgets('weight command keeps listening and start closes the sheet', (
    tester,
  ) async {
    final received = <List<VoiceAction>>[];
    await _mountHost(tester, (actions) {
      received.add(actions);
      if (actions.single is SetCoffee) {
        return const VoiceCommandOutcome(
          notice: 'Coffee 17 g, water 272 ml. Say start, or wait.',
        );
      }
      return const VoiceCommandOutcome(closeSheet: true);
    });

    await _emit(tester, const VoiceEvent(VoiceEventType.ready));
    expect(find.text('Listening...'), findsOneWidget);

    await _emit(
      tester,
      const VoiceEvent(VoiceEventType.finalTranscript, '17 grams'),
    );
    expect(received, hasLength(1));
    expect(received.single, [
      isA<SetCoffee>().having((action) => action.grams, 'grams', 17),
    ]);
    expect(
      find.text('Coffee 17 g, water 272 ml. Say start, or wait.'),
      findsOneWidget,
    );
    expect(find.byType(VoiceSheet), findsOneWidget);
    expect(calls.where((call) => call == 'startVoice'), hasLength(1));

    await _emit(
      tester,
      const VoiceEvent(VoiceEventType.finalTranscript, 'start'),
    );
    expect(received, hasLength(2));
    expect(received.last, [isA<StartTimer>()]);

    await _pumpSheetClosed(tester);
    expect(find.byType(VoiceSheet), findsNothing);
    expect(calls, contains('stopVoice'));
  });

  testWidgets('partial transcript is shown and cleared at final', (
    tester,
  ) async {
    final received = <List<VoiceAction>>[];
    await _mountHost(tester, (actions) {
      received.add(actions);
      return const VoiceCommandOutcome(closeSheet: true);
    });

    await _emit(tester, const VoiceEvent(VoiceEventType.ready));
    await _emit(tester, const VoiceEvent(VoiceEventType.partial, 'sixteen'));
    expect(find.textContaining('sixteen'), findsOneWidget);
    expect(
      find.text('Try "16 grams and start" or "start timer".'),
      findsNothing,
    );

    await _emit(
      tester,
      const VoiceEvent(VoiceEventType.finalTranscript, '16 grams and start'),
    );
    expect(received, hasLength(1));
    expect(received.single, [
      isA<SetCoffee>().having((action) => action.grams, 'grams', 16),
      isA<StartTimer>(),
    ]);
    expect(find.textContaining('sixteen'), findsNothing);

    await _pumpSheetClosed(tester);
    expect(find.byType(VoiceSheet), findsNothing);
    expect(calls, contains('stopVoice'));
  });

  testWidgets('unrecognized and invalid phrases keep listening', (
    tester,
  ) async {
    final received = <List<VoiceAction>>[];
    await _mountHost(tester, (actions) {
      received.add(actions);
      return const VoiceCommandOutcome();
    });

    await _emit(tester, const VoiceEvent(VoiceEventType.ready));
    await _emit(
      tester,
      const VoiceEvent(VoiceEventType.finalTranscript, 'hello'),
    );
    expect(received, isEmpty);
    expect(
      find.text('Try "16 grams and start" or "start timer".'),
      findsOneWidget,
    );
    expect(find.textContaining("Didn't catch a command."), findsOneWidget);
    expect(find.byType(VoiceSheet), findsOneWidget);

    await _emit(
      tester,
      const VoiceEvent(VoiceEventType.finalTranscript, '17.5 grams'),
    );
    expect(find.text(kVoiceGramsError), findsOneWidget);
    expect(find.byType(VoiceSheet), findsOneWidget);
    expect(received, isEmpty);

    await _emit(
      tester,
      const VoiceEvent(VoiceEventType.finalTranscript, 'seventeen grams'),
    );
    expect(received, hasLength(1));
    expect(received.single, [
      isA<SetCoffee>().having((action) => action.grams, 'grams', 17),
    ]);

    await tester.tap(find.text('Done'));
    await _pumpSheetClosed(tester);
  });

  testWidgets('idle timeout closes the sheet and stops listening', (
    tester,
  ) async {
    await _mountHost(tester, (_) => const VoiceCommandOutcome());

    await _emit(tester, const VoiceEvent(VoiceEventType.ready));
    await tester.pump(const Duration(seconds: 9));
    expect(find.byType(VoiceSheet), findsOneWidget);

    await _emit(tester, const VoiceEvent(VoiceEventType.partial, 'seventeen'));
    await tester.pump(const Duration(seconds: 9));
    expect(find.byType(VoiceSheet), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(VoiceSheet), findsNothing);
    expect(calls, contains('stopVoice'));
  });

  testWidgets('native error shows its message and waits for Done', (
    tester,
  ) async {
    var handlerCalls = 0;
    await _mountHost(tester, (_) {
      handlerCalls++;
      return const VoiceCommandOutcome();
    });

    await _emit(tester, const VoiceEvent(VoiceEventType.ready));
    await _emit(
      tester,
      const VoiceEvent(VoiceEventType.error, 'Microphone unavailable.'),
    );
    expect(find.text('Microphone unavailable.'), findsOneWidget);
    expect(find.byType(VoiceSheet), findsOneWidget);

    await tester.pump(const Duration(seconds: 12));
    expect(find.byType(VoiceSheet), findsOneWidget);
    expect(handlerCalls, 0);

    await tester.tap(find.text('Done'));
    await _pumpSheetClosed(tester);
    expect(find.byType(VoiceSheet), findsNothing);
    expect(calls, contains('stopVoice'));
  });

  testWidgets('start failure retries then shows unavailable and Done closes', (
    tester,
  ) async {
    startResult = false;
    var handlerCalls = 0;
    await _mountHost(tester, (_) {
      handlerCalls++;
      return const VoiceCommandOutcome();
    });
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
    await tester.pump();

    expect(calls.where((call) => call == 'startVoice'), hasLength(4));
    expect(find.text("Voice commands aren't available."), findsOneWidget);
    expect(find.byType(VoiceSheet), findsOneWidget);
    expect(handlerCalls, 0);

    await tester.tap(find.text('Done'));
    await _pumpSheetClosed(tester);
    expect(find.byType(VoiceSheet), findsNothing);
  });

  testWidgets('start retry succeeds after a transient rejection', (
    tester,
  ) async {
    startFailures = 1;
    await _mountHost(tester, (_) => const VoiceCommandOutcome());
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();

    expect(calls.where((call) => call == 'startVoice'), hasLength(2));
    expect(find.text("Voice commands aren't available."), findsNothing);

    await _emit(tester, const VoiceEvent(VoiceEventType.ready));
    expect(find.text('Listening...'), findsOneWidget);
    expect(find.byType(VoiceSheet), findsOneWidget);
  });

  testWidgets('stale stopped before ready does not close a reopened sheet', (
    tester,
  ) async {
    await _mountHost(tester, (_) => const VoiceCommandOutcome());
    await _emit(tester, const VoiceEvent(VoiceEventType.ready));
    await tester.tap(find.text('Done'));
    await _pumpSheetClosed(tester);
    expect(find.byType(VoiceSheet), findsNothing);

    await tester.tap(find.text('Open voice'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await _emit(tester, const VoiceEvent(VoiceEventType.stopped));

    expect(find.byType(VoiceSheet), findsOneWidget);
    await _emit(tester, const VoiceEvent(VoiceEventType.ready));
    expect(find.text('Listening...'), findsOneWidget);
    expect(find.byType(VoiceSheet), findsOneWidget);
  });

  testWidgets('long notice and Done stay reachable in 640x360 landscape', (
    tester,
  ) async {
    _setViewSize(tester, const Size(640, 360));
    await _mountHost(
      tester,
      (_) => const VoiceCommandOutcome(notice: _longNotice),
    );
    await _emit(tester, const VoiceEvent(VoiceEventType.ready));
    await _emit(
      tester,
      const VoiceEvent(VoiceEventType.finalTranscript, '17 grams'),
    );

    expect(tester.takeException(), isNull);
    expect(find.text(_longNotice), findsOneWidget);
    await _expectReachableAndDismiss(tester, _longNotice);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fatal error and Done stay reachable in 640x360 landscape', (
    tester,
  ) async {
    _setViewSize(tester, const Size(640, 360));
    await _mountHost(tester, (_) => const VoiceCommandOutcome());
    await _emit(tester, const VoiceEvent(VoiceEventType.ready));
    await _emit(tester, const VoiceEvent(VoiceEventType.error, _longError));

    expect(tester.takeException(), isNull);
    expect(find.text(_longError), findsOneWidget);
    await _expectReachableAndDismiss(tester, _longError);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long notice stays reachable at large text scale in portrait', (
    tester,
  ) async {
    _setViewSize(tester, const Size(360, 640));
    await _mountHost(
      tester,
      (_) => const VoiceCommandOutcome(notice: _longNotice),
      textScale: 1.6,
    );
    await _emit(tester, const VoiceEvent(VoiceEventType.ready));
    await _emit(
      tester,
      const VoiceEvent(VoiceEventType.finalTranscript, '17 grams'),
    );

    expect(tester.takeException(), isNull);
    expect(find.text(_longNotice), findsOneWidget);
    await _expectReachableAndDismiss(tester, _longNotice);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fatal error stays reachable at large text scale in portrait', (
    tester,
  ) async {
    _setViewSize(tester, const Size(360, 640));
    await _mountHost(
      tester,
      (_) => const VoiceCommandOutcome(),
      textScale: 1.6,
    );
    await _emit(tester, const VoiceEvent(VoiceEventType.ready));
    await _emit(tester, const VoiceEvent(VoiceEventType.error, _longError));

    expect(tester.takeException(), isNull);
    expect(find.text(_longError), findsOneWidget);
    await _expectReachableAndDismiss(tester, _longError);
    expect(tester.takeException(), isNull);
  });

  testWidgets('late events after closing are ignored', (tester) async {
    final received = <List<VoiceAction>>[];
    await _mountHost(tester, (actions) {
      received.add(actions);
      return const VoiceCommandOutcome();
    });

    await _emit(tester, const VoiceEvent(VoiceEventType.ready));
    await tester.tap(find.text('Done'));
    await _pumpSheetClosed(tester);
    expect(find.byType(VoiceSheet), findsNothing);

    await _emit(
      tester,
      const VoiceEvent(VoiceEventType.finalTranscript, '17 grams'),
    );
    expect(received, isEmpty);
  });

  testWidgets('route dismissal stops listening and ignores late events', (
    tester,
  ) async {
    var handlerCalls = 0;
    await _mountHost(tester, (_) {
      handlerCalls++;
      return const VoiceCommandOutcome();
    });

    await _emit(tester, const VoiceEvent(VoiceEventType.ready));
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    await _emit(
      tester,
      const VoiceEvent(VoiceEventType.finalTranscript, '17 grams'),
    );
    expect(handlerCalls, 0);

    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(VoiceSheet), findsNothing);
    expect(calls, contains('stopVoice'));
  });

  testWidgets('dismiss stops the bridge and pops at most once', (tester) async {
    final key = GlobalKey<VoiceSheetState>();
    var handlerCalls = 0;
    await _mountHost(tester, (_) {
      handlerCalls++;
      return const VoiceCommandOutcome();
    }, sheetKey: key);

    await _emit(tester, const VoiceEvent(VoiceEventType.ready));
    key.currentState!.dismiss();
    key.currentState!.dismiss();
    await _pumpSheetClosed(tester);

    expect(find.byType(VoiceSheet), findsNothing);
    expect(calls.where((call) => call == 'stopVoice'), hasLength(1));

    await _emit(
      tester,
      const VoiceEvent(VoiceEventType.finalTranscript, 'start'),
    );
    expect(handlerCalls, 0);
  });
}
