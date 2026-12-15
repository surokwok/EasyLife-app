import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../ai.dart';
import '../app_icon.dart';
import '../csv_io.dart';
import '../links.dart';
import '../mascot/gecko_view.dart';
import '../models.dart';
import '../sleep.dart';
import '../state.dart';
import '../ui.dart';
import 'goals.dart';
import 'profile.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final look = Look.of(context);
        return Scaffold(
          appBar: plainBar(context, 'Настройки'),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
            children: [
              const _Head('Профили'),
              Panel(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    for (final x in app.profiles)
                      ListTile(
                        leading: ProfileAvatar(profile: x, size: 46),
                        title: Text(x.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                        onTap: () => app.setActive(x.id),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (x.id == app.activeId) Icon(Icons.verified, color: look.accentFg),
                            IconButton(
                              icon: Icon(Icons.more_vert, color: look.muted),
                              onPressed: () async {
                                final v = await showChoiceSheet<String>(context, x.name, const [
                                  ChoiceItem('rename', 'Переименовать', subtitle: 'Изменить имя профиля', icon: Icons.edit_outlined),
                                  ChoiceItem('delete', 'Удалить', subtitle: 'Профиль и все его данные', icon: Icons.delete_outline, danger: true),
                                ]);
                                if (!context.mounted) return;
                                if (v == 'rename') {
                                  final t = await askText(context, 'Имя профиля', initial: x.name, maxLength: 30);
                                  if (t != null && t.isNotEmpty) {
                                    x.name = t;
                                    app.commit();
                                  }
                                } else if (v == 'delete') {
                                  if (app.profiles.length <= 1) {
                                    snack(context, 'Нельзя удалить единственный профиль.');
                                  } else if (await confirm(context, 'Удалить профиль «${x.name}»? Все его данные исчезнут.')) {
                                    app.deleteProfile(x.id);
                                  }
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                      child: Opacity(
                        opacity: app.canAddProfile ? 1 : 0.45,
                        child: Material(
                          color: look.card2,
                          borderRadius: BorderRadius.circular(16),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () async {
                              if (!app.canAddProfile) {
                                snack(context, 'Максимум $maxProfiles профиля.');
                                return;
                              }
                              final t = await askText(context, 'Имя нового профиля', maxLength: 30);
                              if (t != null && t.isNotEmpty) app.addProfile(t);
                            },
                            child: const Padding(
                              padding: EdgeInsets.symmetric(vertical: 14),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [Icon(Icons.add, size: 20), SizedBox(width: 6), Text('Добавить профиль', style: TextStyle(fontWeight: FontWeight.w600))],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                child: Text('Профилей не больше $maxProfiles. У каждого свои записи, цели и вес. Новый профиль начинается с чистого листа.',
                    style: TextStyle(fontSize: 12, color: look.muted, height: 1.35)),
              ),
              const _Head('Оформление'),
              Panel(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(child: Text('Выбор темы', style: TextStyle(fontSize: 16))),
                        SizedBox(
                          width: 190,
                          child: Segmented(
                            labels: const ['Светлая', 'Тёмная'],
                            selected: app.themeName == 'light' ? 0 : 1,
                            onChanged: (i) => app.setTheme(i == 0 ? 'light' : 'dark'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const _AccentRow(),
                    const SizedBox(height: 14),
                    const Text('Геккон', style: TextStyle(fontSize: 16)),
                    Text('маскот на страницах', style: TextStyle(fontSize: 12, color: look.muted)),
                    const SizedBox(height: 8),
                    Segmented(
                      labels: const ['Живой', 'Статичный', 'Скрыт'],
                      selected: const ['live', 'still', 'hidden'].indexOf(app.geckoMode).clamp(0, 2),
                      onChanged: (i) => app.setGeckoMode(const ['live', 'still', 'hidden'][i]),
                    ),
                  ],
                ),
              ),
              const _Head('Система'),
              Panel(
                padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
                child: Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Офлайн-режим', style: TextStyle(fontSize: 16)),
                          SizedBox(height: 2),
                          Text('Без интернета КБЖУ продуктов нужно вписывать вручную: поиск в базе отключён.',
                              style: TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                    AccentSwitch(value: app.offline, onChanged: app.setOffline),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Panel(
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PageSettingsScreen())),
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Настройки страниц', style: TextStyle(fontSize: 16)),
                          const SizedBox(height: 2),
                          Text('Сон и восстановление · Питание', style: TextStyle(fontSize: 12, color: look.muted)),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, color: look.muted),
                  ],
                ),
              ),
              const _Head('ИИ'),
              Panel(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Segmented(
                        labels: const ['Gemini', 'Claude'],
                        selected: app.aiProvider == 'claude' ? 1 : 0,
                        onChanged: (i) => app.setAiProvider(i == 1 ? 'claude' : 'gemini'),
                      ),
                    ),
                    const SizedBox(height: 4),
                    ListTile(
                      leading: Icon(Icons.auto_awesome, color: app.aiReady ? look.accentFg : look.muted),
                      title: Text(app.aiReady ? 'Ключ сохранён' : 'Вставить ключ ${app.aiProvider == 'claude' ? 'Claude' : 'Gemini'}'),
                      subtitle: Text(app.aiReady
                          ? 'Распознавание фото еды и советы включены'
                          : 'Нужен для распознавания еды по фото и советов'),
                      trailing: Icon(Icons.chevron_right, color: look.muted),
                      onTap: () => showSheet<void>(context, (_) => AiKeySheet(provider: app.aiProvider)),
                    ),
                    if (app.aiReady)
                      ListTile(
                        leading: const Icon(Icons.memory),
                        title: const Text('Модель'),
                        subtitle: Text(app.aiModel),
                        onTap: () async {
                          final claude = app.aiProvider == 'claude';
                          final list = claude ? app.claudeModels : app.geminiModels;
                          if (list.isEmpty) return;
                          final m = await showChoiceSheet<String>(
                            context,
                            'Модель',
                            [for (final x in list) ChoiceItem(x, x, icon: Icons.auto_awesome_outlined)],
                            selected: app.aiModel,
                          );
                          if (m == null) return;
                          if (claude) {
                            app.setClaudeModel(m);
                          } else {
                            app.setGeminiModel(m);
                          }
                        },
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                child: Text(
                  app.aiProvider == 'claude'
                      ? 'Claude платный: оплата за запросы с баланса на platform.claude.com. Ключ хранится только на этом телефоне.'
                      : 'Gemini можно использовать бесплатно в пределах лимитов. Ключ хранится только на этом телефоне.',
                  style: TextStyle(fontSize: 12, color: look.muted, height: 1.35),
                ),
              ),
              const _Head('Иконка приложения'),
              const _IconPicker(),
              const _Head('Резервные копии'),
              _BackupCard(onOpen: () => _openBackupSheet(context)),
              const _Head('Таблицы CSV'),
              Panel(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.download),
                      title: const Text('Скачать шаблон CSV'),
                      subtitle: const Text('Колонки: дата, калории, белки, жиры, углеводы'),
                      onTap: () => _saveTemplate(context),
                    ),
                    ListTile(
                      leading: const Icon(Icons.upload_file),
                      title: const Text('Импортировать данные из таблицы'),
                      subtitle: Text('CSV по шаблону, попадёт в профиль «${app.me.name}»'),
                      onTap: () => _importCsv(context),
                    ),
                  ],
                ),
              ),
              const _Head('Удаление данных'),
              Panel(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: ListTile(
                  leading: const Icon(Icons.delete_sweep_outlined, color: MC.over),
                  title: const Text('Удалить записи питания за период'),
                  subtitle: Text('Только в профиле «${app.me.name}». Отменить нельзя.'),
                  onTap: () => _deletePeriod(context),
                ),
              ),
              // версия и секрет: геккон без подсказок, нажатие — язычок
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('$appName 0.11.1', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: look.muted)),
                    const SizedBox(width: 6),
                    const SecretGecko(),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _openBackupSheet(BuildContext context) {
    showSheet<void>(
      context,
      (ctx) => _BackupSheet(onSend: () => _backup(ctx), onRestore: () => _restore(ctx)),
    );
  }

  Future<void> _restore(BuildContext context) async {
    final r = await AppIcon.external(() => FilePicker.platform.pickFiles(type: FileType.any));
    final path = r?.files.single.path;
    if (path == null) return;
    // сначала проверяем файл: неподходящий не должен оставлять копию текущих данных
    final problem = await app.checkBackupFile(path);
    if (!context.mounted) return;
    if (problem != null) {
      snack(context, problem);
      return;
    }
    if (!await confirm(context, 'Заменить все текущие данные данными из файла?', ok: 'Заменить')) return;
    String? saved;
    try {
      saved = await app.backupBeforeRestore();
    } catch (_) {
      if (!context.mounted) return;
      if (!await confirm(context, 'Не удалось сохранить копию текущих данных. Всё равно заменить?', ok: 'Заменить')) return;
    }
    final err = await app.restoreFile(path);
    if (context.mounted) snack(context, err ?? (saved == null ? 'Данные восстановлены.' : 'Данные восстановлены. Прежние сохранены в копии.'));
  }

  Future<void> _backup(BuildContext context) async {
    final mb = app.photosBytes() / (1024 * 1024);
    final withPhotos = await showChoiceSheet<bool>(context, 'Отправить копию', [
      ChoiceItem(true, 'С фото',
          subtitle: 'Архив .zip, примерно ${mb < 1 ? '<1' : mb.toStringAsFixed(mb < 10 ? 1 : 0)} МБ',
          icon: Icons.photo_library_outlined),
      const ChoiceItem(false, 'Только данные', subtitle: 'Лёгкий файл .json, без фото', icon: Icons.description_outlined),
    ]);
    if (withPhotos == null) return;
    final f = await app.exportFile(withPhotos: withPhotos);
    await AppIcon.external(() => Share.shareXFiles([XFile(f.path)], text: '$appName: копия данных'));
  }

  Future<void> _saveTemplate(BuildContext context) async {
    final bytes = csvTemplateBytes();
    try {
      final path = await AppIcon.external(() => FilePicker.platform.saveFile(
        dialogTitle: 'Сохранить шаблон',
        fileName: 'easylife_template.csv',
        bytes: bytes,
        type: FileType.custom,
        allowedExtensions: ['csv'],
      ));
      if (path != null && context.mounted) snack(context, 'Шаблон сохранён.');
    } catch (_) {
      final tmp = await getTemporaryDirectory();
      final f = File('${tmp.path}/easylife_template.csv');
      await f.writeAsBytes(bytes);
      await AppIcon.external(() => Share.shareXFiles([XFile(f.path)], text: 'Шаблон CSV для $appName'));
    }
  }

  Future<void> _deletePeriod(BuildContext context) async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: 'Период для удаления',
      // крупный системный шрифт обрезал «Дата окончания»
      builder: (ctx, child) {
        final theme = Theme.of(ctx);
        return Theme(
          // иначе часы и значки вверху белые на светлом фоне
          data: theme.copyWith(
            appBarTheme: theme.appBarTheme.copyWith(
              systemOverlayStyle: theme.brightness == Brightness.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
            ),
          ),
          child: MediaQuery(data: MediaQuery.of(ctx).copyWith(textScaler: const TextScaler.linear(.85)), child: child!),
        );
      },
      saveText: 'Выбрать',
    );
    if (range == null || !context.mounted) return;
    final n = app.foodDaysIn(range.start, range.end);
    final df = DateFormat('d.MM.yyyy');
    if (n == 0) {
      snack(context, 'За ${df.format(range.start)} — ${df.format(range.end)} записей питания нет.');
      return;
    }
    final ok = await confirm(
      context,
      'Удалить записи питания за $n ${plural(n, 'день', 'дня', 'дней')} '
      '(${df.format(range.start)} — ${df.format(range.end)}) в профиле «${app.me.name}»? Это нельзя отменить.',
    );
    if (!ok || !context.mounted) return;
    final removed = app.deleteFoodIn(range.start, range.end);
    snack(context, 'Удалено дней: $removed.');
  }

  Future<void> _info(BuildContext context, String title, String text) {
    return showAppDialog<void>(
      context,
      icon: Icons.info_outline,
      title: title,
      text: text,
      actions: const [DlgAction('Понятно', null, kind: DlgKind.primary)],
    );
  }

  Future<void> _importCsv(BuildContext context) async {
    final r = await AppIcon.external(() => FilePicker.platform.pickFiles(type: FileType.any));
    final path = r?.files.single.path;
    if (path == null) return;
    final bytes = await File(path).readAsBytes();
    final parsed = parseCsv(decodeCsvBytes(bytes));
    if (!context.mounted) return;
    String errs() => [
          ...parsed.errors.take(6),
          if (parsed.errors.length > 6) '…и ещё ${parsed.errors.length - 6}',
        ].join('\n');

    if (parsed.rows.isEmpty) {
      await _info(context, 'Не удалось импортировать',
          'В файле не нашлось подходящих строк.\n${errs()}\n\nСкачай шаблон и заполни его по примеру.');
      return;
    }
    final conflicts = app.conflictDates(parsed.rows);
    final df = DateFormat('d.MM.yyyy');
    final first = df.format(parseKey(parsed.rows.first.date));
    final last = df.format(parseKey(parsed.rows.last.date));
    final lines = <String>[
      'Профиль: «${app.me.name}»',
      'Найдено дней: ${parsed.rows.length} ($first — $last)',
      if (parsed.errors.isNotEmpty) 'Не распознано строк: ${parsed.errors.length}',
      if (conflicts.isNotEmpty) 'За ${conflicts.length} ${plural(conflicts.length, 'дату', 'даты', 'дат')} уже есть записи.',
    ];
    final choice = await showAppDialog<int>(
      context,
      icon: Icons.upload_file_outlined,
      title: 'Загрузить данные?',
      text: lines.join('\n'),
      actions: conflicts.isEmpty
          ? const [DlgAction('Отмена', 0), DlgAction('Загрузить', 2, kind: DlgKind.primary)]
          : const [
              DlgAction('Заменить', 2, kind: DlgKind.primary),
              DlgAction('Пропустить занятые', 1),
              DlgAction('Отмена', 0),
            ],
    );
    if (choice == null || choice == 0 || !context.mounted) return;
    final res = app.importCsv(parsed.rows, replace: choice == 2);
    final msg = StringBuffer('Добавлено: ${res.added}');
    if (res.replaced > 0) msg.write('\nЗаменено: ${res.replaced}');
    if (res.skipped > 0) msg.write('\nПропущено: ${res.skipped}');
    if (parsed.duplicates > 0) msg.write('\nПовторяющихся дат в файле: ${parsed.duplicates} (взята последняя строка)');
    if (parsed.errors.isNotEmpty) msg.write('\n\nНе распознано:\n${errs()}');
    await _info(context, 'Готово', msg.toString());
  }
}

class _Head extends StatelessWidget {
  final String text;
  const _Head(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 20, 6, 10),
        child: Text(text, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
      );
}

/// Окно ввода ключа ИИ: проверяет ключ и подбирает модель.
class AiKeySheet extends StatefulWidget {
  final String provider; // gemini | claude
  const AiKeySheet({super.key, required this.provider});
  @override
  State<AiKeySheet> createState() => _AiKeySheetState();
}

class _AiKeySheetState extends State<AiKeySheet> {
  final keyC = TextEditingController();
  bool busy = false, hidden = true, guide = false;
  String? error;
  String? linkError; // адрес, который не удалось открыть
  String? pasted; // ключ, вставленный кнопкой из буфера обмена

  bool get claude => widget.provider == 'claude';

  @override
  void initState() {
    super.initState();
    keyC.text = claude ? app.claudeKey : app.geminiKey;
  }

  @override
  void dispose() {
    keyC.dispose();
    super.dispose();
  }

  Future<void> _open(String url) async {
    setState(() => linkError = null);
    if (await openLink(url)) return;
    if (!mounted) return;
    // Снэкбар под нижним окном не виден, поэтому сообщение прямо в окне.
    setState(() => linkError = url);
  }

  /// Инструкция «Где взять ключ» в том же окне.
  Widget _guide(BuildContext context) {
    final look = Look.of(context);
    Widget step(int n, String text, [List<(String, String)> links = const []]) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: look.card2, shape: BoxShape.circle),
                child: Text('$n', style: TextStyle(color: look.accentFg, fontWeight: FontWeight.w700, fontSize: 13)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(text, style: const TextStyle(fontSize: 15, height: 1.35)),
                    ),
                    for (final (label, url) in links)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Material(
                          color: look.card2,
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => _open(url),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                              child: Row(children: [
                                Expanded(
                                  child: Text(label,
                                      style: TextStyle(color: look.accentFg, fontSize: 15, fontWeight: FontWeight.w600)),
                                ),
                                Icon(Icons.open_in_new, size: 18, color: look.accentFg),
                              ]),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
    return SheetFrame(
      title: claude ? 'Ключ Claude · платно' : 'Ключ Gemini · бесплатно',
      header: Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => setState(() => guide = false),
          icon: const Icon(Icons.arrow_back, size: 18),
          label: const Text('Назад к ключу'),
          style: TextButton.styleFrom(foregroundColor: look.accentFg, padding: const EdgeInsets.symmetric(horizontal: 4)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (claude) ...[
            step(1, 'Войди в Claude Console', [('Claude Console', Links.claudeConsole)]),
            step(2, 'Пополни баланс, без него ключ не работает', [('Billing', Links.claudeBilling)]),
            step(3, 'В разделе API keys нажми «Create key». Ключ начинается с sk-ant- и показывается один раз.'),
            Text('Подписка Claude Pro в чате ключ не даёт. Нужен отдельный аккаунт в Claude Console.',
                style: TextStyle(color: look.accentFg, fontSize: 13, height: 1.4)),
          ] else ...[
            step(1, 'Открой Google AI Studio', [('Google AI Studio', Links.geminiKeys)]),
            step(2, 'Войди в Google-аккаунт и прими условия. Если ключа нет, нажми «Create API key».'),
            step(3, 'Скопируй ключ и вставь его сюда.'),
            Text(
                'На бесплатном тарифе Google может использовать запросы для улучшения своих сервисов. '
                'Пользоваться можно с 18 лет.',
                style: TextStyle(color: look.muted, fontSize: 12, height: 1.4)),
          ],
          if (linkError != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
              decoration: BoxDecoration(color: look.card2, borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                Expanded(
                  child: Text('Не открылось: $linkError', style: TextStyle(color: look.muted, fontSize: 13)),
                ),
                TextButton(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: linkError!));
                    setState(() => linkError = null);
                  },
                  style: TextButton.styleFrom(foregroundColor: look.accentFg),
                  child: const Text('Копировать'),
                ),
              ]),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = (d?.text ?? '').trim();
    if (t.isNotEmpty) {
      setState(() {
        keyC.text = t;
        pasted = t;
      });
    }
  }

  Future<void> _check() async {
    final key = keyC.text.trim();
    if (key.isEmpty) {
      setState(() => error = 'Вставь ключ.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      String model;
      if (claude) {
        final models = await listClaudeModels(key);
        model = models.contains(app.claudeModel) ? app.claudeModel : pickClaudeModel(models);
        app.setClaude(key, model, models.isEmpty ? [model] : models);
      } else {
        final models = await listModels(key);
        if (models.isEmpty) throw AiException('По этому ключу нет доступных моделей Gemini.');
        model = models.contains(app.geminiModel) ? app.geminiModel : pickDefaultModel(models);
        app.setGemini(key, model, models);
      }
      app.setAiProvider(widget.provider);
      // ключ вставлен кнопкой из буфера — убираем его оттуда, чтобы случайно не вставить в чат
      if (pasted == key) await Clipboard.setData(const ClipboardData(text: ''));
      if (!mounted) return;
      Navigator.pop(context);
      snack(context, 'Ключ работает. Модель: $model');
    } on AiException catch (e) {
      setState(() => error = e.message);
    } catch (_) {
      setState(() => error = 'Не удалось проверить ключ. Проверь интернет.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (guide) return _guide(context);
    final hasKey = claude ? app.claudeKey.isNotEmpty : app.geminiKey.isNotEmpty;
    return SheetFrame(
      title: claude ? 'Ключ Claude' : 'Ключ Gemini',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
              app.keysSecure
                  ? 'Ключ хранится только на этом телефоне в защищённом хранилище'
                  : 'Ключ хранится только на этом телефоне, в файле настроек приложения',
              style: TextStyle(color: Look.of(context).muted, height: 1.4)),
          const SizedBox(height: 14),
          TextField(
            controller: keyC,
            obscureText: hidden,
            autocorrect: false,
            enableSuggestions: false,
            decoration: deco(context, 'API-ключ').copyWith(
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(onPressed: () => setState(() => hidden = !hidden), icon: Icon(hidden ? Icons.visibility : Icons.visibility_off)),
                  IconButton(onPressed: _paste, icon: const Icon(Icons.content_paste)),
                ],
              ),
            ),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(error!, style: TextStyle(color: errorColor(context), fontSize: 13)),
            ),
          const SizedBox(height: 16),
          AccentButton(label: busy ? 'Проверяю…' : 'Проверить и сохранить', onPressed: busy ? null : _check),
          const SizedBox(height: 10),
          PillButton(
            label: 'Где взять ключ',
            icon: Icons.help_outline,
            onTap: () => setState(() {
              guide = true;
              linkError = null;
            }),
          ),
          if (hasKey)
            TextButton(
              onPressed: busy
                  ? null
                  : () {
                      if (claude) {
                        app.setClaude('', '', []);
                      } else {
                        app.setGemini('', '', []);
                      }
                      Navigator.pop(context);
                    },
              child: const Text('Удалить ключ'),
            ),
        ],
      ),
    );
  }
}

class _IconPicker extends StatefulWidget {
  const _IconPicker();
  @override
  State<_IconPicker> createState() => _IconPickerState();
}

class _IconPickerState extends State<_IconPicker> {
  String? current;

  @override
  void initState() {
    super.initState();
    AppIcon.current().then((v) {
      if (mounted) setState(() => current = app.iconRandom ? v : app.iconFixed);
    });
  }

  Future<void> _choose(String id) async {
    app.setIconMode(random: false, fixed: id);
    setState(() => current = id);
    snack(context, 'Иконка сменится, когда выйдешь из приложения жестом «Назад».');
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    // закреплённый значок берём из настроек: после восстановления копии он мог смениться
    final current = app.iconRandom ? this.current : app.iconFixed;
    return Panel(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Менять случайно после каждого использования', style: TextStyle(fontSize: 16)),
              ),
              AccentSwitch(value: app.iconRandom, onChanged: (v) => setState(() => app.setIconMode(random: v))),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final o in appIcons)
                GestureDetector(
                  onTap: () => _choose(o.id),
                  child: SizedBox(
                    width: 74,
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: o.id == current ? look.accentFg : Colors.transparent, width: 2.5),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: Opacity(
                              opacity: app.iconRandom && !randomIconIds.contains(o.id) ? 0.5 : 1,
                              child: Image.asset(o.asset, width: 62, height: 62, fit: BoxFit.cover),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        oneLine(o.title, TextStyle(fontSize: 12, color: o.id == current ? look.accentFg : look.muted)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Text(
              app.iconRandom
                  ? 'Новая иконка ставится, когда выходишь из приложения жестом «Назад» с главного экрана. Если просто свернуть, иконка не меняется.'
                  : 'Иконка закреплена. Включи переключатель, чтобы она снова менялась сама.',
              style: TextStyle(fontSize: 12, color: look.muted, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

/// Короткая строка «Цвета»: два кружка-превью, по нажатию открывается окно с палитрой.
class _AccentRow extends StatelessWidget {
  const _AccentRow();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final look = Look.of(context);
        Widget dot(Color c) => Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c,
                border: Border.all(color: look.card, width: 2),
              ),
            );
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              const Expanded(child: Text('Акцентные цвета', style: TextStyle(fontSize: 16))),
              SizedBox(
                width: 36,
                height: 22,
                child: Stack(children: [dot(app.accent), Positioned(left: 14, child: dot(app.accent2))]),
              ),
              const SizedBox(width: 10),
              FilledButton(
                onPressed: () => showSheet(context, (_) => const SheetFrame(title: 'Цвета', child: _AccentPicker())),
                style: FilledButton.styleFrom(
                  backgroundColor: look.accent,
                  foregroundColor: look.onAccent,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Выбрать цвета'),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Выбор двух акцентов: основной обведён одной линией, дополнительный — двумя тонкими.
/// Режим выбора хранится в app.accentRole, поэтому не сбрасывается при перестройке экрана.
class _AccentPicker extends StatelessWidget {
  const _AccentPicker();

  @override
  Widget build(BuildContext context) {
    // Слушаем состояние приложения напрямую: переключатель и обводки обновляются сразу после нажатия.
    return ListenableBuilder(listenable: app, builder: (context, _) => _content(context));
  }

  Widget _content(BuildContext context) {
    final look = Look.of(context);
    final role = app.accentRole;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Segmented(labels: const ['Основной', 'Дополнительный'], selected: role, onChanged: app.setAccentRole),
        const SizedBox(height: 14),
        for (final g in accentGroups) ...[
          Padding(
            padding: EdgeInsets.only(top: g == accentGroups.first ? 0 : 12, bottom: 4, left: 2),
            child: Text(g, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: look.muted)),
          ),
          ..._groupRows(g, look),
        ],
        const SizedBox(height: 12),
        _pairHint(look),
        const SizedBox(height: 10),
        Row(
          children: [
            _legend(look, twoLines: false),
            const SizedBox(width: 6),
            Expanded(child: Text('основной — кнопки, кольца и цвета БЖУ', style: TextStyle(fontSize: 12, color: look.muted))),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            _legend(look, twoLines: true),
            const SizedBox(width: 6),
            Expanded(child: Text('дополнительный — графики и шаги', style: TextStyle(fontSize: 12, color: look.muted))),
          ],
        ),
      ],
    );
  }

  /// Цвета группы по 4 в ряд: одинаковая сетка у всех групп.
  List<Widget> _groupRows(String group, Look look) {
    final ids = [for (var i = 0; i < accentDefs.length; i++) if (accentDefs[i].group == group) i];
    const perRow = 4;
    return [
      for (var r = 0; r * perRow < ids.length; r++)
        Row(
          children: [
            for (var k = 0; k < perRow; k++)
              Expanded(
                child: r * perRow + k < ids.length
                    ? Center(child: _tapSwatch(ids[r * perRow + k], look))
                    : const SizedBox.shrink(),
              ),
          ],
        ),
    ];
  }

  Widget _tapSwatch(int i, Look look) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (app.accentRole == 0) {
            app.setAccent(i);
          } else {
            app.setAccent2(i);
          }
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _swatch(i, look),
            SizedBox(
              width: 72,
              child: accentDefs[i].name.contains(' ')
                  ? Text(accentDefs[i].name,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: look.muted))
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(accentDefs[i].name, style: TextStyle(fontSize: 11, color: look.muted))),
            ),
          ],
        ),
      );

  /// Подсказка пары: дополнительный цвет сам не меняется, только по кнопке.
  Widget _pairHint(Look look) {
    final pair = app.accentDef.pair;
    final has = app.accent2Index == pair;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(color: look.card2, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(shape: BoxShape.circle, color: accentDefs[pair].color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              has
                  ? 'Пара к «${app.accentDef.name}» уже выбрана: ${accentDefs[pair].name}'
                  : 'Пара к «${app.accentDef.name}»: ${accentDefs[pair].name}',
              style: TextStyle(fontSize: 13, color: look.text),
            ),
          ),
          if (!has)
            TextButton(
              onPressed: () => app.setAccent2(pair),
              style: TextButton.styleFrom(foregroundColor: look.accentFg, visualDensity: VisualDensity.compact),
              child: const Text('Взять'),
            ),
        ],
      ),
    );
  }

  Widget _swatch(int i, Look look) {
    final primary = i == app.accentIndex;
    final secondary = i == app.accent2Index;
    final dot = Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: accentChoices[i],
        border: Border.all(color: look.muted.withAlpha(look.dark ? 0 : 120)),
      ),
    );
    Widget ring(Color c, double w, double pad, Widget child) => Container(
          padding: EdgeInsets.all(pad),
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c, width: w)),
          child: child,
        );
    Widget content;
    if (primary && secondary) {
      // один цвет в обеих ролях: основное кольцо снаружи, двойное тонкое внутри
      content = ring(look.text, 2.5, 1.5, ring(look.text, 1.2, 1.5, ring(look.text, 1.2, 1.5, dot)));
    } else if (primary) {
      content = ring(look.text, 2.5, 4, dot);
    } else if (secondary) {
      content = ring(look.text, 1.2, 1.8, ring(look.text, 1.2, 2.2, dot)); // две тонкие линии
    } else {
      content = Padding(padding: const EdgeInsets.all(6.5), child: dot);
    }
    return SizedBox(width: 52, height: 52, child: content);
  }

  Widget _legend(Look look, {required bool twoLines}) {
    final c = look.text;
    final inner = Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: look.muted));
    final w = twoLines
        ? Container(
            padding: const EdgeInsets.all(1.2),
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c, width: 1)),
            child: Container(
              padding: const EdgeInsets.all(1.2),
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c, width: 1)),
              child: inner,
            ),
          )
        : Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c, width: 2)),
            child: inner,
          );
    return SizedBox(width: 18, height: 18, child: Center(child: w));
  }
}

String _whenText(DateTime d) => '${relDay(d)}, ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Последняя копия любого вида.
DateTime? _lastAnyBackup() {
  final a = app.lastAutoBackupAt, m = app.lastManualBackup;
  if (a == null) return m;
  if (m == null) return a;
  return a.isAfter(m) ? a : m;
}

/// Цветной круг со значком — стиль значков в окне копий.
class _CircleIcon extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  const _CircleIcon(this.icon, this.color, {this.size = 40});
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color.withAlpha(40)),
        child: Icon(icon, color: color, size: size * 0.52),
      );
}

const _cAuto = Color(0xFF3DDC97);
const _cPhoto = Color(0xFF5AB4FF);
const _cBell = Color(0xFFFFC24A);
const _cFolder = Color(0xFFB07CFF);
const _cShare = Color(0xFF2EC5E8);
const _cRestore = Color(0xFFFFA06B);
const _cClean = Color(0xFF8F999E);

/// Строка «Ненужные фото»: фото от удалённых записей. Видна, только если такие есть; удаляет после вопроса.
class _UnusedPhotos extends StatefulWidget {
  final Widget Function(String label, VoidCallback onTap) builder;
  const _UnusedPhotos({required this.builder});
  @override
  State<_UnusedPhotos> createState() => _UnusedPhotosState();
}

class _UnusedPhotosState extends State<_UnusedPhotos> {
  List<File> files = [];
  int bytes = 0;

  @override
  void initState() {
    super.initState();
    files = app.unusedPhotos();
    for (final f in files) {
      try {
        bytes += f.lengthSync();
      } catch (_) {}
    }
  }

  String get _mb {
    final mb = bytes / (1024 * 1024);
    return mb < 1 ? '<1' : mb.toStringAsFixed(mb < 10 ? 1 : 0);
  }

  Future<void> _clean() async {
    final ok = await confirm(context, 'Найдено ${files.length} ненужных фото, $_mb МБ. Это фото от удалённых записей. Удалить?',
        title: 'Ненужные фото');
    if (!ok || !mounted) return;
    final n = app.deleteUnusedPhotos(files);
    setState(() => files = []);
    snack(context, 'Удалено $n фото');
  }

  @override
  Widget build(BuildContext context) =>
      files.isEmpty ? const SizedBox.shrink() : widget.builder('${files.length} фото, $_mb МБ — от удалённых записей', _clean);
}

/// Карточка в настройках: состояние копий и кнопка «Настройка резервных копий».
class _BackupCard extends StatelessWidget {
  final VoidCallback onOpen;
  const _BackupCard({required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final last = _lastAnyBackup();
    final safe = app.autoBackup && last != null;
    return Panel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _CircleIcon(safe ? Icons.inventory_2_outlined : Icons.warning_amber_rounded, safe ? _cAuto : MC.over, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(safe ? 'Данные под защитой' : (app.autoBackup ? 'Копий ещё нет' : 'Автокопия выключена'),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(last == null ? 'Сделай первую копию' : 'Последняя копия: ${_whenText(last)}',
                        style: TextStyle(color: look.muted, fontSize: 13)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Material(
            color: look.card2,
            borderRadius: BorderRadius.circular(22),
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: onOpen,
              child: SizedBox(
                height: 44,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.folder_outlined, size: 19, color: look.accentFg),
                    const SizedBox(width: 8),
                    const Text('Настройка резервных копий', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Окно «Резервные копии».
class _BackupSheet extends StatelessWidget {
  final VoidCallback onSend, onRestore;
  const _BackupSheet({required this.onSend, required this.onRestore});

  Widget _row(Look look, IconData icon, Color c, String title, String sub, {Widget? trailing, VoidCallback? onTap}) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              _CircleIcon(icon, c),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 15.5)),
                    const SizedBox(height: 2),
                    Text(sub, style: TextStyle(color: look.muted, fontSize: 12.5, height: 1.35)),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 8), trailing],
            ],
          ),
        ),
      );

  Widget _group(Look look, List<Widget> rows) => Material(
        color: look.card2,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Column(children: rows),
      );

  Future<void> _pickFolder(BuildContext context) async {
    final path = await AppIcon.external(() => FilePicker.platform.getDirectoryPath(dialogTitle: 'Папка для копий'));
    if (path == null || !context.mounted) return;
    final ok = await app.setBackupFolder(path);
    if (context.mounted) snack(context, ok ? 'Копии будут сохраняться в ${app.backupFolderLabel}' : 'В эту папку нельзя сохранять, выбери другую');
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final look = Look.of(context);
        final chev = Icon(Icons.chevron_right, color: look.muted);
        return SheetFrame(
          title: 'Резервные копии',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PillButton(
                kind: DlgKind.primary,
                icon: Icons.download_rounded,
                label: 'Сохранить копию сейчас',
                onTap: () => runBackupToPhone(context),
              ),
              const SizedBox(height: 6),
              Text(
                app.lastManualBackup == null ? 'Своих копий ещё не было' : 'Последняя своя копия: ${_whenText(app.lastManualBackup!)}',
                textAlign: TextAlign.center,
                style: TextStyle(color: look.muted, fontSize: 12.5),
              ),
              const SizedBox(height: 16),
              _group(look, [
                _row(look, Icons.autorenew_rounded, _cAuto, 'Автокопия каждый день', 'Хранятся 2: сегодня и вчера',
                    trailing: AccentSwitch(value: app.autoBackup, onChanged: (v) => app.setBackupOptions(auto: v)),
                    onTap: () => app.setBackupOptions(auto: !app.autoBackup)),
                _row(look, Icons.image_outlined, _cPhoto, 'Копии с фото', 'Сохранять копии с фото. Занимает больше места.',
                    trailing: AccentSwitch(value: app.backupPhotos, onChanged: (v) => app.setBackupOptions(photos: v)),
                    onTap: () => app.setBackupOptions(photos: !app.backupPhotos)),
                _row(look, Icons.notifications_none_rounded, _cBell, 'Напоминать раз в 2 недели', 'Предложит сохранить свою копию',
                    trailing: AccentSwitch(value: app.backupRemind, onChanged: (v) => app.setBackupOptions(remind: v)),
                    onTap: () => app.setBackupOptions(remind: !app.backupRemind)),
              ]),
              const SizedBox(height: 10),
              _group(look, [
                _row(look, Icons.folder_open_outlined, _cFolder, 'Папка для копий', app.backupFolderLabel,
                    trailing: Text('Изменить', style: TextStyle(color: look.accentFg, fontSize: 14, fontWeight: FontWeight.w600)),
                    onTap: () => _pickFolder(context)),
                _row(look, Icons.ios_share, _cShare, 'Отправить копию', 'В Telegram, почту, на компьютер', trailing: chev, onTap: onSend),
                _row(look, Icons.restore, _cRestore, 'Восстановить из копии', 'Выбери сохраненную копию. Она заменит все текущие данные.',
                    trailing: chev, onTap: onRestore),
              ]),
              _UnusedPhotos(
                builder: (label, onTap) => Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: _group(look, [
                    _row(look, Icons.cleaning_services_outlined, _cClean, 'Ненужные фото', label,
                        trailing: Text('Убрать', style: TextStyle(color: look.accentFg, fontSize: 14, fontWeight: FontWeight.w600)),
                        onTap: onTap),
                  ]),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
