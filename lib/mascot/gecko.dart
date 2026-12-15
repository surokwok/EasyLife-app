// Маскот-геккон: геометрия, рисование и движение.
// Порт эталона docs/mascot/gecko.html, places-v4.html, sleep-tongue-final.html.
// Все размеры — в единицах эталона; на экран геккон выводится с масштабом.

import 'dart:math' as math;
import 'dart:ui';

import 'pixel.dart';

export 'pixel.dart';

const gBody = Color(0xFFC8F53C);
const gSpot = Color(0xFF9FCB1E);
const gEye = Color(0xFF121517);
const gLine = Color(0xFF16220A);
const gWhite = Color(0xFFF4F7E8);
const gTongue = Color(0xFFFF7A93);
const gCheek = Color(0xFFFF8FA3);
const _ow = 3.2;

const gStride = 25.0, _duty = .62, _amp = 4.0, gBodyLen = 124.0, _ut = .36, _n = 60;
const _deg = math.pi / 180;

/// Ширина силуэта в точке u (0 — нос, 1 — кончик хвоста).
double _w(double u) => u < .36
    ? (u < .04
        ? 8 + 50 * u
        : u < .17
            ? 10 + (u - .04) * 15
            : u < .3
                ? 12 - (u - .17) * 20
                : 9.4 - (u - .3) * 45)
    : math.max(.7, 6.7 * math.pow(1 - (u - .36) / .64, 1.15).toDouble());

double _smooth(double x) => x <= 0 ? 0 : (x >= 1 ? 1 : x * x * (3 - 2 * x));

/// Угол в диапазоне −π…π.
double _wrap(double a) => ((a + math.pi * 3) % (2 * math.pi)) - math.pi;


/// Параметры походки. По умолчанию — обычный геккон на страницах; заставка задаёт свои.
class Gait {
  final double stride, duty, amp, l1, l2, tailK;
  const Gait({this.stride = gStride, this.duty = _duty, this.amp = _amp, this.l1 = 13, this.l2 = 12, this.tailK = 1});
  static const normal = Gait();
}

/// Последний шаг лапы [leg] ставит её со смещением (dx, dy) в опоре, которая начинается в smF.
/// Стоящая лапа не скользит: в опоре смещение целиком, в переносе к ней — плавно.
class Landing {
  final int leg;
  final double smF, dx, dy;
  const Landing(this.leg, this.smF, this.dx, this.dy);
}
/// Язык: длина, постоянный изгиб, волна, поверх головы.
class Tongue {
  final double len, k, w, ph;
  final bool over;
  const Tongue(this.len, {this.k = 0, this.w = 0, this.ph = 0, this.over = false});

  /// Короткий язычок из «силы» флика 0…1 (как число tongue в эталоне).
  static Tongue? flick(double v) => v > 0 ? Tongue(4 + 12 * v) : null;
}

/// Состояние кадра: фаза шага, волна, покой, взгляд, хвост, лицо.
class GState {
  double ph = 0, move = 0, idle = 0, t = 0, look = 0, curl = 0;
  double? dt; // задано — хвост запаздывает (сглаживание)
  Tongue? tongue;
  bool sleep = false, joy = false;
  double surprise = 0;
  Color? bodyFill;
  double fs = 1; // размер пальцев
  List<List<double>>? footOff; // лапы в заданной позе (сон)
  Gait gait;
  Landing? land;

  GState({
    this.move = 0,
    this.idle = 0,
    this.t = 0,
    this.look = 0,
    this.curl = 0,
    this.dt,
    this.tongue,
    this.sleep = false,
    this.joy = false,
    this.surprise = 0,
    this.bodyFill,
    this.fs = 1,
    this.footOff,
    this.gait = Gait.normal,
    this.land,
  });
}

class GPoint {
  final double x, y, a;
  const GPoint(this.x, this.y, this.a);
}

/// Путь головы: точки через единицу длины. Тело и хвост повторяют его.
class GPath {
  final List<double> x = [], y = [], a = [];
  double s0 = 0;
  final List<double?> ts = List.filled(_n + 1, null); // углы хвоста с запаздыванием

  GPoint at(double s) {
    final i = s - s0;
    final n = x.length - 1;
    final k = math.max(0, math.min(n - 1, i.floor()));
    final f = (i - k).clamp(0.0, 1.0);
    return GPoint(x[k] + (x[k + 1] - x[k]) * f, y[k] + (y[k + 1] - y[k]) * f, a[k] + (a[k + 1] - a[k]) * f);
  }

  /// Прямой путь длиной 400, голова в (hx, hy) смотрит по углу ha.
  void straight(double hx, double hy, double ha) {
    x.clear();
    y.clear();
    a.clear();
    s0 = -400;
    for (var i = 0; i <= 400; i++) {
      final d = 400 - i;
      x.add(hx - math.cos(ha) * d);
      y.add(hy - math.sin(ha) * d);
      a.add(ha);
    }
    ts.fillRange(0, ts.length, null);
  }

  /// Изогнутый путь для позы: curv(i) — поворот на шаге i назад от головы.
  void bent(double hx, double hy, double ha, double Function(int i) curv, [int len = 260]) {
    final pts = <GPoint>[];
    var px = hx, py = hy, pa = ha;
    for (var i = 0; i <= len; i++) {
      pts.add(GPoint(px, py, pa));
      pa -= curv(i);
      px -= math.cos(pa);
      py -= math.sin(pa);
    }
    x.clear();
    y.clear();
    a.clear();
    for (final p in pts.reversed) {
      x.add(p.x);
      y.add(p.y);
      a.add(p.a);
    }
    s0 = -len.toDouble();
    ts.fillRange(0, ts.length, null);
  }

  void put(double s, double px, double py, double pa) {
    final i = (s - s0).round();
    if (i >= x.length) {
      x.add(px);
      y.add(py);
      a.add(pa);
    } else if (i >= 0) {
      x[i] = px;
      y[i] = py;
      a[i] = pa;
    }
    // старое начало пути больше не нужно
    if (x.length > 3000) {
      x.removeRange(0, 1500);
      y.removeRange(0, 1500);
      a.removeRange(0, 1500);
      s0 += 1500;
    }
  }
}

class _Leg {
  final double u, s, o;
  final bool front;
  const _Leg(this.u, this.s, this.front, this.o);
}

const _legs = [_Leg(.07, -1, true, 0), _Leg(.07, 1, true, .5), _Leg(.31, -1, false, .5), _Leg(.31, 1, false, 0)];

class _Foot {
  final Offset pos;
  final double ang; // градусы
  const _Foot(this.pos, this.ang);
}

// ---------------------------------------------------------------------------
// Рисование кадра
// ---------------------------------------------------------------------------

double _lat(double u, GState st) => st.gait.amp * math.sin(2 * math.pi * st.ph) * math.sin(math.pi * math.min(u, .5) / .5) * st.move;

double _tailAng(double u, GState st) {
  final k = (u - _ut) / (1 - _ut);
  final a = .28 * st.gait.tailK * k * math.sin(2 * math.pi * st.ph - 1.0 - 3.2 * k) * st.move +
      st.idle * .045 * k * math.sin(st.t * 3.1 - 2.6 * k) +
      .05 * k * math.sin(st.t * 1.3 - 2 * k);
  return a + st.curl * (.8 * k + 3.8 * k * k * k * k);
}

GPoint _spinePt(GPath h, double u, double s, GState st) {
  final p = h.at(s - u * gBodyLen);
  final l = _lat(u, st);
  return GPoint(p.x - math.sin(p.a) * l, p.y + math.cos(p.a) * l, p.a);
}

/// Ось тела и хвоста: 61 точка (x, y, угол, u).
List<List<double>> _spine(GPath h, double s, GState st) {
  final out = <List<double>>[];
  var x0 = 0.0, y0 = 0.0;
  for (var i = 0; i <= _n; i++) {
    final u = i / _n;
    if (u <= _ut + 1e-9) {
      final p = _spinePt(h, u, s, st);
      out.add([p.x, p.y, p.a, u]);
      x0 = p.x;
      y0 = p.y;
    } else {
      final hp = h.at(s - u * gBodyLen);
      var ta = _tailAng(u, st);
      final dt = st.dt;
      if (dt != null) {
        final prev = h.ts[i] ?? ta;
        final tau = .05 + .16 * (u - _ut) / (1 - _ut);
        h.ts[i] = prev + (ta - prev) * (1 - math.exp(-dt / tau));
        ta = h.ts[i]!;
      }
      final d = hp.a + math.pi + ta;
      x0 += math.cos(d) * gBodyLen / _n;
      y0 += math.sin(d) * gBodyLen / _n;
      out.add([x0, y0, d - math.pi, u]);
    }
  }
  return out;
}

GPoint _attach(GPath h, _Leg l, double s, GState st) {
  final p = _spinePt(h, l.u, s, st);
  final w = _w(l.u) * .55 * l.s;
  return GPoint(p.x - math.sin(p.a) * w, p.y + math.cos(p.a) * w, p.a);
}

GPoint _homeAt(GPath h, _Leg l, double sm) {
  final p = h.at(sm - l.u * gBodyLen);
  final side = l.s * (_w(l.u) * .55 + 17), fw = l.front ? 3.0 : -6.0;
  return GPoint(p.x - math.sin(p.a) * side + math.cos(p.a) * fw, p.y + math.cos(p.a) * side + math.sin(p.a) * fw, p.a);
}

List<_Foot> _feet(GPath h, double s, GState st) {
  final off = st.footOff;
  if (off != null) {
    return [
      for (var i = 0; i < 4; i++)
        () {
          final l = _legs[i];
          final a = _spinePt(h, l.u, s, st), fo = off[i];
          final ca = math.cos(a.a), sa = math.sin(a.a);
          return _Foot(Offset(a.x + ca * fo[0] - sa * fo[1] * l.s, a.y + sa * fo[0] + ca * fo[1] * l.s), a.a / _deg + fo[2] * l.s);
        }(),
    ];
  }
  return [
    for (final l in _legs)
      () {
        final p = (((st.ph + l.o) % 1) + 1) % 1;
        final g = st.gait;
        final sm = s - (p - g.duty / 2) * g.stride;
        final h1 = _homeAt(h, l, sm);
        double ang(double a) => a / _deg + (l.front ? l.s * 35 : 180 - l.s * 40);
        if (p < g.duty) return _Foot(Offset(h1.x, h1.y), ang(h1.a));
        final h2 = _homeAt(h, l, sm + g.stride);
        final q = (p - g.duty) / (1 - g.duty), e = q * q * (3 - 2 * q);
        final aa = h1.a + (h2.a - h1.a) * e;
        final lift = l.s * 2.5 * math.sin(math.pi * q);
        return _Foot(
          Offset(h1.x + (h2.x - h1.x) * e - math.sin(aa) * lift, h1.y + (h2.y - h1.y) * e + math.cos(aa) * lift),
          ang(aa),
        );
      }(),
  ];
}

/// Рисует геккона в состоянии st, голова в точке пути s. Холст — в единицах эталона.
void paintGecko(Canvas c, GPath h, double s, GState st) => geckoArt(h, s, st).paint(c);

/// Пиксельная картинка геккона (в единицах эталона), её можно запомнить и рисовать повторно.
PixelArt geckoArt(GPath h, double s, GState st) {
  st.ph = s / st.gait.stride;
  final feet = _feet(h, s, st);
  final ld = st.land;
  if (ld != null && st.footOff == null) {
    final g = st.gait, l = _legs[ld.leg];
    final p = (((st.ph + l.o) % 1) + 1) % 1;
    final smm = s - (p - g.duty / 2) * g.stride;
    var w = 0.0;
    if (p < g.duty) {
      if ((smm - ld.smF).abs() < 1) w = 1;
    } else if ((smm + g.stride - ld.smF).abs() < 1) {
      final q = (p - g.duty) / (1 - g.duty);
      w = q * q * (3 - 2 * q);
    }
    final f = feet[ld.leg];
    feet[ld.leg] = _Foot(f.pos.translate(ld.dx * w, ld.dy * w), f.ang);
  }
  final sp = _spine(h, s, st);
  final px = PixelSheet();
  _draw(px, h, s, st, sp, feet);
  return px.build(); // контур, тень и блик добавляются здесь
}

void _draw(PixelSheet c, GPath h, double s, GState st, List<List<double>> sp, List<_Foot> feet) {
  // тело с хвостом
  final left = <Offset>[], right = <Offset>[];
  for (var i = 0; i <= _n; i++) {
    final p = sp[i], q = sp[math.min(i + 1, _n)], o = sp[math.max(i - 1, 0)];
    final dx = q[0] - o[0], dy = q[1] - o[1];
    var m = math.sqrt(dx * dx + dy * dy);
    if (m == 0) m = 1;
    final w = _w(p[3]);
    left.add(Offset(p[0] - dy / m * w, p[1] + dx / m * w));
    right.add(Offset(p[0] + dy / m * w, p[1] - dx / m * w));
  }
  c.fill([...left, ...right.reversed], st.bodyFill ?? gBody);
  // пятнышки на спине
  for (var i = 0; i < 3; i++) {
    final p = sp[([.12, .2, .27][i] * _n).round()];
    final k = i.isOdd ? 3.0 : -3.0;
    c.ell(Offset(p[0] - math.sin(p[2]) * k, p[1] + math.cos(p[2]) * k), 1.6, 1.6, gSpot);
  }

  // лапы
  for (var i = 0; i < 4; i++) {
    final l = _legs[i];
    final a = _attach(h, l, s, st);
    _limb(c, Offset(a.x, a.y), feet[i].pos, l.front, feet[i].ang, a.a, st.fs, st.gait);
  }

  // голова
  final fd = math.atan2(sp[0][1] - sp[2][1], sp[0][0] - sp[2][0]);
  final hc = Offset(sp[0][0] + math.cos(fd) * 9, sp[0][1] + math.sin(fd) * 9);
  c.save();
  c.translate(hc.dx, hc.dy);
  c.rotate(fd + (90 + st.look) * _deg);
  final tg = st.tongue;
  if (tg != null && !tg.over) _tongue(c, tg);
  c.ell(Offset.zero, 13.5, 18, gBody);
  for (final k in const [-1.0, 1.0]) {
    final x = k * 11.6;
    c.ell(Offset(x, 0), 7 + _ow / 2, 7 + _ow / 2, gLine);
    c.ell(Offset(x, 0), 7, 7, gBody);
    if (st.joy) {
      c.line(PixelSheet.quad(Offset(x - 4, -.5), Offset(x, 3.5), Offset(x + 4, -.5)), 2.6, gLine);
      c.ell(Offset(x + k * 1.5, 7.5), 3.2, 2, gCheek);
    } else if (st.sleep) {
      c.line(PixelSheet.quad(Offset(x - 4.2, .5), Offset(x, 3.7), Offset(x + 4.2, .5)), 2, gLine);
    } else if (st.surprise > 0) {
      c.ell(Offset(x, 0), 6.3, 6.3, gWhite);
      final r = 3.4 - 1.6 * st.surprise;
      c.ell(Offset(x, 0), r, r, gEye);
      c.ell(Offset(x + .9, -1.1), .8, .8, const Color(0xFFFFFFFF));
    } else {
      c.ell(Offset(x, 0), 5.7, 5.7, gWhite);
      c.ell(Offset(x, -.5), 3.36, 3.36, gEye);
      c.ell(Offset(x + 1.28, -1.78), 1.08, 1.08, const Color(0xFFFFFFFF));
    }
  }
  if (tg != null && tg.over) _tongue(c, tg);
  // улыбка выгнута к носу
  c.line(PixelSheet.quad(const Offset(-6.5, -9.5), const Offset(0, -15), const Offset(6.5, -9.5)), 2, gLine);
  c.restore();
}

void _tongue(PixelSheet c, Tongue tg) {
  if (tg.len <= .5) return;
  var x = 0.0, y = -14.0, a = -math.pi / 2;
  final pts = [Offset(x, y)];
  final n = math.max(2, tg.len.round());
  for (var i = 0; i < n; i++) {
    a += tg.k + tg.w * .14 * math.sin(tg.ph + i * .7);
    x += math.cos(a) * tg.len / n;
    y += math.sin(a) * tg.len / n;
    pts.add(Offset(x, y));
  }
  // раздвоенный кончик
  final tip = Offset(x, y);
  final f1 = Offset(x + math.cos(a - .6) * 3.6, y + math.sin(a - .6) * 3.6);
  final f2 = Offset(x + math.cos(a + .6) * 3.6, y + math.sin(a + .6) * 3.6);
  for (final (w, col) in const [(4.6, gLine), (2.4, gTongue)]) {
    c.line(pts, w, col);
    c.seg(tip, f1, w, col);
    c.seg(tip, f2, w, col);
  }
}

void _limb(PixelSheet c, Offset s, Offset f, bool front, double ang, double fwd, double fs, Gait gait) {
  final l1 = gait.l1, l2 = gait.l2;
  final dx = f.dx - s.dx, dy = f.dy - s.dy, d = math.sqrt(dx * dx + dy * dy);
  final dm = d.clamp(4.0, l1 + l2 - .6);
  final base = math.atan2(dy, dx);
  final th = math.acos(((l1 * l1 + dm * dm - l2 * l2) / (2 * l1 * dm)).clamp(-1.0, 1.0));
  final c1 = Offset(s.dx + math.cos(base + th) * l1, s.dy + math.sin(base + th) * l1);
  final c2 = Offset(s.dx + math.cos(base - th) * l1, s.dy + math.sin(base - th) * l1);
  final fx = math.cos(fwd), fy = math.sin(fwd);
  final p1 = (c1.dx - s.dx) * fx + (c1.dy - s.dy) * fy, p2 = (c2.dx - s.dx) * fx + (c2.dy - s.dy) * fy;
  final el = front ? (p1 < p2 ? c1 : c2) : (p1 > p2 ? c1 : c2);
  const k = 4.5;
  var u1 = (el - s).distance, u2 = (f - el).distance;
  if (u1 == 0) u1 = 1;
  if (u2 == 0) u2 = 1;
  final a = el + (s - el) / u1 * k, b = el + (f - el) / u2 * k;
  c.line([s, ...PixelSheet.quad(a, el, b), f], 5.3, gBody);
  // кисть: 5 пальцев с подушечками
  const spread = [-72.0, -36.0, 0.0, 36.0, 72.0], lens = [8.0, 10.5, 11.5, 10.5, 8.0];
  for (var i = 0; i < 5; i++) {
    final aa = (ang + spread[i]) * _deg, l = lens[i] * fs;
    final p = Offset(f.dx + math.cos(aa) * l, f.dy + math.sin(aa) * l);
    c.seg(f, p, 2.2, gBody);
    c.ell(p, 1.75, 1.75, gBody);
  }
  c.ell(f, 3.3, 3.3, gBody);
}

// ---------------------------------------------------------------------------
// Поза: неподвижный геккон
// ---------------------------------------------------------------------------

/// Описание позы: голова в (0, 0) смотрит по углу [angle] (градусы), изгиб тела [curv].
class GeckoPose {
  final double angle;
  final double Function(int i) curv;
  final double curl, fs;
  final bool sleep;
  final Color? bodyFill;
  final List<List<double>>? footOff;
  const GeckoPose(this.angle, this.curv, {this.curl = 0, this.fs = 1, this.sleep = false, this.bodyFill, this.footOff});
}

/// Рисует позу; лицо и язык можно менять на каждом кадре.
void paintPose(Canvas c, GeckoPose p,
    {Tongue? tongue, double look = 0, bool sleep = false, bool joy = false, double surprise = 0, double curl = double.nan}) {
  // одна и та же поза не пересчитывается: картинка берётся из памяти
  final tg = tongue;
  final key = (p, look, sleep, joy, surprise, curl.isNaN ? p.curl : curl, tg?.len, tg?.k, tg?.w, tg?.ph, tg?.over);
  final hit = _poseCache.remove(key);
  if (hit != null) {
    _poseCache[key] = hit; // в конец: недавно нужная
    hit.paint(c);
    return;
  }
  final h = GPath()..bent(0, 0, p.angle * _deg, p.curv);
  final st = GState(
    tongue: tongue,
    look: look,
    sleep: sleep || p.sleep,
    joy: joy,
    surprise: surprise,
    curl: curl.isNaN ? p.curl : curl,
    fs: p.fs,
    bodyFill: p.bodyFill,
    footOff: p.footOff,
  );
  final art = geckoArt(h, 0, st);
  _poseCache[key] = art;
  if (_poseCache.length > 16) _poseCache.remove(_poseCache.keys.first); // старые забываются
  art.paint(c);
}

final _poseCache = <Object, PixelArt>{};

/// Границы позы в единицах эталона (голова в 0, 0). Считается один раз.
Rect poseBounds(GeckoPose p) => _bounds[p] ??= geckoArt(
        GPath()..bent(0, 0, p.angle * _deg, p.curv),
        0,
        GState(sleep: p.sleep, curl: p.curl, fs: p.fs, bodyFill: p.bodyFill, footOff: p.footOff))
    .bounds;
final _bounds = Expando<Rect>();

// ---------------------------------------------------------------------------
// Анимации языка (6 штук)
// ---------------------------------------------------------------------------

/// Кадр языка: язык, поворот головы, закрытые глаза.
class TongueFrame {
  final Tongue? tongue;
  final double look;
  final bool sleep;
  const TongueFrame([this.tongue, this.look = 0, this.sleep = false]);
}

double flick(double t, double period, double ofs) {
  final p = (t + ofs) % period;
  if (p > .9) return 0;
  final q = p / .45;
  return q <= 1 ? math.sin(q * math.pi) : math.sin((q - 1) * math.pi) * .8;
}

/// Длительность каждой анимации, с.
const tongueDur = [0.9, 2.3, 1.4, 1.8, 2.0, 3.0];

/// Кадр анимации языка k в момент c (с от начала).
TongueFrame tongueAnim(int k, double c) {
  switch (k) {
    case 0: // двойной флик
      return TongueFrame(c < .9 ? Tongue(16 * flick(c, 9, 0)) : null);
    case 1: // «бе-е»
      final l = c < .5 ? _smooth(c / .5) : (c < 1.8 ? 1.0 : (c < 2.3 ? 1 - _smooth((c - 1.8) / .5) : 0.0));
      return TongueFrame(Tongue(14 * l));
    case 2: // лизнул глаз
      if (c > 1.4) return const TongueFrame();
      final l = c < .4 ? _smooth(c / .4) : (c < 1 ? 1.0 : 1 - _smooth((c - 1) / .4));
      return TongueFrame(Tongue(24 * l, k: .17 * l, over: true));
    case 3: // дразнится
      if (c > 1.8) return const TongueFrame();
      final l = c < .3 ? _smooth(c / .3) : (c < 1.5 ? 1.0 : 1 - _smooth((c - 1.5) / .3));
      return TongueFrame(Tongue(12 * l), math.sin(c * 14) * 14 * l);
    case 4: // волна
      if (c > 2) return const TongueFrame();
      final l = c < .3 ? _smooth(c / .3) : (c < 1.7 ? 1.0 : 1 - _smooth((c - 1.7) / .3));
      return TongueFrame(Tongue(18 * l, w: 1.4, ph: -c * 10));
    default: // сонный
      if (c >= 3) return const TongueFrame();
      final l = c < .8 ? _smooth(c / .8) : (c < 2.2 ? 1.0 : 1 - _smooth((c - 2.2) / .8));
      return TongueFrame(Tongue(5 * l), 0, true);
  }
}

// ---------------------------------------------------------------------------
// Движение
// ---------------------------------------------------------------------------

/// Кадр движения: где голова на пути и состояние тела.
class GFrame {
  final double s;
  final GState st;
  const GFrame(this.s, this.st);
}

abstract class GeckoMover {
  final GPath path = GPath();

  /// Следующий кадр в момент t (с). null — геккона сейчас не видно.
  GFrame? step(double t);

  /// Идёт рывок (нужна частая перерисовка).
  bool get running;
}

typedef Steer = double Function(double x, double y, double a, double kap);

/// Держит геккона внутри прямоугольника: у краёв поворачивает к центру.
Steer boxSteer(double x0, double y0, double x1, double y1, double mg) => (x, y, a, kap) {
      final da = _wrap(math.atan2((y0 + y1) / 2 - y, (x0 + x1) / 2 - x) - a);
      final edge = math.max(0.0, (mg - [x - x0, x1 - x, y - y0, y1 - y].reduce(math.min)) / mg);
      return (kap * (1 - math.min(1.0, edge)) + da * .03 * edge * edge).clamp(-.035, .035);
    };

/// Отворачивает от зон с текстом.
double Function(double x, double y, double a) zoneRepel(List<Rect> zones) => (x, y, a) {
      var s = 0.0;
      for (final z in zones) {
        const mx = 40.0;
        if (x > z.left - mx && x < z.right + mx && y > z.top - mx && y < z.bottom + mx) {
          s += _wrap(math.atan2(y - z.center.dy, x - z.center.dx) - a) * .025;
        }
      }
      return s.clamp(-.03, .03);
    };

bool Function(double x, double y) inZones(List<Rect> zones) =>
    (x, y) => zones.any((z) => x > z.left - 20 && x < z.right + 20 && y > z.top - 20 && y < z.bottom + 20);

/// Гуляет рывками: 2–6 шагов, пауза 1.1–2.7 с, в паузе осматривается и крутит хвост.
class Walker extends GeckoMover {
  final math.Random rnd;
  Steer steer;
  double Function(double x, double y, double a)? repel;
  bool Function(double x, double y)? noStop;
  double x, y, a;
  double _lt = 0, _s = gStride * .06, _t0 = 0, _dur = .8, _s0 = 0, _s1 = 0;
  double _lookFrom = 0, _lookTo = 0, _move = 0, _kap = 0, _curlTarget = 0, _curl = 0, _idle = 0, _last = 0;
  bool _run = false;

  final int maxSteps; // шагов за одну перебежку: от 2 до maxSteps

  Walker(this.rnd, this.x, this.y, this.a, this.steer, {this.repel, this.noStop, this.maxSteps = 6}) {
    path.straight(x, y, a);
    _s0 = _s;
    _s1 = _s;
    _last = _s;
  }

  @override
  bool get running => _run;

  void _advance(double to) {
    while (_last < to - 1e-6) {
      final step = math.min(1.0, to - _last);
      a += (steer(x, y, a, _kap) + (repel?.call(x, y, a) ?? 0)) * step;
      x += math.cos(a) * step;
      y += math.sin(a) * step;
      _last += step;
      path.put(_last, x, y, a);
    }
  }

  @override
  GFrame step(double t) {
    final dt = (t - _lt).clamp(0.0, .05);
    _lt = t;
    if (!_run && t - _t0 > _dur) {
      _run = true;
      _t0 = t;
      _s0 = _s;
      final n = 2 + rnd.nextInt(maxSteps - 1);
      _s1 = ((_s / gStride).floor() + n) * gStride + gStride * (rnd.nextBool() ? .06 : .56);
      if (_s1 <= _s + gStride) _s1 += gStride;
      _dur = (_s1 - _s0) / 115 * 1.35;
      _lookFrom = _lookTo;
      _lookTo = 0;
      _kap = (rnd.nextDouble() - .5) * .028;
      _curlTarget = 0;
    } else if (_run && t - _t0 > _dur) {
      _run = false;
      _t0 = t;
      _s = _s1;
      final mid = path.at(_s - 60);
      final ns = noStop;
      _dur = (ns != null && (ns(x, y) || ns(mid.x, mid.y))) ? 0 : 1.1 + rnd.nextDouble() * 1.6;
      _lookFrom = 0;
      _lookTo = (rnd.nextDouble() - .5) * 40;
      _curlTarget = rnd.nextDouble() < .4 ? (rnd.nextBool() ? 1 : -1) : 0;
    }
    var look = 0.0;
    if (_run) {
      final x_ = math.min(1.0, (t - _t0) / _dur);
      final xw = x_ < .1 ? x_ * x_ / .2 : x_ - .05;
      final yy = xw / .95;
      _s = _s0 + (_s1 - _s0) * (1 - math.pow(1 - yy, 2.4).toDouble());
      _move = math.min(1, _move + dt / .18);
      look = _lookFrom * (1 - math.min(1.0, x_ * 4));
      _idle += (0 - _idle) * math.min(1.0, dt / .25);
    } else {
      _move = math.max(0, _move - dt / .7);
      final x_ = math.min(1.0, (t - _t0) / .45);
      look = _lookFrom + (_lookTo - _lookFrom) * (x_ * x_ * (3 - 2 * x_));
      final tau = t - _t0, want = 2.6 * (1 - math.exp(-tau * 1.6)) * math.exp(-tau * .5) + 1;
      _idle += (want - _idle) * math.min(1.0, dt / .3);
    }
    final cT = !_run && t - _t0 > .5 ? _curlTarget : 0.0;
    _curl += (cT - _curl) * math.min(1.0, dt / (!_run ? .9 : .35));
    _advance(_s);
    return GFrame(_s, GState(idle: _idle, t: t, dt: dt, move: _move * _move * (3 - 2 * _move), look: look, curl: _curl));
  }
}

/// Откуда появляется ищущий геккон: точка и направление на цель.
typedef Spawn = Offset Function(math.Random r);

/// Прибегает из-за края к цели, прячется под ней 3–5 с, показывает язычок, убегает.
/// 5 с его нет, потом появляется с другой стороны.
class Seeker extends GeckoMover {
  final math.Random rnd;
  double w, h;
  Offset target;
  List<Spawn> spawns;
  String _mode = 'away';
  double _tm = -3.5, x = 0, y = 0, a = 0, _s = 0, _last = 0, _t0 = 0, _dur = 0, _s0 = 0, _s1 = 0;
  double _move = 0, _idle = 0, _lt = 0, _look = 0, _tx = 0, _ty = 0;
  int _lastSide = -1;
  bool _run = false;

  Seeker(this.rnd, {required this.w, required this.h, required this.target, required this.spawns});

  @override
  bool get running => _mode != 'away' && (_run || _mode == 'hide');

  bool get away => _mode == 'away';

  void _reset(Offset sp) {
    x = sp.dx;
    y = sp.dy;
    a = math.atan2(target.dy - y, target.dx - x);
    path.straight(x, y, a);
    _s = gStride * .06;
    _last = _s;
    _run = false;
    _dur = .15;
    _move = 0;
  }

  void _advance(double to) {
    while (_last < to - 1e-6) {
      final step = math.min(1.0, to - _last);
      final da = _wrap(math.atan2(_ty - y, _tx - x) - a);
      a += (da * .04).clamp(-.045, .045) * step;
      x += math.cos(a) * step;
      y += math.sin(a) * step;
      _last += step;
      path.put(_last, x, y, a);
    }
  }

  bool _outside(double px, double py, double m) => px < -m || py < -m || px > w + m || py > h + m;

  @override
  GFrame? step(double t) {
    final dt = (t - _lt).clamp(0.0, .05);
    _lt = t;
    if (_mode == 'away') {
      if (t - _tm <= 5) return null;
      int k;
      do {
        k = rnd.nextInt(spawns.length);
      } while (k == _lastSide && spawns.length > 1);
      _lastSide = k;
      _reset(spawns[k](rnd));
      _mode = 'enter';
      _tx = target.dx;
      _ty = target.dy;
      _t0 = t;
    }
    if (_mode == 'enter') {
      _tx = target.dx; // цель могла сдвинуться (поворот экрана и т. п.)
      _ty = target.dy;
    }
    if (!_run && t - _t0 > _dur) {
      if (_mode == 'hide') {
        _mode = 'exit';
        final ep = spawns[rnd.nextInt(spawns.length)](rnd);
        _tx = ep.dx;
        _ty = ep.dy;
      }
      _run = true;
      _t0 = t;
      _s0 = _s;
      final d = math.sqrt(math.pow(_tx - x, 2) + math.pow(_ty - y, 2));
      var n = 2 + rnd.nextInt(3);
      if (_mode == 'enter') n = math.max(1, math.min(n, (d / gStride).round()));
      _s1 = ((_s / gStride).floor() + n) * gStride + gStride * (rnd.nextBool() ? .06 : .56);
      if (_s1 <= _s + gStride * .5) _s1 += gStride;
      _dur = (_s1 - _s0) / 115 * 1.35;
    } else if (_run && t - _t0 > _dur) {
      _run = false;
      _t0 = t;
      _s = _s1;
      final d = math.sqrt(math.pow(_tx - x, 2) + math.pow(_ty - y, 2));
      if (_mode == 'enter' && d < 45) {
        _mode = 'hide';
        _dur = 3 + rnd.nextDouble() * 2;
      } else if (_mode == 'exit') {
        final tail = path.at(_s - gBodyLen);
        if (_outside(x, y, 40) && _outside(tail.x, tail.y, 10)) {
          _mode = 'away';
          _tm = t;
          return null;
        }
        _dur = .25 + rnd.nextDouble() * .4;
      } else {
        _dur = .45 + rnd.nextDouble() * .7;
      }
      _look = (rnd.nextDouble() - .5) * 30;
    }
    if (_run) {
      final x_ = math.min(1.0, (t - _t0) / _dur);
      final xw = x_ < .1 ? x_ * x_ / .2 : x_ - .05;
      final yy = xw / .95;
      _s = _s0 + (_s1 - _s0) * (1 - math.pow(1 - yy, 2.4).toDouble());
      _move = math.min(1, _move + dt / .18);
      _idle += (0 - _idle) * math.min(1.0, dt / .25);
    } else {
      _move = math.max(0, _move - dt / .7);
      final tau = t - _t0, want = 2.6 * (1 - math.exp(-tau * 1.6)) * math.exp(-tau * .5) + 1;
      _idle += (want - _idle) * math.min(1.0, dt / .3);
    }
    _advance(_s);
    final tg = _mode == 'hide' && !_run ? flick(t - _t0, 1.8, 0) : 0.0;
    return GFrame(
      _s,
      GState(
        idle: _idle,
        t: t,
        dt: dt,
        move: _move * _move * (3 - 2 * _move),
        look: !_run ? _look * math.min(1.0, (t - _t0) * 2) : 0,
        tongue: Tongue.flick(tg),
      ),
    );
  }
}
