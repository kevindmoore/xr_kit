import 'dart:async';

import 'package:flutter/foundation.dart';

/// What the mock Jarvis card is doing.
enum JarvisPhase {
  /// Waiting for the user to tap the microphone.
  idle,

  /// "Recording". Tapping the microphone again stops and answers.
  listening,

  /// Streaming the sample answer word by word.
  responding,

  /// Answer complete.
  done,

  /// Card hidden by the user.
  dismissed,
}

/// State for the mock Jarvis card (plan section 6).
///
/// Everything is local and canned: no microphone access, network, model or
/// credentials. The real Jarvis app owns those.
class JarvisCardController extends ChangeNotifier {
  JarvisCardController({
    this.wordInterval = const Duration(milliseconds: 90),
    List<String>? answers,
  }) : _answers = answers ?? sampleAnswers;

  /// Delay between streamed words.
  final Duration wordInterval;

  static const List<String> sampleAnswers = [
    'Your next meeting is the design review at 3 pm in room 4B. '
        'Traffic is light, so leaving at 2:45 gets you there early.',
    'It is 18 degrees and clear outside. Rain is expected after 8 pm, '
        'so take a jacket if you are heading out tonight.',
    'You have three unread messages. The most recent is from Sam, '
        'asking whether Friday still works for the demo.',
  ];

  final List<String> _answers;
  int _answerIndex = 0;
  Timer? _timer;

  JarvisPhase get phase => _phase;
  JarvisPhase _phase = JarvisPhase.idle;

  /// The answer streamed so far.
  String get text => _text;
  String _text = '';

  bool get isVisible => _phase != JarvisPhase.dismissed;

  /// Microphone button: starts listening, or stops and answers.
  void onMicPressed() {
    switch (_phase) {
      case JarvisPhase.idle:
      case JarvisPhase.done:
        _cancel();
        _text = '';
        _set(JarvisPhase.listening);
      case JarvisPhase.listening:
        _startAnswer();
      case JarvisPhase.responding:
        // Interrupt the answer and listen again.
        _cancel();
        _text = '';
        _set(JarvisPhase.listening);
      case JarvisPhase.dismissed:
        break;
    }
  }

  void dismiss() {
    _cancel();
    _text = '';
    _set(JarvisPhase.dismissed);
  }

  /// Brings the card back after [dismiss].
  void show() {
    if (_phase != JarvisPhase.dismissed) return;
    _set(JarvisPhase.idle);
  }

  void _startAnswer() {
    final words = _answers[_answerIndex % _answers.length].split(' ');
    _answerIndex++;
    var next = 0;
    _text = '';
    _set(JarvisPhase.responding);
    _timer = Timer.periodic(wordInterval, (timer) {
      _text = next == 0 ? words[0] : '$_text ${words[next]}';
      next++;
      if (next == words.length) {
        timer.cancel();
        _timer = null;
        _set(JarvisPhase.done);
      } else {
        notifyListeners();
      }
    });
  }

  void _cancel() {
    _timer?.cancel();
    _timer = null;
  }

  void _set(JarvisPhase phase) {
    _phase = phase;
    notifyListeners();
  }

  @override
  void dispose() {
    _cancel();
    super.dispose();
  }
}
