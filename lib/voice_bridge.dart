import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum VoiceEventType { ready, partial, finalTranscript, stopped, error }

class VoiceEvent {
  const VoiceEvent(this.type, [this.text]);

  final VoiceEventType type;
  final String? text;
}

/// Dart side of `coffee_timer/voice`: microphone permission, listening
/// sessions, and the stream of recognition events.
class VoiceBridge {
  static const _channel = MethodChannel('coffee_timer/voice');
  static final _events = StreamController<VoiceEvent>.broadcast();
  static bool _initialized = false;

  /// Hooks up native-to-Dart calls. Call once before `runApp`.
  static void init() {
    if (_initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      final type = switch (call.method) {
        'voiceReady' => VoiceEventType.ready,
        'voicePartial' => VoiceEventType.partial,
        'voiceFinal' => VoiceEventType.finalTranscript,
        'voiceStopped' => VoiceEventType.stopped,
        'voiceError' => VoiceEventType.error,
        _ => null,
      };
      if (type == null) return;
      final args = call.arguments;
      _events.add(VoiceEvent(type, args is String ? args : null));
    });
  }

  static Stream<VoiceEvent> get events {
    init();
    return _events.stream;
  }

  @visibleForTesting
  static void emitForTest(VoiceEvent event) => _events.add(event);

  static Future<bool> _invokeBool(String method) async {
    init();
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> isAvailable() => _invokeBool('isVoiceAvailable');

  static Future<bool> hasMicrophonePermission() =>
      _invokeBool('hasMicrophonePermission');

  static Future<bool> requestMicrophonePermission() =>
      _invokeBool('requestMicrophonePermission');

  static Future<bool> start() => _invokeBool('startVoice');

  static Future<void> stop() async {
    init();
    try {
      await _channel.invokeMethod<void>('stopVoice');
    } on PlatformException {
      // Nothing to stop.
    } on MissingPluginException {
      // No voice bridge on this platform.
    }
  }

  static Future<void> release() async {
    init();
    try {
      await _channel.invokeMethod<void>('releaseVoice');
    } on PlatformException {
      // Nothing to release.
    } on MissingPluginException {
      // No voice bridge on this platform.
    }
  }
}
