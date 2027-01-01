import 'package:coffee_timer/voice_bridge.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('coffee_timer/voice');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    VoiceBridge.init();
    messenger.setMockMethodCallHandler(channel, (call) async {
      return switch (call.method) {
        'isVoiceAvailable' => true,
        'hasMicrophonePermission' => true,
        'requestMicrophonePermission' => true,
        'startVoice' => true,
        _ => null,
      };
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('forwards bridge calls', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return switch (call.method) {
        'isVoiceAvailable' => true,
        'hasMicrophonePermission' => true,
        'requestMicrophonePermission' => true,
        'startVoice' => true,
        _ => null,
      };
    });

    expect(await VoiceBridge.isAvailable(), isTrue);
    expect(await VoiceBridge.hasMicrophonePermission(), isTrue);
    expect(await VoiceBridge.requestMicrophonePermission(), isTrue);
    expect(await VoiceBridge.start(), isTrue);
    await VoiceBridge.stop();
    await VoiceBridge.release();

    expect(calls, [
      'isVoiceAvailable',
      'hasMicrophonePermission',
      'requestMicrophonePermission',
      'startVoice',
      'stopVoice',
      'releaseVoice',
    ]);
  });

  test('maps native events to stream events', () async {
    final events = <VoiceEvent>[];
    final sub = VoiceBridge.events.listen(events.add);
    addTearDown(sub.cancel);

    const codec = StandardMethodCodec();
    for (final call in [
      const MethodCall('voiceReady'),
      const MethodCall('voicePartial', 'seventeen'),
      const MethodCall('voiceFinal', '17 grams'),
      const MethodCall('voiceStopped'),
      const MethodCall('voiceError', 'Microphone unavailable.'),
    ]) {
      await messenger.handlePlatformMessage(
        'coffee_timer/voice',
        codec.encodeMethodCall(call),
        (_) {},
      );
    }

    expect(events.map((e) => e.type), [
      VoiceEventType.ready,
      VoiceEventType.partial,
      VoiceEventType.finalTranscript,
      VoiceEventType.stopped,
      VoiceEventType.error,
    ]);
    expect(events[1].text, 'seventeen');
    expect(events[2].text, '17 grams');
    expect(events[4].text, 'Microphone unavailable.');
  });

  test('missing native plugin returns false instead of throwing', () async {
    messenger.setMockMethodCallHandler(channel, null);
    expect(await VoiceBridge.isAvailable(), isFalse);
    expect(await VoiceBridge.start(), isFalse);
    await VoiceBridge.stop();
    await VoiceBridge.release();
  });
}
