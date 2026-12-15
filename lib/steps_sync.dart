import 'package:health/health.dart';

import 'app_icon.dart';
import 'models.dart';
import 'state.dart';

/// Шаги из Health Connect (туда их пишет Google Fit).
class StepsSync {
  static final Health _h = Health();
  static bool _configured = false;
  static bool _running = false;
  static const _types = [HealthDataType.STEPS];
  static const _access = [HealthDataAccess.READ];

  static Future<void> _cfg() async {
    if (_configured) return;
    await _h.configure();
    _configured = true;
  }

  /// null — всё хорошо, иначе текст проблемы для пользователя.
  static Future<String?> availability() async {
    try {
      await _cfg();
      final s = await _h.getHealthConnectSdkStatus();
      if (s == HealthConnectSdkStatus.sdkAvailable) return null;
      if (s == HealthConnectSdkStatus.sdkUnavailableProviderUpdateRequired) {
        return 'Нужно обновить Health Connect в Google Play.';
      }
      return 'Health Connect недоступен на этом телефоне.';
    } catch (e) {
      return 'Не удалось проверить Health Connect: $e';
    }
  }

  static Future<bool> hasAccess() async {
    try {
      await _cfg();
      return await _h.hasPermissions(_types, permissions: _access) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Показывает системное окно Health Connect с разрешением на чтение шагов.
  static Future<bool> requestAccess() async {
    await _cfg();
    final problem = await availability();
    if (problem != null) throw Exception(problem);
    // Пока открыто окно Health Connect, иконку приложения не трогаем.
    return AppIcon.external(() => _h.requestAuthorization(_types, permissions: _access));
  }

  /// Забирает шаги за последние [days] дней и записывает их в профиль. Возвращает число обновлённых дней.
  static Future<int> sync({int days = 14}) async {
    if (_running) return 0;
    _running = true;
    try {
      await _cfg();
      if (!await hasAccess()) return 0;
      final now = DateTime.now();
      final today = dayOnly(now);
      final out = <String, int>{};
      for (var i = 0; i < days; i++) {
        final start = today.subtract(Duration(days: i));
        var end = start.add(const Duration(days: 1));
        if (end.isAfter(now)) end = now;
        final n = await _h.getTotalStepsInInterval(start, end);
        if (n != null && n > 0) out[dkey(start)] = n;
      }
      return app.applyHealthSteps(out);
    } finally {
      _running = false;
    }
  }
}
