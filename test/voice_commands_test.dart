import 'package:coffee_timer/voice_commands.dart';
import 'package:flutter_test/flutter_test.dart';

List<VoiceAction> _actions(String text) =>
    (parseVoiceCommand(text) as VoiceActions).actions;

Matcher _set(int grams) =>
    isA<SetCoffee>().having((a) => a.grams, 'grams', grams);
Matcher _adjust(int delta) =>
    isA<AdjustCoffee>().having((a) => a.delta, 'delta', delta);
Matcher _start() => isA<StartTimer>();

void main() {
  test('sets coffee from digits and English number words', () {
    expect(_actions('17 grams'), [_set(17)]);
    expect(_actions('seventeen grams'), [_set(17)]);
    expect(_actions('twenty-one grams'), [_set(21)]);
    expect(_actions('one hundred and five grams'), [_set(105)]);
    expect(_actions('200 grams'), [_set(200)]);
    for (final phrase in [
      'set coffee to 17 grams',
      'set the coffee weight to 17 grams',
      'use 17 grams of coffee',
      'please set coffee to 17 grams',
    ]) {
      expect(_actions(phrase), [_set(17)], reason: phrase);
    }
  });

  test('sets coffee with common modify verbs and optional wording', () {
    for (final phrase in [
      'set to 16 grams',
      'set it to 16 grams',
      'set the coffee to 16 grams',
      'set the coffee amount to 16 grams',
      'set the amount to 16 grams',
      'set 16 grams',
      'change to 16 grams',
      'change it to 16 grams',
      'change coffee to 16 grams',
      'change the coffee to 16 grams',
      'change the coffee amount to 16 grams',
      'change the amount to 16 grams',
      'change coffee weight to 16 grams',
      'change 16 grams',
      'make it 16 grams',
      'make the coffee 16 grams',
      'make coffee 16 grams',
      'update to 16 grams',
      'adjust to 16 grams',
      'adjust the coffee to 16 grams',
      'use 16 grams',
      'please change it to sixteen grams',
    ]) {
      expect(_actions(phrase), [_set(16)], reason: phrase);
    }
  });

  test('adjusts coffee with add, remove, and subtract', () {
    expect(_actions('add 2 grams'), [_adjust(2)]);
    expect(_actions('add one gram'), [_adjust(1)]);
    expect(_actions('remove two grams'), [_adjust(-2)]);
    expect(_actions('subtract 1 gram'), [_adjust(-1)]);
  });

  test('starts the timer', () {
    for (final phrase in [
      'start',
      'start timer',
      'start the timer',
      'start brewing',
      'start the brew',
      'please start brewing',
    ]) {
      expect(_actions(phrase), [_start()], reason: phrase);
    }
  });

  test('combines a weight and start in order', () {
    expect(_actions('16 grams and start'), [_set(16), _start()]);
    expect(_actions('16 grams then start'), [_set(16), _start()]);
    expect(_actions('set coffee to 16 grams and start the timer'), [
      _set(16),
      _start(),
    ]);
    expect(_actions('start with 16 grams'), [_set(16), _start()]);
    expect(_actions('remove two grams and start'), [_adjust(-2), _start()]);
    expect(_actions('change to 16 grams and start'), [_set(16), _start()]);
    expect(_actions('change to 16 grams, start timer'), [_set(16), _start()]);
    expect(_actions('16 grams, start'), [_set(16), _start()]);
    expect(_actions('16 grams start'), [_set(16), _start()]);
    expect(_actions('set it to seventeen grams then start brewing'), [
      _set(17),
      _start(),
    ]);
  });

  test('rejects invalid weights with one message', () {
    for (final phrase in [
      '0 grams',
      '201 grams',
      '17.5 grams',
      'add 0 grams',
      'start with 0 grams',
      'change to 0 grams',
      'set the amount to 201 grams',
      'update it to 17.5 grams',
    ]) {
      final result = parseVoiceCommand(phrase);
      expect(result, isA<VoiceInvalid>(), reason: phrase);
      expect((result as VoiceInvalid).message, kVoiceGramsError);
    }
  });

  test('leaves ordinary speech and unsupported order unrecognized', () {
    for (final phrase in [
      '',
      'hello',
      '17',
      'grams',
      'start fifty',
      'start timer and 16 grams',
      'change the timer to 16 grams',
      'change coffee by 2 grams',
      'set the timer to 16 grams',
      'make it 16',
    ]) {
      expect(
        parseVoiceCommand(phrase),
        isA<VoiceNotRecognized>(),
        reason: phrase,
      );
    }
  });
}
