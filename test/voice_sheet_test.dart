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
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: FilledButton(
              onPressed: () {
                showModalBottomSheet<String>(
                  context: context,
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

  setUp(() {
    VoiceBridge.init();
    calls = [];
    startResult = true;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call.method);
      if (call.method == 'startVoice') return startResult;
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

  testWidgets('start failure shows unavailable and Done closes', (
    tester,
  ) async {
    startResult = false;
    var handlerCalls = 0;
    await _mountHost(tester, (_) {
      handlerCalls++;
      return const VoiceCommandOutcome();
    });
    await tester.pump();

    expect(find.text("Voice commands aren't available."), findsOneWidget);
    expect(find.byType(VoiceSheet), findsOneWidget);
    expect(handlerCalls, 0);

    await tester.tap(find.text('Done'));
    await _pumpSheetClosed(tester);
    expect(find.byType(VoiceSheet), findsNothing);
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
