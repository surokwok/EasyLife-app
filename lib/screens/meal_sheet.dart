import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path_provider/path_provider.dart';

import '../ai.dart';
import '../models.dart';
import '../off_api.dart';
import '../speech.dart';
import '../state.dart';
import '../ui.dart';
import 'camera_screen.dart';
import 'menu.dart';

Future<void> showMealSheet(BuildContext context, {required String date, Entry? entry, Dish? preset}) async {
  // В закрытый день новое блюдо — только после подтверждения.
  if (entry == null && app.isClosed(date) && !await confirmClosedAdd(context, date)) return;
  if (!context.mounted) return;
  // тянуть вниз нельзя: закрытие только с вопросом о несохранённых изменениях
  await showSheet<void>(context, (_) => MealSheet(date: date, entry: entry, preset: preset, closedOk: entry == null ? date : null), enableDrag: false);
}

/// Предупреждение: день закрыт. true — всё равно добавить (день закроется снова).
Future<bool> confirmClosedAdd(BuildContext context, String date) async {
  final r = await showAppDialog<bool>(
    context,
    icon: Icons.lock_outline,
    title: 'День закрыт',
    text: '${relDay(parseKey(date))} уже закрыт и учтён в статистике.\n'
        'Добавить блюдо всё равно?\n'
        'После добавления день сразу закроется снова.',
    actions: const [DlgAction('Отмена', false), DlgAction('Добавить', true, kind: DlgKind.primary)],
  );
  return r ?? false;
}

String _hhmm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Окно «Добавить блюдо» / «Итог за день».
class MealSheet extends StatefulWidget {
  final String date;
  final Entry? entry;
  final String? closedOk; // день, для которого добавление в закрытый день уже подтверждено
  final Dish? preset; // заготовка из совета «Что съесть»
  const MealSheet({super.key, required this.date, this.entry, this.closedOk, this.preset});
  @override
  State<MealSheet> createState() => _MealSheetState();
}

class _MealSheetState extends State<MealSheet> {
  late String date;
  int mode = 0; // 0 — приём пищи, 1 — итог за день
  String title = '';
  String? time;
  String? photo;
  Macros? per100; // КБЖУ на 100 г выбранного продукта
  bool saveProd = false; // «Запомнить продукт» — по умолчанию выключен
  List<DishItem>? ing; // состав блюда (выбрано «моё блюдо» или собирается из продуктов)
  final List<TextEditingController> ingC = [];
  List<double> ingBase = []; // веса, от которых считается смена общего веса
  Dish? dish; // выбранное «моё блюдо»
  bool updateDish = false, saveDish = false;
  final gramsC = TextEditingController();
  final kcalC = TextEditingController();
  final pC = TextEditingController();
  final fC = TextEditingController();
  final cC = TextEditingController();
  final noteC = _DictController();
  final _noteFocus = FocusNode();
  SpeechInput? _speech;
  String? _speechMode;
  bool _dictating = false; // идёт диктовка в «Подпись»
  bool _speechWait = false; // запись остановлена, ИИ расшифровывает
  String _dictBase = ''; // текст поля до текущей фразы
  String? speechMsg; // причина, если диктовка не началась (снэкбар под окном не виден)
  TextEditingController? _titleCtrl;
  bool aiBusy = false;
  AiMeal? ai;
  String? aiError;
  String? searchMsg; // подсказка под «Найти КБЖУ в базе»: снэкбар под окном не виден
  String? saveMsg;
  final List<String> labels = []; // фото этикеток: только для ИИ, не сохраняются
  final scroll = ScrollController();
  bool showFloat = false;
  late String _initial; // состояние при открытии — чтобы понять, есть ли несохранённые изменения

  bool get isTotal => mode == 1;
  bool get editing => widget.entry != null;

  @override
  void initState() {
    super.initState();
    date = widget.date;
    final e = widget.entry;
    if (e != null) {
      mode = e.isTotal ? 1 : 0;
      title = e.isTotal ? '' : e.title;
      time = e.time;
      photo = e.photo;
      gramsC.text = e.grams == null ? '' : fmtNum(e.grams!);
      kcalC.text = fmtNum(e.kcal);
      pC.text = fmtNum(e.p);
      fC.text = fmtNum(e.f);
      cC.text = fmtNum(e.c);
      noteC.text = e.note;
    }
    final pr = widget.preset;
    if (pr != null && e == null) _applyPreset(pr);
    _initial = _snapshot();
  }

  @override
  void dispose() {
    _speech?.cancel();
    _noteFocus.dispose();
    for (final c in [gramsC, kcalC, pC, fC, cC, noteC]) {
      c.dispose();
    }
    scroll.dispose();
    for (final c in ingC) {
      c.dispose();
    }
    for (final l in labels) {
      _dropTemp(l);
    }
    super.dispose();
  }

  /// Начали исправлять — прежние красные сообщения больше не нужны.
  void _clearErrors() => saveMsg = searchMsg = speechMsg = aiError = null;

  void _recalc() {
    final g = parseNum(gramsC.text);
    final b = per100;
    if (b == null || g == null || g <= 0) return;
    final m = b * (g / 100);
    kcalC.text = fmtNum(m.kcal);
    pC.text = fmtNum(m.p);
    fC.text = fmtNum(m.f);
    cC.text = fmtNum(m.c);
  }

  void _pickProduct(Product p) {
    setState(() {
      _clearErrors();
      _setIng(null);
      dish = null;
      per100 = p.per100;
      title = p.name;
      _titleCtrl?.text = p.name;
      gramsC.text = fmtNum(app.portionOf(p));
      _recalc();
    });
  }

  /// Заготовка из совета: моё блюдо, один продукт или новый состав.
  void _applyPreset(Dish d) {
    title = d.name;
    saveProd = false;
    for (final x in app.me.dishes) {
      if (x.id == d.id) {
        dish = x;
        _setIng([...x.items]);
        return;
      }
    }
    if (d.items.length == 1) {
      final it = d.items.first;
      per100 = it.per100;
      gramsC.text = fmtNum(it.grams);
      _recalc();
      return;
    }
    _setIng([...d.items]);
  }

  void _pickOption(Object o) => o is Dish ? _pickDish(o) : _pickProduct(o as Product);

  void _pickDish(Dish d) {
    setState(() {
      _clearErrors();
      dish = d;
      per100 = null;
      saveProd = false;
      updateDish = false;
      title = d.name;
      _titleCtrl?.text = d.name;
      _setIng([...d.items]);
    });
  }

  /// Новый состав: пересоздаёт поля веса и пересчитывает итог.
  void _setIng(List<DishItem>? items) {
    for (final c in ingC) {
      c.dispose();
    }
    ingC.clear();
    ing = items;
    _rebaseIng();
    if (items == null) return;
    for (final x in items) {
      ingC.add(TextEditingController(text: fmtNum(x.grams)));
    }
    _fromIng();
  }

  /// Итог из состава: вес и КБЖУ.
  void _fromIng() {
    final list = ing;
    if (list == null) return;
    final m = list.fold(Macros.zero, (s, x) => s + x.macros);
    final g = list.fold(0.0, (s, x) => s + x.grams);
    gramsC.text = g > 0 ? fmtNum(g) : '';
    kcalC.text = fmtNum(m.kcal);
    pC.text = fmtNum(m.p);
    fC.text = fmtNum(m.f);
    cC.text = fmtNum(m.c);
  }

  void _ingGrams(int i, String v) {
    if (ing == null) return;
    final g = parseNum(v) ?? 0; // стёрли — веса нет, старое число не остаётся
    setState(() {
      _clearErrors();
      ing![i] = ing![i].withGrams(g);
      _rebaseIng();
      _fromIng();
    });
  }

  /// Пока набирают общий вес, эти веса не меняются, иначе пропорции
  /// сбиваются из-за округления на каждой цифре.
  void _rebaseIng() => ingBase = [for (final x in ing ?? const <DishItem>[]) x.grams];

  /// Общий вес блюда поменяли — все продукты меняются пропорционально.
  void _scaleIng() {
    final list = ing;
    final g = parseNum(gramsC.text);
    final old = ingBase.fold(0.0, (s, x) => s + x);
    if (list == null || g == null || g <= 0 || old <= 0) return;
    final k = g / old;
    for (var i = 0; i < list.length; i++) {
      list[i] = list[i].withGrams((ingBase[i] * k * 10).round() / 10);
      ingC[i].text = fmtNum(list[i].grams);
    }
    final m = list.fold(Macros.zero, (s, x) => s + x.macros);
    kcalC.text = fmtNum(m.kcal);
    pC.text = fmtNum(m.p);
    fC.text = fmtNum(m.f);
    cC.text = fmtNum(m.c);
  }

  void _removeIng(int i) {
    setState(() {
      ing!.removeAt(i);
      ingC.removeAt(i).dispose();
      _rebaseIng();
      _fromIng();
    });
  }

  Future<void> _addIng() async {
    if (app.me.products.isEmpty) {
      setState(() => saveMsg = 'Сначала сохрани продукты: включи «Запомнить продукт» при добавлении блюда.');
      return;
    }
    final p = await pickProduct(context);
    if (p == null || !mounted) return;
    setState(() {
      _clearErrors();
      final list = [...?ing, DishItem(p.name, app.portionOf(p), p.per100)];
      _setIng(list);
      per100 = null;
      saveProd = false;
      if (dish == null) saveDish = true;
    });
  }

  /// Распознанное ИИ — в состав блюда, чтобы его запомнить.
  void _ingFromAi() {
    final res = ai;
    if (res == null) return;
    _setIng([
      for (final it in res.items)
        it.grams > 0
            ? DishItem(it.name, it.grams, Macros(it.kcal, it.p, it.f, it.c) * (100 / it.grams))
            : DishItem(it.name, 100, Macros(it.kcal, it.p, it.f, it.c)),
    ]);
  }

  /// Позиции для «Сохранить как продукты»: состав с поправленными весами, иначе ответ ИИ.
  List<ProductDraft> _productDrafts() {
    final list = ing;
    if (list != null) return [for (final x in list) ProductDraft.fromItem(x)];
    return [
      for (final it in ai!.items)
        ProductDraft(it.name, it.grams, it.grams > 0 ? Macros(it.kcal, it.p, it.f, it.c) * (100 / it.grams) : null),
    ];
  }

  Future<void> _online() async {
    if (app.offline) {
      setState(() => searchMsg = 'Включён офлайн-режим: поиск недоступен. Впиши КБЖУ вручную или выключи офлайн в настройках.');
      return;
    }
    if (title.trim().isEmpty) {
      setState(() => searchMsg = 'Сначала впиши название продукта.');
      return;
    }
    setState(() => searchMsg = null);
    final r = await showDialog<Object>(context: context, builder: (_) => _SearchDialog(query: title.trim()));
    if (r is Product) _pickProduct(r);
    if (r == _askAi) {
      // База не помогла: считаем через ИИ по названию блюда.
      if (noteC.text.trim().isEmpty) noteC.text = title.trim();
      await _recognize();
    }
  }

  // ---------- диктовка в «Подпись» ----------

  Future<void> _startDictation() async {
    if (_dictating) return;
    if (_speechWait) return;
    final mode = app.speechModeLive;
    if (mode == 'ai' && app.offline) {
      setState(() => speechMsg = 'Включён офлайн-режим');
      return;
    }
    if (mode == 'ai' && !app.aiReady) {
      setState(() => speechMsg = 'Сначала вставь ключ ИИ: Профиль → Настройки → ИИ.');
      return;
    }
    HapticFeedback.lightImpact();
    setState(() => speechMsg = null);
    if (_speech == null || _speechMode != mode) {
      _speech?.cancel();
      _speech = speechInputFor(mode, aiConfig: () => app.aiConfig);
      _speechMode = mode;
    }
    final sp = _speech!;
    _dictBase = noteC.text;
    final err = await sp.start(onText: _onSpeechText, onError: _onSpeechError);
    if (!mounted) return;
    if (err != null) {
      setState(() => speechMsg = err);
      return;
    }
    setState(() => _dictating = true);
    noteC.selection = TextSelection.collapsed(offset: noteC.text.length);
    // фокус — после перестройки, когда поле уже «только чтение»: иначе мелькнёт клавиатура
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _dictating) _noteFocus.requestFocus();
    });
  }

  /// Остановить и дождаться последних слов. Текст остаётся в поле.
  Future<void> _stopDictation() async {
    if (!_dictating || _speechWait) return;
    HapticFeedback.lightImpact();
    // ИИ расшифровывает после остановки — пока ждём, в поле крутилка
    final wait = _speech?.live == false;
    if (wait) setState(() => _speechWait = true);
    await _speech?.stop();
    if (!mounted) return;
    if (wait) _speechWait = false;
    _endDictation();
  }

  void _endDictation() {
    _noteFocus.unfocus();
    setState(() {
      _dictating = false;
      noteC.greyFrom = null;
    });
  }

  void _onSpeechError(String message) {
    if (!mounted) return;
    _endDictation();
    setState(() => speechMsg = message);
  }

  /// Новый текст всегда дописывается в конец, уже написанное не трогаем.
  void _onSpeechText(String text, bool isFinal) {
    if (!mounted) return;
    final base = _dictBase;
    final t = text.trim();
    final sep = base.isEmpty || t.isEmpty || RegExp(r'\s$').hasMatch(base) ? '' : ' ';
    final full = '$base$sep$t';
    int? grey;
    if (isFinal) {
      _dictBase = full;
    } else if (t.isNotEmpty) {
      // ещё не распознанное слово — последнее во фразе
      final start = base.length + sep.length;
      final last = full.lastIndexOf(' ') + 1;
      grey = last > start ? last : start;
    }
    noteC.greyFrom = grey;
    noteC.value = TextEditingValue(text: full, selection: TextSelection.collapsed(offset: full.length));
    setState(() {});
  }

  Future<void> _recognize() async {
    if (_dictating) {
      // сначала дописываем последние слова — на кнопке уже крутилка
      setState(() => aiBusy = true);
      await _stopDictation();
      if (!mounted) return;
      setState(() => aiBusy = false);
    }
    if (app.offline) {
      setState(() => aiError = 'Включён офлайн-режим: распознавание недоступно. Выключается в настройках.');
      return;
    }
    if (!app.aiReady) {
      setState(() => aiError = 'Сначала вставь ключ ИИ: Профиль → Настройки → ИИ.');
      return;
    }
    if (photo == null && labels.isEmpty && noteC.text.trim().isEmpty) {
      setState(() => aiError = 'Добавь фото, этикетку или подпись с продуктами.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      aiBusy = true;
      aiError = null;
    });
    try {
      final raw = await recognizeMeal(
        cfg: app.aiConfig,
        photoPath: photo == null ? null : app.photoFile(photo!),
        labelPaths: [...labels],
        caption: noteC.text,
        title: title,
        saved: {for (final x in app.me.products) x.name: app.portionOf(x)},
      );
      if (!mounted) return;
      // продукты из «моих» — с их КБЖУ, а не с оценкой ИИ
      final res = AiMeal(raw.title, [
        for (final it in raw.items)
          () {
            final pr = it.saved == null ? null : app.productNamed(it.saved!);
            if (pr == null) return it;
            final g = it.grams > 0 ? it.grams : app.portionOf(pr);
            final m = pr.at(g);
            return AiItem(it.name, g, m.kcal, m.p, m.f, m.c, it.fromUser || it.grams <= 0, pr.name);
          }(),
      ], raw.comment);
      setState(() {
        ai = res;
        dish = null;
        saveDish = false;
        _setIng(null);
        per100 = null;
        saveProd = false;
        title = res.title;
        _titleCtrl?.text = res.title;
        gramsC.text = res.grams > 0 ? fmtNum(res.grams) : '';
        kcalC.text = fmtNum(res.kcal);
        pC.text = fmtNum(res.p);
        fC.text = fmtNum(res.f);
        cC.text = fmtNum(res.c);
      });
    } on AiException catch (e) {
      if (mounted) setState(() => aiError = e.message);
    } on SocketException {
      if (mounted) setState(() => aiError = 'Нет интернета.');
    } catch (e) {
      if (mounted) setState(() => aiError = 'Ошибка: $e');
    } finally {
      if (mounted) setState(() => aiBusy = false);
    }
  }

  /// Ошибка ИИ и разбор по продуктам под кнопкой «Распознать».
  Widget _aiResult(Look look) {
    final res = ai;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (aiError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(aiError!, style: TextStyle(color: errorColor(context), fontSize: 13)),
          ),
        if (res != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: look.card2, borderRadius: BorderRadius.circular(16)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final it in res.items)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Expanded(child: Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                        if (it.saved != null)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Tooltip(message: 'Из моих продуктов', child: Icon(Icons.bookmark, size: 15, color: look.accentFg)),
                          ),
                        Text('${fmtNum(it.grams)} г', style: TextStyle(color: it.fromUser ? look.text : look.muted)),
                        if (!it.fromUser) Text(' ≈', style: TextStyle(color: look.muted)),
                        const SizedBox(width: 10),
                        SizedBox(width: 64, child: Text('${f0(it.kcal)} ккал', textAlign: TextAlign.right, style: TextStyle(color: look.muted))),
                      ],
                    ),
                  ),
                if (res.comment.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(res.comment, style: TextStyle(color: look.muted, fontSize: 12, height: 1.35)),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('≈ — вес оценён по фото. Проверь цифры ниже и поправь, если нужно.',
                      style: TextStyle(color: look.muted, fontSize: 12)),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _pickDate() async {
    final r = await pickDate(context, parseKey(date), title: 'Дата приёма пищи');
    if (r != null) setState(() => date = dkey(r));
  }

  Future<void> _pickTime() async {
    final now = TimeOfDay.now();
    final cur = time == null
        ? now
        : TimeOfDay(hour: int.parse(time!.split(':')[0]), minute: int.parse(time!.split(':')[1]));
    final r = await showTimePicker(context: context, initialTime: cur);
    if (r != null) setState(() => time = _hhmm(r));
  }

  Future<void> _save() async {
    if (!isTotal && ing != null && ing!.isEmpty) {
      setState(() => saveMsg = 'Добавь хотя бы один продукт.');
      return;
    }
    if (!isTotal && ing != null && ing!.any((x) => x.grams <= 0)) {
      setState(() => saveMsg = 'Впиши вес у каждого продукта.');
      return;
    }
    final p = parseNum(pC.text) ?? 0;
    final f = parseNum(fC.text) ?? 0;
    final c = parseNum(cC.text) ?? 0;
    var kcal = parseNum(kcalC.text);
    if (kcal == null && (p > 0 || f > 0 || c > 0)) kcal = 4 * p + 9 * f + 4 * c;
    if (kcal == null) {
      setState(() => saveMsg = 'Впиши калории или хотя бы белки, жиры и углеводы.');
      return;
    }
    // итог не больше суммы блюд ничего не добавил бы и пропал бы с экрана
    final known = app.dayView(date).known.kcal;
    if (isTotal && known > 0 && kcal.round() <= known.round()) {
      setState(() => saveMsg = 'Блюда за день уже дают ${f0(known)} ккал. Итог должен быть больше.');
      return;
    }
    // Дату могли сменить на другой закрытый день — спрашиваем ещё раз.
    final wasClosed = !editing && app.isClosed(date);
    if (wasClosed && widget.closedOk != date && !await confirmClosedAdd(context, date)) return;
    if (!mounted) return;
    final t = title.trim();
    final g = isTotal ? null : parseNum(gramsC.text);
    final e = Entry(
      id: widget.entry?.id ?? newId(),
      date: date,
      kind: isTotal ? Entry.total : Entry.meal,
      title: isTotal ? 'Итог за день' : (t.isEmpty ? 'Неизвестный приём пищи' : t),
      note: noteC.text.trim(),
      time: isTotal ? null : time,
      kcal: kcal,
      p: p,
      f: f,
      c: c,
      grams: (g != null && g > 0) ? g : null,
      photo: isTotal ? null : photo,
      pos: widget.entry?.date == date ? widget.entry?.pos : null, // место в списке дня сохраняем
    );
    final list = ing;
    // блюдо с таким названием уже есть — заменяем только с согласия
    if (!isTotal && list != null && list.isNotEmpty && (dish != null ? updateDish : saveDish)) {
      final other = app.dishClash(t.isEmpty ? 'Моё блюдо' : t, dish?.id);
      if (other != null && (!await confirmReplace(context, other.name) || !mounted)) return;
    }
    if (!isTotal && list != null && list.isNotEmpty) {
      final name = t.isEmpty ? 'Моё блюдо' : t;
      if (dish != null && updateDish) {
        app.upsertDish(Dish(id: dish!.id, name: name, items: [...list]));
      } else if (dish == null && saveDish) {
        app.upsertDish(Dish(id: newId(), name: name, items: [...list]));
      }
    } else if (!isTotal && saveProd && t.isNotEmpty && e.grams != null) {
      final k = 100 / e.grams!;
      app.upsertProduct(Product(name: t, kcal: kcal * k, p: p * k, f: f * k, c: c * k, portion: e.grams));
    }
    app.saveEntry(e);
    // закрываем день обратно, только если он открылся: иначе подпись менялась бы на «закрыт вручную»
    if (wasClosed && !app.isClosed(date)) app.setClosed(date, true);
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    if (await confirm(context, editing && widget.entry!.isTotal ? 'Удалить итог за день?' : 'Удалить эту запись?')) {
      app.deleteEntry(widget.entry!.id);
      if (mounted) Navigator.pop(context);
    }
  }

  Widget _box(TextEditingController c, String label, double max) => Expanded(
        child: TextField(
          controller: c,
          textAlign: TextAlign.center,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [MaxNumberFormatter(max)],
          decoration: deco(context, label).copyWith(contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14)),
          onChanged: (_) => setState(() {
            _clearErrors();
            per100 = null;
          }),
        ),
      );

  // ---------- фото блюда и этикетки ----------

  /// Камера блюда: главное фото и/или этикетки.
  Future<void> _shoot({bool labels = false}) async {
    final shots = await openMealCamera(context, labels: labels);
    if (shots == null || shots.isEmpty || !mounted) return;
    if (shots.dish != null) {
      final rel = await app.savePhoto(XFile(shots.dish!));
      _dropTemp(shots.dish!);
      if (mounted) {
        setState(() {
          _clearErrors();
          photo = rel;
        });
      }
    }
    if (shots.labels.isNotEmpty) await _addLabels(shots.labels);
  }

  /// Этикетки живут только пока открыт экран: сжимаем во временную папку, после закрытия удаляем.
  Future<void> _addLabels(List<String> paths) async {
    final dir = await getTemporaryDirectory();
    final out = <String>[];
    for (var i = 0; i < paths.length; i++) {
      final target = '${dir.path}/lbl_${DateTime.now().microsecondsSinceEpoch}_$i.jpg';
      try {
        final f = await FlutterImageCompress.compressAndGetFile(paths[i], target,
            minWidth: 1600, minHeight: 1600, quality: 85, format: CompressFormat.jpeg);
        if (f == null) throw Exception();
      } catch (_) {
        await File(paths[i]).copy(target);
      }
      out.add(target);
      _dropTemp(paths[i]);
    }
    if (mounted) {
      setState(() {
        _clearErrors();
        labels.addAll(out);
      });
    }
  }

  /// Удаляет только наши временные файлы (обрезанные снимки), не трогая фото из галереи.
  void _dropTemp(String path) {
    final name = path.split(Platform.pathSeparator).last;
    if (name.startsWith('sq_') || name.startsWith('lbl_')) {
      try {
        File(path).deleteSync();
      } catch (_) {}
    }
  }

  void _removeLabel(String p) {
    setState(() => labels.remove(p));
    _dropTemp(p);
  }

  /// Крупный просмотр этикетки (только когда она стоит вместо фото блюда).
  void _zoomLabel(String p) {
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Закрыть',
      barrierColor: Colors.black.withAlpha(235),
      pageBuilder: (ctx, _, __) => GestureDetector(
        onTap: () => Navigator.pop(ctx),
        child: InteractiveViewer(maxScale: 5, child: Center(child: Image.file(File(p)))),
      ),
    );
  }

  String get _recogHint {
    final n = labels.length;
    final l = n == 0 ? '' : '$n ${plural(n, 'этикетка', 'этикетки', 'этикеток')}';
    if (photo != null && n > 0) return 'фото + $l';
    if (photo != null) return 'по фото';
    if (n > 0) return l;
    return 'фото или подпись';
  }

  Widget _glassBtn(IconData icon, VoidCallback onTap, String tip) => Tooltip(
        message: tip,
        child: Material(
          color: Colors.black.withAlpha(120),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 38, height: 38, child: Icon(icon, color: Colors.white, size: 19)),
          ),
        ),
      );

  Widget _hero(Look look) {
    if (photo == null && labels.isEmpty) {
      Widget tile(IconData icon, String text, VoidCallback onTap, {bool main = false}) => Expanded(
            flex: main ? 7 : 5,
            child: Material(
              color: main ? look.card2 : Colors.transparent,
              borderRadius: BorderRadius.circular(22),
              child: InkWell(
                borderRadius: BorderRadius.circular(22),
                onTap: onTap,
                child: Container(
                  height: 124,
                  decoration: main
                      ? null
                      : BoxDecoration(borderRadius: BorderRadius.circular(22), border: Border.all(color: look.muted.withAlpha(140), width: 1.5)),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: main ? look.accent : look.card2),
                        child: Icon(icon, color: main ? look.onAccent : look.accentFg, size: 24),
                      ),
                      const SizedBox(height: 8),
                      Text(text, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                    ],
                  ),
                ),
              ),
            ),
          );
      return Row(children: [
        tile(Icons.photo_camera_outlined, 'Фото блюда', () => _shoot(), main: true),
        const SizedBox(width: 10),
        tile(Icons.receipt_long_outlined, 'Этикетка', () => _shoot(labels: true)),
      ]);
    }
    final asLabel = photo == null; // фото блюда нет — вместо него первая этикетка
    return AspectRatio(
      aspectRatio: 1,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(mealFrameRadius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (asLabel)
              GestureDetector(
                onTap: () => _zoomLabel(labels.first),
                child: Image.file(File(labels.first), fit: BoxFit.cover, cacheWidth: 1000, gaplessPlayback: true),
              )
            else
              PhotoLarge(path: photo!),
            if (asLabel)
              Positioned(
                left: 10,
                top: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: Colors.black.withAlpha(140), borderRadius: BorderRadius.circular(12)),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.receipt_long_outlined, size: 15, color: Colors.white),
                      SizedBox(width: 5),
                      Text('Этикетка', style: TextStyle(color: Colors.white, fontSize: 12.5)),
                    ],
                  ),
                ),
              )
            else
              Positioned(
                right: 10,
                top: 10,
                child: Row(children: [
                  _glassBtn(Icons.photo_camera_outlined, () => _shoot(), 'Переснять'),
                  const SizedBox(width: 8),
                  _glassBtn(Icons.close, () => setState(() => photo = null), 'Убрать фото'),
                ]),
              ),
            if (asLabel)
              Positioned(
                right: 10,
                bottom: 10,
                child: Material(
                  color: look.accent,
                  borderRadius: BorderRadius.circular(19),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(19),
                    onTap: () => _shoot(),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 9, 14, 9),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.photo_camera_outlined, size: 18, color: look.onAccent),
                          const SizedBox(width: 6),
                          Text('Фото блюда', style: TextStyle(color: look.onAccent, fontWeight: FontWeight.w600, fontSize: 13.5)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _labelsRow(Look look) {
    Widget thumb(String p, bool sel) => Padding(
          padding: const EdgeInsets.only(right: 10),
          child: Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: sel ? Border.all(color: look.accent, width: 2) : null,
            ),
            padding: EdgeInsets.all(sel ? 2 : 0),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(sel ? 11 : 14),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.file(File(p), fit: BoxFit.cover, cacheWidth: 200),
                  Positioned(
                    top: 3,
                    right: 3,
                    child: GestureDetector(
                      onTap: () => _removeLabel(p),
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                        child: const Icon(Icons.close, size: 14, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 6),
          child: Row(
            children: [
              const Text('Этикетки', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              const Spacer(),
              Flexible(
                child: Text(photo == null && labels.isNotEmpty ? 'первая показана вместо фото блюда' : 'ИИ прочитает КБЖУ с упаковок',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: look.muted, fontSize: 12)),
              ),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < labels.length; i++) thumb(labels[i], photo == null && i == 0),
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _shoot(labels: true),
                child: Container(
                  width: 62,
                  height: 62,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: look.muted.withAlpha(150), width: 1.5),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add, color: look.accentFg, size: 22),
                      Text('Этикетка', style: TextStyle(color: look.muted, fontSize: 10.5)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------- закрытие без сохранения ----------

  String _snapshot() => [
        mode, title, time, photo, date, labels.length,
        gramsC.text, kcalC.text, pC.text, fC.text, cC.text, noteC.text,
      ].join('|');

  Future<void> _tryClose() async {
    if (_snapshot() == _initial) {
      Navigator.pop(context);
      return;
    }
    final ok = await showAppDialog<bool>(
      context,
      icon: Icons.warning_amber_rounded,
      danger: true,
      title: 'Закрыть без сохранения?',
      text: 'Изменения не сохранятся.',
      actions: const [DlgAction('Остаться', false), DlgAction('Закрыть', true, kind: DlgKind.danger)],
    );
    if (ok == true && mounted) Navigator.pop(context);
  }

  // ---------- плавающая кнопка «Сохранить» ----------

  bool _onScrollMetrics(ScrollMetrics m) {
    // плавает, пока до своего места внизу далеко; докрутил — стоит на месте
    final show = m.maxScrollExtent - m.pixels > 70;
    if (show != showFloat) setState(() => showFloat = show);
    return false;
  }

  Widget _saveButton({bool floating = false}) {
    final look = Look.of(context);
    return Container(
      height: 56,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        boxShadow: floating
            ? [BoxShadow(color: Colors.black.withAlpha(140), blurRadius: 24, offset: const Offset(0, 8))]
            : null,
      ),
      child: Material(
        color: look.accent,
        borderRadius: BorderRadius.circular(28),
        child: InkWell(
          borderRadius: BorderRadius.circular(28),
          onTap: _save,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.check_rounded, color: look.onAccent, size: 22),
              const SizedBox(width: 8),
              Text('Сохранить', style: TextStyle(color: look.onAccent, fontSize: 17, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(IconData icon, String text, VoidCallback onTap, {Widget? trailing}) {
    final look = Look.of(context);
    return Material(
      color: look.card2,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: look.muted),
              const SizedBox(width: 6),
              Text(text, style: const TextStyle(fontSize: 13.5)),
              if (trailing != null) ...[const SizedBox(width: 6), trailing],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final mq = MediaQuery.of(context);
    final keyboard = mq.viewInsets.bottom > 0;
    final dateRow = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _chip(Icons.event_outlined, relDay(parseKey(date)), _pickDate),
        if (!isTotal)
          _chip(
            Icons.schedule,
            time ?? 'Время',
            _pickTime,
            trailing: time == null
                ? null
                : GestureDetector(onTap: () => setState(() => time = null), child: Icon(Icons.close, size: 15, color: look.muted)),
          ),
      ],
    );
    final macros = Row(children: [
      _box(kcalC, 'Ккал', maxMealKcal),
      const SizedBox(width: 8),
      _box(pC, 'Б', maxMealMacro),
      const SizedBox(width: 8),
      _box(fC, 'Ж', maxMealMacro),
      const SizedBox(width: 8),
      _box(cC, 'У', maxMealMacro),
    ]);

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!editing) ...[
          Segmented(labels: const ['Приём пищи', 'Итог за день'], selected: mode, onChanged: (i) => setState(() {
                _clearErrors();
                mode = i;
              })),
          const SizedBox(height: 12),
        ],
        if (isTotal) ...[
          Text(
            'Сумма за весь день. Если за этот день уже есть приёмы пищи, оставшиеся калории '
            'появятся как «Неизвестный приём пищи». Повторный итог заменяет прежний.',
            style: TextStyle(color: look.muted, fontSize: 13, height: 1.35),
          ),
          const SizedBox(height: 12),
          dateRow,
          const SizedBox(height: 12),
          macros,
          const SizedBox(height: 10),
          TextField(controller: noteC, minLines: 2, maxLines: 4, decoration: deco(context, 'Заметка')),
        ],
        if (!isTotal) ...[
          _hero(look),
          const SizedBox(height: 10),
          dateRow,
          if (photo != null || labels.isNotEmpty) ...[
            const SizedBox(height: 12),
            _labelsRow(look),
          ] else
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 8, 2, 0),
              child: Text('Сними блюдо и/или таблицу КБЖУ с упаковки — ИИ посчитает. Или впиши вручную.',
                  style: TextStyle(color: look.muted, fontSize: 12.5, height: 1.35)),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: noteC,
            focusNode: _noteFocus,
            minLines: 1,
            maxLines: 4,
            // во время диктовки клавиатура не нужна, но курсор виден
            readOnly: _dictating,
            showCursor: true,
            onChanged: (_) => setState(_clearErrors),
            decoration: deco(context, 'Подпись', hint: 'что и сколько грамм, если знаешь').copyWith(
              suffixIcon: _speechWait
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : _dictating
                  ? IconButton(onPressed: _stopDictation, icon: const _VoiceWave(), tooltip: 'Остановить')
                  : IconButton(
                      onPressed: aiBusy ? null : _startDictation,
                      icon: Icon(Icons.mic_none_rounded, color: look.muted),
                      tooltip: 'Диктовать',
                    ),
            ),
          ),
          if (speechMsg != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
              child: Text(speechMsg!, style: TextStyle(color: errorColor(context), fontSize: 13)),
            ),
          const SizedBox(height: 10),
          SizedBox(
            height: 48,
            child: OutlinedButton(
              onPressed: aiBusy ? null : _recognize,
              style: OutlinedButton.styleFrom(
                foregroundColor: look.accentFg,
                side: BorderSide(color: look.accentFg.withAlpha(170), width: 1.5),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  aiBusy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.auto_awesome, size: 20),
                  const SizedBox(width: 8),
                  Text(aiBusy ? 'Считаю КБЖУ…' : (ai == null ? 'Распознать КБЖУ' : 'Распознать заново'),
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                  if (!aiBusy) ...[
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text('· $_recogHint',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: look.muted, fontSize: 12)),
                    ),
                  ],
                ],
              ),
            ),
          ),
          _aiResult(look),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _titleField()),
              const SizedBox(width: 10),
              SizedBox(
                width: 108,
                child: TextField(
                  controller: gramsC,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [MaxNumberFormatter(maxMealGrams)],
                  decoration: deco(context, 'Вес', suffix: 'г'),
                  onChanged: (_) => setState(() {
                    _clearErrors();
                    if (ing == null) {
                      _recalc();
                    } else {
                      _scaleIng();
                    }
                  }),
                ),
              ),
            ],
          ),
          if (searchMsg != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
              child: Text(searchMsg!, style: TextStyle(color: errorColor(context), fontSize: 13)),
            ),
          if (ing != null) ...[
            const SizedBox(height: 10),
            _ingCard(look),
          ],
          const SizedBox(height: 10),
          macros,
          if (ing != null && dish != null)
            _switchRow('Обновить рецепт', 'запомнить новый состав и веса', updateDish, (v) => setState(() => updateDish = v), look)
          else if (ing != null)
            _switchRow('Запомнить как блюдо', 'с составом и весами', saveDish, (v) {
              setState(() {
                saveDish = v;
                if (!v && ai != null) _setIng(null); // состав из ИИ больше не нужен
              });
            }, look)
          else ...[
            if (ai != null && ai!.items.length >= 2)
              _switchRow('Запомнить как блюдо', 'с составом и весами', false, (v) {
                setState(() {
                  saveDish = true;
                  saveProd = false;
                  _ingFromAi();
                });
              }, look),
            _switchRow('Запомнить продукт', null, saveProd, (v) => setState(() => saveProd = v), look),
            if (ai == null && !editing)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _addIng,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Собрать блюдо из моих продуктов'),
                  style: TextButton.styleFrom(foregroundColor: look.accentFg, padding: const EdgeInsets.symmetric(horizontal: 4)),
                ),
              ),
          ],
        ],
        if (!isTotal && ai != null && ai!.items.isNotEmpty)
          SaveAsProductsButton(onTap: () => showSaveAsProducts(context, _productDrafts())),
        if (editing && !isTotal && title.trim().isNotEmpty) _tasteRow(look),
        if (saveMsg != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text(saveMsg!, style: TextStyle(color: errorColor(context), fontSize: 13)),
          ),
        const SizedBox(height: 14),
        _saveButton(),
      ],
    );

    final floatOn = showFloat && !keyboard;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _tryClose();
      },
      child: Container(
        constraints: BoxConstraints(maxHeight: mq.size.height - mq.padding.top - 8),
        decoration: BoxDecoration(color: look.card, borderRadius: const BorderRadius.vertical(top: Radius.circular(28))),
        padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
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
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(isTotal ? 'Итог за день' : (editing ? 'Блюдо' : 'Добавить блюдо'),
                        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
                  ),
                  if (editing) IconButton(onPressed: _delete, icon: const Icon(Icons.delete_outline)),
                  IconButton(onPressed: _tryClose, icon: const Icon(Icons.close, size: 26)),
                ],
              ),
            ),
            Flexible(
              child: Stack(
                children: [
                  NotificationListener<ScrollMetricsNotification>(
                    onNotification: (n) => _onScrollMetrics(n.metrics),
                    child: NotificationListener<ScrollNotification>(
                      onNotification: (n) => _onScrollMetrics(n.metrics),
                      child: SingleChildScrollView(
                        controller: scroll,
                        padding: EdgeInsets.fromLTRB(16, 4, 16, 18 + mq.padding.bottom),
                        child: content,
                      ),
                    ),
                  ),
                  // мягкое затемнение под плавающей кнопкой
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      child: AnimatedOpacity(
                        opacity: floatOn ? 1 : 0,
                        duration: const Duration(milliseconds: 180),
                        child: Container(
                          height: 104 + mq.padding.bottom,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [look.card.withAlpha(0), look.card.withAlpha(240)],
                              stops: const [0, 0.6],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 16 + mq.padding.bottom,
                    child: IgnorePointer(
                      ignoring: !floatOn,
                      child: AnimatedSlide(
                        offset: floatOn ? Offset.zero : const Offset(0, 0.4),
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        child: AnimatedOpacity(
                          opacity: floatOn ? 1 : 0,
                          duration: const Duration(milliseconds: 160),
                          child: _saveButton(floating: true),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// «В любимые» / «Не предлагать» для советов «Что съесть».
  Widget _tasteRow(Look look) {
    final k = AppState.foodKey(title);
    final fav = app.foodFav.contains(k), stop = app.foodStop.contains(k);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          TextButton.icon(
            onPressed: () => setState(() => app.setFoodFav(title, !fav)),
            icon: Icon(fav ? Icons.favorite : Icons.favorite_border, size: 18),
            label: Text(fav ? 'В любимых' : 'В любимые'),
            style: TextButton.styleFrom(foregroundColor: fav ? look.accentFg : look.muted),
          ),
          const Spacer(),
          TextButton.icon(
            onPressed: () => setState(() => app.setFoodStop(title, !stop)),
            icon: Icon(stop ? Icons.undo : Icons.block, size: 18),
            label: Text(stop ? 'Снова предлагать' : 'Не предлагать'),
            style: TextButton.styleFrom(foregroundColor: look.muted),
          ),
        ],
      ),
    );
  }

  Widget _switchRow(String text, String? sub, bool value, ValueChanged<bool> onChanged, Look look) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(text, style: TextStyle(color: look.muted, fontSize: 14)),
                  if (sub != null) Text(sub, style: TextStyle(color: look.muted.withAlpha(170), fontSize: 12)),
                ],
              ),
            ),
            AccentSwitch(value: value, onChanged: onChanged),
          ],
        ),
      );

  /// Состав блюда: вес каждого продукта можно поменять (общий блок с «Меню»).
  Widget _ingCard(Look look) =>
      IngredientsCard(items: ing!, controllers: ingC, onGrams: _ingGrams, onRemove: _removeIng, onAdd: _addIng);

  /// Долгое нажатие на блюдо в подсказках: переименовать или удалить.
  Future<void> _dishActions(Dish d) async {
    final a = await showChoiceSheet<String>(context, d.name, const [
      ChoiceItem('rename', 'Переименовать', icon: Icons.edit_outlined),
      ChoiceItem('delete', 'Удалить', icon: Icons.delete_outline, danger: true),
    ]);
    if (!mounted || a == null) return;
    if (a == 'rename') {
      final n = await askText(context, 'Название блюда', initial: d.name);
      if (n != null && n.trim().isNotEmpty) {
        final other = app.dishClash(n, d.id);
        if (other == null) {
          app.renameDish(d.id, n);
        } else if (mounted && await confirmReplace(context, other.name)) {
          app.upsertDish(Dish(id: d.id, name: n.trim(), items: d.items)); // заодно убирает тёзку
        }
        if (!mounted) return;
      }
    } else if (await confirm(context, 'Удалить «${d.name}» из моих блюд?')) {
      app.deleteDish(d.id);
    }
    _refreshOptions();
  }

  /// Обновляем подсказки: меняем текст и возвращаем его обратно.
  void _refreshOptions() {
    final c = _titleCtrl;
    if (c == null) return;
    final v = c.value;
    c.value = v.copyWith(text: '${v.text} ');
    c.value = v;
  }

  /// Поле названия с подсказками «моих продуктов» и лупой — поиск КБЖУ в базе.
  Widget _titleField() => Autocomplete<Object>(
        initialValue: TextEditingValue(text: title),
        displayStringForOption: (o) => o is Dish ? o.name : (o as Product).name,
        optionsBuilder: (v) {
          final q = v.text.trim().toLowerCase();
          if (q.isEmpty) return const Iterable<Object>.empty();
          return <Object>[
            ...app.me.dishes.where((d) => d.name.toLowerCase().contains(q)).take(4),
            ...app.me.products.where((p) => p.name.toLowerCase().contains(q)).take(6),
          ];
        },
        onSelected: _pickOption,
        optionsViewOpenDirection: OptionsViewOpenDirection.up, // под полем клавиатура
        optionsViewBuilder: (ctx, onSelected, options) => _ProductOptions(
          options: options.toList(),
          onSelected: onSelected,
          onDishLong: _dishActions,
          onDelete: (p) async {
            if (!await confirm(context, 'Удалить «${p.name}» из моих продуктов?')) return;
            app.deleteProduct(p.name);
            _refreshOptions();
          },
        ),
        fieldViewBuilder: (ctx, ctrl, focus, submit) {
          _titleCtrl = ctrl;
          return TextField(
            controller: ctrl,
            focusNode: focus,
            decoration: deco(ctx, 'Название').copyWith(
              suffixIcon: IconButton(
                tooltip: 'Найти КБЖУ в базе',
                onPressed: _online,
                icon: Icon(Icons.search, color: Look.of(ctx).accentFg),
              ),
            ),
            onChanged: (v) => setState(() {
              _clearErrors();
              title = v;
              per100 = null;
            }),
          );
        },
      );
}

/// Ответ диалога поиска: «посчитать через ИИ».
const Object _askAi = 'askAi';

/// Подсказки «моих продуктов» с кнопкой удаления.
class _ProductOptions extends StatelessWidget {
  final List<Object> options;
  final AutocompleteOnSelected<Object> onSelected;
  final ValueChanged<Product> onDelete;
  final ValueChanged<Dish> onDishLong;
  const _ProductOptions({required this.options, required this.onSelected, required this.onDelete, required this.onDishLong});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Align(
      alignment: Alignment.bottomLeft,
      child: Material(
        color: look.card2,
        elevation: 6,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: 300, maxWidth: MediaQuery.of(context).size.width - 40),
          child: ListView(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            children: [
              for (final o in options)
                if (o is Dish)
                  ListTile(
                    leading: Icon(Icons.ramen_dining_outlined, color: look.accentFg),
                    title: Text(o.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(o.items.map((x) => x.name).join(' + '),
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: look.muted, fontSize: 12)),
                        Text('${fmtNum(o.grams)} г · ${f0(o.macros.kcal)} ккал',
                            style: TextStyle(color: look.muted, fontSize: 12)),
                      ],
                    ),
                    onTap: () => onSelected(o),
                    onLongPress: () => onDishLong(o),
                  )
                else if (o is Product)
                  ListTile(
                    title: Text(o.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${fmtNum(app.portionOf(o))} г · ${f0(o.at(app.portionOf(o)).kcal)} ккал',
                        style: TextStyle(color: look.muted, fontSize: 12)),
                    onTap: () => onSelected(o),
                    trailing: IconButton(
                      tooltip: 'Удалить из моих продуктов',
                      icon: Icon(Icons.delete_outline, color: look.muted),
                      onPressed: () => onDelete(o),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchDialog extends StatefulWidget {
  final String query;
  const _SearchDialog({required this.query});
  @override
  State<_SearchDialog> createState() => _SearchDialogState();
}

class _SearchDialogState extends State<_SearchDialog> {
  late final Future<List<Product>> future = searchFood(widget.query);

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 40),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: look.accentFg.withAlpha(36)),
                  child: Icon(Icons.search, color: look.accentFg),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text('«${widget.query}»',
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
            const SizedBox(height: 12),
      SizedBox(
        height: 380,
        child: FutureBuilder<List<Product>>(
          future: future,
          builder: (c, s) {
            if (s.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (s.hasError) {
              final msg = s.error is FoodSearchException ? (s.error as FoodSearchException).message : 'База продуктов недоступна.';
              return _fallback(context, msg);
            }
            final list = s.data ?? [];
            if (list.isEmpty) {
              return _fallback(context, 'В базе ничего не нашлось. Это часто бывает с домашними блюдами.');
            }
            return ListView(
              children: [
                for (final p in list)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Material(
                      color: look.card2,
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => Navigator.pop(context, p),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                              const SizedBox(height: 2),
                              Text('на 100 г: ${f0(p.kcal)} ккал · Б ${fmtNum(p.p)} · Ж ${fmtNum(p.f)} · У ${fmtNum(p.c)}',
                                  style: TextStyle(color: look.muted, fontSize: 13)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
            const SizedBox(height: 12),
            PillButton(label: 'Закрыть', onTap: () => Navigator.pop(context)),
          ],
        ),
      ),
    );
  }

  /// Ошибка или пустой ответ: предлагаем посчитать через ИИ, если он настроен.
  Widget _fallback(BuildContext context, String msg) {
    final canAi = app.aiReady && !app.offline;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(msg, textAlign: TextAlign.center),
          const SizedBox(height: 14),
          if (canAi)
            PillButton(
              kind: DlgKind.primary,
              icon: Icons.auto_awesome,
              label: 'Посчитать через ИИ',
              onTap: () => Navigator.pop(context, _askAi),
            )
          else
            Text('Впиши КБЖУ вручную или подключи ИИ в настройках.',
                textAlign: TextAlign.center, style: TextStyle(color: Look.of(context).muted, fontSize: 13)),
        ],
      ),
    );
  }
}

/// Поле «Подпись»: ещё не распознанное слово диктовки — серым.
class _DictController extends TextEditingController {
  int? greyFrom;

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final g = greyFrom;
    if (g == null || g < 0 || g >= text.length) {
      return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    }
    return TextSpan(style: style, children: [
      TextSpan(text: text.substring(0, g)),
      TextSpan(text: text.substring(g), style: TextStyle(color: Look.of(context).muted)),
    ]);
  }
}

/// Мини-волна вместо микрофона: 5 столбиков акцентного цвета.
class _VoiceWave extends StatefulWidget {
  const _VoiceWave();
  @override
  State<_VoiceWave> createState() => _VoiceWaveState();
}

class _VoiceWaveState extends State<_VoiceWave> with SingleTickerProviderStateMixin {
  late final AnimationController ac = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  static const _still = [0.45, 0.8, 1.0, 0.7, 0.4];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      ac.stop();
    } else if (!ac.isAnimating) {
      ac.repeat();
    }
  }

  @override
  void dispose() {
    ac.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Look.of(context).accentFg;
    return SizedBox(
      width: 24,
      height: 20,
      child: AnimatedBuilder(
        animation: ac,
        builder: (context, _) => Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var i = 0; i < 5; i++)
              Container(
                width: 3,
                height: 20 * (ac.isAnimating ? 0.3 + 0.7 * (0.5 + 0.5 * math.sin(2 * math.pi * (ac.value + i * 0.21))) : _still[i]),
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
              ),
          ],
        ),
      ),
    );
  }
}
