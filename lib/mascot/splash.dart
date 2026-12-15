// Заставка при запуске: геккон подбегает к названию и облизывает его.
// Порт эталона docs/mascot/splash.html. Макет 360 × 780, масштаб по ширине, вертикаль от центра.

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'gecko.dart';

const _bg = Color(0xFF121517);
const _lime = Color(0xFFCCFF33);
const _d0 = .10; // пустой экран в начале, с
const _run = .9, _lick = .42, _fade = .3, _fade0 = 1.45;
const _sc = 1.5; // масштаб геккона

/// Файл с режимом геккона: заставке он нужен раньше, чем загрузятся данные.
const geckoModeFile = 'gecko_mode';

double _sm(double x) => x <= 0 ? 0 : (x >= 1 ? 1 : x * x * (3 - 2 * x));

/// Путь заставки: кубическая Безье в координатах экрана, шаг пути — 1 единица геккона.
class _SplashPath {
  final GPath path = GPath();
  late final double total, stride;
  late final double endAngle;

  _SplashPath() {
    const cp = [Offset(-34, 592), Offset(105, 604), Offset(200, 530), Offset(200, 418)];
    Offset bez(double t) {
      final u = 1 - t;
      return cp[0] * (u * u * u) + cp[1] * (3 * u * u * t) + cp[2] * (3 * u * t * t) + cp[3] * (t * t * t);
    }

    final raw = [for (var i = 0; i <= 2000; i++) bez(i / 2000) / _sc];
    final cum = <double>[0];
    for (var i = 1; i < raw.length; i++) {
      cum.add(cum[i - 1] + (raw[i] - raw[i - 1]).distance);
    }
    final pts = <Offset>[];
    var j = 1;
    for (double d = 0; d <= cum.last; d += 1) {
      while (cum[j] < d) {
        j++;
      }
      final span = cum[j] - cum[j - 1];
      final k = (d - cum[j - 1]) / (span == 0 ? 1 : span);
      pts.add(Offset.lerp(raw[j - 1], raw[j], k)!);
    }
    final x = path.x, y = path.y, a = path.a;
    x.clear();
    y.clear();
    a.clear();
    path.s0 = -400;
    // до старта тело продолжает траекторию по прямой за левым краем
    final a0 = math.atan2(pts[3].dy - pts[0].dy, pts[3].dx - pts[0].dx);
    for (var i = 0; i < 400; i++) {
      final d = 400 - i;
      x.add(pts[0].dx - math.cos(a0) * d);
      y.add(pts[0].dy - math.sin(a0) * d);
      a.add(a0);
    }
    for (var i = 0; i < pts.length; i++) {
      final n = pts[math.min(pts.length - 1, i + 1)], p = pts[math.max(0, i - 1)];
      x.add(pts[i].dx);
      y.add(pts[i].dy);
      a.add(math.atan2(n.dy - p.dy, n.dx - p.dx));
    }
    final n = pts.length - 1;
    endAngle = a.last;
    for (var i = 1; i < 300; i++) {
      x.add(pts[n].dx + math.cos(endAngle) * i);
      y.add(pts[n].dy + math.sin(endAngle) * i);
      a.add(endAngle);
    }
    total = n.toDouble();
    stride = total / (3 + .025); // ровно 3 шага, остановка с фазой 0,025: все лапы стоят
  }
}

/// Язык во время облизывания (tau — с от остановки).
Tongue? _tongueAt(double tau) {
  if (tau < 0 || tau > _lick) return null;
  final out = tau < .1 ? _sm(tau / .1) : (tau < .32 ? 1.0 : 1 - _sm((tau - .32) / .1));
  final sweep = tau < .1 ? 0.0 : (tau < .32 ? math.sin((tau - .1) / .22 * math.pi * 2) : 0.0);
  return Tongue(38 * out, k: .035 * sweep, w: .6 * out, ph: tau * 18);
}

enum _Mode { live, still, none }

/// Корень приложения на время запуска: заставка, пока грузятся данные, потом приложение проявляется поверх.
class SplashGate extends StatefulWidget {
  final Future<void> loading;
  final Widget Function() app;
  const SplashGate({super.key, required this.loading, required this.app});
  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> with SingleTickerProviderStateMixin {
  static final _sp = _SplashPath();
  late final Ticker _ticker = createTicker(_tick);
  final _repaint = _Ping();
  double _tv = 0; // с от первого кадра
  bool _loaded = false, _done = false;
  double? _fadeAt;
  _Mode? _readMode; // из файла, пока не решено — null
  _Mode? _mode; // зафиксирован на старте анимации
  Widget? _app;
  late final double _titleSize = _fitTitle();

  @override
  void initState() {
    super.initState();
    _ticker.start();
    _loadMode();
    widget.loading.catchError((Object _) {}).whenComplete(() {
      if (!mounted) return;
      setState(() {
        _loaded = true;
        _app = widget.app();
      });
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  Future<void> _loadMode() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final f = File('${dir.path}/$geckoModeFile');
      final v = await f.exists() ? (await f.readAsString()).trim() : 'live';
      _readMode = v == 'hidden' ? _Mode.none : (v == 'still' ? _Mode.still : _Mode.live);
    } catch (_) {
      _readMode = _Mode.live;
    }
  }

  void _tick(Duration e) {
    _tv = e.inMicroseconds / 1e6;
    if (_mode == null && _tv >= _d0) {
      final reduce = WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;
      _mode = reduce ? _Mode.none : (_readMode ?? _Mode.live);
    }
    // приложение проявляется: живой геккон — после облизывания, иначе не раньше 0,6 с
    if (_fadeAt == null && _loaded && _mode != null && _tv >= (_mode == _Mode.live ? _fade0 : .6)) {
      _fadeAt = _tv;
    }
    final fa = _fadeAt;
    if (fa != null) {
      if (_tv - fa >= _fade) {
        _ticker.stop();
        setState(() => _done = true);
        return;
      }
      setState(() {}); // прозрачность приложения
    }
    _repaint.ping();
  }

  /// Размер названия: 64 на ширине 360, но не шире 260 (как в эталоне).
  static double _fitTitle() {
    final tp = TextPainter(
      text: const TextSpan(
          text: 'EasyLife', style: TextStyle(fontFamily: 'DMSansSplash', fontWeight: FontWeight.w800, fontSize: 100, letterSpacing: 1.5 * 100 / 54)),
      textDirection: TextDirection.ltr,
    )..layout();
    final w = tp.width;
    tp.dispose();
    return w <= 0 ? 64 : math.min(64, 100 * 260 / w);
  }

  void _paint(Canvas c, Size size) {
    c.drawRect(Offset.zero & size, Paint()..color = _bg);
    final mode = _mode;
    if (mode == null) return; // первые 0,1 с — пустой экран
    final k = size.width / 360;
    c.save();
    c.translate(0, size.height / 2 - 390 * k);
    c.scale(k);
    final g = _tv - _d0;
    _title(c, g, mode == _Mode.live);
    _spinner(c, g);
    if (mode != _Mode.none) _gecko(c, g, mode == _Mode.live);
    c.restore();
  }

  void _title(Canvas c, double g, bool react) {
    final lt = g - _run;
    var sc = 1.0, gl = 0.0;
    if (react && lt > .08 && lt < .5) {
      final q = (lt - .08) / .42;
      sc = 1 + .035 * math.sin(q * math.pi) * math.exp(-q * 1.5);
      gl = math.sin(math.min(1, q * 1.4) * math.pi);
    }
    final op = _sm(g / .25);
    final a = (op * 255).round();
    final tp = TextPainter(
      text: TextSpan(
        style: TextStyle(fontFamily: 'DMSansSplash', fontWeight: FontWeight.w800, fontSize: _titleSize, letterSpacing: 1.5),
        children: [
          TextSpan(text: 'Easy', style: TextStyle(color: const Color(0xFFF2F4F5).withAlpha(a))),
          TextSpan(text: 'Life', style: TextStyle(color: _lime.withAlpha(a))),
        ],
      ),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout();
    c.save();
    c.translate(180, 302);
    c.scale(sc);
    c.translate(-180, -302);
    tp.paint(c, Offset(180 - tp.width / 2, 312 - tp.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
    tp.dispose();
    if (gl > 0) {
      c.drawOval(Rect.fromCenter(center: const Offset(200, 304), width: 52 * gl, height: 10 * gl),
          Paint()..color = Colors.white.withAlpha((.18 * gl * op * 255).round()));
    }
    c.restore();
  }

  /// Пунктирная дуга: длина 12–67 % окружности, период 1,25 с, вращение 300°/с.
  void _spinner(Canvas c, double g) {
    const r = 24.0, cx = 180.0, cy = 623.0;
    final circ = 2 * math.pi * r;
    final q = (g * .8) % 1;
    final len = circ * (.12 + .55 * (.5 - .5 * math.cos(q * 2 * math.pi)));
    final rot = g * 300 * math.pi / 180;
    final p = Paint()
      ..color = _lime.withAlpha((_sm(g / .25) * 255).round())
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    final rect = Rect.fromCircle(center: const Offset(cx, cy), radius: r);
    for (double acc = 0; acc < len; acc += 12) {
      c.drawArc(rect, rot + acc / r, math.min(7, len - acc) / r, false, p);
    }
  }

  void _gecko(Canvas c, double g, bool live) {
    final sp = _sp;
    final gait = Gait(stride: sp.stride, duty: .55, amp: 3, l1: 16, l2: 15, tailK: .3);
    double s, move = 0, idle = 0, curl;
    Tongue? tongue;
    var t = g;
    if (!live) {
      // статичный режим: сразу конечная поза, хвост свёрнут, язык спрятан
      s = sp.total;
      curl = -1.3;
      t = 0;
    } else if (g < _run) {
      final x = g / _run;
      s = sp.total * (1 - (1 - x) * (1 - x));
      move = math.min(1, 3.2 * (1 - x));
      curl = 0;
    } else {
      s = sp.total;
      final tau = g - _run;
      tongue = _tongueAt(tau);
      idle = 1;
      curl = -1.3 * _sm(math.min(1, tau / .55));
    }
    // задняя правая лапа на остановке встаёт на 24 назад вдоль тела
    final pF = ((sp.total / sp.stride) % 1 + 1) % 1;
    final land = Landing(3, sp.total - (pF - .55 / 2) * sp.stride, -math.cos(sp.endAngle) * 24, -math.sin(sp.endAngle) * 24);
    final st = GState(move: _sm(move), idle: idle, t: t, curl: curl, tongue: tongue, gait: gait, land: land);
    c.save();
    c.scale(_sc);
    paintGecko(c, sp.path, s, st);
    c.restore();
  }

  @override
  Widget build(BuildContext context) {
    final fa = _fadeAt;
    final op = _done ? 1.0 : (fa == null ? 0.0 : _sm((_tv - fa) / _fade));
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        // заставка снизу; когда приложение проявилось — убирается (место в дереве то же, приложение не пересоздаётся)
        if (_done)
          const SizedBox.shrink()
        else
          Positioned.fill(child: CustomPaint(painter: _SplashPainter(_paint, _repaint))),
        if (_app != null)
          Positioned.fill(
            child: IgnorePointer(ignoring: !_done, child: Opacity(opacity: op, child: _app)),
          ),
      ],
    );
  }
}

class _Ping extends ChangeNotifier {
  void ping() => notifyListeners();
}

class _SplashPainter extends CustomPainter {
  final void Function(Canvas c, Size size) fn;
  _SplashPainter(this.fn, Listenable repaint) : super(repaint: repaint);
  @override
  void paint(Canvas canvas, Size size) => fn(canvas, size);
  @override
  bool shouldRepaint(_SplashPainter old) => true;
}
