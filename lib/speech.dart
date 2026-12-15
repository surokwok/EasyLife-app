import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'ai.dart';

/// Диктовка. Экран работает только с этим интерфейсом и не знает, кто распознаёт речь.
///
/// onText(text, isFinal) — кусок текста текущей фразы. Пока isFinal == false, кусок ещё может
/// поменяться и приходит целиком заново. После isFinal == true кусок готов, следующий начнётся с нуля.
/// onError — короткая причина для snack; запись после неё остановлена.
abstract class SpeechInput {
  /// Текст виден во время речи (иначе приходит после остановки).
  bool get live;

  /// Начать запись. Возвращает причину, если начать не удалось, иначе null.
  Future<String?> start({
    required void Function(String text, bool isFinal) onText,
    required void Function(String message) onError,
  });

  /// Остановить запись. Завершается, когда пришли последние слова.
  Future<void> stop();

  /// Бросить запись без ожидания (окно закрыли).
  Future<void> cancel();
}

/// mode: device — встроенное распознавание телефона, ai — запись звука и расшифровка ИИ.
/// Режим «ИИ» от платформы не зависит. На iPhone понадобятся NSMicrophoneUsageDescription
/// и NSSpeechRecognitionUsageDescription в Info.plist.
SpeechInput speechInputFor(String mode, {required AiConfig Function() aiConfig}) =>
    mode == 'ai' ? AiSpeechInput(aiConfig) : DeviceSpeechInput();

/// Речь распознаёт ИИ: пишем звук, после остановки отправляем его целиком.
class AiSpeechInput implements SpeechInput {
  final AiConfig Function() _cfg;
  AiSpeechInput(this._cfg);

  final _rec = AudioRecorder();
  void Function(String, bool)? _onText;
  void Function(String)? _onError;
  String? _path;

  @override
  bool get live => false;

  @override
  Future<String?> start({
    required void Function(String text, bool isFinal) onText,
    required void Function(String message) onError,
  }) async {
    _onText = onText;
    _onError = onError;
    try {
      if (!await _rec.hasPermission()) return 'Нет доступа к микрофону';
      final dir = await getTemporaryDirectory();
      final path = _path = '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.wav';
      await _rec.start(const RecordConfig(encoder: AudioEncoder.wav, sampleRate: 16000, numChannels: 1), path: path);
    } catch (_) {
      return 'Запись звука недоступна';
    }
    return null;
  }

  @override
  Future<void> stop() async {
    if (!await _rec.isRecording()) return;
    final path = await _rec.stop() ?? _path;
    if (path == null) return;
    try {
      // ~7 минут речи; больше ИИ одним куском не примет
      if (await File(path).length() > 14 * 1024 * 1024) {
        _onError?.call('Слишком длинная запись');
        return;
      }
      final text = await transcribeSpeech(cfg: _cfg(), audioPath: path);
      if (text.isNotEmpty) _onText?.call(text, true);
    } on AiException catch (e) {
      _onError?.call(e.message);
    } on SocketException {
      _onError?.call('Нет интернета');
    } catch (_) {
      _onError?.call('Не удалось распознать речь');
    } finally {
      _drop(path);
    }
  }

  @override
  Future<void> cancel() async {
    _onText = null;
    _onError = null;
    try {
      await _rec.cancel(); // удаляет файл записи
      await _rec.dispose();
    } catch (_) {}
  }

  void _drop(String path) {
    File(path).delete().catchError((_) => File(path));
  }
}

/// Встроенное распознавание речи телефона (бесплатно).
/// Телефон сам заканчивает фразу после паузы, поэтому запись тихо перезапускается,
/// пока её не остановят.
class DeviceSpeechInput implements SpeechInput {
  static final _stt = SpeechToText();
  static const _locale = 'ru_RU';

  void Function(String, bool)? _onText;
  void Function(String)? _onError;
  bool _active = false; // запись идёт, пока её не остановили
  bool _restarting = false;
  Completer<void>? _done;

  @override
  bool get live => true;

  @override
  Future<String?> start({
    required void Function(String text, bool isFinal) onText,
    required void Function(String message) onError,
  }) async {
    _onText = onText;
    _onError = onError;
    bool ok;
    try {
      ok = await _stt.initialize(onStatus: _status, onError: _error);
    } catch (_) {
      ok = false;
    }
    // слушатели задаются только при первом initialize — переназначаем для этого окна
    _stt.statusListener = _status;
    _stt.errorListener = _error;
    if (!ok) {
      final perm = await _stt.hasPermission.catchError((_) => false);
      return perm ? 'Распознавание речи недоступно на телефоне' : 'Нет доступа к микрофону';
    }
    _active = true;
    await _listen();
    return null;
  }

  Future<void> _listen() async {
    try {
      await _stt.listen(
        onResult: (r) {
          if (_onText != null) _onText!(r.recognizedWords, r.finalResult);
        },
        listenOptions: SpeechListenOptions(
          localeId: _locale,
          partialResults: true,
          listenMode: ListenMode.dictation,
          cancelOnError: false,
          autoPunctuation: true,
          pauseFor: const Duration(seconds: 8),
          listenFor: const Duration(minutes: 5),
        ),
      );
    } catch (_) {
      _fail('Распознавание речи недоступно на телефоне');
    }
  }

  void _status(String s) {
    if (s != SpeechToText.doneStatus) return;
    if (_done != null) {
      // остановили — последние слова уже пришли
      _done!.complete();
      _done = null;
      return;
    }
    _restart();
  }

  void _error(SpeechRecognitionError e) {
    final m = e.errorMsg;
    // тишина и «не расслышал» — обычное дело, просто слушаем дальше
    if (m == 'error_no_match' || m == 'error_speech_timeout' || m == 'error_busy') {
      _restart();
      return;
    }
    if (m == 'error_permission' || m == 'error_insufficient_permissions') {
      _fail('Нет доступа к микрофону');
    } else if (m == 'error_network' || m == 'error_network_timeout' || m == 'error_server') {
      _fail('Нет связи с распознаванием речи');
    } else {
      _fail('Распознавание речи прервалось');
    }
  }

  Future<void> _restart() async {
    if (!_active || _done != null || _restarting) return;
    _restarting = true;
    await Future<void>.delayed(const Duration(milliseconds: 150));
    _restarting = false;
    if (!_active || _done != null || _stt.isListening) return;
    await _listen();
  }

  void _fail(String message) {
    if (!_active) return;
    _active = false;
    _done?.complete();
    _done = null;
    _stt.cancel();
    _onError?.call(message);
  }

  @override
  Future<void> stop() async {
    if (!_active) return;
    if (!_stt.isListening) {
      // между фразами: дописывать нечего
      _active = false;
      return;
    }
    final done = _done = Completer<void>();
    await _stt.stop();
    // если телефон уже закончил фразу, «done» может не прийти — ждём недолго
    await done.future.timeout(const Duration(milliseconds: 2500), onTimeout: () {});
    _done = null;
    _active = false;
  }

  @override
  Future<void> cancel() async {
    _active = false;
    _done = null;
    _onText = null;
    _onError = null;
    await _stt.cancel();
  }
}
