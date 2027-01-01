/// A coffee or timer action recognized from a spoken English command.
sealed class VoiceAction {
  const VoiceAction();
}

final class SetCoffee extends VoiceAction {
  const SetCoffee(this.grams);

  final int grams;
}

final class AdjustCoffee extends VoiceAction {
  const AdjustCoffee(this.delta);

  final int delta;
}

final class StartTimer extends VoiceAction {
  const StartTimer();
}

/// Outcome of parsing a voice transcript.
sealed class VoiceParseResult {
  const VoiceParseResult();
}

final class VoiceActions extends VoiceParseResult {
  const VoiceActions(this.actions);

  final List<VoiceAction> actions;
}

final class VoiceInvalid extends VoiceParseResult {
  const VoiceInvalid(this.message);

  final String message;
}

final class VoiceNotRecognized extends VoiceParseResult {
  const VoiceNotRecognized();
}

const String kVoiceGramsError = 'Coffee must be 1-200 whole grams.';

const int _minGrams = 1;
const int _maxGrams = 200;

/// Parses an English voice command into coffee-weight and timer actions.
VoiceParseResult parseVoiceCommand(String transcript) {
  final tokens = _tokenize(transcript);
  if (tokens.isEmpty) return const VoiceNotRecognized();

  if (tokens.first == 'start') {
    if (_isStartPhrase(tokens)) {
      return const VoiceActions([StartTimer()]);
    }
    if (tokens.length > 2 && tokens[1] == 'with') {
      final weight = _parseWeight(tokens.sublist(2));
      if (weight is VoiceInvalid) return weight;
      if (weight is VoiceActions && weight.actions.length == 1) {
        return VoiceActions([weight.actions.first, const StartTimer()]);
      }
      return const VoiceNotRecognized();
    }
  }

  for (var i = 1; i < tokens.length; i++) {
    final startsAt = tokens[i] == 'start'
        ? i
        : (tokens[i] == 'and' || tokens[i] == 'then') &&
              i + 1 < tokens.length &&
              tokens[i + 1] == 'start'
        ? i + 1
        : null;
    if (startsAt == null) continue;
    final right = tokens.sublist(startsAt);
    if (!_isStartPhrase(right)) continue;
    final weight = _parseWeight(tokens.sublist(0, i));
    if (weight is VoiceInvalid) return weight;
    if (weight is VoiceActions && weight.actions.length == 1) {
      return VoiceActions([weight.actions.first, const StartTimer()]);
    }
  }

  final weight = _parseWeight(tokens);
  if (weight is VoiceActions || weight is VoiceInvalid) return weight;
  return const VoiceNotRecognized();
}

List<String> _tokenize(String input) {
  final tokens = RegExp(r'-?\d+(?:\.\d+)?|[a-z]+')
      .allMatches(input.toLowerCase())
      .map((match) => match[0]!)
      .where((token) => token != 'please')
      .toList();
  return tokens;
}

bool _isStartPhrase(List<String> tokens) {
  if (tokens.isEmpty || tokens.first != 'start') return false;
  final rest = tokens.sublist(1).join(' ');
  return rest.isEmpty ||
      rest == 'timer' ||
      rest == 'the timer' ||
      rest == 'brewing' ||
      rest == 'the brew';
}

VoiceParseResult _parseWeight(List<String> tokens) {
  if (tokens.isEmpty) return const VoiceNotRecognized();
  switch (tokens.first) {
    case 'set':
    case 'change':
    case 'make':
    case 'update':
    case 'adjust':
      return _parseNumberGrams(
        tokens,
        _setWeightNumberStart(tokens, 1),
        tokens.length,
        adjust: false,
      );
    case 'use':
      var end = tokens.length;
      if (tokens.length >= 2 &&
          tokens[tokens.length - 2] == 'of' &&
          tokens.last == 'coffee') {
        end -= 2;
      }
      return _parseNumberGrams(tokens, 1, end, adjust: false);
    case 'add':
      return _parseNumberGrams(tokens, 1, tokens.length, adjust: true, sign: 1);
    case 'remove':
    case 'subtract':
      return _parseNumberGrams(
        tokens,
        1,
        tokens.length,
        adjust: true,
        sign: -1,
      );
    default:
      return _parseNumberGrams(tokens, 0, tokens.length, adjust: false);
  }
}

const List<String> _setWeightLeads = [
  'to',
  'it',
  'it to',
  'coffee',
  'coffee to',
  'the coffee',
  'the coffee to',
  'coffee weight',
  'coffee weight to',
  'the coffee weight',
  'the coffee weight to',
  'coffee amount',
  'coffee amount to',
  'the coffee amount',
  'the coffee amount to',
  'weight',
  'weight to',
  'the weight',
  'the weight to',
  'amount',
  'amount to',
  'the amount',
  'the amount to',
];

int _setWeightNumberStart(List<String> tokens, int start) {
  var best = start;
  for (final lead in _setWeightLeads) {
    final parts = lead.split(' ');
    if (start + parts.length > tokens.length) continue;
    var matches = true;
    for (var i = 0; i < parts.length; i++) {
      if (tokens[start + i] != parts[i]) {
        matches = false;
        break;
      }
    }
    if (matches && start + parts.length > best) {
      best = start + parts.length;
    }
  }
  return best;
}

VoiceParseResult _parseNumberGrams(
  List<String> tokens,
  int numberStart,
  int end, {
  required bool adjust,
  int sign = 1,
}) {
  final number = _readNumber(tokens, numberStart);
  if (number == null) return const VoiceNotRecognized();
  var index = number.next;
  if (index >= tokens.length) return const VoiceNotRecognized();
  if (tokens[index] != 'gram' && tokens[index] != 'grams') {
    return const VoiceNotRecognized();
  }
  index++;
  if (index != end) return const VoiceNotRecognized();

  final value = number.value;
  if (value == null || value < _minGrams || value > _maxGrams) {
    return const VoiceInvalid(kVoiceGramsError);
  }
  final action = adjust ? AdjustCoffee(sign * value) : SetCoffee(value);
  return VoiceActions([action]);
}

class _Number {
  const _Number(this.value, this.next);

  /// Null when the token is a decimal or too large to be a whole gram count.
  final int? value;
  final int next;
}

final RegExp _digits = RegExp(r'^-?\d+$');
final RegExp _decimal = RegExp(r'^-?\d+\.\d+$');

_Number? _readNumber(List<String> tokens, int start) {
  if (start >= tokens.length) return null;
  var index = start;
  var negative = false;
  if (tokens[index] == 'minus' || tokens[index] == 'negative') {
    negative = true;
    index++;
    if (index >= tokens.length) return null;
  }

  final token = tokens[index];
  if (_digits.hasMatch(token)) {
    final value = int.tryParse(token);
    return _Number(
      value == null ? null : (negative ? -value : value),
      index + 1,
    );
  }
  if (_decimal.hasMatch(token)) {
    return _Number(null, index + 1);
  }

  final word = _readWordNumber(tokens, index);
  if (word == null) return null;
  return _Number(negative ? -word.value : word.value, word.next);
}

class _WordNumber {
  const _WordNumber(this.value, this.next);

  final int value;
  final int next;
}

const Map<String, int> _ones = {
  'zero': 0,
  'one': 1,
  'two': 2,
  'three': 3,
  'four': 4,
  'five': 5,
  'six': 6,
  'seven': 7,
  'eight': 8,
  'nine': 9,
  'ten': 10,
  'eleven': 11,
  'twelve': 12,
  'thirteen': 13,
  'fourteen': 14,
  'fifteen': 15,
  'sixteen': 16,
  'seventeen': 17,
  'eighteen': 18,
  'nineteen': 19,
};

const Map<String, int> _tens = {
  'twenty': 20,
  'thirty': 30,
  'forty': 40,
  'fifty': 50,
  'sixty': 60,
  'seventy': 70,
  'eighty': 80,
  'ninety': 90,
};

_WordNumber? _readSmallNumber(List<String> tokens, int start) {
  if (start >= tokens.length) return null;
  final token = tokens[start];
  final ones = _ones[token];
  if (ones != null) return _WordNumber(ones, start + 1);
  final tens = _tens[token];
  if (tens != null) {
    var next = start + 1;
    var value = tens;
    if (next < tokens.length) {
      final unit = _ones[tokens[next]];
      if (unit != null && unit > 0 && unit < 10) {
        value += unit;
        next++;
      }
    }
    return _WordNumber(value, next);
  }
  return null;
}

_WordNumber? _readWordNumber(List<String> tokens, int start) {
  if (start >= tokens.length) return null;
  var index = start;
  var value = 0;

  final small = _readSmallNumber(tokens, index);
  if (small != null) {
    if (small.next < tokens.length && tokens[small.next] == 'hundred') {
      if (small.value > 9) return null;
      value = small.value * 100;
      index = small.next + 1;
    } else {
      return small;
    }
  } else if (tokens[index] == 'hundred') {
    value = 100;
    index++;
  } else {
    return null;
  }

  if (index < tokens.length) {
    if (tokens[index] == 'and') {
      final remainder = _readSmallNumber(tokens, index + 1);
      if (remainder != null && remainder.value < 100) {
        value += remainder.value;
        index = remainder.next;
      }
    } else {
      final remainder = _readSmallNumber(tokens, index);
      if (remainder != null && remainder.value < 100) {
        value += remainder.value;
        index = remainder.next;
      }
    }
  }

  return _WordNumber(value, index);
}
