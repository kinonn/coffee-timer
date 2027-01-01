import 'package:coffee_timer/brew_settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'auto-listen defaults off and round-trips through native settings',
    () async {
      expect(BrewSettings().autoListen, isFalse);

      const channel = MethodChannel('coffee_timer/native');
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'loadSettings') {
          return <String, Object?>{
            'ratio': 15,
            'alarmUri': null,
            'alarmTitle': 'Timer Event',
            'presets': [90],
            'autoListen': true,
          };
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final loaded = await BrewSettings.load();
      expect(loaded.autoListen, isTrue);

      loaded.autoListen = false;
      await loaded.save();

      final save = calls.singleWhere((call) => call.method == 'saveSettings');
      expect((save.arguments as Map<Object?, Object?>)['autoListen'], isFalse);
    },
  );
}
