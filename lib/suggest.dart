import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'ai.dart';
import 'models.dart';
import 'screens/meal_sheet.dart';
import 'sleep.dart';
import 'state.dart';
import 'ui.dart';

/// Блюдо-кандидат для совета: то, что пользователь уже ел или сохранил.
class FoodCand {
  final String key, name;
  final Macros m; // на обычную порцию
  final double grams;
  final int count; // сколько раз ел за последние месяцы
  final List<int> hours; // в какие часы ел
  final String? lastDate;
  final Dish? dish;
  const FoodCand(this.key, this.name, this.m, this.grams, this.count, this.hours, this.lastDate, this.dish);

  Dish get preset => dish ?? Dish(id: '', name: name, items: [DishItem(name, grams, grams > 0 ? m * (100 / grams) : m)]);
}

class FoodPick {
  final FoodCand c;
  final List<String> chips;
  const FoodPick(this.c, this.chips);
}

class FoodAdvice {
  final List<FoodPick> picks;
  final String head; // «Осталось … · не хватает …»
  final String? note; // пометка: поздно / калории закончились
  const FoodAdvice(this.picks, this.head, this.note);
}

class FoodSuggest {
  static const _skip = {'неизвестный приём пищи', 'итог за день'};

  /// Часов до обычного отбоя.
  static double hoursToBed([DateTime? now]) {
    final n = now ?? DateTime.now();
    var bed = SleepCalc.usual().bed;
    if (bed < 12 * 60) bed += 1440; // после полуночи — это «завтра»
    var cur = n.hour * 60 + n.minute;
    if (cur < 6 * 60) cur += 1440; // ночью ещё «сегодня»
    return (bed - cur) / 60;
  }

  /// Все кандидаты: история за 120 дней, мои блюда, мои продукты.
  static List<FoodCand> candidates() {
    final from = dkey(DateTime.now().subtract(const Duration(days: 120)));
    final groups = <String, List<Entry>>{};
    for (final e in app.me.entries) {
      if (e.isTotal || e.kcal <= 0 || e.date.compareTo(from) < 0) continue;
      final k = AppState.foodKey(e.title);
      if (k.isEmpty || _skip.contains(k)) continue;
      groups.putIfAbsent(k, () => []).add(e);
    }
    final out = <String, FoodCand>{};
    groups.forEach((k, list) {
      list.sort((a, b) => b.date.compareTo(a.date));
      final n = list.length;
      final m = list.fold(Macros.zero, (s, e) => s + Macros(e.kcal, e.p, e.f, e.c)) * (1 / n);
      final gs = list.where((e) => e.grams != null).map((e) => e.grams!).toList();
      final hours = [
        for (final e in list)
          if (e.time != null) int.tryParse(e.time!.split(':').first) ?? 12
      ];
      out[k] = FoodCand(k, list.first.title, m, gs.isEmpty ? 0 : gs.reduce((a, b) => a + b) / gs.length, n, hours,
          list.first.date, null);
    });
    for (final d in app.me.dishes) {
      final k = AppState.foodKey(d.name);
      final h = out[k];
      out[k] = FoodCand(k, d.name, d.macros, d.grams, h?.count ?? 0, h?.hours ?? const [], h?.lastDate, d);
    }
    for (final p in app.me.products) {
      final k = AppState.foodKey(p.name);
      final g = app.portionOf(p);
      final h = out[k];
      out[k] = FoodCand(k, h?.name ?? p.name, p.at(g), g, h?.count ?? 0, h?.hours ?? const [], h?.lastDate, h?.dish);
    }
    return out.values.where((c) => !app.foodStop.contains(c.key) && !app.foodSnoozed(c.key)).toList();
  }

  /// Совет на сегодня или null — карточку не показывать.
  static FoodAdvice? today() {
    if (!app.foodTips) return null;
    final now = DateTime.now();
    final key = dkey(now);
    if (app.isClosed(key)) return null;
    final goal = app.goalOn(key);
    if (goal.kcal <= 0) return null;
    final eaten = app.dayView(key).total;
    final r = goal.kcal - eaten.kcal;
    final pg = goal.p - eaten.p;
    final fr = goal.f - eaten.f;
    final hb = hoursToBed(now);
    final light = hb < 3;

    final head = StringBuffer(r > 0 ? 'Осталось ${f0(r)} ккал' : 'Калории на сегодня закрыты');
    if (pg >= 10) head.write(' · не хватает ${f0(pg)} г белка');

    if (r < 150 && pg < 10) return null; // день в цели
    if (r <= 100) return FoodAdvice(const [], head.toString(), 'На сегодня всё — норма калорий набрана.');

    String? note;
    if (light && r > 600) note = 'Остаток лучше не догонять перед сном: последний плотный приём — за 2–3 часа до сна.';

    final cands = candidates();
    final yesterday = dkey(now.subtract(const Duration(days: 1)));
    final first = _best(cands, r, pg, fr, light, now.hour, key, yesterday, null);
    if (first == null) return FoodAdvice(const [], head.toString(), note ?? 'Пока не из чего выбрать: записывай блюда — советы появятся.');
    final picks = [first];
    final r2 = r - first.c.m.kcal, pg2 = pg - first.c.m.p, fr2 = fr - first.c.m.f;
    if (r2 > 120) {
      final second = _best(cands, r2, pg2, fr2, light, now.hour, key, yesterday, first.c.key);
      if (second != null) picks.add(second);
    } else {
      final second = _best(cands, r, pg, fr, light, now.hour, key, yesterday, first.c.key);
      if (second != null) picks.add(second);
    }
    return FoodAdvice(picks, head.toString(), note);
  }

  static FoodPick? _best(List<FoodCand> cands, double r, double pg, double fr, bool light, int hour, String today,
      String yesterday, String? except) {
    final maxK = light ? math.min(r, 500.0) : r * 1.1 + 50;
    final target = light ? math.min(r, 400.0) : (r > 800 ? math.min(r, 900.0) : r);
    FoodPick? best;
    var bestScore = -1e9;
    for (final c in cands) {
      if (c.key == except) continue;
      final k = c.m.kcal;
      if (k < 60 || k > maxK) continue;
      if (light && c.m.f > 20) continue; // перед сном — не жирное
      if (app.foodFatGuard && c.m.f > math.max(fr, 0) + 3) continue;
      var score = 0.0;
      if (pg > 5) score += 3 * math.min(c.m.p, pg) / pg;
      score += 2 * (1 - (k - target).abs() / math.max(target, 1)).clamp(0.0, 1.0);
      final near = c.hours.where((h) => (h - hour).abs() <= 2 || (h - hour).abs() >= 22).length;
      final timeFit = c.hours.isEmpty ? 0.0 : near / c.hours.length;
      score += 1.5 * timeFit;
      score += 0.5 * math.log(c.count + 1);
      final fav = app.foodFav.contains(c.key);
      if (fav) score += 1.5;
      if (c.lastDate == today) score -= 3;
      if (c.lastDate == yesterday) score -= 1.5;
      if (score > bestScore) {
        bestScore = score;
        final chips = <String>[
          if (c.m.p >= 10) '+${f0(c.m.p)} г белка',
          if (timeFit >= 0.5 && c.hours.length >= 2) 'обычно ${_part(hour)}',
          if (c.count >= 3) 'ел ${c.count} ${plural(c.count, 'раз', 'раза', 'раз')}',
          if (fav) '♥',
        ];
        best = FoodPick(c, chips);
      }
    }
    return best;
  }

  static String _part(int h) => h < 11 ? 'утром' : (h < 16 ? 'днём' : 'вечером');

  /// Цифры для ИИ: «идея нового блюда».
  static String ideaFacts() {
    final now = DateTime.now();
    final key = dkey(now);
    final goal = app.goalOn(key);
    final eaten = app.dayView(key).total;
    final r = (goal - eaten);
    final c = candidates()..sort((a, b) => b.count.compareTo(a.count));
    final liked = {
      ...app.foodFav,
      for (final x in c.take(20)) x.name.toLowerCase(),
    };
    final b = StringBuffer()
      ..writeln('Сейчас ${hm(now)}, до сна примерно ${math.max(0, hoursToBed(now)).toStringAsFixed(1)} ч.')
      ..writeln('Остаток на сегодня: ${f0(r.kcal)} ккал, белок ${f0(r.p)} г, жиры ${f0(r.f)} г, углеводы ${f0(r.c)} г.')
      ..writeln('Любит и часто ест: ${liked.join(', ')}.');
    if (app.foodStop.isNotEmpty) b.writeln('Не предлагать (стоп-лист): ${app.foodStop.join(', ')}.');
    if (app.foodFatGuard) b.writeln('Не превышать остаток по жирам.');
    return b.toString();
  }
}

// ---------------------------------------------------------------------------
// Карточка «Что съесть» на «Питании»
// ---------------------------------------------------------------------------

class FoodSuggestCard extends StatefulWidget {
  const FoodSuggestCard({super.key});
  @override
  State<FoodSuggestCard> createState() => _FoodSuggestCardState();
}

class _FoodSuggestCardState extends State<FoodSuggestCard> {
  bool busy = false;

  Future<void> _idea() async {
    if (!app.aiReady) {
      snack(context, 'Сначала вставь ключ ИИ: Профиль → Настройки → ИИ.');
      return;
    }
    if (app.offline) {
      snack(context, 'Включён офлайн-режим: ИИ недоступен.');
      return;
    }
    setState(() => busy = true);
    try {
      final res = await dishIdea(cfg: app.aiConfig, facts: FoodSuggest.ideaFacts());
      if (!mounted) return;
      final dish = await showSheet<Dish>(context, (_) => _IdeaSheet(res: res));
      if (dish != null && mounted) await showMealSheet(context, date: dkey(DateTime.now()), preset: dish);
    } on AiException catch (e) {
      if (mounted) snack(context, e.message);
    } catch (e) {
      if (mounted) snack(context, 'Ошибка: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _stop(FoodCand c) {
    app.setFoodStop(c.name, true);
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
      content: Text('«${c.name}» больше не предлагаю'),
      duration: const Duration(seconds: 5),
      persist: false, // с кнопкой сообщение иначе висит, пока не нажмёшь
      action: SnackBarAction(label: 'Вернуть', onPressed: () => app.setFoodStop(c.name, false)),
    ));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: app, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final adv = FoodSuggest.today();
    if (adv == null) return const SizedBox.shrink();
    final look = Look.of(context);
    Widget btn(String t, VoidCallback onTap, {bool main = false, IconData? icon, String? tip}) => Material(
          color: main ? look.accent : look.card,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Tooltip(
              message: tip ?? t,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 12),
                child: icon != null
                    ? Icon(icon, size: 18, color: look.muted)
                    : Text(t,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 13, fontWeight: main ? FontWeight.w600 : FontWeight.w500, color: main ? look.onAccent : look.text)),
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Icon(Icons.restaurant_menu, color: look.accentFg, size: 20),
              const SizedBox(width: 8),
              const Text('Что съесть', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            ]),
            const SizedBox(height: 4),
            Text(adv.head, style: TextStyle(color: look.muted, fontSize: 13)),
            if (adv.note != null) ...[
              const SizedBox(height: 6),
              Text(adv.note!, style: TextStyle(color: MC.warn, fontSize: 13, height: 1.35)),
            ],
            for (final p in adv.picks)
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: look.card2, borderRadius: BorderRadius.circular(16)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Expanded(
                          child: Text(p.c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15))),
                      Text('${f0(p.c.m.kcal)} ккал', style: TextStyle(color: look.muted, fontSize: 13)),
                    ]),
                    if (p.chips.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(spacing: 6, runSpacing: 4, children: [
                        for (final ch in p.chips)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: ch.startsWith('+') ? MC.good.withAlpha(40) : look.card,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(ch, style: TextStyle(fontSize: 11, color: ch.startsWith('+') ? MC.good : look.muted)),
                          ),
                      ]),
                    ],
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(
                          child: btn('Добавить', () => showMealSheet(context, date: dkey(DateTime.now()), preset: p.c.preset), main: true)),
                      const SizedBox(width: 6),
                      Expanded(child: btn('Не сейчас', () => app.snoozeFood(p.c.name))),
                      const SizedBox(width: 6),
                      btn('', () => _stop(p.c), icon: Icons.block, tip: 'Не предлагать'),
                    ]),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: busy ? null : _idea,
              icon: busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.auto_awesome, size: 18),
              label: Text(busy ? 'Придумываю…' : 'Идея нового блюда'),
              style: OutlinedButton.styleFrom(
                foregroundColor: look.accentFg,
                side: BorderSide(color: look.accentFg.withAlpha(150)),
                padding: const EdgeInsets.symmetric(vertical: 11),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Идея от ИИ: состав и «Добавить».
class _IdeaSheet extends StatelessWidget {
  final AiMeal res;
  const _IdeaSheet({required this.res});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return SheetFrame(
      title: res.title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (res.comment.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(res.comment, style: TextStyle(color: look.muted, height: 1.35)),
            ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: look.card2, borderRadius: BorderRadius.circular(16)),
            child: Column(children: [
              for (final it in res.items)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(children: [
                    Expanded(child: Text(it.name)),
                    Text('${fmtNum(it.grams)} г', style: TextStyle(color: look.muted)),
                    SizedBox(width: 72, child: Text('${f0(it.kcal)} ккал', textAlign: TextAlign.right, style: TextStyle(color: look.muted))),
                  ]),
                ),
            ]),
          ),
          const SizedBox(height: 10),
          Text('Итого: ${f0(res.kcal)} ккал · Б ${fmtNum(res.p)} · Ж ${fmtNum(res.f)} · У ${fmtNum(res.c)}',
              style: const TextStyle(fontWeight: FontWeight.w500)),
          const SizedBox(height: 16),
          AccentButton(
            label: 'Добавить',
            icon: Icons.add,
            onPressed: () {
              final dish = Dish(id: '', name: res.title, items: [
                for (final it in res.items)
                  it.grams > 0
                      ? DishItem(it.name, it.grams, Macros(it.kcal, it.p, it.f, it.c) * (100 / it.grams))
                      : DishItem(it.name, 100, Macros(it.kcal, it.p, it.f, it.c)),
              ]);
              Navigator.pop(context, dish);
            },
          ),
        ],
      ),
    );
  }
}
