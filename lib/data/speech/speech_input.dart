import 'package:flutter/services.dart';

/// FR-7 voice reply: the hearing partner speaks (Filipino, English or a
/// mix) and Android's speech recognizer writes down what it heard.
class SpeechInput {
  static const _channel = MethodChannel('talkhimik/speech');

  /// The recognized text, or null if cancelled or nothing was heard.
  /// Throws [PlatformException] when the phone has no recognizer.
  Future<String?> listen() => _channel.invokeMethod<String>('listen');
}
