import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app_icon.dart';
import 'mascot/gecko_view.dart';
import 'mascot/splash.dart';
import 'steps_sync.dart';
import 'models.dart';
import 'sleep.dart';
import 'screens/activity.dart';
import 'screens/goals.dart';
import 'screens/nutrition.dart';
import 'screens/profile.dart';
import 'screens/stats.dart';
import 'screens/weight.dart';
import 'state.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // данные грузятся параллельно с заставкой
  final loading = () async {
    await initializeDateFormatting('ru');
    await app.load();
  }();
  runApp(SplashGate(loading: loading, app: () => const EasyLifeApp()));
}

/// Темы строятся заново только при смене цветов, а не при каждом сохранении данных.
final _themes = <String, ThemeData>{};

ThemeData _theme(Brightness b) {
  final key = '$b ${app.accentIndex} ${app.accent2Index}';
  final hit = _themes[key];
  if (hit != null) return hit;
  if (_themes.length >= 4) _themes.clear();
  return _themes[key] = buildTheme(b, app.accent, app.accent2);
}

class EasyLifeApp extends StatelessWidget {
  const EasyLifeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) => MaterialApp(
        title: appName,
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        themeMode: app.themeMode,
        locale: const Locale('ru'),
        supportedLocales: const [Locale('ru')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        // касания экрана будят геккона (после 30 с без касаний он замирает)
        builder: (context, child) => Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => geckoPoke(),
          child: Stack(children: [
            if (child != null) child,
            const _SaveFailBanner(),
          ]),
        ),
        home: const RootScreen(),
      ),
    );
  }
}

/// Запись на диск не удалась: предупреждение сверху, пока следующая запись не пройдёт.
class _SaveFailBanner extends StatelessWidget {
  const _SaveFailBanner();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        if (!app.saveFailed) return const SizedBox.shrink();
        final look = Look.of(context);
        return Positioned(
          left: 16,
          right: 16,
          top: MediaQuery.paddingOf(context).top + 8,
          child: Material(
            color: look.card2,
            elevation: 8,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(children: [
                const Icon(Icons.warning_amber_rounded, color: MC.over),
                const SizedBox(width: 12),
                Expanded(
                  child: Text('Не удалось сохранить. Освободи место в памяти телефона.',
                      style: TextStyle(color: look.text, height: 1.3)),
                ),
                TextButton(onPressed: app.retrySave, child: const Text('Ещё раз')),
              ]),
            ),
          ),
        );
      },
    );
  }
}

class RootScreen extends StatefulWidget {
  const RootScreen({super.key});
  @override
  State<RootScreen> createState() => _RootScreenState();
}

class _RootScreenState extends State<RootScreen> with WidgetsBindingObserver {
  int index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (app.stepsSync) StepsSync.sync();
    SleepSync.sync();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await AppIcon.takeChanged(); // флаг сбрасываем, но ничего не показываем
      final note = app.startupNotice;
      if (note != null && mounted) {
        app.startupNotice = null;
        await showAppDialog<void>(
          context,
          icon: Icons.warning_amber_rounded,
          danger: true,
          title: 'Данные восстановлены',
          text: note,
          actions: const [DlgAction('Понятно', null, kind: DlgKind.primary)],
        );
      }
      // автокопия за день — чуть позже, чтобы не мешать запуску
      Future<void>.delayed(const Duration(seconds: 3), () => app.maybeAutoBackup());
      if (mounted && app.backupDue) await backupReminder(context);
      if (mounted && app.goalEnded) await showGoalEndSheet(context);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Иконку меняем, когда приложение уходит в фон: смена на открытом приложении его закрывает.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) app.refreshToday();
    if (state == AppLifecycleState.resumed && app.stepsSync && !AppIcon.busy) {
      StepsSync.sync(days: 3); // при возвращении в приложение достаточно последних дней
    }
    if (state == AppLifecycleState.resumed && !AppIcon.busy) SleepSync.sync(days: 3);
    if (state == AppLifecycleState.resumed) app.maybeAutoBackup();
    if (state == AppLifecycleState.paused) app.maybeAutoBackup(); // сегодняшние записи — в копию
    // Значок меняется только при выходе из приложения, а не при сворачивании: смена значка закрывает приложение.
    if (state != AppLifecycleState.paused) return;
    if (app.iconRandom) {
      AppIcon.planRandom();
    } else {
      AppIcon.setPending(app.iconFixed);
    }
  }

  static const _icons = [
    Icons.restaurant,
    Icons.fitness_center,
    Icons.monitor_weight_outlined,
    Icons.bar_chart_rounded,
    Icons.person_outline,
  ];
  static const _names = ['Питание', 'Активности', 'Вес', 'Статистика', 'Профиль'];

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        // С другой вкладки «Назад» ведёт на «Питание», с «Питания» — выход из приложения.
        if (index != 0) {
          setState(() => index = 0);
          return;
        }
        if (app.iconRandom) {
          await AppIcon.planRandom();
        } else {
          await AppIcon.setPending(app.iconFixed);
        }
        await AppIcon.exitApp();
      },
      child: Scaffold(
      // страницы мягко проявляются; все остаются живыми, как раньше (прокрутка не сбрасывается)
      body: Stack(
        children: [
          for (var i = 0; i < _pages.length; i++)
            Positioned.fill(
              child: IgnorePointer(
                ignoring: i != index,
                // затухание — снаружи TickerMode: иначе у ушедшей вкладки оно «засыпает» и она остаётся видна
                child: AnimatedOpacity(
                  opacity: i == index ? 1 : 0,
                  duration: motion(context, i == index ? 180 : 120),
                  curve: Curves.easeOut,
                  child: TickerMode(
                    enabled: i == index,
                    // у скрытых страниц отключаем «героев» (кнопки «+»), иначе переходы между экранами ломаются
                    child: HeroMode(
                      enabled: i == index,
                      // свой ScaffoldMessenger: всплывающее сообщение поднимает «+», а не закрывает его
                      child: ExcludeSemantics(excluding: i != index, child: ScaffoldMessenger(child: _pages[i])),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: look.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 62,
            child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Row(
              children: [
                for (var i = 0; i < _icons.length; i++)
                  Expanded(
                    child: Semantics(
                      label: _names[i],
                      button: true,
                      selected: i == index,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => index = i),
                        child: Center(
                          heightFactor: 1,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            width: 52,
                            height: 46,
                            decoration: BoxDecoration(
                              color: i == index ? look.accent.withAlpha(look.dark ? 36 : 60) : Colors.transparent,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: _PopIcon(icon: _icons[i], selected: i == index, color: i == index ? look.accentFg : look.muted),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          ),
        ),
      ),
      ),
    );
  }
}

const _pages = [NutritionScreen(), ActivityScreen(), WeightScreen(), StatsScreen(), ProfileScreen()];

/// Значок нижнего меню: при выборе коротко увеличивается и возвращается.
class _PopIcon extends StatefulWidget {
  final IconData icon;
  final bool selected;
  final Color color;
  const _PopIcon({required this.icon, required this.selected, required this.color});
  @override
  State<_PopIcon> createState() => _PopIconState();
}

class _PopIconState extends State<_PopIcon> with SingleTickerProviderStateMixin {
  late final AnimationController ac = AnimationController(vsync: this, duration: const Duration(milliseconds: 260), value: 1);

  @override
  void didUpdateWidget(_PopIcon old) {
    super.didUpdateWidget(old);
    if (widget.selected && !old.selected && !reduceMotion(context)) ac.forward(from: 0);
  }

  @override
  void dispose() {
    ac.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: ac,
        builder: (_, child) => Transform.scale(scale: 1 + 0.2 * math.sin(math.pi * ac.value), child: child),
        child: Icon(widget.icon, size: 27, color: widget.color),
      );
}
