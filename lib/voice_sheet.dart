import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'voice_bridge.dart';
import 'voice_commands.dart';

class VoiceCommandOutcome {
  const VoiceCommandOutcome({this.notice, this.error, this.closeSheet = false});

  final String? notice;
  final String? error;
  final bool closeSheet;
}

typedef VoiceCommandHandler = VoiceCommandOutcome Function(
  List<VoiceAction> actions,
);

enum _VoiceSheetStatus { loading, listening, fatal }

class VoiceSheet extends StatefulWidget {
  const VoiceSheet({super.key, required this.onCommands});

  final VoiceCommandHandler onCommands;

  static const Duration idleTimeout = Duration(seconds: 10);

  @override
  State<VoiceSheet> createState() => VoiceSheetState();
}

class VoiceSheetState extends State<VoiceSheet> {
  static const _unavailable = "Voice commands aren't available.";
  static const _hint = 'Try "16 grams and start" or "start timer".';
  static const _notRecognized =
      'Didn\'t catch a command. Try "16 grams and start" or "start timer".';

  static const _maxStartAttempts = 4;
  static const _startRetryDelay = Duration(milliseconds: 150);

  StreamSubscription<VoiceEvent>? _subscription;
  Timer? _idleTimer;
  Timer? _retryTimer;
  String? _partial;
  String? _message;
  String? _fatalError;
  _VoiceSheetStatus _status = _VoiceSheetStatus.loading;
  int _startAttempts = 0;
  bool _ready = false;
  bool _closing = false;
  bool _stopped = false;

  @override
  void initState() {
    super.initState();
    _subscription = VoiceBridge.events.listen(_onEvent);
    unawaited(_tryStart());
  }

  Future<void> _tryStart() async {
    _startAttempts++;
    final started = await VoiceBridge.start();
    if (!mounted || _closing || _status == _VoiceSheetStatus.fatal) return;
    if (started) return;
    if (_startAttempts >= _maxStartAttempts) {
      _showFatal(_unavailable);
      return;
    }
    _retryTimer = Timer(_startRetryDelay, () {
      _retryTimer = null;
      if (!mounted || _closing || _status == _VoiceSheetStatus.fatal) return;
      unawaited(_tryStart());
    });
  }

  void _cancelRetryTimer() {
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  void _stopBridge() {
    if (_stopped) return;
    _stopped = true;
    unawaited(VoiceBridge.stop());
  }

  void _cancelIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  void _resetIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = Timer(VoiceSheet.idleTimeout, _close);
  }

  void _cancelSubscription() {
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.cancel());
  }

  void _onEvent(VoiceEvent event) {
    if (!mounted || _closing || _status == _VoiceSheetStatus.fatal) return;
    switch (event.type) {
      case VoiceEventType.ready:
        _ready = true;
        setState(() {
          _status = _VoiceSheetStatus.listening;
        });
        _resetIdleTimer();
      case VoiceEventType.partial:
        final text = event.text ?? '';
        setState(() {
          _status = _VoiceSheetStatus.listening;
          _partial = text.isEmpty ? null : text;
        });
        _resetIdleTimer();
      case VoiceEventType.finalTranscript:
        setState(() {
          _status = _VoiceSheetStatus.listening;
          _partial = null;
          _message = null;
        });
        _resetIdleTimer();
        _handleFinal(event.text ?? '');
      case VoiceEventType.stopped:
        if (!_ready) return;
        _close();
      case VoiceEventType.error:
        final message = event.text;
        _showFatal(
          message != null && message.isNotEmpty ? message : _unavailable,
        );
    }
  }

  void _handleFinal(String transcript) {
    switch (parseVoiceCommand(transcript)) {
      case VoiceActions(:final actions):
        final outcome = widget.onCommands(actions);
        if (!mounted || _closing) return;
        if (outcome.closeSheet) {
          _close(result: outcome.notice);
        } else if (outcome.error != null) {
          setState(() => _message = outcome.error);
        } else if (outcome.notice != null) {
          setState(() => _message = outcome.notice);
        }
      case VoiceInvalid(:final message):
        setState(() => _message = message);
      case VoiceNotRecognized():
        setState(() => _message = _notRecognized);
    }
  }

  void _showFatal(String message) {
    if (!mounted || _closing) return;
    _cancelIdleTimer();
    _cancelRetryTimer();
    _cancelSubscription();
    _stopBridge();
    setState(() {
      _status = _VoiceSheetStatus.fatal;
      _fatalError = message;
      _partial = null;
      _message = null;
    });
  }

  void _cleanup() {
    _closing = true;
    _cancelIdleTimer();
    _cancelRetryTimer();
    _cancelSubscription();
    _stopBridge();
  }

  void _close({String? result}) {
    if (_closing || !mounted) return;
    _cleanup();
    Navigator.of(context).pop(result);
  }

  void dismiss() => _close();

  @override
  void dispose() {
    _cleanup();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isFatal = _status == _VoiceSheetStatus.fatal;
    final statusText = switch (_status) {
      _VoiceSheetStatus.loading => 'Getting ready...',
      _VoiceSheetStatus.listening => 'Listening...',
      _VoiceSheetStatus.fatal => _fatalError ?? _unavailable,
    };
    return PopScope<String>(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _cleanup();
      },
      child: Material(
        color: kMilk,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: kLatte,
                    shape: BoxShape.circle,
                    border: Border.all(color: kCaramel.withValues(alpha: 0.35)),
                  ),
                  child: Icon(
                    isFatal ? Icons.mic_off_rounded : Icons.mic_rounded,
                    size: 30,
                    color: _status == _VoiceSheetStatus.listening
                        ? kCaramel
                        : kRoast,
                  ),
                ),
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  container: true,
                  child: Column(
                    children: [
                      if (_status == _VoiceSheetStatus.loading) ...[
                        const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: kCaramel,
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      Text(
                        statusText,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: isFatal ? kEspresso : kRoast,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (_partial != null)
                        Text(
                          '"$_partial"',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            color: kEspresso,
                          ),
                        )
                      else
                        const Text(
                          _hint,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            color: kRoast,
                          ),
                        ),
                      if (_message != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          _message!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13.5,
                            height: 1.35,
                            fontWeight: FontWeight.w600,
                            color: kEspresso,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _close,
                    style: FilledButton.styleFrom(
                      backgroundColor: kEspresso,
                      foregroundColor: kCream,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: const Text('Done'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
