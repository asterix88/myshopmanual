import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'diagnostics.dart';

/// Speaking instead of typing, with the phone's own speech recognizer
/// (Google on most Android phones: on the phone when it has the Indonesian
/// offline pack, otherwise online). Nothing is added to the app's size.
abstract class VoiceInput {
  /// Starts listening in Indonesian. [onWords] gets what was heard so far;
  /// [onEnd] comes once, when listening is over (the mechanic paused, tapped
  /// Selesai, or it failed), with an error text to show or null.
  /// Returns an error text when listening can't start.
  Future<String?> start({
    required void Function(String words) onWords,
    required void Function(double level) onLevel,
    required void Function(String? error) onEnd,
  });

  /// Ends listening and keeps the words; [onEnd] follows.
  Future<void> stop();

  /// Ends listening and drops the words; [onEnd] doesn't follow.
  Future<void> cancel();
}

class PhoneVoiceInput implements VoiceInput {
  final _speech = SpeechToText();
  void Function(String? error)? _onEnd;
  bool _ready = false;

  @override
  Future<String?> start({
    required void Function(String words) onWords,
    required void Function(double level) onLevel,
    required void Function(String? error) onEnd,
  }) async {
    try {
      if (!_ready) {
        _ready = await _speech.initialize(onError: _error, onStatus: _status);
      }
      if (!_ready) {
        return await _speech.hasPermission ? 'Input suara tidak tersedia di HP ini' : 'Izin mikrofon belum diberikan';
      }
      _onEnd = onEnd;
      await _speech.listen(
        onResult: (SpeechRecognitionResult r) {
          onWords(r.recognizedWords);
          if (r.finalResult) _end(null);
        },
        // Android gives about -2 (quiet) to 10 (loud).
        onSoundLevelChange: (level) => onLevel(((level + 2) / 12).clamp(0, 1)),
        listenOptions: SpeechListenOptions(
          localeId: 'id_ID',
          listenMode: ListenMode.dictation,
          partialResults: true,
          cancelOnError: true,
          listenFor: const Duration(seconds: 60),
          pauseFor: const Duration(seconds: 4),
        ),
      );
      return null;
    } on Object catch (e) {
      Diagnostics.log('voice: $e');
      _onEnd = null;
      return 'Input suara gagal. Coba lagi';
    }
  }

  void _status(String status) {
    if (status == SpeechToText.doneStatus) _end(null);
  }

  void _error(SpeechRecognitionError e) {
    Diagnostics.log('voice: ${e.errorMsg}');
    _end(switch (e.errorMsg) {
      'error_no_match' || 'error_speech_timeout' => 'Suara tidak terdengar',
      'error_network' ||
      'error_network_timeout' ||
      'error_server' ||
      'error_server_disconnected' => 'Input suara perlu koneksi internet',
      'error_permission' || 'error_insufficient_permissions' => 'Izin mikrofon belum diberikan',
      'error_busy' || 'error_recognizer_busy' => 'Mikrofon sedang dipakai aplikasi lain',
      _ => 'Input suara gagal. Coba lagi',
    });
  }

  void _end(String? error) {
    final onEnd = _onEnd;
    _onEnd = null;
    onEnd?.call(error);
  }

  @override
  Future<void> stop() => _speech.stop();

  @override
  Future<void> cancel() {
    _onEnd = null;
    return _speech.cancel();
  }
}
