// Геккон на страницах: слой в карточке, позы, сон, секрет в настройках, реакция на вес.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../state.dart';
import '../ui.dart';
import 'gecko.dart';

// ---------------------------------------------------------------------------
// Режим и бездействие
// ---------------------------------------------------------------------------

enum GeckoMode { live, still, hidden }

/// Режим с учётом настройки и системного «меньше анимаций».
GeckoMode geckoMode(BuildContext c) {
  if (app.geckoMode == 'hidden') return GeckoMode.hidden;
  if (app.geckoMode == 'still' || reduceMotion(c)) return GeckoMode.still;
  return GeckoMode.live;
}

/// Последнее касание экрана: через 30 с без касаний геккон замирает.
DateTime _lastTouch = DateTime.now();
final _touch = _Repaint();

/// Вызывается при каждом касании экрана (Listener в main.dart).
void geckoPoke() {
  _lastTouch = DateTime.now();
  _touch.ping();
}

bool get _idleTooLong => DateTime.now().difference(_lastTouch) > const Duration(seconds: 30);

/// Сигнал «день закрыт в цели»: геккон на Питании облизывается.
final geckoLick = ValueNotifier<int>(0);

/// Часы геккона: ≈30 кадров/с во время движения, редко в паузе, стоят в фоне и после 30 с без касаний.
class GeckoClock {
  final void Function(double t) onFrame;
  final bool Function() fast;
  late final Ticker _ticker;
  double t = 0, _since = 1;
  Duration _prev = Duration.zero;
  bool _enabled = false;

  GeckoClock(TickerProvider vsync, this.onFrame, this.fast) {
    _ticker = vsync.createTicker(_tick);
    _touch.addListener(_wake);
  }

  void start() {
    _enabled = true;
    if (_ticker.isActive || _idleTooLong) return;
    _prev = Duration.zero;
    _since = 1;
    _ticker.start();
  }

  void stop() {
    _enabled = false;
    if (_ticker.isActive) _ticker.stop();
  }

  void _wake() {
    if (_enabled && !_ticker.isActive) {
      _prev = Duration.zero;
      _ticker.start();
    }
  }

  void _tick(Duration e) {
    final dt = ((e - _prev).inMicroseconds / 1e6).clamp(0.0, .1);
    _prev = e;
    if (_idleTooLong) {
      _ticker.stop();
      return;
    }
    t += dt;
    _since += dt;
    if (_since >= (fast() ? 1 / 30 : 1 / 8) - .004) {
      _since = 0;
      onFrame(t);
    }
  }

  void dispose() {
    _touch.removeListener(_wake);
    _ticker.dispose();
  }
}

class _Repaint extends ChangeNotifier {
  void ping() => notifyListeners();
}

/// Холст в единицах эталона: голова позы в точке [at] (px), масштаб [scale].
void _withPose(Canvas c, Offset at, double scale, void Function() draw) {
  c.save();
  c.translate(at.dx, at.dy);
  c.scale(scale);
  draw();
  c.restore();
}

/// Как [_withPose], но геккон в [geckoZoom] раз крупнее, а центр фигуры остаётся там же, где был.
void _withPoseZ(Canvas c, GeckoPose p, Offset at, double scale, void Function() draw, {double zoom = geckoZoom}) {
  final m = poseBounds(p).center; // центр фигуры относительно головы, в единицах эталона
  _withPose(c, at + m * (scale * (1 - zoom)), scale * zoom, draw);
}

// ---------------------------------------------------------------------------
// Слой в карточке: гуляет (Активность, Дневник) или прячется под кольцом (Питание)
// ---------------------------------------------------------------------------

/// Ставится в Stack карточки под содержимым (Positioned.fill). Содержимое и кольцо рисуются поверх.
class GeckoLayer extends StatefulWidget {
  final bool seek; // true — прячется под [target], false — гуляет
  final double scale;
  final GlobalKey? target; // кольцо: цель и опора статичной позы
  final List<GlobalKey> avoid; // зоны текста: там не останавливается
  final GeckoPose pose; // статичная поза
  final Offset poseAt; // голова позы относительно центра цели (или центра слоя), px
  final bool lick; // облизываться по сигналу geckoLick
  const GeckoLayer({
    super.key,
    required this.seek,
    required this.scale,
    this.target,
    this.avoid = const [],
    required this.pose,
    required this.poseAt,
    this.lick = false,
  });

  @override
  State<GeckoLayer> createState() => _GeckoLayerState();
}

class _GeckoLayerState extends State<GeckoLayer> with SingleTickerProviderStateMixin {
  final _paintKey = GlobalKey();
  final _repaint = _Repaint();
  final _rnd = math.Random();
  late final GeckoClock _clock = GeckoClock(this, _frame, () => _licking || (_mover?.running ?? true));
  GeckoMover? _mover;
  GFrame? _f;
  bool _painted = false;
  GeckoMode _mode = GeckoMode.live;
  // облизывание
  int _lickK = 0;
  double _lickT0 = -99;
  bool _stillTongue = false;
  Timer? _stillTimer;

  bool get _licking => _clock.t - _lickT0 < tongueDur[_lickK] + .4;

  @override
  void initState() {
    super.initState();
    if (widget.lick) geckoLick.addListener(_onLick);
  }

  @override
  void dispose() {
    geckoLick.removeListener(_onLick);
    _stillTimer?.cancel();
    _clock.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _onLick() {
    if (!mounted) return;
    if (_mode == GeckoMode.still) {
      setState(() => _stillTongue = true);
      _stillTimer?.cancel();
      _stillTimer = Timer(const Duration(milliseconds: 2500), () {
        if (mounted) setState(() => _stillTongue = false);
      });
      return;
    }
    _lickK = _rnd.nextInt(6);
    _lickT0 = _clock.t;
    _clock.start();
  }

  /// Масштаб на экране: масштаб места × общий размер геккона.
  double get _k => widget.scale * geckoZoom;

  RenderBox? get _box => _paintKey.currentContext?.findRenderObject() as RenderBox?;

  /// Прямоугольник виджета по ключу в координатах слоя, px.
  Rect? _rectOf(GlobalKey k) {
    final me = _box, rb = k.currentContext?.findRenderObject() as RenderBox?;
    if (me == null || rb == null || !me.attached || !rb.attached || !me.hasSize || !rb.hasSize) return null;
    final o = rb.localToGlobal(Offset.zero) - me.localToGlobal(Offset.zero);
    return o & rb.size;
  }

  Offset _anchor(Size size) {
    final t = widget.target == null ? null : _rectOf(widget.target!);
    return (t?.center ?? size.center(Offset.zero)) + widget.poseAt;
  }

  void _frame(double t) {
    final me = _box;
    if (me == null || !me.hasSize) return;
    final k = _k;
    final w = me.size.width / k, h = me.size.height / k;
    if (_licking) {
      _repaint.ping();
      return;
    }
    final zones = [
      for (final z in widget.avoid)
        if (_rectOf(z) case final r?) Rect.fromLTRB(r.left / k, r.top / k, r.right / k, r.bottom / k),
    ];
    if (widget.seek) {
      final tr = widget.target == null ? null : _rectOf(widget.target!);
      final target = (tr?.center ?? me.size.center(Offset.zero)) / k;
      final s = (_mover ??= Seeker(_rnd, w: w, h: h, target: target, spawns: const [])) as Seeker;
      s
        ..w = w
        ..h = h
        ..target = target
        ..spawns = [
          // только сверху, снизу, справа и из правых углов: слева текст
          (r) => Offset(w * .52 + r.nextDouble() * w * .44, -170),
          (r) => Offset(w * .52 + r.nextDouble() * w * .44, h + 170),
          (r) => Offset(w + 170, h * .11 + r.nextDouble() * h * .76),
          (r) => Offset(w + 130, -130),
          (r) => Offset(w + 130, h + 130),
        ];
    } else {
      // отступ от краёв на экране прежний, в единицах геккона — меньше во столько раз, во сколько он крупнее
      final mg = math.min(135.0 / geckoZoom, math.min(w, h) * .3);
      if (_mover == null) {
        // старт в случайной точке, не на тексте
        var x = w * .6, y = h * .5;
        final bad = inZones(zones);
        for (var i = 0; i < 20; i++) {
          x = mg + _rnd.nextDouble() * math.max(1, w - 2 * mg);
          y = mg + _rnd.nextDouble() * math.max(1, h - 2 * mg);
          if (!bad(x, y)) break;
        }
        // крупный геккон делает перебежки короче: 2–4 шага
        _mover = Walker(_rnd, x, y, _rnd.nextDouble() * math.pi * 2, boxSteer(0, 0, w, h, mg), maxSteps: geckoZoom > 1 ? 4 : 6);
      }
      final wk = _mover as Walker;
      wk
        ..steer = boxSteer(0, 0, w, h, mg)
        ..repel = zones.isEmpty ? null : zoneRepel(zones)
        ..noStop = zones.isEmpty ? null : inZones(zones);
    }
    _f = _mover!.step(t);
    _painted = false;
    _repaint.ping();
  }

  void _paint(Canvas c, Size size) {
    c.clipRect(Offset.zero & size);
    final still = _mode == GeckoMode.still;
    if (still || _licking) {
      final tf = still ? null : tongueAnim(_lickK, _clock.t - _lickT0);
      _withPose(c, _anchor(size), _k, () {
        paintPose(c, widget.pose,
            tongue: still ? (_stillTongue ? const Tongue(12) : null) : tf?.tongue,
            look: tf?.look ?? 0,
            sleep: tf?.sleep ?? false);
      });
      return;
    }
    final f = _f;
    if (f == null || _mover == null) return;
    c.save();
    c.scale(_k);
    if (_painted) f.st.dt = 0; // повторная отрисовка того же кадра: хвост не сглаживаем второй раз
    paintGecko(c, _mover!.path, f.s, f.st);
    _painted = true;
    c.restore();
  }

  @override
  Widget build(BuildContext context) {
    _mode = geckoMode(context);
    if (_mode == GeckoMode.hidden) {
      _clock.stop();
      return const SizedBox.shrink();
    }
    if (_mode == GeckoMode.live) {
      _clock.start();
    } else {
      _clock.stop();
      // статичная поза стоит у кольца: перерисовать после раскладки, когда кольцо уже на месте
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _repaint.ping();
      });
    }
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(key: _paintKey, painter: _FnPainter(_paint, _repaint), size: Size.infinite),
      ),
    );
  }
}

class _FnPainter extends CustomPainter {
  final void Function(Canvas c, Size size) fn;
  _FnPainter(this.fn, [Listenable? repaint]) : super(repaint: repaint);
  @override
  void paint(Canvas canvas, Size size) => fn(canvas, size);
  @override
  bool shouldRepaint(_FnPainter old) => true;
}

// ---------------------------------------------------------------------------
// Неподвижная поза (Профиль)
// ---------------------------------------------------------------------------

class GeckoPoseView extends StatelessWidget {
  final GeckoPose pose;
  final double scale;
  final Size size;
  final Offset headAt;
  final Tongue? tongue;
  const GeckoPoseView({super.key, required this.pose, required this.scale, required this.size, required this.headAt, this.tongue});

  @override
  Widget build(BuildContext context) {
    if (geckoMode(context) == GeckoMode.hidden) return const SizedBox.shrink();
    return IgnorePointer(
      child: CustomPaint(
        size: size,
        painter: _FnPainter((c, _) => _withPose(c, headAt, scale, () => paintPose(c, pose, tongue: tongue))),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Секрет в настройках: нажатие — анимация языка
// ---------------------------------------------------------------------------

class SecretGecko extends StatefulWidget {
  const SecretGecko({super.key});
  @override
  State<SecretGecko> createState() => _SecretGeckoState();
}

class _SecretGeckoState extends State<SecretGecko> with SingleTickerProviderStateMixin {
  static final _pose = GeckoPose(-100, (i) => i < 120 ? .006 : .012, curl: .35);
  static const _z = 1.5; // здесь геккон ×1,5, а не как на страницах (выбор пользователя)
  final _repaint = _Repaint();
  late final GeckoClock _clock = GeckoClock(this, (_) => _repaint.ping(), () => true);
  int _k = 0;
  double _t0 = -99;
  bool _out = false; // статичный режим: язык наружу

  @override
  void dispose() {
    _clock.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _tap() {
    if (geckoMode(context) == GeckoMode.still) {
      setState(() => _out = !_out);
      return;
    }
    _k = math.Random().nextInt(6);
    _t0 = _clock.t;
    _clock.start();
    Future.delayed(Duration(milliseconds: ((tongueDur[_k] + .3) * 1000).round()), () {
      if (mounted && _clock.t - _t0 >= tongueDur[_k]) _clock.stop();
      _repaint.ping();
    });
  }

  @override
  Widget build(BuildContext context) {
    final mode = geckoMode(context);
    if (mode == GeckoMode.hidden) return const SizedBox.shrink();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _tap,
      child: CustomPaint(
        size: const Size(84 * _z, 96 * _z),
        painter: _FnPainter((c, size) {
          final c0 = _clock.t - _t0;
          final tf = mode == GeckoMode.live && c0 < tongueDur[_k] + .2 ? tongueAnim(_k, c0) : const TongueFrame();
          _withPose(c, const Offset(46 * _z, 20 * _z), .45 * _z, () {
            paintPose(c, _pose,
                tongue: mode == GeckoMode.still ? (_out ? const Tongue(13) : null) : tf.tongue, look: tf.look, sleep: tf.sleep);
          });
        }, _repaint),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Сон: спящий геккон, поза случайная на каждую ночь
// ---------------------------------------------------------------------------

const _sleepColor = Color(0xFFB07CFF);

final _sleepPoses = [
  GeckoPose(-120, (_) => .028, sleep: true, curl: -1.4), // калачик
  GeckoPose(180, (i) => i < 110 ? 0 : .012, sleep: true, fs: .65, curl: -.8, footOff: const [
    [4, 12, 30],
    [4, 12, 30],
    [-2, 12, 150],
    [-2, 12, 150],
  ]), // гамак
  GeckoPose(-90, (_) => .004, sleep: true, fs: .6, bodyFill: const Color(0xFFE3FA8E), curl: .3, footOff: const [
    [-2, 16, -70],
    [-2, 16, -70],
    [2, 16, -110],
    [2, 16, -110],
  ]), // на спинке
  GeckoPose(180, (_) => .001, sleep: true, fs: .75, curl: -.25, footOff: const [
    [22, 4, -20],
    [22, 4, -20],
    [0, 15, 150],
    [0, 15, 150],
  ]), // голова на лапках
];

/// Поза на ночь [date]: случайная, но одна и та же весь день.
int sleepPoseFor(String date) => math.Random(date.hashCode).nextInt(4);

class SleepGecko extends StatefulWidget {
  final String date;
  const SleepGecko({super.key, required this.date});
  @override
  State<SleepGecko> createState() => _SleepGeckoState();
}

class _SleepGeckoState extends State<SleepGecko> with SingleTickerProviderStateMixin {
  final _repaint = _Repaint();
  late final GeckoClock _clock = GeckoClock(this, (_) => _repaint.ping(), () => true);

  @override
  void dispose() {
    _clock.dispose();
    _repaint.dispose();
    super.dispose();
  }

  /// «z» из клеток: (x, y) — линия, на которой стояла бы буква; клетка [cell], прозрачность [alpha].
  void _z(Canvas c, double x, double y, double cell, double alpha) =>
      paintPxIcon(c, x, y - 8, pxZ, cell, _sleepColor.withAlpha((alpha * 255).round()));

  void _zz(Canvas c, double t, double x, double y, bool still) {
    if (still) {
      _z(c, x, y, 1.6, .55);
      _z(c, x + 7, y - 10, 2.2, .8);
      _z(c, x + 16, y - 24, 2.8, 1);
      return;
    }
    // всплывают и растут: клетка от 1,6 до 3
    for (var i = 0; i < 3; i++) {
      final p = (t * .45 + i / 3) % 1;
      _z(c, x + p * 14, y - p * 30, 1.6 + p * 1.4, 1 - p);
    }
  }

  void _paint(Canvas c, Size size, bool still) {
    // сцена эталона 240 × 150
    final k = math.min(size.width / 240, size.height / 150);
    c.translate((size.width - 240 * k) / 2, (size.height - 150 * k) / 2);
    c.scale(k);
    final t = _clock.t;
    final i = sleepPoseFor(widget.date);
    final p = _sleepPoses[i];
    switch (i) {
      case 0:
        _withPoseZ(c, p, const Offset(120, 92), .6, () => paintPose(c, p));
        _zz(c, t, 160, 52, still);
      case 1:
        // гамак покачивается
        final sw = still ? 0.0 : math.sin(t * 1.4) * 3;
        c.save();
        c.translate(120, -40);
        c.rotate(sw * math.pi / 180);
        c.translate(-120, 40);
        final rope = Paint()
          ..color = const Color(0xFF8F999E)
          ..strokeWidth = 1.6;
        c.drawLine(const Offset(10, 70), const Offset(34, 76), rope);
        c.drawLine(const Offset(230, 70), const Offset(206, 76), rope);
        final net = Path()
          ..moveTo(32, 76)
          ..quadraticBezierTo(120, 30, 208, 76)
          ..quadraticBezierTo(120, 128, 32, 76)
          ..close();
        c.drawPath(net, Paint()..color = _sleepColor);
        c.drawPath(
            net,
            Paint()
              ..color = gLine
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.4
              ..strokeJoin = StrokeJoin.round);
        c.drawPath(
            Path()
              ..moveTo(56, 76)
              ..quadraticBezierTo(120, 54, 184, 76)
              ..moveTo(56, 78)
              ..quadraticBezierTo(120, 102, 184, 78),
            Paint()
              ..color = const Color(0xFF9A68E8)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6);
        _withPoseZ(c, p, const Offset(86, 78), .5, () => paintPose(c, p));
        c.restore();
        _zz(c, t, 178, 40, still);
      case 2:
        // дышит
        final br = still ? 1.0 : 1 + math.sin(t * 2) * .02;
        // «На спинке» длинная по высоте: ×1,5, иначе не помещается в блок (выбор пользователя)
        _withPoseZ(c, p, const Offset(120, 50), .66 * br, () => paintPose(c, p), zoom: math.min(1.5, geckoZoom));
        _zz(c, t, 160, 46, still);
      default:
        _withPoseZ(c, p, const Offset(60, 76), .66, () => paintPose(c, p));
        _zz(c, t, 42, 40, still);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = geckoMode(context);
    if (mode == GeckoMode.hidden) {
      _clock.stop();
      return const SizedBox.shrink();
    }
    final still = mode == GeckoMode.still;
    if (still) {
      _clock.stop();
    } else {
      _clock.start();
    }
    return SizedBox(
      height: 104,
      child: IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(painter: _FnPainter((c, s) => _paint(c, s, still), _repaint), size: Size.infinite),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Вес: радость или удивление после сохранения
// ---------------------------------------------------------------------------

class WeightGecko extends StatefulWidget {
  final bool joy;
  const WeightGecko({super.key, required this.joy});
  @override
  State<WeightGecko> createState() => _WeightGeckoState();
}

class _WeightGeckoState extends State<WeightGecko> with SingleTickerProviderStateMixin {
  static final _pose = GeckoPose(-90, (_) => .004, curl: .3);
  final _repaint = _Repaint();
  late final GeckoClock _clock = GeckoClock(this, (_) => _repaint.ping(), () => true);
  static const _head = Offset(56, 62); // голова на холсте

  @override
  void initState() {
    super.initState();
    HapticFeedback.lightImpact();
  }

  @override
  void dispose() {
    _clock.dispose();
    _repaint.dispose();
    super.dispose();
  }

  double _sm(double x) => x <= 0 ? 0 : (x >= 1 ? 1 : x * x * (3 - 2 * x));

  void _paint(Canvas c, bool still) {
    final t = still ? 99.0 : _clock.t;
    // выскакивает: 0 → 1.12 → 1
    final pop = t < .3 ? _sm(t / .3) * 1.12 : (t < .45 ? 1.12 - .12 * _sm((t - .3) / .15) : 1.0);
    final rc = t - .3; // время реакции
    var hop = 0.0;
    if (widget.joy) {
      if (!still && rc > 0 && rc < 1.4) hop = (math.sin(rc * 5)).abs() * 6;
      final tg = still ? const Tongue(12) : (rc > 0 ? Tongue.flick(flick(rc, 1.1, 0)) : null);
      _withPose(c, _head.translate(0, -hop), .45 * geckoZoom * pop, () => paintPose(c, _pose, joy: rc > 0 || still, tongue: tg));
      // искорки ✦ из клеток: всплывают, растут и тают
      if (rc > 0 || still) {
        for (var i = 0; i < 3; i++) {
          final p = still ? 0.0 : (rc * .8 + i / 3) % 1;
          final x = _head.dx - 36 + i * 28 + (still ? 0 : math.sin(i * 2 + rc) * 6);
          final y = still ? _head.dy + const [-62.0, -76.0, -68.0][i] : _head.dy - 62 - p * 30;
          final cell = still ? const [1.6, 2.2, 1.8][i] : 1.4 + p;
          paintPxIcon(c, x, y, pxSpark, cell, const Color(0xFFCCFF33).withAlpha(((1 - p) * 255).round()));
        }
      }
      return;
    }
    // удивление
    final sur = still ? 1.0 : (rc > 0 ? _sm(rc / .15) : 0.0);
    if (!still && rc > 0 && rc < .4) hop = math.sin(rc / .4 * math.pi) * 8;
    _withPose(c, _head.translate(0, -hop), .45 * geckoZoom * pop, () => paintPose(c, _pose, surprise: sur));
    if (sur <= .05) return;
    final cx = _head.dx, cy = _head.dy - 6 - hop;
    // чёрточки и капелька крупнее вместе с гекконом: ×1,5 при геккона ×2
    final g = (1 + geckoZoom) / 2;
    c.save();
    c.translate(cx, cy);
    c.scale(g);
    c.translate(-cx, -cy);
    // чёрточки из клеток по 2
    final px = PixelSheet(2);
    const angs = [-55.0, -22.0, 11.0, 44.0];
    for (var i = 0; i < 4; i++) {
      final a0 = (angs[i] - 90) * math.pi / 180;
      final w = still ? 0.0 : math.sin(rc * 11 + i * 1.7);
      final r0 = 18 + 2 * w;
      final r1 = still ? r0 + 8 : r0 + 6 + 4.5 * (.5 + .5 * math.sin(rc * 9 + i * 2.3));
      px.seg(Offset(cx + math.cos(a0) * r0, cy + math.sin(a0) * r0), Offset(cx + math.cos(a0) * r1, cy + math.sin(a0) * r1), 2.4,
          const Color(0xFFFFB86B));
    }
    px.build(outline: false).paint(c, opacity: sur);
    // капелька пота из клеток стекает и повторяется
    final dp = still ? 0.0 : (rc % 1.1) / 1.1;
    final dy = still ? _head.dy - 10 : cy - 12 + _sm(dp) * 22;
    final da = still ? 1.0 : sur * (1 - _sm((dp - .7) / .3));
    paintPxIcon(c, cx + 15, dy - 6, pxDrop, 2.2, const Color(0xFF5AB4FF).withAlpha((da * 255).round()));
    c.restore();
  }

  @override
  Widget build(BuildContext context) {
    final mode = geckoMode(context);
    if (mode == GeckoMode.hidden) return const SizedBox.shrink();
    final still = mode == GeckoMode.still;
    if (!still) _clock.start();
    return IgnorePointer(
      // высота по геккону: голова + тело до кончика хвоста (геккон крупнее — окно выше)
      child: CustomPaint(
          size: Size(112, math.max(120, _head.dy + poseBounds(_pose).bottom * .45 * geckoZoom + 6)),
          painter: _FnPainter((c, _) => _paint(c, still), _repaint)),
    );
  }
}
