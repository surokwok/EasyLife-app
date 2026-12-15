import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'models.dart';
import 'state.dart';

// ---------------------------------------------------------------------------
// Цвета и тема
// ---------------------------------------------------------------------------

/// Разумные пределы ввода. За ними значение просто не принимается, без предупреждений.
const double minKg = 20, maxKg = 300;
const double maxMealGrams = 5000, maxMealKcal = 10000, maxMealMacro = 1000;

/// Не даёт вписать в поле число больше [max]: лишний символ просто не появляется.
class MaxNumberFormatter extends TextInputFormatter {
  final double max;
  MaxNumberFormatter(this.max);
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final t = newValue.text.trim();
    if (t.isEmpty) return newValue;
    if (!RegExp(r'^\d{0,6}([.,]\d{0,2})?$').hasMatch(t)) return oldValue;
    final v = double.tryParse(t.replaceAll(',', '.'));
    if (v != null && v > max) return oldValue;
    return newValue;
  }
}

/// Цвета показателей.
class MC {
  static const over = Color(0xFFFFA06B);
  static const good = Color(0xFF7DD98F);
  static const warn = Color(0xFFF2C94C);
  static const time = Color(0xFF6DB8F2);
  static const burn = Color(0xFFFF5A3C); // активные калории: отдельно от кораллового акцента
}

/// Анимации выключены в настройках телефона — показываем всё сразу.
bool reduceMotion(BuildContext c) => MediaQuery.maybeDisableAnimationsOf(c) ?? false;

/// Длительность анимации с учётом настроек телефона.
Duration motion(BuildContext c, int ms) => reduceMotion(c) ? Duration.zero : Duration(milliseconds: ms);

/// Цвет акцента для текста и значков: на светлом фоне яркие цвета затемняем, на тёмном тёмные осветляем.
Color _fgFor(bool dark, Color c) {
  final lum = c.computeLuminance();
  if (!dark) {
    if (c == const Color(0xFFFFFFFF)) return const Color(0xFF1B1F21);
    return lum > 0.25 ? HSLColor.fromColor(c).withLightness(0.34).withSaturation(0.75).toColor() : c;
  }
  if (lum < 0.18) {
    final h = HSLColor.fromColor(c);
    return h.withLightness((h.lightness + 0.2).clamp(0.0, 0.72).toDouble()).toColor();
  }
  return c;
}

/// Цвет кольца БЖУ: на светлой теме слишком светлые цвета набора затемняем, чтобы их было видно на белом.
Color _macroFor(bool dark, Color c) {
  if (dark) return c;
  if (c.computeLuminance() < 0.25) return c;
  final h = HSLColor.fromColor(c);
  return h.withLightness(0.4).withSaturation(h.saturation.clamp(0.55, 1.0).toDouble()).toColor();
}

class Look {
  final bool dark;
  final Color bg, card, card2, text, muted, accent, accentFg, onAccent;

  /// Дополнительный акцент: графики, шаги, второстепенные подсветки.
  final Color accent2, accent2Fg;

  /// Белки, жиры, углеводы — из набора основного цвета.
  final Color prot, fat, carb;
  const Look._(this.dark, this.bg, this.card, this.card2, this.text, this.muted, this.accent, this.accentFg, this.onAccent,
      this.accent2, this.accent2Fg, this.prot, this.fat, this.carb);

  factory Look.from(bool dark, Color accent, [Color? accent2, Color? onAccent, List<Color>? macro]) {
    final lum = accent.computeLuminance();
    // текст на кнопках цвета акцента: из таблицы палитры, иначе тёмный или белый — что контрастнее
    const darkText = Color(0xFF14181A);
    final cDark = (lum + 0.05) / (darkText.computeLuminance() + 0.05);
    final cWhite = 1.05 / (lum + 0.05);
    final on = onAccent ?? (cDark >= cWhite ? darkText : Colors.white);
    final a2 = accent2 ?? accent;
    final m = macro ?? macroSets[0];
    return Look._(
      dark,
      dark ? const Color(0xFF121517) : const Color(0xFFF0F3F1),
      dark ? const Color(0xFF1E2326) : const Color(0xFFFFFFFF),
      dark ? const Color(0xFF282F33) : const Color(0xFFE6EBE8),
      dark ? const Color(0xFFF2F4F5) : const Color(0xFF1B1F21),
      dark ? const Color(0xFF8F999E) : const Color(0xFF69747A),
      accent,
      _fgFor(dark, accent),
      on,
      a2,
      _fgFor(dark, a2),
      _macroFor(dark, m[0]),
      _macroFor(dark, m[1]),
      _macroFor(dark, m[2]),
    );
  }

  static Look of(BuildContext c) =>
      Look.from(Theme.of(c).brightness == Brightness.dark, app.accent, app.accent2, app.onAccent, app.macroColors);
}

ThemeData buildTheme(Brightness b, Color accent, [Color? accent2]) {
  final look = Look.from(b == Brightness.dark, accent, accent2, app.onAccent, app.macroColors);
  final scheme = ColorScheme.fromSeed(seedColor: accent, brightness: b).copyWith(
    primary: look.accentFg,
    secondary: look.accent2Fg, // дополнительный цвет в теме: экраны перерисуются при его смене
    onPrimary: look.dark ? look.onAccent : Colors.white,
    surface: look.card,
    onSurface: look.text,
    surfaceContainerHigh: look.card,
    surfaceContainerHighest: look.card2,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: b,
    colorScheme: scheme,
    scaffoldBackgroundColor: look.bg,
    dialogTheme: DialogThemeData(
      backgroundColor: look.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: look.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      hourMinuteColor: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? look.accent.withAlpha(60) : look.card2),
      hourMinuteTextColor: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? look.accentFg : look.text),
      dialBackgroundColor: look.card2,
      dialHandColor: look.accent,
      dialTextColor: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? look.onAccent : look.text),
      dayPeriodColor: look.accent.withAlpha(60),
      cancelButtonStyle: TextButton.styleFrom(foregroundColor: look.muted),
      confirmButtonStyle: TextButton.styleFrom(foregroundColor: look.accentFg, textStyle: const TextStyle(fontWeight: FontWeight.w700)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: look.card2,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
  );
}

// ---------------------------------------------------------------------------
// Форматирование и диалоги
// ---------------------------------------------------------------------------

double? parseNum(String s) {
  final v = double.tryParse(s.trim().replaceAll(',', '.'));
  return v == null || !v.isFinite ? null : v; // «NaN» и слишком длинное число — не числа
}

String fmtNum(double v) {
  final r = (v * 10).round() / 10;
  return r == r.roundToDouble() ? r.toInt().toString() : r.toStringAsFixed(1);
}

String f0(double v) => v.round().toString();

String fmtD(double v, int digits) => digits == 0 ? f0(v) : fmtNum(v);

/// Число с пробелом тысяч: 8450 -> «8 450».
String thousands(num v) {
  final s = v.round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
    b.write(s[i]);
  }
  return b.toString();
}

String signedN(double v, {int d = 0}) {
  final eps = d == 0 ? 0.5 : (d == 1 ? 0.05 : 0.005);
  if (v.abs() < eps) return '0';
  final a = d == 0 ? v.abs().round().toString() : (d == 1 ? fmtNum(v.abs()) : v.abs().toStringAsFixed(d));
  return v > 0 ? '+$a' : '−$a';
}

String cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

String fmtDur(int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  if (h == 0) return '$m мин';
  if (m == 0) return '$h ч';
  return '$h ч $m мин';
}

String relDay(DateTime d) {
  final t = dayOnly(DateTime.now());
  final x = dayOnly(d);
  final diff = x.difference(t).inDays;
  final base = DateFormat('d MMM', 'ru').format(x);
  if (diff == 0) return 'Сегодня, $base';
  if (diff == -1) return 'Вчера, $base';
  if (diff == 1) return 'Завтра, $base';
  // год пишем только у дат не этого года
  return x.year == t.year ? base : DateFormat('d MMM yyyy', 'ru').format(x);
}

String plural(int n, String one, String few, String many) {
  final a = n.abs() % 100, b = n.abs() % 10;
  if (a > 10 && a < 20) return many;
  if (b > 1 && b < 5) return few;
  if (b == 1) return one;
  return many;
}

InputDecoration deco(BuildContext c, String label, {String? suffix, String? hint}) {
  final look = Look.of(c);
  return InputDecoration(
    labelText: label.isEmpty ? null : label,
    hintText: hint,
    suffixText: suffix,
    filled: true,
    fillColor: look.card2,
    labelStyle: TextStyle(color: look.muted),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
  );
}

// ---------------------------------------------------------------------------
// Поиск по названию: слово в любом месте, «е» = «ё», все слова в любом порядке
// ---------------------------------------------------------------------------

String _searchNorm(String s) => s.toLowerCase().replaceAll('ё', 'е');

final _wordChar = RegExp(r'[0-9a-zа-я]');

/// Фильтрует список по запросу. Сначала названия, где каждое слово запроса
/// стоит в начале слова, потом остальные; внутри групп порядок исходный.
/// Пустой запрос возвращает весь список.
List<T> searchByName<T>(Iterable<T> list, String query, String Function(T) nameOf) {
  final words = _searchNorm(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return list.toList();
  final starts = <T>[], rest = <T>[];
  for (final x in list) {
    final name = _searchNorm(nameOf(x));
    var all = true, atStart = true;
    for (final w in words) {
      var i = name.indexOf(w);
      if (i < 0) {
        all = false;
        break;
      }
      var head = false;
      while (i >= 0) {
        if (i == 0 || !_wordChar.hasMatch(name[i - 1])) {
          head = true;
          break;
        }
        i = name.indexOf(w, i + 1);
      }
      if (!head) atStart = false;
    }
    if (!all) continue;
    (atStart ? starts : rest).add(x);
  }
  return [...starts, ...rest];
}

/// Поле «Найти» с лупой и крестиком очистки.
class SearchField extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  const SearchField({super.key, required this.controller, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, v, _) => TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        decoration: deco(context, '', hint: 'Найти').copyWith(
          prefixIcon: Icon(Icons.search, color: look.muted),
          suffixIcon: v.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Очистить',
                  icon: Icon(Icons.close, size: 20, color: look.muted),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
        ),
      ),
    );
  }
}

/// Выбор даты нижним окном. null — отменили. [caption] — мелкая подпись под днём.
Future<DateTime?> pickDate(BuildContext c, DateTime init,
        {DateTime? first, DateTime? last, String title = 'Выберите дату', String? Function(String date)? caption}) =>
    showSheet<DateTime>(
        c,
        (_) => _DateSheet(
              init: init,
              first: dayOnly(first ?? DateTime(2020)),
              last: dayOnly(last ?? DateTime(2100, 12, 31)),
              title: title,
              caption: caption,
            ));

/// Что сейчас показывает окно даты: дни месяца, список годов или месяцев.
enum _DateView { days, years, months }

class _DateSheet extends StatefulWidget {
  final DateTime init, first, last;
  final String title;
  final String? Function(String date)? caption;
  const _DateSheet({required this.init, required this.first, required this.last, required this.title, this.caption});
  @override
  State<_DateSheet> createState() => _DateSheetState();
}

class _DateSheetState extends State<_DateSheet> {
  late DateTime sel = _clamp(dayOnly(widget.init));
  late DateTime month = DateTime(sel.year, sel.month);
  _DateView view = _DateView.days;

  DateTime _clamp(DateTime d) => d.isBefore(widget.first) ? widget.first : (d.isAfter(widget.last) ? widget.last : d);
  bool _ok(DateTime d) => !d.isBefore(widget.first) && !d.isAfter(widget.last);
  bool get _canBack => month.isAfter(DateTime(widget.first.year, widget.first.month));
  bool get _canNext => month.isBefore(DateTime(widget.last.year, widget.last.month));

  void _pick(DateTime d) {
    HapticFeedback.selectionClick();
    setState(() {
      sel = d;
      month = DateTime(d.year, d.month);
      view = _DateView.days;
    });
  }

  void _month(int d) {
    if (d < 0 ? !_canBack : !_canNext) return;
    setState(() => month = DateTime(month.year, month.month + d));
  }

  Color _dim(Look look) => look.dark ? const Color(0xFF454D52) : look.muted.withAlpha(110);

  Widget _chip(Look look, String label, {required bool active, VoidCallback? onTap}) => Expanded(
        child: Material(
          color: active ? look.accent : look.card2,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(label,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      color: active ? look.onAccent : (onTap == null ? _dim(look) : look.text))),
            ),
          ),
        ),
      );

  Widget _arrow(Look look, IconData icon, VoidCallback? onTap) => Material(
        color: look.card2,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: 36, height: 36, child: Icon(icon, size: 20, color: onTap == null ? _dim(look) : look.text)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final today = dayOnly(DateTime.now());
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final words = DateFormat(sel.year == today.year ? 'EEEE, d MMMM' : 'EEEE, d MMMM y', 'ru').format(sel);
    return Container(
      decoration: BoxDecoration(color: look.card, borderRadius: const BorderRadius.vertical(top: Radius.circular(28))),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 20),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: look.muted.withAlpha(120), borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 14),
              Text(widget.title, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(cap(words), style: TextStyle(fontSize: 15, color: look.muted)),
              const SizedBox(height: 12),
              Row(children: [
                _chip(look, 'Сегодня', active: false, onTap: _ok(today) ? () => _pick(today) : null),
                const SizedBox(width: 8),
                _chip(look, 'Вчера', active: false, onTap: _ok(yesterday) ? () => _pick(yesterday) : null),
                const SizedBox(width: 8),
                _chip(look, DateFormat('d MMM', 'ru').format(sel).replaceAll('.', ''), active: true, onTap: () => _pick(sel)),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                // нажатие на месяц открывает список годов
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => setState(() => view = view == _DateView.days ? _DateView.years : _DateView.days),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                    child: Row(children: [
                      Text(cap(DateFormat('LLLL', 'ru').format(month)), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 6),
                      Text('${month.year}', style: TextStyle(fontSize: 19, color: look.muted)),
                      Icon(view == _DateView.days ? Icons.arrow_drop_down : Icons.arrow_drop_up, color: look.muted),
                    ]),
                  ),
                ),
                const Spacer(),
                if (view == _DateView.days) ...[
                  _arrow(look, Icons.chevron_left, _canBack ? () => _month(-1) : null),
                  const SizedBox(width: 6),
                  _arrow(look, Icons.chevron_right, _canNext ? () => _month(1) : null),
                ],
              ]),
              const SizedBox(height: 8),
              // высота одна для всех видов, чтобы окно не прыгало
              SizedBox(
                height: 18 + 6 * 44,
                child: switch (view) {
                  _DateView.days => _days(look, today),
                  _DateView.years => _years(look),
                  _DateView.months => _months(look),
                },
              ),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(child: PillButton(label: 'Отмена', onTap: () => Navigator.pop(context))),
                const SizedBox(width: 10),
                Expanded(child: PillButton(label: 'Выбрать', kind: DlgKind.primary, onTap: () => Navigator.pop(context, sel))),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _days(Look look, DateTime today) {
    final lead = month.weekday - 1; // пн = 0
    final count = DateTime(month.year, month.month + 1, 0).day;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v < -250) _month(1);
        if (v > 250) _month(-1);
      },
      child: Column(
        children: [
          SizedBox(
            height: 18,
            child: Row(children: [
              for (final d in const ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'])
                Expanded(child: Text(d, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: look.muted))),
            ]),
          ),
          for (var r = 0; r < 6; r++)
            Row(children: [
              for (var c = 0; c < 7; c++)
                Expanded(
                  child: (r * 7 + c < lead || r * 7 + c >= lead + count)
                      ? const SizedBox(height: 44)
                      : _cell(look, DateTime(month.year, month.month, r * 7 + c - lead + 1), today),
                ),
            ]),
        ],
      ),
    );
  }

  Widget _cell(Look look, DateTime d, DateTime today) {
    final ok = _ok(d);
    final selected = d == sel;
    final caption = widget.caption?.call(dkey(d));
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: ok ? () => _pick(d) : null,
      child: SizedBox(
        height: 44,
        child: Center(
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: selected ? look.accent : null,
              border: d == today && !selected ? Border.all(color: look.dark ? look.accent : look.accentFg, width: 1.5) : null,
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Text('${d.day}',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected ? look.onAccent : (ok ? look.text : _dim(look)))),
                if (caption != null)
                  Positioned(
                    bottom: 3,
                    child: Text(caption,
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                            fontSize: 8,
                            height: 1.1,
                            fontWeight: FontWeight.w600,
                            color: selected ? look.onAccent : (look.dark ? look.accent : look.accentFg))),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _option(Look look, String label, bool selected, VoidCallback? onTap) => Material(
        color: selected ? look.accent : look.card2,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Center(
            child: Text(label,
                style: TextStyle(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? look.onAccent : (onTap == null ? _dim(look) : look.text))),
          ),
        ),
      );

  static const _grid = SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 4, mainAxisExtent: 44, mainAxisSpacing: 8, crossAxisSpacing: 8);

  Widget _years(Look look) {
    // открываем список на текущем годе месяца
    final row = (month.year - widget.first.year) ~/ 4;
    final rows = (widget.last.year - widget.first.year) ~/ 4 + 1;
    final maxOffset = math.max(0.0, rows * 52.0 - 8 - (18 + 6 * 44));
    return GridView.builder(
      controller: ScrollController(initialScrollOffset: (row * 52.0 - 104).clamp(0.0, maxOffset)),
      padding: EdgeInsets.zero,
      gridDelegate: _grid,
      itemCount: widget.last.year - widget.first.year + 1,
      itemBuilder: (_, i) {
        final y = widget.first.year + i;
        return _option(look, '$y', y == month.year, () {
          HapticFeedback.selectionClick();
          setState(() {
            month = DateTime(y, month.month);
            view = _DateView.months;
          });
        });
      },
    );
  }

  Widget _months(Look look) => GridView.builder(
        padding: EdgeInsets.zero,
        gridDelegate: _grid,
        itemCount: 12,
        itemBuilder: (_, i) {
          final m = DateTime(month.year, i + 1);
          final inRange = !m.isBefore(DateTime(widget.first.year, widget.first.month)) && !m.isAfter(widget.last);
          return _option(
            look,
            cap(DateFormat('LLL', 'ru').format(m).replaceAll('.', '')),
            i + 1 == sel.month && month.year == sel.year,
            !inRange
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      month = m;
                      view = _DateView.days;
                    });
                  },
          );
        },
      );
}

// ---------------------------------------------------------------------------
// Окна в стиле приложения: карточка со скруглением, значок в кружке, кнопки-плашки
// ---------------------------------------------------------------------------

enum DlgKind { primary, secondary, danger }

class DlgAction<T> {
  final String label;
  final T? value;
  final DlgKind kind;
  const DlgAction(this.label, this.value, {this.kind = DlgKind.secondary});
}

/// Кнопка-плашка: основная — цвет акцента, второстепенная — серая, опасная — оранжевая.
class PillButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final DlgKind kind;
  final IconData? icon;
  const PillButton({super.key, required this.label, this.onTap, this.kind = DlgKind.secondary, this.icon});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final bg = switch (kind) {
      DlgKind.primary => look.accent,
      DlgKind.danger => MC.over.withAlpha(38),
      DlgKind.secondary => look.card2,
    };
    final fg = switch (kind) {
      DlgKind.primary => look.onAccent,
      DlgKind.danger => MC.over,
      DlgKind.secondary => look.text,
    };
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(25),
      child: InkWell(
        borderRadius: BorderRadius.circular(25),
        onTap: onTap,
        child: SizedBox(
          height: 50,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[Icon(icon, size: 20, color: fg), const SizedBox(width: 8)],
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: fg, fontSize: 16, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Окно приложения. text — каждое предложение с новой строки (передавай с \n).
Future<T?> showAppDialog<T>(
  BuildContext context, {
  IconData? icon,
  bool danger = false,
  String? title,
  String? text,
  Widget? content,
  WidgetBuilder? body,
  required List<DlgAction<T>> actions,
  bool dismissible = true,
  bool blur = false, // за окном — размытый экран, а не тёмная заливка
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    barrierLabel: 'Закрыть',
    barrierColor: Colors.black.withAlpha(blur ? 70 : 150),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (ctx, _, __) {
      final look = Look.of(ctx);
      final tint = danger ? MC.over : look.accentFg;
      final buttons = [
        for (final a in actions) PillButton(label: a.label, kind: a.kind, onTap: () => Navigator.pop(ctx, a.value)),
      ];
      final dialog = SafeArea(
        child: Center(
          child: Padding(
            padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + MediaQuery.of(ctx).viewInsets.bottom),
            child: Material(
              color: look.card,
              elevation: 12,
              shadowColor: Colors.black,
              borderRadius: BorderRadius.circular(28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (icon != null)
                        Center(
                          child: Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: tint.withAlpha(36)),
                            child: Icon(icon, color: tint, size: 28),
                          ),
                        ),
                      if (icon != null) const SizedBox(height: 14),
                      if (title != null)
                        Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700)),
                      if (text != null) ...[
                        const SizedBox(height: 10),
                        Text(text, textAlign: TextAlign.center, style: TextStyle(color: look.muted, fontSize: 15, height: 1.45)),
                      ],
                      if (content != null) ...[const SizedBox(height: 16), content],
                      if (body != null) ...[const SizedBox(height: 16), body(ctx)],
                      const SizedBox(height: 20),
                      if (buttons.length == 2)
                        Row(children: [Expanded(child: buttons[0]), const SizedBox(width: 10), Expanded(child: buttons[1])])
                      else
                        for (final b in buttons) Padding(padding: const EdgeInsets.only(top: 8), child: b),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      if (!blur) return dialog;
      return Stack(
        children: [
          Positioned.fill(
            child: BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: 7, sigmaY: 7), child: const SizedBox.expand()),
          ),
          dialog,
        ],
      );
    },
    transitionBuilder: (ctx, a, _, child) {
      final c = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
      return FadeTransition(opacity: c, child: ScaleTransition(scale: Tween(begin: 0.92, end: 1.0).animate(c), child: child));
    },
  );
}

/// Напоминание «пора сделать копию»: копию можно сделать прямо отсюда, не заходя в настройки.
Future<void> backupReminder(BuildContext context) async {
  final last = app.lastManualBackup;
  final days = last == null ? null : DateTime.now().difference(last).inDays;
  final r = await showAppDialog<bool>(
    context,
    icon: Icons.save_alt_rounded,
    title: 'Пора сделать копию',
    text: days == null ? 'Своей копии ещё не было.' : 'Последняя своя копия — $days ${plural(days, 'день', 'дня', 'дней')} назад.',
    blur: true,
    actions: const [DlgAction('Позже', false), DlgAction('Сделать копию', true, kind: DlgKind.primary)],
  );
  if (!context.mounted) return;
  if (r == true) {
    await runBackupToPhone(context);
  } else {
    app.snoozeBackupRemind();
  }
}

/// Делает копию в память телефона и показывает, куда она легла.
Future<void> runBackupToPhone(BuildContext context) async {
  snack(context, 'Сохраняю копию…');
  try {
    final path = await app.backupToPhone();
    if (context.mounted) snack(context, 'Копия сохранена: ${app.backupFolderLabel}/${path.split('/').last}');
  } catch (e) {
    if (context.mounted) snack(context, 'Не удалось сохранить копию: $e');
  }
}

/// Пункт нижнего окна выбора.
class ChoiceItem<T> {
  final T value;
  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool danger;
  const ChoiceItem(this.value, this.title, {this.subtitle, this.icon, this.danger = false});
}

/// Нижнее окно со списком вариантов (вместо системных меню и списков).
Future<T?> showChoiceSheet<T>(BuildContext context, String title, List<ChoiceItem<T>> items, {T? selected}) {
  return showSheet<T>(context, (ctx) {
    final look = Look.of(ctx);
    return SheetFrame(
      title: title,
      child: Column(
        children: [
          for (final it in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: it.value == selected ? look.accent.withAlpha(30) : look.card2,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => Navigator.pop(ctx, it.value),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(
                      children: [
                        if (it.icon != null) ...[
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              color: (it.danger ? MC.over : look.accentFg).withAlpha(36),
                            ),
                            child: Icon(it.icon, color: it.danger ? MC.over : look.accentFg),
                          ),
                          const SizedBox(width: 14),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(it.title,
                                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: it.danger ? MC.over : look.text)),
                              if (it.subtitle != null)
                                Text(it.subtitle!, style: TextStyle(color: look.muted, fontSize: 13)),
                            ],
                          ),
                        ),
                        if (it.value == selected) Icon(Icons.check_circle, color: look.accentFg),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  });
}

/// Разбивает текст на предложения — каждое с новой строки.
List<String> sentences(String t) =>
    t.split(RegExp(r'(?<=[.?!…])\s+')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

Future<bool> confirm(BuildContext c, String text, {String ok = 'Удалить', String? title, IconData? icon}) async {
  final danger = ok == 'Удалить';
  final parts = sentences(text);
  // Первое предложение — заголовок, остальные — по строке ниже.
  final head = title ?? (parts.isEmpty ? text : parts.first);
  final rest = title != null ? parts : parts.skip(1).toList();
  final r = await showAppDialog<bool>(
    c,
    icon: icon ?? (danger ? Icons.delete_outline : Icons.help_outline),
    danger: danger,
    title: head,
    text: rest.isEmpty ? null : rest.join('\n'),
    actions: [
      const DlgAction('Отмена', false),
      DlgAction(ok, true, kind: danger ? DlgKind.danger : DlgKind.primary),
    ],
  );
  return r ?? false;
}

Future<String?> askText(BuildContext c, String title,
    {String initial = '', String? suffix, bool number = false, String? hint, int? maxLength}) async {
  final ctrl = TextEditingController(text: initial);
  // старое значение выделено: новое можно набирать сразу
  ctrl.selection = TextSelection(baseOffset: 0, extentOffset: initial.length);
  final ok = await showAppDialog<bool>(
    c,
    title: title,
    content: TextField(
      controller: ctrl,
      autofocus: true,
      inputFormatters: [if (maxLength != null) LengthLimitingTextInputFormatter(maxLength)],
      keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
      decoration: deco(c, '', suffix: suffix, hint: hint),
    ),
    actions: const [DlgAction('Отмена', false), DlgAction('Сохранить', true, kind: DlgKind.primary)],
  );
  return ok == true ? ctrl.text.trim() : null;
}

/// Цвет текста ошибки: на светлой теме обычный оранжевый читается плохо.
Color errorColor(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? MC.over : const Color(0xFFB4471F);

void snack(BuildContext c, String text) {
  // под нижним окном обычное сообщение не видно — показываем сверху, над всем
  if (ModalRoute.of(c) is PopupRoute) return _topMessage(c, text);
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(text)));
}

OverlayEntry? _top;
Timer? _topTimer;

void _hideTop() {
  _topTimer?.cancel();
  _top?.remove();
  _top = null;
}

void _topMessage(BuildContext c, String text) {
  _hideTop();
  final entry = OverlayEntry(builder: (ctx) {
    final look = Look.of(ctx);
    return Positioned(
      left: 16,
      right: 16,
      top: MediaQuery.paddingOf(ctx).top + 8,
      child: IgnorePointer(
        child: Material(
          color: look.card2,
          elevation: 8,
          borderRadius: BorderRadius.circular(16),
          child: Padding(padding: const EdgeInsets.all(16), child: Text(text, style: TextStyle(color: look.text))),
        ),
      ),
    );
  });
  Overlay.of(c, rootOverlay: true).insert(entry);
  _top = entry;
  _topTimer = Timer(const Duration(seconds: 4), _hideTop);
}

// ---------------------------------------------------------------------------
// Базовые виджеты
// ---------------------------------------------------------------------------

class Panel extends StatefulWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final String? flashId; // запись только что добавлена — коротко подсветить
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.color, this.flashId});
  @override
  State<Panel> createState() => _PanelState();
}

class _PanelState extends State<Panel> {
  bool down = false;

  void _set(bool v) {
    if (widget.onTap != null && down != v) setState(() => down = v);
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    Widget p = Material(
      color: widget.color ?? look.card,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        onHighlightChanged: _set,
        child: Padding(padding: widget.padding, child: widget.child),
      ),
    );
    if (widget.flashId != null) p = FlashOnce(id: widget.flashId!, radius: 20, child: p);
    if (widget.onTap == null) return p;
    // лёгкое «вдавливание» под пальцем
    return AnimatedScale(
      scale: down ? 0.97 : 1,
      duration: motion(context, 120),
      curve: Curves.easeOutCubic,
      child: p,
    );
  }
}

/// Подсветка только что добавленной записи: вспыхивает цветом акцента и гаснет.
class FlashOnce extends StatefulWidget {
  final String id;
  final double radius;
  final Widget child;
  const FlashOnce({super.key, required this.id, required this.child, this.radius = 0});
  @override
  State<FlashOnce> createState() => _FlashOnceState();
}

class _FlashOnceState extends State<FlashOnce> with SingleTickerProviderStateMixin {
  late final AnimationController ac = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void initState() {
    super.initState();
    if (app.takeFlash(widget.id)) {
      // ждём, пока закроется окно добавления, чтобы вспышку было видно
      Future<void>.delayed(const Duration(milliseconds: 320), () {
        if (mounted) ac.forward(from: 0);
      });
    }
  }

  @override
  void dispose() {
    ac.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: ac,
              builder: (_, __) {
                final t = ac.value;
                if (t == 0 || t == 1) return const SizedBox();
                final a = (t < 0.15 ? t / 0.15 : 1 - (t - 0.15) / 0.85) * 0.35;
                return DecoratedBox(
                  decoration: BoxDecoration(
                    color: look.accent.withAlpha((a * 255).round()),
                    borderRadius: BorderRadius.circular(widget.radius),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// Содержимое дня: листается свайпом за пальцем и мягко проявляется, когда день выбран на полоске.
///
/// [builder] строит прокрутку вокруг содержимого: свайп ловится по всей её площади,
/// а двигается только `days`. [page] строит один день; `current == false` — соседний,
/// который виден только во время свайпа (в нём не должно быть GlobalKey).
class DaySwipe extends StatefulWidget {
  final DateTime date;
  final ValueChanged<DateTime> onChanged;
  final Widget Function(DateTime date, bool current) page;
  final Widget Function(Widget days) builder;
  const DaySwipe({super.key, required this.date, required this.onChanged, required this.page, required this.builder});
  @override
  State<DaySwipe> createState() => _DaySwipeState();
}

class _DaySwipeState extends State<DaySwipe> with TickerProviderStateMixin {
  late final AnimationController fadeC = AnimationController(vsync: this, duration: const Duration(milliseconds: 200), value: 1);
  // сдвиг текущего дня в пикселях
  late final AnimationController dx = AnimationController.unbounded(vsync: this);
  double _width = 1, _drag = 0;
  int _side = 0; // где виден соседний день: -1 слева, 1 справа, 0 не виден
  DateTime? _other;
  DateTime? _swipedTo; // этот день выбран свайпом: проявлять не нужно
  // ключи мест «слева, по центру, справа»: соседний день становится текущим без пересоздания
  List<int> _ids = [0, 1, 2];
  int _lastId = 2;

  DateTime _plus(int days) => DateTime(widget.date.year, widget.date.month, widget.date.day + days);

  @override
  void didUpdateWidget(DaySwipe old) {
    super.didUpdateWidget(old);
    if (old.date == widget.date) return;
    if (widget.date != _swipedTo) {
      _reset();
      if (!reduceMotion(context)) fadeC.forward(from: 0.15);
    }
    _swipedTo = null;
  }

  @override
  void dispose() {
    fadeC.dispose();
    dx.dispose();
    super.dispose();
  }

  void _reset() {
    dx.stop();
    dx.value = 0;
    _side = 0;
    _other = null;
  }

  void _start(DragStartDetails d) {
    _drag = 0;
    setState(_reset);
  }

  void _update(DragUpdateDetails d) {
    _drag = (_drag + d.delta.dx).clamp(-_width, _width).toDouble();
    if (reduceMotion(context)) return;
    final side = _drag < 0 ? 1 : (_drag > 0 ? -1 : 0);
    if (side != _side) {
      setState(() {
        _side = side;
        _other = side == 0 ? null : _plus(side);
      });
    }
    dx.value = _drag;
  }

  void _end(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    final far = _drag.abs() > _width / 3 && v * _drag >= 0;
    final fast = v.abs() > 250 && v * _drag > 0;
    if (!far && !fast) return _back();
    final step = _drag < 0 ? 1 : -1;
    final next = _plus(step);
    HapticFeedback.selectionClick();
    _swipedTo = next;
    if (!reduceMotion(context)) {
      setState(() {
        _ids = step > 0 ? [_ids[1], _ids[2], ++_lastId] : [++_lastId, _ids[0], _ids[1]];
        _other = widget.date; // прежний день уезжает за край
        _side = -step;
      });
      dx.value = _drag + step * _width;
      _settle();
    }
    _drag = 0;
    widget.onChanged(next);
  }

  void _back() {
    _drag = 0;
    _settle();
  }

  void _settle() => dx.animateTo(0, duration: motion(context, 220), curve: Curves.easeOutCubic).then((_) {
        if (mounted) setState(() => _side = 0);
      });

  Widget _slot(int side, DateTime date) {
    final current = side == 0;
    return KeyedSubtree(
      key: ValueKey(_ids[side + 1]),
      child: IgnorePointer(
        ignoring: !current,
        child: ExcludeSemantics(
          excluding: !current,
          child: AnimatedBuilder(
            animation: dx,
            builder: (_, child) => Transform.translate(offset: Offset(dx.value + side * _width, 0), child: child),
            child: widget.page(date, current),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final days = FadeTransition(
      opacity: CurvedAnimation(parent: fadeC, curve: Curves.easeOut),
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.passthrough,
        children: [
          _slot(0, widget.date),
          if (_side != 0 && _other != null) _slot(_side, _other!),
        ],
      ),
    );
    return LayoutBuilder(builder: (context, box) {
      _width = box.maxWidth;
      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: _start,
        onHorizontalDragUpdate: _update,
        onHorizontalDragEnd: _end,
        onHorizontalDragCancel: _back,
        child: widget.builder(days),
      );
    });
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          ],
        ),
      );
}

class AccentButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  const AccentButton({super.key, required this.label, required this.onPressed, this.icon});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: look.accent,
          foregroundColor: look.onAccent,
          disabledBackgroundColor: look.card2,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
            Text(label),
          ],
        ),
      ),
    );
  }
}

/// Круглая кнопка «+» как в макетах.
class AddFab extends StatelessWidget {
  final VoidCallback onPressed;
  const AddFab({super.key, required this.onPressed});
  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: look.accent.withAlpha(look.dark ? 110 : 90), blurRadius: 18, spreadRadius: 1)],
      ),
      child: FloatingActionButton(
        heroTag: null, // кнопка «+» есть на нескольких страницах сразу — без анимации-«героя»
        onPressed: onPressed,
        elevation: 0,
        backgroundColor: look.accent,
        foregroundColor: look.onAccent,
        shape: const CircleBorder(),
        child: const Icon(Icons.add, size: 30),
      ),
    );
  }
}

/// Переключатель из нескольких вариантов.
class Segmented extends StatelessWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;
  final Set<int> off; // недоступные варианты: серые, нажатие не выбирает
  const Segmented({super.key, required this.labels, required this.selected, required this.onChanged, this.off = const {}});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: look.card2, borderRadius: BorderRadius.circular(18)),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: off.contains(i) ? null : () => onChanged(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  decoration: BoxDecoration(
                    color: i == selected ? look.accent : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    labels[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: i == selected ? FontWeight.w700 : FontWeight.w500,
                      color: i == selected ? look.onAccent : look.muted.withAlpha(off.contains(i) ? 90 : 255),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Маленькие «таблетки» выбора периода.
class PeriodChips extends StatelessWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;
  const PeriodChips({super.key, required this.labels, required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Row(
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          Expanded(
            child: GestureDetector(
              onTap: () => onChanged(i),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: i == selected ? Colors.transparent : look.card2,
                  border: Border.all(color: i == selected ? look.accentFg : Colors.transparent, width: 1.5),
                  borderRadius: BorderRadius.circular(20),
                ),
                alignment: Alignment.center,
                child: FittedBox(
                  child: Text(
                    labels[i],
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: i == selected ? FontWeight.w700 : FontWeight.w500,
                      color: i == selected ? look.accentFg : look.muted,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (i < labels.length - 1) const SizedBox(width: 6),
        ],
      ],
    );
  }
}

/// Плашка с отклонением от цели («+138 ккал перебор»).
class DiffChip extends StatelessWidget {
  final String text;
  final bool ok;
  const DiffChip(this.text, {super.key, required this.ok});
  @override
  Widget build(BuildContext context) {
    final c = ok ? MC.good : MC.warn;
    final look = Look.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: c.withAlpha(look.dark ? 46 : 70), borderRadius: BorderRadius.circular(10)),
      child: Text(text,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
              fontSize: 13, fontWeight: FontWeight.w600, color: look.dark ? c : HSLColor.fromColor(c).withLightness(0.28).toColor())),
    );
  }
}

// ---------------------------------------------------------------------------
// Кольцо прогресса
// ---------------------------------------------------------------------------

class Ring extends StatelessWidget {
  final double value; // 0..1
  final Color color;
  final double size, stroke;
  final bool glow;
  final Widget? child;

  /// Непрозрачная подложка под дорожкой (цвет карточки): геккон прячется под кольцом.
  final Color? backing;
  const Ring(
      {super.key, required this.value, required this.color, this.size = 64, this.stroke = 7, this.glow = false, this.child, this.backing});

  @override
  Widget build(BuildContext context) {
    final v = value.isNaN ? 0.0 : value.clamp(0.0, 1.0).toDouble();
    // кольцо плавно дозаполняется от прошлого значения (при первом показе — сразу готовое)
    return TweenAnimationBuilder<double>(
      tween: Tween(end: v),
      duration: motion(context, 600),
      curve: Curves.easeOutCubic,
      builder: (_, a, ch) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _RingPainter(a, color, stroke, glow, backing), child: ch),
      ),
      child: Center(child: child),
    );
  }
}

/// Число, которое «досчитывается» до нового значения.
class CountUp extends StatelessWidget {
  final double value;
  final String Function(double v) format;
  final Widget Function(String text) builder;
  const CountUp({super.key, required this.value, required this.format, required this.builder});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: value),
        duration: motion(context, 600),
        curve: Curves.easeOutCubic,
        builder: (_, v, __) => builder(format(v)),
      );
}

class _RingPainter extends CustomPainter {
  final double v, stroke;
  final Color color;
  final bool glow;
  final Color? backing;
  _RingPainter(this.v, this.color, this.stroke, this.glow, [this.backing]);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(stroke / 2, stroke / 2, size.width - stroke, size.height - stroke);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = color.withAlpha(48);
    if (backing != null) {
      canvas.drawArc(rect, 0, math.pi * 2, false, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke + 1
        ..color = backing!);
    }
    canvas.drawArc(rect, 0, math.pi * 2, false, track);
    if (v <= 0) return;
    final sweep = math.pi * 2 * v;
    if (glow) {
      final g = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color.withAlpha(120)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
      canvas.drawArc(rect, -math.pi / 2, sweep, false, g);
    }
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(rect, -math.pi / 2, sweep, false, p);
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.v != v || o.color != color || o.stroke != stroke || o.glow != glow || o.backing != backing;
}

// ---------------------------------------------------------------------------
// Полоска дней сверху с раскрывающимся календарём
// ---------------------------------------------------------------------------

class DayStrip extends StatefulWidget {
  /// true для дат, у которых есть записи (под числом ставится точка).
  final bool Function(String date) marked;

  /// Доля цели за день (null — данных нет). Если задана, в календаре у дней кольца.
  final double? Function(String date)? progress;

  /// true для прошлых дней, которые не закрыты (под датой красная чёрточка).
  final bool Function(String date)? unclosed;

  /// Значки тренировок в календаре. Если заданы, кольцо [progress] — это шаги: без «перебора».
  final ({bool workout, bool cardio}) Function(String date)? badges;

  /// Мелкая подпись под числом в календаре (вес за день).
  final String? Function(String date)? caption;
  const DayStrip({super.key, required this.marked, this.progress, this.unclosed, this.badges, this.caption});
  @override
  State<DayStrip> createState() => _DayStripState();
}

class _DayStripState extends State<DayStrip> with TickerProviderStateMixin {
  // раскрытие календаря
  late final AnimationController openC = AnimationController(vsync: this, duration: const Duration(milliseconds: 280));
  // полоса дней: при смене дня числа плавно переезжают, плашка остаётся по центру
  late final AnimationController slideC = AnimationController(vsync: this, duration: const Duration(milliseconds: 240), value: 1);
  // кольца в календаре дорисовываются при открытии и смене месяца
  late final AnimationController drawC = AnimationController(vsync: this, duration: const Duration(milliseconds: 450), value: 1);
  DateTime? _shown; // день, который сейчас по центру
  int _shift = 0; // на сколько дней сдвинулись
  late DateTime month = DateTime(app.selectedDate.year, app.selectedDate.month);

  bool get open => openC.status == AnimationStatus.forward || openC.status == AnimationStatus.completed;

  @override
  void dispose() {
    openC.dispose();
    slideC.dispose();
    drawC.dispose();
    super.dispose();
  }

  void _toggle([bool? v]) {
    final want = v ?? !open;
    if (want == open) return;
    if (want) {
      month = DateTime(app.selectedDate.year, app.selectedDate.month);
      openC.duration = motion(context, 280);
      openC.forward();
      _draw();
    } else {
      openC.duration = motion(context, 220);
      openC.reverse();
    }
    setState(() {});
  }

  void _draw() {
    if (reduceMotion(context)) {
      drawC.value = 1;
    } else {
      drawC.forward(from: 0);
    }
  }

  void _month(int d) {
    setState(() => month = DateTime(month.year, month.month + d));
    _draw();
  }

  /// Прошлый день с едой, который не закрыт.
  bool _unclosed(DateTime d) => widget.unclosed != null && d.isBefore(dayOnly(DateTime.now())) && widget.unclosed!(dkey(d));

  static Widget _dash() => Container(
        width: 16,
        height: 3,
        decoration: BoxDecoration(color: const Color(0xFFFF5A52), borderRadius: BorderRadius.circular(2)),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: app, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final look = Look.of(context);
    final sel = app.selectedDate;
    if (_shown != null && _shown != sel) {
      if (sel.year != month.year || sel.month != month.month) {
        month = DateTime(sel.year, sel.month);
        if (open) _draw();
      }
      final diff = sel.difference(_shown!).inDays;
      if (diff.abs() <= 10 && !reduceMotion(context)) {
        _shift = diff;
        slideC.forward(from: 0);
      }
    }
    _shown = sel;
    return Column(
      children: [
        GestureDetector(
          onHorizontalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v < -250) app.selectDate(DateTime(sel.year, sel.month, sel.day + 7));
            if (v > 250) app.selectDate(DateTime(sel.year, sel.month, sel.day - 7));
          },
          child: LayoutBuilder(builder: (context, box) {
            final cw = box.maxWidth / 7;
            const extra = 10; // дни за краями — видны во время сдвига
            final days = [for (var i = -3 - extra; i <= 3 + extra; i++) DateTime(sel.year, sel.month, sel.day + i)];
            return SizedBox(
              height: 84,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  // плашка выбранного дня — всегда по центру
                  Positioned(
                    left: cw * 3 + 1,
                    width: cw - 2,
                    top: 2,
                    bottom: 2,
                    child: Container(
                      decoration: BoxDecoration(
                        color: look.accent,
                        borderRadius: BorderRadius.circular(26),
                        boxShadow: [BoxShadow(color: look.accent.withAlpha(look.dark ? 110 : 80), blurRadius: 16)],
                      ),
                    ),
                  ),
                  // каждый день — отдельно в своей позиции: так нажатия попадают точно в число
                  AnimatedBuilder(
                    animation: slideC,
                    builder: (_, __) {
                      final t = Curves.easeOutCubic.transform(slideC.value);
                      final dx = _shift * cw * (1 - t);
                      return Stack(
                        clipBehavior: Clip.hardEdge,
                        children: [
                          for (var j = 0; j < days.length; j++)
                            if (((j - extra) * cw + dx) > -cw && ((j - extra) * cw + dx) < box.maxWidth)
                              Positioned(
                                left: (j - extra) * cw + dx,
                                width: cw,
                                top: 0,
                                bottom: 0,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => app.selectDate(days[j]),
                                  child: Center(child: _dayCell(days[j], days[j] == sel, look)),
                                ),
                              ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            );
          }),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggle,
          onVerticalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v > 150) _toggle(true);
            if (v < -150) _toggle(false);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(color: look.muted.withAlpha(140), borderRadius: BorderRadius.circular(2)),
            ),
          ),
        ),
        AnimatedBuilder(
          animation: openC,
          builder: (_, child) => openC.value == 0
              ? const SizedBox(width: double.infinity)
              : ClipRect(
                  child: Align(
                    alignment: Alignment.topCenter,
                    heightFactor: Curves.easeOutCubic.transform(openC.value),
                    child: Opacity(opacity: openC.value.clamp(0.0, 1.0), child: child),
                  ),
                ),
          child: Padding(padding: const EdgeInsets.only(bottom: 8), child: _calendar(look, sel)),
        ),
      ],
    );
  }

  // ---------- календарь месяца с кольцами ----------

  Widget _calendar(Look look, DateTime sel) {
    final today = dayOnly(DateTime.now());
    final first = DateTime(month.year, month.month);
    final lead = first.weekday - 1; // пн = 0
    final count = DateTime(month.year, month.month + 1, 0).day;
    final cells = <DateTime?>[for (var i = 0; i < lead; i++) null, for (var d = 1; d <= count; d++) DateTime(month.year, month.month, d)];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    final rings = widget.progress != null;
    final isCurMonth = month.year == today.year && month.month == today.month;
    Widget circle(IconData icon, VoidCallback onTap) => Material(
          color: look.card2,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 36, height: 36, child: Icon(icon, size: 20)),
          ),
        );
    return Panel(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: GestureDetector(
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (v < -250) _month(1);
          if (v > 250) _month(-1);
        },
        child: Column(
          children: [
            Row(
              children: [
                // на узком экране месяц с годом уменьшаются, чтобы стрелки помещались
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(children: [
                      Text(cap(DateFormat('LLLL', 'ru').format(month)), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 6),
                      Text('${month.year}', style: TextStyle(fontSize: 19, color: look.muted)),
                      const SizedBox(width: 8),
                    ]),
                  ),
                ),
                if (!isCurMonth || dayOnly(sel) != today)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Material(
                      color: look.accent.withAlpha(look.dark ? 46 : 36),
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () {
                          app.selectDate(today);
                          if (!isCurMonth) {
                            setState(() => month = DateTime(today.year, today.month));
                            _draw();
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                          child: Text('Сегодня', style: TextStyle(color: look.accentFg, fontSize: 13, fontWeight: FontWeight.w600)),
                        ),
                      ),
                    ),
                  ),
                circle(Icons.chevron_left, () => _month(-1)),
                const SizedBox(width: 6),
                circle(Icons.chevron_right, () => _month(1)),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Text(['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'][i],
                        textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: look.muted)),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            AnimatedBuilder(
              animation: drawC,
              builder: (_, __) => Column(
                children: [
                  for (var r = 0; r < cells.length ~/ 7; r++)
                    Row(
                      children: [
                        for (var c = 0; c < 7; c++)
                          Expanded(child: _calCell(look, cells[r * 7 + c], sel, today, rings, r * 7 + c)),
                      ],
                    ),
                ],
              ),
            ),
            if (rings)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: widget.badges == null
                      ? [
                          _legend(_ringColor(look), 'в цели', look),
                          const SizedBox(width: 16),
                          _legend(_overColor, 'перебор', look),
                        ]
                      : [
                          _legend(_ringColor(look), 'шаги', look),
                          const SizedBox(width: 16),
                          _iconLegend(Icons.local_fire_department, _ringColor(look), 'силовая', look),
                          const SizedBox(width: 16),
                          _iconLegend(Icons.directions_run, _cardioColor, 'кардио', look),
                        ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _legend(Color c, String t, Look look) => Row(children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Text(t, style: TextStyle(fontSize: 12, color: look.muted)),
      ]);

  static const _overColor = Color(0xFFFF5C5C);
  static const _cardioColor = Color(0xFF5AC8FA);

  Widget _iconLegend(IconData icon, Color c, String t, Look look) => Row(children: [
        Icon(icon, size: 13, color: c),
        const SizedBox(width: 4),
        Text(t, style: TextStyle(fontSize: 12, color: look.muted)),
      ]);

  /// Значок в углу клетки, на кружке цвета карточки, чтобы не сливался с кольцом.
  Widget _badge(IconData icon, double size, Color c, Look look) => Container(
        decoration: BoxDecoration(color: look.card, shape: BoxShape.circle),
        child: Icon(icon, size: size, color: c),
      );
  Color _ringColor(Look look) => look.dark ? look.accent : look.accentFg;

  Widget _calCell(Look look, DateTime? d, DateTime sel, DateTime today, bool rings, int i) {
    if (d == null) return const SizedBox(height: 44);
    final selected = d == dayOnly(sel);
    final isToday = d == today;
    final future = d.isAfter(today);
    final key = dkey(d);
    // сегодня — залитый круг, у будущих дней пусто: ни колец, ни отметок
    final plain = isToday || future;
    double? p;
    if (rings && !plain) p = widget.progress!(key);
    // кольца дорисовываются волной: каждое следующее чуть позже
    final t = Curves.easeOutCubic.transform(((drawC.value * 1.6) - i * 0.015).clamp(0.0, 1.0));
    final over = widget.badges == null && p != null && p > 1.05;
    final badges = plain ? null : widget.badges?.call(key);
    final caption = plain ? null : widget.caption?.call(key);
    final marked = !rings && !plain && widget.badges == null && widget.caption == null && widget.marked(key);
    final unclosed = _unclosed(d);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        app.selectDate(d);
        _toggle(false);
      },
      child: SizedBox(
        height: 44,
        child: CustomPaint(
          painter: _DayRingPainter(
            p == null ? 0 : (p.clamp(0.0, 1.0) * t),
            over ? _overColor : _ringColor(look),
            p != null,
            isToday ? look.accent : null,
            selected && !isToday ? _ringColor(look) : null,
            look.dark ? const Color(0xFF2B3236) : look.text.withAlpha(24),
          ),
          child: Center(
            child: SizedBox(
              width: 40,
              height: 44,
              child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              Text(
                '${d.day}',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: selected || isToday ? FontWeight.w700 : FontWeight.w500,
                  color: isToday
                      ? look.onAccent
                      : (future && !selected ? (look.dark ? const Color(0xFF454D52) : look.muted.withAlpha(110)) : look.text),
                ),
              ),
              // отметка под числом, внутри кольца: число всегда по центру
              if (unclosed)
                Positioned(bottom: 9, child: _dash())
              else if (marked)
                Positioned(
                  bottom: 9,
                  child: Container(width: 4, height: 4, decoration: BoxDecoration(color: look.accent2Fg, shape: BoxShape.circle)),
                ),
              if (caption != null)
                Positioned(
                  bottom: 6,
                  child: Text(caption,
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(fontSize: 8, height: 1.1, fontWeight: FontWeight.w600, color: _ringColor(look))),
                ),
              if (badges != null && badges.workout)
                Positioned(top: 2, right: 0, child: _badge(Icons.local_fire_department, 12, _ringColor(look), look)),
              if (badges != null && badges.cardio)
                Positioned(bottom: 2, right: 0, child: _badge(Icons.directions_run, 11, _cardioColor, look)),
            ],
          ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _dayCell(DateTime d, bool selected, Look look) {
    final isToday = d == dayOnly(DateTime.now());
    final color = selected ? look.onAccent : (isToday ? look.accentFg : look.muted);
    final has = !selected && widget.marked(dkey(d));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedDefaultTextStyle(
            duration: motion(context, 160),
            style: TextStyle(fontSize: selected ? 22 : 20, fontWeight: selected ? FontWeight.w700 : FontWeight.w400, color: color),
            child: Text('${d.day}'),
          ),
          Text(cap(DateFormat('E', 'ru').format(d)), style: TextStyle(fontSize: 13, color: color)),
          const SizedBox(height: 4),
          SizedBox(
            height: 5,
            child: Center(
              child: _unclosed(d)
                  ? _dash()
                  : Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: has ? look.accent2Fg : Colors.transparent),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Кольцо дня в календаре: круг «сегодня», дорожка с дугой прогресса, контур выбранного дня.
class _DayRingPainter extends CustomPainter {
  final double v;
  final Color color;
  final bool track;
  final Color? fill, outline;
  final Color trackColor;
  _DayRingPainter(this.v, this.color, this.track, this.fill, this.outline, this.trackColor);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    if (fill != null) canvas.drawCircle(c, 16, Paint()..color = fill!);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    if (track) {
      final rect = Rect.fromCircle(center: c, radius: 16);
      canvas.drawArc(rect, 0, math.pi * 2, false, p..color = trackColor);
      if (v > 0) canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * v, false, p..color = color);
    }
    // контур выбранного дня снаружи кольца, чтобы не путать его с заполненным кольцом
    if (outline != null) {
      canvas.drawCircle(c, track ? 20 : 16, p
        ..color = outline!
        ..strokeWidth = 1.5);
    }
  }

  @override
  bool shouldRepaint(_DayRingPainter o) =>
      o.v != v || o.color != color || o.track != track || o.fill != fill || o.outline != outline || o.trackColor != trackColor;
}

// ---------------------------------------------------------------------------
// Нижние окна
// ---------------------------------------------------------------------------

Future<T?> showSheet<T>(BuildContext context, WidgetBuilder builder, {bool enableDrag = true}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    enableDrag: enableDrag,
    backgroundColor: Colors.transparent,
    builder: builder,
  );
}

class SheetFrame extends StatelessWidget {
  final String title;
  final Widget child;
  final List<Widget>? actions;
  /// Закреплённый блок над прокруткой (например, поле поиска).
  final Widget? header;
  const SheetFrame({super.key, required this.title, required this.child, this.actions, this.header});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Container(
      decoration: BoxDecoration(
        color: look.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(color: look.muted.withAlpha(120), borderRadius: BorderRadius.circular(2)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 14, 10, 8),
            child: Row(
              children: [
                Expanded(child: Text(title, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600))),
                ...?actions,
                // maybePop: окно может спросить «закрыть без сохранения?»
                IconButton(onPressed: () => Navigator.maybePop(context), icon: const Icon(Icons.close, size: 26)),
              ],
            ),
          ),
          if (header != null) Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 8), child: header),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Фото
// ---------------------------------------------------------------------------

/// Клош на подносе — картинка для блюда без фото и «неизвестного приёма пищи».
class ClocheIcon extends StatelessWidget {
  final double size;
  final Color color;
  const ClocheIcon({super.key, required this.size, required this.color});
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _ClochePainter(color));
}

class _ClochePainter extends CustomPainter {
  final Color color;
  _ClochePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24; // исходный рисунок 24×24
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.75 * k
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(Offset(12 * k, 6.5 * k), 1.5 * k, p); // ручка
    canvas.drawArc(Rect.fromCircle(center: Offset(12 * k, 16 * k), radius: 8 * k), math.pi, math.pi, false, p); // купол
    canvas.drawLine(Offset(2.5 * k, 16 * k), Offset(21.5 * k, 16 * k), p); // поднос
    canvas.drawLine(Offset(4.5 * k, 18.5 * k), Offset(19.5 * k, 18.5 * k), p); // основание
  }

  @override
  bool shouldRepaint(_ClochePainter o) => o.color != color;
}

/// Долгое нажатие на миниатюру: фото вырастает из своего места в центр экрана,
/// фон затемняется; отпустил палец — возвращается обратно.
class PeekPhoto extends StatefulWidget {
  final String? path;
  final Widget child;

  /// Название и строка «время · ккал» над увеличенным фото (необязательно).
  final String? title, subtitle;
  const PeekPhoto({super.key, required this.path, required this.child, this.title, this.subtitle});
  @override
  State<PeekPhoto> createState() => _PeekPhotoState();
}

class _PeekPhotoState extends State<PeekPhoto> with TickerProviderStateMixin {
  late final AnimationController ac = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    reverseDuration: const Duration(milliseconds: 180),
  );
  late final Animation<double> curve = CurvedAnimation(parent: ac, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
  // появление текста по словам: своя шкала времени, длина зависит от числа слов
  late final AnimationController textC = AnimationController(vsync: this);
  OverlayEntry? entry;
  bool sticky = false; // открыто тапом: закрывается следующим тапом
  bool closing = false;

  static const _wordDelay = 100, _wordStep = 70, _wordDur = 280;

  /// Видимая часть названия: не больше 2 строк, лишнее — многоточием (режем по словам, как обычный текст).
  static String _fitTitle(String title, TextStyle st, double width, ui.TextDirection dir, TextScaler scaler) {
    int lines(String s) {
      final tp = TextPainter(text: TextSpan(text: s, style: st), textDirection: dir, textScaler: scaler)..layout(maxWidth: width);
      final n = tp.computeLineMetrics().length;
      tp.dispose();
      return n;
    }

    if (lines(title) <= 2) return title;
    var lo = 0, hi = title.length; // наибольшая длина, при которой «начало…» влезает в 2 строки
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      if (lines('${title.substring(0, mid).trimRight()}…') <= 2) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return '${title.substring(0, lo).trimRight()}…';
  }

  /// Доля появления элемента номер k (0 — первое слово) в момент ms.
  static double _wordT(double ms, int k) =>
      Curves.easeOutCubic.transform(((ms - _wordDelay - k * _wordStep) / _wordDur).clamp(0.0, 1.0));

  Widget _appear(double v, Widget child) => Opacity(
        opacity: v,
        child: Transform.translate(offset: Offset(0, 4 * (1 - v)), child: child),
      );

  bool get _hasPhoto {
    final rel = widget.path;
    return rel != null && File(app.photoFile(rel)).existsSync();
  }

  void _open({bool byTap = false}) {
    if (!_hasPhoto || entry != null) return;
    final f = File(app.photoFile(widget.path!));
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final from = box.localToGlobal(Offset.zero) & box.size;
    sticky = byTap;
    closing = false;
    HapticFeedback.mediumImpact();
    final still = reduceMotion(context);
    final mq0 = MediaQuery.of(context);
    final dir = Directionality.of(context);
    // слова названия (с учётом лимита в 2 строки) и общая длина появления текста
    final fullTitle = widget.title?.trim() ?? '';
    final words = fullTitle.isEmpty
        ? const <String>[]
        : _fitTitle(
            fullTitle,
            const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, height: 1.25),
            math.min(mq0.size.width - 40, mq0.size.height * 0.62),
            dir,
            mq0.textScaler,
          ).split(RegExp(r'\s+'));
    final totalMs = _wordDelay + words.length * _wordStep + _wordDur;
    textC.duration = Duration(milliseconds: totalMs);
    entry = OverlayEntry(
      builder: (ctx) {
        final mq = MediaQuery.of(ctx);
        final size = mq.size;
        var side = math.min(size.width - 40, size.height * 0.62);
        final title = widget.title?.trim() ?? '';
        final sub = widget.subtitle?.trim() ?? '';
        const titleStyle = TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: Colors.white, height: 1.25);
        const subStyle = TextStyle(fontSize: 13, color: Color(0xFFB8C0C4));
        // высота текста над фото: блок «текст + фото» центрируется целиком
        double textH = 0;
        if (title.isNotEmpty || sub.isNotEmpty) {
          double measure(String s, TextStyle st, int lines) {
            if (s.isEmpty) return 0;
            final tp = TextPainter(
              text: TextSpan(text: s, style: st),
              maxLines: lines,
              ellipsis: '…',
              textDirection: Directionality.of(ctx),
              textScaler: mq.textScaler,
            )..layout(maxWidth: side);
            final h = tp.height;
            tp.dispose();
            return h;
          }

          textH = measure(title, titleStyle, 2) + (sub.isEmpty ? 0 : 3 + measure(sub, subStyle, 1)) + 10;
          final avail = size.height - mq.padding.vertical - 40;
          if (textH + side > avail) side = math.max(120.0, avail - textH);
        }
        final top = (size.height - textH - side) / 2;
        final to = Rect.fromLTWH((size.width - side) / 2, top + textH, side, side);
        // слова под итоговую ширину фото: переносятся как обычный текст, не больше 2 строк
        final shown = title.isEmpty ? const <String>[] : _fitTitle(title, titleStyle, side, dir, mq.textScaler).split(RegExp(r'\s+'));
        final view = AnimatedBuilder(
          animation: Listenable.merge([curve, textC]),
          builder: (_, __) {
            final t = curve.value;
            // время с начала появления текста; закончилось — всё видно полностью
            final ms = textC.isCompleted ? double.infinity : textC.value * totalMs;
            // при закрытии весь текст гаснет вместе с фото
            final fade = closing ? t.clamp(0.0, 1.0) : 1.0;
            return Stack(
              children: [
                Positioned.fill(child: ColoredBox(color: Colors.black.withAlpha((150 * t).round()))),
                if (textH > 0)
                  Positioned(
                    left: to.left,
                    top: top,
                    width: side,
                    child: Opacity(
                      opacity: fade,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (shown.isNotEmpty)
                            Text.rich(
                              TextSpan(children: [
                                for (var k = 0; k < shown.length; k++) ...[
                                  if (k > 0) const TextSpan(text: ' '),
                                  WidgetSpan(
                                    alignment: PlaceholderAlignment.baseline,
                                    baseline: TextBaseline.alphabetic,
                                    child: _appear(_wordT(ms, k), Text(shown[k], style: titleStyle)),
                                  ),
                                ],
                              ]),
                              style: titleStyle,
                              maxLines: 2,
                            ),
                          if (sub.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: _appear(
                                _wordT(ms, shown.length),
                                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: subStyle),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                Positioned.fromRect(
                  rect: Rect.lerp(from, to, t)!,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12 + 8 * t),
                    child: Image.file(f, fit: BoxFit.cover, gaplessPlayback: true),
                  ),
                ),
              ],
            );
          },
        );
        // открыто тапом — закрываем тапом в любом месте; долгим нажатием — по отпусканию пальца
        // в Overlay нет стиля текста: без Material текст рисуется с жёлтым подчёркиванием
        return Material(
          type: MaterialType.transparency,
          child: sticky ? GestureDetector(behavior: HitTestBehavior.opaque, onTap: _close, child: view) : IgnorePointer(child: view),
        );
      },
    );
    Overlay.of(context, rootOverlay: true).insert(entry!);
    ac.forward(from: 0);
    if (still) {
      textC.value = 1; // анимации выключены — текст просто появляется
    } else {
      textC.forward(from: 0);
    }
  }

  Future<void> _close() async {
    if (entry == null) return;
    closing = true;
    await ac.reverse();
    entry?.remove();
    entry = null;
    sticky = false;
  }

  @override
  void dispose() {
    entry?.remove();
    ac.dispose();
    textC.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasPhoto) return widget.child; // без фото — обычная карточка
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        // тап по фото — только посмотреть фото, карточка блюда не открывается
        TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
          () => TapGestureRecognizer(),
          (r) => r.onTap = () => _open(byTap: true),
        ),
        // долгое нажатие короче обычного: 0,15 с вместо 0,5 с
        LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
          () => LongPressGestureRecognizer(duration: const Duration(milliseconds: 150)),
          (r) {
            r.onLongPressStart = (_) {
              _open();
            };
            r.onLongPressEnd = (_) {
              if (!sticky) _close();
            };
            r.onLongPressCancel = () {
              if (!sticky) _close();
            };
          },
        ),
      },
      child: widget.child,
    );
  }
}

class PhotoThumb extends StatelessWidget {
  final String? path;
  final double size;
  final IconData? fallback; // null — клош
  const PhotoThumb({super.key, this.path, this.size = 56, this.fallback});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    if (path != null) {
      final f = File(app.photoFile(path!));
      if (f.existsSync()) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Image.file(f, width: size, height: size, fit: BoxFit.cover, cacheWidth: 240),
        );
      }
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: look.card2, borderRadius: BorderRadius.circular(14)),
      alignment: Alignment.center,
      child: fallback == null
          ? ClocheIcon(size: size * 0.56, color: look.muted)
          : Icon(fallback, color: look.muted, size: size * 0.46),
    );
  }
}

/// Маленькая «плитка» в ряду (как Возраст / Рост / Пол).
/// Одна строка текста, которая уменьшается, а не переносится.
Widget oneLine(String text, TextStyle style, {Alignment align = Alignment.center}) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: align,
      child: Text(text, maxLines: 1, softWrap: false, style: style),
    );

/// Все плитки одной высоты, чтобы ряды стояли ровно.
const double tileHeight = 134;

class StatTile extends StatelessWidget {
  final IconData icon;
  final String label, value;
  final String? sub;
  final VoidCallback? onTap;
  const StatTile({super.key, required this.icon, required this.label, required this.value, this.sub, this.onTap});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return SizedBox(
      height: tileHeight,
      child: Panel(
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: look.muted, size: 26),
            const SizedBox(height: 6),
            oneLine(label, TextStyle(color: look.muted, fontSize: 14)),
            const SizedBox(height: 2),
            oneLine(value, const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            if (sub != null) oneLine(sub!, TextStyle(color: look.muted, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Прочее
// ---------------------------------------------------------------------------

class AccentSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  const AccentSwitch({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Switch(
      value: value,
      onChanged: onChanged,
      thumbColor: WidgetStateProperty.resolveWith<Color?>(
          (s) => s.contains(WidgetState.selected) ? look.onAccent : look.muted),
      trackColor: WidgetStateProperty.resolveWith<Color?>(
          (s) => s.contains(WidgetState.selected) ? look.accent : look.card2),
      trackOutlineColor: WidgetStateProperty.resolveWith<Color?>((s) => Colors.transparent),
    );
  }
}

/// Небольшая плитка «подпись + значение».
class MiniStat extends StatelessWidget {
  final String label, value;
  final IconData? icon;
  const MiniStat({super.key, required this.label, required this.value, this.icon});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return SizedBox(
      height: 92,
      child: Panel(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Expanded(child: oneLine(label, TextStyle(color: look.muted, fontSize: 13), align: Alignment.centerLeft)),
              if (icon != null) Icon(icon, size: 16, color: look.muted),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
      ),
    );
  }
}

class Empty extends StatelessWidget {
  final String text;
  const Empty(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
        child: Center(
          child: Text(text, textAlign: TextAlign.center, style: TextStyle(color: Look.of(context).muted, height: 1.4)),
        ),
      );
}

Widget deleteBackground({double radius = 20}) => Container(
      decoration: BoxDecoration(color: Colors.red.shade400, borderRadius: BorderRadius.circular(radius)),
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.only(right: 22),
      child: const Icon(Icons.delete_outline, color: Colors.white),
    );

/// Большое фото (заполняет родителя).
class PhotoLarge extends StatelessWidget {
  final String path;
  const PhotoLarge({super.key, required this.path});
  @override
  Widget build(BuildContext context) {
    final f = File(app.photoFile(path));
    if (!f.existsSync()) return Container(color: Look.of(context).card2);
    return Image.file(f, fit: BoxFit.cover, cacheWidth: 900);
  }
}

// ---------------------------------------------------------------------------
// Кнопка «Закрыть день»: круглая кнопка-замок (UI kit, вариант 3)
// ---------------------------------------------------------------------------

class _DcbTokens {
  final Color offBg, offBorder, offIcon, onBg, onBorder, onIcon, pressOff, focus, caption;
  const _DcbTokens(this.offBg, this.offBorder, this.offIcon, this.onBg, this.onBorder, this.onIcon, this.pressOff, this.focus, this.caption);

  /// Закрытый день красится в основной цвет, открытый — нейтральный, как в ките.
  static _DcbTokens of(BuildContext c) {
    final look = Look.of(c);
    return look.dark
        ? _DcbTokens(const Color(0xFF1C2226), const Color(0xFF3A4348), const Color(0xFF98A3A8), look.accent, look.accent,
            look.onAccent, const Color(0xFF242C31), look.accentFg, look.accentFg)
        : _DcbTokens(const Color(0xFFEEF1F2), const Color(0xFFCFD6D9), const Color(0xFF5F6B70), look.accent, look.accentFg,
            look.onAccent, const Color(0xFFE2E7E9), look.accentFg, look.accentFg);
  }
}

/// Цвет подписи «В статистике:» для кнопки закрытия дня.
Color dayCloseCaptionColor(BuildContext c) => _DcbTokens.of(c).caption;

class DayCloseButton extends StatefulWidget {
  final bool closed;
  final ValueChanged<bool> onChanged;
  const DayCloseButton({super.key, required this.closed, required this.onChanged});

  @override
  State<DayCloseButton> createState() => _DayCloseButtonState();
}

class _DayCloseButtonState extends State<DayCloseButton> {
  bool pressed = false, focused = false;

  void _toggle() {
    final next = !widget.closed;
    // Короткий отклик при переключении
    if (next) {
      HapticFeedback.lightImpact();
    } else {
      HapticFeedback.selectionClick();
    }
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final t = _DcbTokens.of(context);
    final on = widget.closed;
    final bg = on ? t.onBg : (pressed ? t.pressOff : t.offBg);
    final border = on ? t.onBorder : t.offBorder;
    final icon = on ? t.onIcon : t.offIcon;
    return Semantics(
      button: true,
      toggled: on,
      label: on ? 'Открыть день' : 'Закрыть день',
      excludeSemantics: true,
      child: FocusableActionDetector(
        onShowFocusHighlight: (v) => setState(() => focused = v),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _toggle())},
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => pressed = true),
          onTapCancel: () => setState(() => pressed = false),
          onTapUp: (_) => setState(() => pressed = false),
          onTap: _toggle,
          child: AnimatedScale(
            scale: pressed ? 0.94 : 1,
            duration: const Duration(milliseconds: 100),
            curve: Curves.easeOut,
            child: Container(
              // кольцо фокуса: 2 px с отступом 3 px
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: focused ? t.focus : Colors.transparent, width: 2),
              ),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: on && pressed ? Color.lerp(bg, Colors.black, 0.08) : bg,
                  border: Border.all(color: border, width: 1.5),
                ),
                alignment: Alignment.center,
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(end: icon),
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  builder: (context, color, _) => Stack(
                    alignment: Alignment.center,
                    children: [
                      _LockIcon(visible: !on, closed: false, color: color ?? icon, turn: 12),
                      _LockIcon(visible: on, closed: true, color: color ?? icon, turn: -12),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Иконка замка 22×22 с появлением: прозрачность 150 мс, масштаб 0.6 → 1 и поворот ±12° за 180 мс с лёгким перелётом.
class _LockIcon extends StatelessWidget {
  final bool visible, closed;
  final Color color;
  final double turn; // градусы, на которые иконка повёрнута, когда скрыта
  const _LockIcon({required this.visible, required this.closed, required this.color, required this.turn});

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOut,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: visible ? 1 : 0),
        duration: const Duration(milliseconds: 180),
        curve: const Cubic(0.3, 1.4, 0.5, 1),
        builder: (context, v, child) => Transform.rotate(
          angle: (1 - v) * turn * math.pi / 180,
          child: Transform.scale(scale: 0.6 + 0.4 * v, child: child),
        ),
        child: CustomPaint(size: const Size(22, 22), painter: _LockPainter(closed, color)),
      ),
    );
  }
}

class _LockPainter extends CustomPainter {
  final bool closed;
  final Color color;
  _LockPainter(this.closed, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24; // исходная иконка 24×24
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * k
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // корпус: rect x3 y11 w18 h11 rx2
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(3 * k, 11 * k, 18 * k, 11 * k), Radius.circular(2 * k)), p);
    // дужка: M7 11V7a5 5 0 0 1 10 0v4 (закрыт) / ...a5 5 0 0 1 9.9-1 (открыт)
    final path = Path()
      ..moveTo(7 * k, 11 * k)
      ..lineTo(7 * k, 7 * k);
    final arc = Rect.fromCircle(center: Offset(12 * k, 7 * k), radius: 5 * k);
    if (closed) {
      path.arcTo(arc, math.pi, math.pi, false);
      path.lineTo(17 * k, 11 * k);
    } else {
      path.arcTo(arc, math.pi, math.pi - math.atan2(1, 4.9), false);
    }
    canvas.drawPath(path, p);
  }

  @override
  bool shouldRepaint(_LockPainter o) => o.closed != closed || o.color != color;
}
