import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../mascot/gecko.dart';
import '../mascot/gecko_view.dart';
import '../models.dart';
import '../sleep.dart';
import '../suggest.dart';
import '../state.dart';
import '../ui.dart';
import 'goals.dart';
import 'meal_sheet.dart';

/// Кольцо калорий: под ним прячется геккон.
final _calRing = GlobalKey();
final _calPose = GeckoPose(-120, (_) => .004, curl: .4);

class NutritionScreen extends StatelessWidget {
  const NutritionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final key = dkey(app.selectedDate);
        return Scaffold(
          floatingActionButton: AddFab(onPressed: () => showMealSheet(context, date: key)),
          body: SafeArea(
            bottom: false,
            child: DaySwipe(
              date: app.selectedDate,
              onChanged: app.selectDate,
              page: (date, current) => _day(context, date, current),
              builder: (days) => ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
                children: [
                  DayStrip(
                    marked: app.hasFoodOn,
                    unclosed: (d) => app.hasFoodOn(d) && !app.isClosed(d),
                    progress: (d) {
                      if (!app.hasFoodOn(d)) return null;
                      final g = app.goalOn(d).kcal;
                      return g > 0 ? app.dayView(d).total.kcal / g : null;
                    },
                  ),
                  days,
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Один день под полоской. [current] — выбранный, а не соседний при свайпе.
  Widget _day(BuildContext context, DateTime date, bool current) {
    final key = dkey(date);
    final view = app.dayView(key);
    final total = view.total;
    final goal = app.goalOn(key);
    final look = Look.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (morningCardVisible(key)) const MorningSleepCard(),
        GoalCards(date: key),
        _caloriesCard(context, look, total.kcal, goal.kcal, current),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: _macroCard(context, look, 'Белки', total.p, goal.p, look.prot, Icons.egg_outlined)),
            const SizedBox(width: 10),
            Expanded(child: _macroCard(context, look, 'Жиры', total.f, goal.f, look.fat, Icons.water_drop_outlined)),
            const SizedBox(width: 10),
            Expanded(child: _macroCard(context, look, 'Углеводы', total.c, goal.c, look.carb, Icons.bakery_dining_outlined)),
          ],
        ),
        if (!app.hasGoals)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text('Цели не заданы: добавь их в Профиль → Текущая цель.',
                style: TextStyle(fontSize: 12, color: look.muted)),
          ),
        SectionTitle(_dayTitle(date), trailing: view.hasData ? _closeToggle(context, key) : null),
        if (view.hasData) _closeHint(context, look, key),
        if (!view.hasData)
          const Empty('За этот день записей нет.\nНажми «+», чтобы добавить приём пищи или итог за день.'),
        _MealList(meals: view.meals, tile: (e) => _mealTile(context, e)),
        if (view.unknown != null)
          _unknownTile(context, view)
        else if (view.totalEntry != null)
          _idleTotalTile(context, view),
        if (key == dkey(DateTime.now())) const FoodSuggestCard(),
      ],
    );
  }

  /// Круглая кнопка-замок: только закрытые дни попадают в статистику.
  Widget _closeToggle(BuildContext context, String key) {
    return DayCloseButton(
      closed: app.isClosed(key),
      onChanged: (v) {
        app.setClosed(key, v);
        // день закрыт в цели — геккон облизывается
        final g = app.goalOn(key).kcal, k = app.dayView(key).total.kcal;
        if (v && g > 0 && k > 0 && k <= g * 1.05) geckoLick.value++;
      },
    );
  }

  /// Подпись под кнопкой: серый 13, не больше двух строк.
  Widget _closeHint(BuildContext context, Look look, String key) {
    final reason = app.closedReason(key);
    final base = TextStyle(fontSize: 13, color: look.muted, height: 1.35);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
      child: Text.rich(
        reason == null
            ? TextSpan(
                // старый день, открытый замком, сам не закроется
                text: app.me.openDays.contains(key) && !app.me.openUntilNext.contains(key)
                    ? 'День открыт и не идёт в статистику. Закрой его замком.'
                    : 'День не закрыт и пока не идёт в статистику. Он закроется сам, когда начнёшь следующий день.')
            : TextSpan(children: [
                TextSpan(text: 'В статистике:', style: TextStyle(fontWeight: FontWeight.w500, color: dayCloseCaptionColor(context))),
                TextSpan(text: ' $reason.'),
              ]),
        style: base,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  String _dayTitle(DateTime d) {
    final diff = dayOnly(d).difference(dayOnly(DateTime.now())).inDays;
    if (diff == 0) return 'Сегодня';
    if (diff == -1) return 'Вчера';
    if (diff == 1) return 'Завтра';
    return relDay(d);
  }

  Widget _caloriesCard(BuildContext context, Look look, double value, double goal, bool current) {
    final has = goal > 0;
    final over = has && value > goal;
    return Panel(
      padding: const EdgeInsets.fromLTRB(20, 18, 18, 18),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // геккон под содержимым: прибегает из-за края и прячется под кольцом
          Positioned(
            left: -20,
            top: -18,
            right: -18,
            bottom: -18,
            // геккон и ключ кольца только у выбранного дня: два одинаковых GlobalKey нельзя
            child: current
                ? GeckoLayer(
                    seek: true,
                    scale: .45,
                    target: _calRing,
                    pose: _calPose,
                    poseAt: const Offset(-22, 52),
                    lick: true,
                  )
                : const SizedBox(),
          ),
          _caloriesRow(context, look, value, goal, has, over, current),
        ],
      ),
    );
  }

  Widget _caloriesRow(BuildContext context, Look look, double value, double goal, bool has, bool over, bool current) {
    return Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Калории', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500)),
                const SizedBox(height: 8),
                // цифры «досчитываются» вместе с кольцом
                TweenAnimationBuilder<double>(
                  tween: Tween(end: value),
                  duration: motion(context, 600),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, __) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(TextSpan(children: [
                        TextSpan(text: f0(v), style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w700)),
                        if (has)
                          TextSpan(text: ' / ${f0(goal)}', style: TextStyle(fontSize: 22, color: look.muted)),
                      ])),
                      Text(
                        !has
                            ? 'ккал съедено'
                            : (over ? 'перебор ${f0(v - goal)} ккал' : 'осталось ${f0(goal - v)} ккал'),
                        style: TextStyle(color: over ? MC.over : look.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Stack(
            children: [
              Ring(
                value: has ? value / goal : 0,
                color: over ? MC.over : look.accent,
                size: 104,
                stroke: 11,
                glow: true,
                backing: look.card,
                child: Icon(Icons.local_fire_department, size: 40, color: over ? MC.over : look.accentFg),
              ),
              // метка для геккона отдельно от кольца, чтобы ключ не уносил кольцо на другой день
              if (current) Positioned.fill(child: IgnorePointer(child: SizedBox(key: _calRing))),
            ],
          ),
        ],
    );
  }

  Widget _macroCard(BuildContext context, Look look, String label, double value, double goal, Color color, IconData icon) {
    final has = goal > 0;
    final over = has && value > goal;
    return SizedBox(
      // при крупном шрифте карточка выше на столько, на сколько выросли строки
      height: 170 + MediaQuery.textScalerOf(context).scale(40) - 40,
      child: Panel(
      padding: const EdgeInsets.fromLTRB(8, 14, 8, 14),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          oneLine(label, const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          CountUp(
            value: value,
            format: (v) {
              final n = v == value ? fmtNum(v) : f0(v);
              return has ? '$n / ${f0(goal)}г' : '$nг';
            },
            builder: (t) => oneLine(t, TextStyle(fontSize: 13, color: look.muted)),
          ),
          const SizedBox(height: 10),
          Ring(
            value: has ? value / goal : 0,
            color: over ? MC.over : color,
            size: 76,
            stroke: 8,
            child: Icon(icon, size: 28, color: over ? MC.over : color),
          ),
        ],
      ),
      ),
    );
  }

  Widget _macroLine(Look look, Macros m) {
    TextStyle s(Color c) => TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c);
    return Row(
      children: [
        Text('Б ${fmtNum(m.p)}г', style: s(look.prot)),
        const SizedBox(width: 10),
        Text('Ж ${fmtNum(m.f)}г', style: s(look.fat)),
        const SizedBox(width: 10),
        Text('У ${fmtNum(m.c)}г', style: s(look.carb)),
      ],
    );
  }

  Widget _mealTile(BuildContext context, Entry e) {
    final look = Look.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Dismissible(
        key: ValueKey(e.id),
        direction: DismissDirection.endToStart,
        background: deleteBackground(),
        confirmDismiss: (_) => confirm(context, 'Удалить «${e.title}»?'),
        onDismissed: (_) => app.deleteEntry(e.id),
        child: Panel(
          padding: const EdgeInsets.all(12),
          flashId: e.id,
          onTap: () => showMealSheet(context, date: e.date, entry: e),
          child: Row(
            children: [
              PeekPhoto(
                path: e.photo,
                title: e.title,
                subtitle: '${e.time == null ? '' : '${e.time} · '}${f0(e.kcal)} ккал',
                child: PhotoThumb(path: e.photo, size: 64),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(e.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                        ),
                        if (e.time != null) Text(e.time!, style: TextStyle(color: look.muted)),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Icon(Icons.local_fire_department, size: 16, color: look.muted),
                        const SizedBox(width: 3),
                        Text(
                          '${f0(e.kcal)} ккал${e.grams == null ? '' : ' · ${fmtNum(e.grams!)} г'}',
                          style: TextStyle(color: look.muted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    _macroLine(look, e.macros),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Итог за день, который блюда уже перекрыли: в расчёт не идёт, но его видно.
  Widget _idleTotalTile(BuildContext context, DayView view) {
    final look = Look.of(context);
    final total = view.totalEntry!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Dismissible(
        key: ValueKey('total-${total.id}'),
        direction: DismissDirection.endToStart,
        background: deleteBackground(),
        confirmDismiss: (_) => confirm(context, 'Удалить итог за день?'),
        onDismissed: (_) => app.deleteEntry(total.id),
        child: Panel(
          padding: const EdgeInsets.all(12),
          onTap: () => showMealSheet(context, date: total.date, entry: total),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Итог за день · ${f0(total.kcal)} ккал',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              const SizedBox(height: 3),
              Text(
                '${total.kcal < view.known.kcal ? 'Меньше суммы блюд' : 'Равен сумме блюд'}, в расчёт не добавляет',
                style: TextStyle(color: look.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _unknownTile(BuildContext context, DayView view) {
    final look = Look.of(context);
    final u = view.unknown!;
    final total = view.totalEntry!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Dismissible(
        key: ValueKey('unknown-${total.id}'),
        direction: DismissDirection.endToStart,
        background: deleteBackground(),
        confirmDismiss: (_) => confirm(context, 'Удалить итог за день? Неизвестный приём пищи исчезнет.'),
        onDismissed: (_) => app.deleteEntry(total.id),
        child: Panel(
          padding: const EdgeInsets.all(12),
          onTap: () => showMealSheet(context, date: total.date, entry: total),
          child: Row(
            children: [
              const PhotoThumb(size: 64),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Неизвестный приём пищи',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Icon(Icons.local_fire_department, size: 16, color: look.muted),
                        const SizedBox(width: 3),
                        Text('${f0(u.kcal)} ккал · остаток итога дня', style: TextStyle(color: look.muted)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    _macroLine(look, u),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Приёмы пищи за день: зажми карточку (не фото) и перетащи.
/// Приёмы со временем стоят первыми по времени, остальные — в порядке, который расставил пользователь.
class _MealList extends StatefulWidget {
  final List<Entry> meals;
  final Widget Function(Entry e) tile;
  const _MealList({required this.meals, required this.tile});
  @override
  State<_MealList> createState() => _MealListState();
}

class _MealListState extends State<_MealList> {
  final Map<String, GlobalKey> _keys = {};
  List<double> _centers = []; // центры карточек на экране в момент подъёма
  int _dragFrom = -1, _hover = -1;

  GlobalKey _key(String id) => _keys.putIfAbsent(id, () => GlobalKey());

  void _start(int index) {
    HapticFeedback.mediumImpact(); // карточка поднялась
    _dragFrom = index;
    _hover = index;
    _centers = [
      for (final e in widget.meals)
        () {
          final box = _key(e.id).currentContext?.findRenderObject() as RenderBox?;
          if (box == null || !box.attached) return 0.0;
          return box.localToGlobal(Offset(0, box.size.height / 2)).dy;
        }(),
    ];
  }

  void _move(PointerMoveEvent ev) {
    if (_dragFrom < 0 || _centers.isEmpty) return;
    // на какое место встанет карточка: сколько других карточек выше пальца
    var slot = 0;
    for (var i = 0; i < _centers.length; i++) {
      if (i == _dragFrom) continue;
      if (_centers[i] < ev.position.dy) slot++;
    }
    if (slot != _hover) {
      _hover = slot;
      HapticFeedback.selectionClick(); // щелчок на каждом шаге
    }
  }

  void _reorder(int from, int to) {
    final list = widget.meals;
    final e = list[from];
    final timed = list.where((m) => m.time != null).length;
    String? why;
    if (e.time != null) {
      if (to != from) why = 'Стоит по времени ${e.time}';
    } else if (to < timed) {
      why = 'Сначала идут приёмы со временем';
    }
    if (why != null) {
      HapticFeedback.heavyImpact(); // нельзя — двойной толчок
      Future<void>.delayed(const Duration(milliseconds: 90), HapticFeedback.heavyImpact);
      snack(context, why);
      return;
    }
    if (to == from) return;
    HapticFeedback.lightImpact(); // встала на место
    final ids = [for (final m in list) m.id]..removeAt(from);
    ids.insert(to, e.id);
    app.reorderMeals([for (final id in ids) if (list.firstWhere((m) => m.id == id).time == null) id]);
  }

  /// Поднятая карточка: чуть крупнее, тень и обводка цвета акцента по скруглению карточки.
  Widget _proxy(Widget child, int index, Animation<double> anim) {
    final look = Look.of(context);
    return AnimatedBuilder(
      animation: anim,
      child: child,
      builder: (_, ch) {
        final t = Curves.easeOutCubic.transform(anim.value);
        return Transform.scale(
          scale: 1 + 0.04 * t,
          child: Material(
            type: MaterialType.transparency,
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  bottom: 10, // отступ под карточкой — не часть карточки
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [BoxShadow(color: Colors.black.withAlpha((140 * t).round()), blurRadius: 28, offset: const Offset(0, 12))],
                    ),
                  ),
                ),
                ch!,
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  bottom: 10,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: look.accent.withAlpha((255 * t).round()), width: 2),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final meals = widget.meals;
    return Listener(
      onPointerMove: _move,
      child: ReorderableListView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        padding: EdgeInsets.zero,
        itemCount: meals.length,
        proxyDecorator: _proxy,
        onReorderStart: _start,
        onReorderEnd: (_) => _dragFrom = -1,
        onReorderItem: _reorder,
        itemBuilder: (_, i) {
          final e = meals[i];
          return _QuickDrag(
            key: ValueKey('meal-${e.id}'),
            index: i,
            child: KeyedSubtree(key: _key(e.id), child: widget.tile(e)),
          );
        },
      ),
    );
  }
}

/// Перетаскивание по удержанию ~0,3 с (стандартное — полсекунды, долго).
class _QuickDrag extends ReorderableDelayedDragStartListener {
  const _QuickDrag({super.key, required super.child, required super.index});
  @override
  MultiDragGestureRecognizer createRecognizer() =>
      DelayedMultiDragGestureRecognizer(delay: const Duration(milliseconds: 300), debugOwner: this);
}
