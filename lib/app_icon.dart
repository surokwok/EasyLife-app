import 'dart:math';

import 'package:flutter/services.dart';

/// Варианты иконки приложения (геккон, 6 цветов). id совпадает с activity-alias в AndroidManifest.xml:
/// имена alias остались от старых значков, чтобы не пропадал ярлык на рабочем столе.
class AppIconOption {
  final String id, title, asset;
  const AppIconOption(this.id, this.title, this.asset);
}

const appIcons = [
  AppIconOption('IconGuy', 'Лайм', 'assets/app_icons/gecko1.png'),
  AppIconOption('IconShaker', 'Тень', 'assets/app_icons/gecko2.png'),
  AppIconOption('IconKettlebell', 'Лайм с язычком', 'assets/app_icons/gecko3.png'),
  AppIconOption('IconElf', 'Тень с язычком', 'assets/app_icons/gecko4.png'),
  AppIconOption('IconSalad', 'Лес', 'assets/app_icons/gecko5.png'),
  AppIconOption('IconFirst', 'Мох', 'assets/app_icons/gecko6.png'),
];

/// Иконки, которые участвуют в случайной смене: все 6.
const randomIconIds = ['IconGuy', 'IconShaker', 'IconKettlebell', 'IconElf', 'IconSalad', 'IconFirst'];

class AppIcon {
  static const _ch = MethodChannel('easylife/icon');
  static int _external = 0;

  /// Пока открыт выбор фото, камера или «Поделиться», иконку не трогаем:
  /// Android может перезапустить приложение и потерять выбранный файл.
  static Future<T> external<T>(Future<T> Function() action) async {
    _external++;
    try {
      return await action();
    } finally {
      // небольшая задержка: приложение возвращается на экран чуть позже, чем завершается вызов
      Future<void>.delayed(const Duration(seconds: 2), () => _external--);
    }
  }

  static bool get busy => _external > 0;

  static Future<String?> current() async {
    try {
      return await _ch.invokeMethod<String>('current');
    } catch (_) {
      return null;
    }
  }

  static Future<bool> set(String id) async {
    if (busy) return false;
    try {
      await _ch.invokeMethod<void>('set', {'name': id});
      return true;
    } catch (_) {
      return false;
    }
  }

  /// true, если значок сменился с прошлого запуска.
  static Future<bool> takeChanged() async {
    try {
      return await _ch.invokeMethod<bool>('takeChanged') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Полностью закрывает приложение (при этом применяется запланированный значок).
  static Future<void> exitApp() async {
    try {
      await _ch.invokeMethod<void>('exit');
    } catch (_) {
      await SystemNavigator.pop();
    }
  }

  /// Запоминает значок, который Android поставит при выходе из приложения.
  static Future<void> setPending(String id) async {
    try {
      await _ch.invokeMethod<void>('setPending', {'name': id});
    } catch (_) {}
  }

  /// Выбирает случайный значок (не текущий) на следующий выход из приложения.
  static Future<void> planRandom() async {
    final cur = await current();
    final pool = randomIconIds.where((x) => x != cur).toList();
    if (pool.isEmpty) return;
    await setPending(pool[Random().nextInt(pool.length)]);
  }
}
