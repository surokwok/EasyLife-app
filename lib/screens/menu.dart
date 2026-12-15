import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../ai.dart';
import '../models.dart';
import '../state.dart';
import '../ui.dart';

/// Красный для «Удалить» и чёрточек.
const _red = Color(0xFFFF5A52);

/// Подтверждение удаления продукта из списка.
Future<bool> confirmDeleteProduct(BuildContext c, String name) =>
    confirm(c, 'Из списка продуктов. Записи в дневнике останутся.', title: 'Удалить «$name»?');

Future<bool> _confirmDeleteDish(BuildContext c, String name) =>
    confirm(c, 'Из моих блюд. Записи в дневнике останутся.', title: 'Удалить «$name»?');

String _productLine(Product p) {
  final g = app.portionOf(p);
  final m = p.at(g);
  return '${fmtNum(g)} г · ${f0(m.kcal)} ккал · Б ${fmtNum(m.p)}';
}

String _dishLine(Dish d) =>
    '${d.items.map((x) => x.name).join(' + ')} · ${fmtNum(d.grams)} г · ${f0(d.macros.kcal)} ккал';

// ---------------------------------------------------------------------------
// Окно «Добавить продукт»: выбор продукта в состав, крестик — удалить из списка
// ---------------------------------------------------------------------------

Future<Product?> pickProduct(BuildContext context) => showSheet<Product>(context, (_) => const _PickProductSheet());

class _PickProductSheet extends StatefulWidget {
  const _PickProductSheet();
  @override
  State<_PickProductSheet> createState() => _PickProductSheetState();
}

class _PickProductSheetState extends State<_PickProductSheet> {
  final search = TextEditingController();
  String query = '';

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (ctx, _) {
        final look = Look.of(ctx);
        final all = app.me.products;
        final list = searchByName(all, query, (Product x) => x.name);
        return SheetFrame(
          title: 'Добавить продукт',
          header: all.isEmpty ? null : SearchField(controller: search, onChanged: (v) => setState(() => query = v)),
          child: all.isEmpty
              ? const Empty('Пока пусто')
              : list.isEmpty
                  ? const Empty('Ничего не найдено')
                  : Column(
                  children: [
                    for (final x in list)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Material(
                          color: look.card2,
                          borderRadius: BorderRadius.circular(18),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () => Navigator.pop(ctx, x),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(x.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                                        Text('${fmtNum(app.portionOf(x))} г · ${f0(x.at(app.portionOf(x)).kcal)} ккал',
                                            style: TextStyle(color: look.muted, fontSize: 13)),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Удалить',
                                    icon: Icon(Icons.close, size: 20, color: look.muted),
                                    onPressed: () async {
                                      if (await confirmDeleteProduct(ctx, x.name)) app.deleteProduct(x.name);
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Состав блюда: общий блок для окна приёма пищи и «Меню»
// ---------------------------------------------------------------------------

class IngredientsCard extends StatelessWidget {
  final List<DishItem> items;
  final List<TextEditingController> controllers;
  final void Function(int i, String v) onGrams;
  final void Function(int i) onRemove;
  final VoidCallback onAdd;
  const IngredientsCard({
    super.key,
    required this.items,
    required this.controllers,
    required this.onGrams,
    required this.onRemove,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
      decoration: BoxDecoration(color: look.card2, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(items[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15)),
                        Text('${f0(items[i].macros.kcal)} ккал · Б ${fmtNum(items[i].macros.p)}',
                            style: TextStyle(color: look.muted, fontSize: 12)),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 92,
                    child: TextField(
                      controller: controllers[i],
                      textAlign: TextAlign.right,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [MaxNumberFormatter(maxMealGrams)],
                      // узкие поля по бокам, чтобы «103.8» не налезало на «г»
                      decoration: deco(context, '', suffix: 'г')
                          .copyWith(contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14)),
                      onChanged: (v) => onGrams(i, v),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Убрать',
                    onPressed: () => onRemove(i),
                    icon: Icon(Icons.close, size: 18, color: look.muted),
                  ),
                ],
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Добавить продукт'),
              style: TextButton.styleFrom(foregroundColor: look.accentFg, padding: const EdgeInsets.symmetric(horizontal: 4)),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Страница «Меню»: продукты и блюда
// ---------------------------------------------------------------------------

class MenuScreen extends StatefulWidget {
  const MenuScreen({super.key});
  @override
  State<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends State<MenuScreen> {
  int tab = 0; // 0 — продукты, 1 — блюда
  String query = '';
  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final look = Look.of(context);
        int byName(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
        final products = searchByName(
            [...app.me.products]..sort((a, b) => byName(a.name, b.name)), query, (Product x) => x.name);
        final dishes = searchByName(
            [...app.me.dishes]..sort((a, b) => byName(a.name, b.name)), query, (Dish x) => x.name);
        final empty = tab == 0 ? products.isEmpty : dishes.isEmpty;
        final searching = query.trim().isNotEmpty;
        return Scaffold(
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              children: [
                Row(children: [
                  IconButton(onPressed: () => Navigator.maybePop(context), icon: const Icon(Icons.arrow_back, size: 26)),
                  const SizedBox(width: 4),
                  const Expanded(child: Text('Меню', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600))),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  for (final (i, t) in [(0, 'Продукты · ${app.me.products.length}'), (1, 'Блюда · ${app.me.dishes.length}')])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Material(
                        color: tab == i ? look.accent : look.card2,
                        borderRadius: BorderRadius.circular(20),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () => setState(() => tab = i),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
                            child: Text(t,
                                style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: tab == i ? FontWeight.w600 : FontWeight.w500,
                                    color: tab == i ? look.onAccent : look.muted)),
                          ),
                        ),
                      ),
                    ),
                ]),
                const SizedBox(height: 12),
                SearchField(controller: search, onChanged: (v) => setState(() => query = v)),
                const SizedBox(height: 12),
                if (empty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                        child: Text(searching ? 'Ничего не найдено' : 'Пока пусто', style: TextStyle(color: look.muted))),
                  ),
                if (tab == 0)
                  for (final p in products)
                    _tile(look, p.name, _productLine(p), () => _openProduct(p), () async {
                      if (await confirmDeleteProduct(context, p.name)) app.deleteProduct(p.name);
                    })
                else
                  for (final d in dishes)
                    _tile(look, d.name, _dishLine(d), () => _openDish(dish: d), () async {
                      if (await _confirmDeleteDish(context, d.name)) app.deleteDish(d.id);
                    }),
                const SizedBox(height: 4),
                _DashedButton(
                  label: tab == 0 ? '+ Новый продукт' : '+ Новое блюдо',
                  onTap: () => tab == 0 ? _openProduct(null) : _openDish(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _tile(Look look, String title, String sub, VoidCallback onTap, VoidCallback onDelete) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: look.card,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                    const SizedBox(height: 2),
                    Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: look.muted, fontSize: 13)),
                  ]),
                ),
                IconButton(tooltip: 'Удалить', onPressed: onDelete, icon: Icon(Icons.close, size: 20, color: look.muted)),
              ]),
            ),
          ),
        ),
      );

  Future<void> _openProduct(Product? p) async {
    final r = await showSheet<String>(context, (_) => _ProductSheet(product: p));
    if (r == 'move' && p != null && mounted) await _openDish(from: p);
  }

  Future<void> _openDish({Dish? dish, Product? from}) =>
      showSheet<void>(context, (_) => _DishSheet(dish: dish, from: from));
}

/// Пунктирная кнопка внизу списка.
class _DashedButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _DashedButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return CustomPaint(
      painter: _DashPainter(look.muted.withAlpha(150)),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: SizedBox(
            height: 52,
            child: Center(
              child: Text(label, style: TextStyle(color: look.accentFg, fontSize: 15, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashPainter extends CustomPainter {
  final Color color;
  _DashPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(0.75), const Radius.circular(16)));
    for (final m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 10) {
        canvas.drawPath(m.extractPath(d, math.min(d + 6, m.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashPainter o) => o.color != color;
}

/// Название занято другой записью: заменять только с согласия.
Future<bool> confirmReplace(BuildContext context, String name) => confirm(
      context,
      'Такое название уже есть. Старая запись удалится.',
      title: 'Заменить «$name»?',
      ok: 'Заменить',
      icon: Icons.warning_amber_rounded,
    );

// ---------------------------------------------------------------------------
// Окно продукта: КБЖУ на порцию
// ---------------------------------------------------------------------------

class _ProductSheet extends StatefulWidget {
  final Product? product;
  const _ProductSheet({this.product});
  @override
  State<_ProductSheet> createState() => _ProductSheetState();
}

class _ProductSheetState extends State<_ProductSheet> {
  final nameC = TextEditingController();
  final portionC = TextEditingController();
  final kcalC = TextEditingController();
  final pC = TextEditingController();
  final fC = TextEditingController();
  final cC = TextEditingController();
  // Ккал, Б, Ж, У на 1 г без округления: от них считаем при смене порции,
  // а не от округлённых чисел в полях. null — значение ещё не привязано к порции.
  final List<double?> rate = [null, null, null, null];
  List<TextEditingController> get _macroC => [kcalC, pC, fC, cC];
  String? msg;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    if (p != null) {
      final g = app.portionOf(p);
      final m = p.at(g);
      nameC.text = p.name;
      portionC.text = fmtNum(g);
      kcalC.text = fmtNum(m.kcal);
      pC.text = fmtNum(m.p);
      fC.text = fmtNum(m.f);
      cC.text = fmtNum(m.c);
      final b = p.per100;
      rate.setAll(0, [b.kcal / 100, b.p / 100, b.f / 100, b.c / 100]);
    }
  }

  @override
  void dispose() {
    for (final c in [nameC, portionC, kcalC, pC, fC, cC]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Порцию поменяли — КБЖУ пропорционально.
  void _portionChanged(String v) {
    final g = parseNum(v);
    if (g == null || g <= 0) return;
    for (var i = 0; i < 4; i++) {
      final r = rate[i];
      if (r != null) _macroC[i].text = fmtNum(r * g);
    }
  }

  /// Значение вписали руками — оно относится к текущей порции.
  void _macroChanged(int i) {
    final g = parseNum(portionC.text);
    final x = parseNum(_macroC[i].text);
    rate[i] = g != null && g > 0 && x != null ? x / g : null;
  }

  /// Перед сменой порции привязываем значения, вписанные раньше самой порции.
  void _bindRates() {
    final g = parseNum(portionC.text);
    if (g == null || g <= 0) return;
    for (var i = 0; i < 4; i++) {
      final x = parseNum(_macroC[i].text);
      if (x != null) rate[i] ??= x / g;
    }
  }

  Future<void> _save() async {
    final name = nameC.text.trim();
    final g = parseNum(portionC.text);
    // точное значение, а не округлённое из поля
    double? value(int i) {
      final r = rate[i];
      return r != null && g != null && g > 0 ? r * g : parseNum(_macroC[i].text);
    }

    final p = value(1) ?? 0;
    final f = value(2) ?? 0;
    final c = value(3) ?? 0;
    var kcal = value(0);
    if (kcal == null && (p > 0 || f > 0 || c > 0)) kcal = 4 * p + 9 * f + 4 * c;
    String? err;
    if (name.isEmpty) {
      err = 'Впиши название';
    } else if (g == null || g <= 0) {
      err = 'Впиши порцию';
    } else if (kcal == null) {
      err = 'Впиши калории';
    }
    if (err != null) {
      setState(() => msg = err);
      return;
    }
    final other = app.productNamed(name);
    if (other != null && other.name.toLowerCase() != widget.product?.name.toLowerCase()) {
      if (!await confirmReplace(context, other.name) || !mounted) return;
    }
    final k = 100 / g!;
    app.replaceProduct(widget.product?.name, Product(name: name, kcal: kcal! * k, p: p * k, f: f * k, c: c * k, portion: g));
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final p = widget.product!;
    if (!await confirmDeleteProduct(context, p.name) || !mounted) return;
    app.deleteProduct(p.name);
    Navigator.pop(context);
  }

  Widget _num(TextEditingController c, String label, double max, {ValueChanged<String>? onChanged}) => Expanded(
        child: TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [MaxNumberFormatter(max)],
          decoration: deco(context, label),
          onChanged: onChanged,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final editing = widget.product != null;
    return SheetFrame(
      title: widget.product?.name ?? 'Новый продукт',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(controller: nameC, textCapitalization: TextCapitalization.sentences, decoration: deco(context, 'Название')),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onFocusChange: (on) {
                  if (on) _bindRates();
                },
                child: Row(children: [_num(portionC, 'Порция, г', maxMealGrams, onChanged: _portionChanged)]),
              ),
            ),
            const SizedBox(width: 10),
            _num(kcalC, 'Ккал', maxMealKcal, onChanged: (_) => _macroChanged(0)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            _num(pC, 'Б', maxMealMacro, onChanged: (_) => _macroChanged(1)),
            const SizedBox(width: 10),
            _num(fC, 'Ж', maxMealMacro, onChanged: (_) => _macroChanged(2)),
            const SizedBox(width: 10),
            _num(cC, 'У', maxMealMacro, onChanged: (_) => _macroChanged(3)),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text('КБЖУ на порцию. Поменяешь порцию — пересчитаются.', style: TextStyle(color: look.muted, fontSize: 13)),
          ),
          if (msg != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(msg!, style: TextStyle(color: errorColor(context), fontSize: 13)),
            ),
          if (editing)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(children: [
                TextButton(
                  onPressed: () => Navigator.pop(context, 'move'),
                  style: TextButton.styleFrom(foregroundColor: look.accentFg),
                  child: const Text('Перенести в блюда'),
                ),
                const Spacer(),
                TextButton(
                  onPressed: _delete,
                  style: TextButton.styleFrom(foregroundColor: _red),
                  child: const Text('Удалить'),
                ),
              ]),
            ),
          const SizedBox(height: 12),
          PillButton(label: 'Сохранить', kind: DlgKind.primary, onTap: _save),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Окно блюда: название и состав. from — перенос продукта в блюда.
// ---------------------------------------------------------------------------

class _DishSheet extends StatefulWidget {
  final Dish? dish;
  final Product? from;
  const _DishSheet({this.dish, this.from});
  @override
  State<_DishSheet> createState() => _DishSheetState();
}

class _DishSheetState extends State<_DishSheet> {
  final nameC = TextEditingController();
  List<DishItem> items = [];
  final List<TextEditingController> ingC = [];
  bool busy = false;
  String? msg;

  @override
  void initState() {
    super.initState();
    final d = widget.dish, src = widget.from;
    if (d != null) {
      nameC.text = d.name;
      _setItems([...d.items]);
    } else if (src != null) {
      nameC.text = src.name;
      _setItems([DishItem(src.name, app.portionOf(src), src.per100)]);
    }
  }

  @override
  void dispose() {
    nameC.dispose();
    for (final c in ingC) {
      c.dispose();
    }
    super.dispose();
  }

  void _setItems(List<DishItem> list) {
    for (final c in ingC) {
      c.dispose();
    }
    ingC
      ..clear()
      ..addAll([for (final x in list) TextEditingController(text: fmtNum(x.grams))]);
    items = list;
  }

  void _grams(int i, String v) {
    final g = parseNum(v) ?? 0; // стёрли — веса нет, старое число не остаётся
    setState(() => items[i] = items[i].withGrams(g));
  }

  void _remove(int i) => setState(() {
        items.removeAt(i);
        ingC.removeAt(i).dispose();
      });

  Future<void> _add() async {
    final p = await pickProduct(context);
    if (p == null || !mounted) return;
    setState(() {
      _setItems([...items, DishItem(p.name, app.portionOf(p), p.per100)]);
      msg = null;
    });
  }

  Future<void> _split() async {
    if (app.offline) {
      setState(() => msg = 'Включён офлайн-режим: ИИ недоступен. Выключается в настройках.');
      return;
    }
    if (!app.aiReady) {
      setState(() => msg = 'Сначала вставь ключ ИИ: Профиль → Настройки → ИИ.');
      return;
    }
    final src = widget.from!;
    final g = app.portionOf(src);
    final m = src.at(g);
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      msg = null;
    });
    try {
      final raw = await splitDish(
        cfg: app.aiConfig,
        name: src.name,
        grams: g,
        kcal: m.kcal,
        p: m.p,
        f: m.f,
        c: m.c,
        saved: {
          for (final x in app.me.products)
            if (x.name.toLowerCase() != src.name.toLowerCase()) x.name: app.portionOf(x),
        },
      );
      if (!mounted) return;
      final list = <DishItem>[
        for (final it in raw)
          () {
            // продукт из «моих» — с его КБЖУ, а не с оценкой ИИ
            final pr = it.saved == null ? null : app.productNamed(it.saved!);
            if (pr != null) return DishItem(pr.name, it.grams > 0 ? it.grams : app.portionOf(pr), pr.per100);
            final own = Macros(it.kcal, it.p, it.f, it.c);
            return it.grams > 0 ? DishItem(it.name, it.grams, own * (100 / it.grams)) : DishItem(it.name, 100, own);
          }(),
      ];
      setState(() => _setItems(list));
    } on AiException catch (e) {
      if (mounted) setState(() => msg = e.message);
    } on SocketException {
      if (mounted) setState(() => msg = 'Нет интернета.');
    } catch (e) {
      if (mounted) setState(() => msg = 'Ошибка: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _save() async {
    final name = nameC.text.trim();
    if (name.isEmpty) {
      setState(() => msg = 'Впиши название');
      return;
    }
    if (items.isEmpty) {
      setState(() => msg = 'Добавь хотя бы один продукт');
      return;
    }
    if (items.any((x) => x.grams <= 0)) {
      setState(() => msg = 'Впиши вес у каждого продукта');
      return;
    }
    final other = app.me.dishes
        .where((x) => x.id != widget.dish?.id && x.name.toLowerCase() == name.toLowerCase())
        .firstOrNull;
    if (other != null) {
      if (!await confirmReplace(context, other.name) || !mounted) return;
    }
    final src = widget.from;
    if (src != null) {
      final ok = await showAppDialog<bool>(
        context,
        icon: Icons.restaurant_menu,
        title: '«${src.name}» станет блюдом и пропадёт из продуктов.',
        actions: const [DlgAction('Отмена', false), DlgAction('Перенести', true, kind: DlgKind.primary)],
      );
      if (ok != true || !mounted) return;
      app.productToDish(src.name, Dish(id: newId(), name: name, items: [...items]));
    } else {
      app.upsertDish(Dish(id: widget.dish?.id ?? newId(), name: name, items: [...items]));
    }
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final d = widget.dish!;
    if (!await _confirmDeleteDish(context, d.name) || !mounted) return;
    app.deleteDish(d.id);
    Navigator.pop(context);
  }

  Widget _smallBtn(Look look, IconData icon, String label, VoidCallback? onTap, {bool accent = false}) => Expanded(
        child: Material(
          color: accent ? look.accent.withAlpha(look.dark ? 46 : 36) : look.card2,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: SizedBox(
              height: 44,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 18, color: accent ? look.accentFg : look.text),
                const SizedBox(width: 6),
                Text(label, style: TextStyle(fontWeight: FontWeight.w600, color: accent ? look.accentFg : look.text)),
              ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final m = items.fold(Macros.zero, (s, x) => s + x.macros);
    final g = items.fold(0.0, (s, x) => s + x.grams);
    TextStyle st(Color c) => TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c);
    return SheetFrame(
      title: widget.dish?.name ?? widget.from?.name ?? 'Новое блюдо',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(controller: nameC, textCapitalization: TextCapitalization.sentences, decoration: deco(context, 'Название')),
          if (widget.from != null) ...[
            const SizedBox(height: 10),
            Row(children: [
              _smallBtn(look, Icons.auto_awesome, 'Разбить с ИИ', busy ? null : _split, accent: true),
              const SizedBox(width: 10),
              _smallBtn(look, Icons.edit_outlined, 'Вручную', busy ? null : () => setState(() => _setItems([]))),
            ]),
            if (busy)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: LinearProgressIndicator(minHeight: 3),
              ),
          ],
          const SizedBox(height: 10),
          IngredientsCard(items: items, controllers: ingC, onGrams: _grams, onRemove: _remove, onAdd: _add),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(children: [
              Text('${fmtNum(g)} г · ${f0(m.kcal)} ккал', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              const Spacer(),
              Text('Б ${fmtNum(m.p)}', style: st(look.prot)),
              const SizedBox(width: 10),
              Text('Ж ${fmtNum(m.f)}', style: st(look.fat)),
              const SizedBox(width: 10),
              Text('У ${fmtNum(m.c)}', style: st(look.carb)),
            ]),
          ),
          if (widget.dish != null && items.isNotEmpty) ...[
            const SizedBox(height: 6),
            SaveAsProductsButton(
              onTap: () => showSaveAsProducts(context, [for (final x in items) ProductDraft.fromItem(x)]),
            ),
          ],
          if (msg != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(msg!, style: TextStyle(color: errorColor(context), fontSize: 13)),
            ),
          if (widget.dish != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _delete,
                  style: TextButton.styleFrom(foregroundColor: _red),
                  child: const Text('Удалить'),
                ),
              ),
            ),
          const SizedBox(height: 12),
          PillButton(label: 'Сохранить', kind: DlgKind.primary, onTap: busy ? null : _save),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// «Сохранить как продукты»: позиции блюда копируются в продукты
// ---------------------------------------------------------------------------

/// Позиция блюда для сохранения в продукты. per100 == null — веса нет, посчитать нельзя.
class ProductDraft {
  final String name;
  final double grams;
  final Macros? per100;
  const ProductDraft(this.name, this.grams, this.per100);

  factory ProductDraft.fromItem(DishItem x) => ProductDraft(x.name, x.grams, x.grams > 0 ? x.per100 : null);
}

/// Блюдо не меняется, в дневник ничего не добавляется — только новые продукты.
Future<void> showSaveAsProducts(BuildContext context, List<ProductDraft> items) =>
    showSheet<void>(context, (_) => _SaveProductsSheet(items: items));

enum _Saved { added, exists }

class _SaveProductsSheet extends StatefulWidget {
  final List<ProductDraft> items;
  const _SaveProductsSheet({required this.items});
  @override
  State<_SaveProductsSheet> createState() => _SaveProductsSheetState();
}

class _SaveProductsSheetState extends State<_SaveProductsSheet> {
  late final Set<int> on = {
    for (var i = 0; i < widget.items.length; i++)
      if (widget.items[i].per100 != null) i,
  };
  Map<int, _Saved>? done; // итог после «Сохранить»

  Product _product(ProductDraft d, String name) {
    final m = d.per100!;
    return Product(name: name, kcal: m.kcal, p: m.p, f: m.f, c: m.c, portion: d.grams);
  }

  void _save() {
    HapticFeedback.lightImpact();
    final res = <int, _Saved>{};
    for (var i = 0; i < widget.items.length; i++) {
      if (!on.contains(i)) continue;
      final d = widget.items[i];
      // уже есть — пропускаем, его КБЖУ не трогаем
      if (app.productNamed(d.name) != null) {
        res[i] = _Saved.exists;
      } else {
        app.upsertProduct(_product(d, d.name.trim()));
        res[i] = _Saved.added;
      }
    }
    setState(() => done = res);
  }

  /// Дубль вручную: своё название, занятое не принимаем.
  Future<void> _addAnyway(int i) async {
    final d = widget.items[i];
    var initial = '${d.name.trim()} 2';
    var title = 'Название продукта';
    while (true) {
      final n = await askText(context, title, initial: initial);
      if (n == null || n.isEmpty || !mounted) return;
      if (app.productNamed(n) == null) {
        app.upsertProduct(_product(d, n));
        HapticFeedback.lightImpact();
        setState(() => done![i] = _Saved.added);
        return;
      }
      initial = n;
      title = 'Такое название уже есть';
    }
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final res = done;
    final rows = <Widget>[];
    for (var i = 0; i < widget.items.length; i++) {
      final d = widget.items[i];
      final noWeight = d.per100 == null;
      if (res == null) {
        rows.add(InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: noWeight
              ? null
              : () => setState(() {
                    HapticFeedback.selectionClick();
                    on.contains(i) ? on.remove(i) : on.add(i);
                  }),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            child: Row(children: [
              Icon(
                on.contains(i) ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                color: on.contains(i) ? look.accentFg : look.muted.withAlpha(noWeight ? 90 : 255),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(d.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, color: noWeight ? look.muted : look.text)),
              ),
              Text(noWeight ? 'нет веса' : '${fmtNum(d.grams)} г', style: TextStyle(color: look.muted)),
            ]),
          ),
        ));
      } else {
        final s = res[i];
        rows.add(Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: Text(d.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, color: s == null ? look.muted : look.text)),
              ),
              Text(
                switch (s) { _Saved.added => 'Добавлено', _Saved.exists => 'Уже есть', null => '—' },
                style: TextStyle(color: s == _Saved.added ? look.accentFg : look.muted, fontWeight: FontWeight.w600),
              ),
            ]),
            if (s == _Saved.exists)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => _addAnyway(i),
                  style: TextButton.styleFrom(
                    foregroundColor: look.accentFg,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    minimumSize: const Size(0, 32),
                  ),
                  child: const Text('Добавить всё равно'),
                ),
              ),
          ]),
        ));
      }
    }
    return SheetFrame(
      title: 'Сохранить как продукты',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...rows,
          const SizedBox(height: 14),
          res == null
              ? PillButton(label: 'Сохранить (${on.length})', kind: DlgKind.primary, onTap: on.isEmpty ? null : _save)
              : PillButton(label: 'Готово', kind: DlgKind.primary, onTap: () => Navigator.pop(context)),
        ],
      ),
    );
  }
}

/// Кнопка «Сохранить как продукты» для окон блюда.
class SaveAsProductsButton extends StatelessWidget {
  final VoidCallback? onTap;
  const SaveAsProductsButton({super.key, this.onTap});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: onTap,
        icon: const Icon(Icons.playlist_add_rounded, size: 20),
        label: const Text('Сохранить как продукты'),
        style: TextButton.styleFrom(foregroundColor: look.accentFg, padding: const EdgeInsets.symmetric(horizontal: 4)),
      ),
    );
  }
}
