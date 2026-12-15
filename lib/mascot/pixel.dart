// Пиксельный рендер геккона. Порт docs/mascot/pixel/pixel_render.js (функция PX).
// Фигуры не рисуются гладко, а закрашивают квадратные клетки сетки.
// Сетка привязана к началу холста (как в эталоне): геккон ходит по неподвижной сетке.

import 'dart:math' as math;
import 'dart:ui';

/// Размер клетки в единицах геккона (вариант В).
const pxCell = 1.5;

/// Во сколько раз геккон крупнее прежнего (×2 или ×1,5 — выбор после просмотра).
const geckoZoom = 2.0;

const _lime = 0xFFC8F53C; // тело: только его клетки получают тень и блик
const _shade = Color(0xFF9FCB1E);
const _shine = Color(0xFFE2FF8C);
const _edge = Color(0xFF16220A);

/// Готовая пиксельная картинка: по одному контуру на цвет. Можно рисовать много раз.
class PixelArt {
  final List<(Color, Path)> layers;
  const PixelArt(this.layers);

  static final _paint = Paint()..isAntiAlias = false;

  /// Прямоугольник, который занимает картинка.
  Rect get bounds => layers.isEmpty ? Rect.zero : layers.map((l) => l.$2.getBounds()).reduce((a, b) => a.expandToInclude(b));

  void paint(Canvas c, {double opacity = 1}) {
    final a = (opacity.clamp(0.0, 1.0) * 255).round();
    if (a == 0) return;
    for (final (col, path) in layers) {
      _paint.color = a == 255 ? col : col.withAlpha((col.a * a).round());
      c.drawPath(path, _paint);
    }
  }
}

/// Значки из клеток, как в эталоне (pxIcon): «#» — закрашенная клетка.
const pxZ = ['####', '..#.', '.#..', '####'];
const pxSpark = ['..#..', '..#..', '##.##', '..#..', '..#..'];
const pxDrop = ['.#.', '.#.', '###', '###', '.#.'];

final _iconPaint = Paint()..isAntiAlias = false;

/// Рисует значок [rows] клетками размера [cell], левый верхний угол в (x, y).
void paintPxIcon(Canvas c, double x, double y, List<String> rows, double cell, Color col) {
  if (col.a <= 0) return;
  final path = Path();
  for (var j = 0; j < rows.length; j++) {
    for (var i = 0; i < rows[j].length; i++) {
      if (rows[j][i] == '#') path.addRect(Rect.fromLTWH(x + i * cell, y + j * cell, cell, cell));
    }
  }
  c.drawPath(path, _iconPaint..color = col);
}

/// Лист клеток. Координаты фигур — в единицах геккона с учётом save/translate/rotate.
class PixelSheet {
  final double c; // размер клетки
  PixelSheet([this.c = pxCell]);

  final _buf = <int, int>{}; // ключ клетки → цвет
  static int _key(int x, int y) => (y + 4000) * 10000 + (x + 4000);
  static int _kx(int k) => k % 10000 - 4000;
  static int _ky(int k) => k ~/ 10000 - 4000;
  void _set(int x, int y, Color col) => _buf[_key(x, y)] = col.toARGB32();
  bool get isEmpty => _buf.isEmpty;

  // текущее преобразование: x' = a·x + c·y + e, y' = b·x + d·y + f
  var _m = const _Mat(1, 0, 0, 1, 0, 0);
  final _stack = <_Mat>[];
  void save() => _stack.add(_m);
  void restore() => _m = _stack.removeLast();
  void translate(double x, double y) => _m = _m.mul(_Mat(1, 0, 0, 1, x, y));
  void scale(double k) => _m = _m.mul(_Mat(k, 0, 0, k, 0, 0));
  void rotate(double r) => _m = _m.mul(_Mat(math.cos(r), math.sin(r), -math.sin(r), math.cos(r), 0, 0));
  Offset _ap(Offset p) => _m.ap(p);
  double get _k => math.sqrt(_m.a * _m.a + _m.b * _m.b);

  /// Залитый многоугольник: клетки, центр которых внутри.
  void fill(List<Offset> pts, Color col) => _fillW(pts.map(_ap).toList(), col);

  void _fillW(List<Offset> pts, Color col) {
    var y0 = 1e9, y1 = -1e9;
    for (final p in pts) {
      y0 = math.min(y0, p.dy);
      y1 = math.max(y1, p.dy);
    }
    final xs = <double>[];
    for (var j = (y0 / c).floor(); j <= (y1 / c).floor(); j++) {
      final yy = (j + .5) * c;
      xs.clear();
      for (var i = 0; i < pts.length; i++) {
        final a = pts[i], b = pts[(i + 1) % pts.length];
        if ((a.dy <= yy) != (b.dy <= yy)) xs.add(a.dx + (yy - a.dy) / (b.dy - a.dy) * (b.dx - a.dx));
      }
      xs.sort();
      for (var k = 0; k + 1 < xs.length; k += 2) {
        for (var i = (xs[k] / c - .5).ceil(); i <= (xs[k + 1] / c - .5).floor(); i++) {
          _set(i, j, col);
        }
      }
    }
  }

  /// Толстый отрезок толщиной w (не тоньше 0,52 клетки).
  void seg(Offset a, Offset b, double w, Color col) => _segW(_ap(a), _ap(b), w * _k, col);

  void _segW(Offset a, Offset b, double w, Color col) {
    final r = math.max(w / 2, c * .52), dx = b.dx - a.dx, dy = b.dy - a.dy;
    var l = dx * dx + dy * dy;
    if (l == 0) l = 1e-9;
    final r2 = r * r;
    for (var j = ((math.min(a.dy, b.dy) - r) / c).floor(); j <= ((math.max(a.dy, b.dy) + r) / c).floor(); j++) {
      for (var i = ((math.min(a.dx, b.dx) - r) / c).floor(); i <= ((math.max(a.dx, b.dx) + r) / c).floor(); i++) {
        final x = (i + .5) * c, y = (j + .5) * c;
        final t = (((x - a.dx) * dx + (y - a.dy) * dy) / l).clamp(0.0, 1.0);
        final ex = x - a.dx - t * dx, ey = y - a.dy - t * dy;
        if (ex * ex + ey * ey <= r2) _set(i, j, col);
      }
    }
  }

  /// Ломаная толщиной w (обводка открытого контура).
  void line(List<Offset> pts, double w, Color col) {
    final p = pts.map(_ap).toList(), ww = w * _k;
    for (var i = 0; i + 1 < p.length; i++) {
      _segW(p[i], p[i + 1], ww, col);
    }
  }

  /// Эллипс (круг при rx = ry). Крупный ставится центром в центр клетки; радиус не меньше 0,72 клетки.
  void ell(Offset center, double rx, double ry, Color col) {
    final p = _ap(center), k = _k, ang = math.atan2(_m.b, _m.a);
    rx *= k;
    ry *= k;
    var cx = p.dx, cy = p.dy;
    if (math.min(rx, ry) >= 3) {
      cx = ((cx / c).floor() + .5) * c;
      cy = ((cy / c).floor() + .5) * c;
    }
    rx = math.max(rx, c * .72);
    ry = math.max(ry, c * .72);
    final r = math.max(rx, ry), co = math.cos(ang), si = math.sin(ang);
    for (var j = ((cy - r) / c).floor(); j <= ((cy + r) / c).floor(); j++) {
      for (var i = ((cx - r) / c).floor(); i <= ((cx + r) / c).floor(); i++) {
        final x = (i + .5) * c - cx, y = (j + .5) * c - cy, u = x * co + y * si, v = -x * si + y * co;
        if (u * u / (rx * rx) + v * v / (ry * ry) <= 1.04) _set(i, j, col);
      }
    }
  }

  /// Квадратичная кривая из (x0, y0) — 6 точек, как в эталоне.
  static List<Offset> quad(Offset p0, Offset q, Offset e) => [
        p0,
        for (var k = 1; k <= 6; k++)
          () {
            final t = k / 6, u = 1 - t;
            return Offset(u * u * p0.dx + 2 * u * t * q.dx + t * t * e.dx, u * u * p0.dy + 2 * u * t * q.dy + t * t * e.dy);
          }(),
      ];

  /// Контур в одну клетку, тень и блик тела. Затем — картинка.
  PixelArt build({bool outline = true}) {
    if (outline && _buf.isNotEmpty) {
      bool has(int x, int y) => _buf.containsKey(_key(x, y));
      final keys = _buf.keys.toList();
      final add = <(int, int, Color)>[], edge = <int>[];
      for (final k in keys) {
        final x = _kx(k), y = _ky(k);
        if (_buf[k] == _lime) {
          if ((!has(x + 1, y) || !has(x, y + 1)) && has(x - 1, y) && has(x, y - 1)) {
            add.add((x, y, _shade));
          } else if (!has(x - 2, y - 2) &&
              has(x - 1, y - 1) &&
              has(x + 1, y + 1) &&
              has(x, y + 1) &&
              has(x + 1, y) &&
              has(x - 1, y) &&
              has(x, y - 1)) {
            add.add((x, y, _shine));
          }
        }
        for (final (a, b) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
          if (!has(x + a, y + b)) edge.add(_key(x + a, y + b));
        }
      }
      for (final (x, y, col) in add) {
        _set(x, y, col);
      }
      final e = _edge.toARGB32();
      for (final k in edge) {
        _buf[k] = e;
      }
    }
    // соседние клетки одного цвета в строке — одна полоска
    final keys = _buf.keys.toList()..sort();
    final paths = <int, Path>{};
    var i = 0;
    while (i < keys.length) {
      final k0 = keys[i], col = _buf[k0]!;
      var n = 1;
      while (i + n < keys.length && keys[i + n] == k0 + n && _buf[keys[i + n]] == col) {
        n++;
      }
      (paths[col] ??= Path()).addRect(Rect.fromLTWH(_kx(k0) * c, _ky(k0) * c, n * c, c));
      i += n;
    }
    return PixelArt([for (final e in paths.entries) (Color(e.key), e.value)]);
  }
}

class _Mat {
  final double a, b, c, d, e, f;
  const _Mat(this.a, this.b, this.c, this.d, this.e, this.f);
  _Mat mul(_Mat n) => _Mat(a * n.a + c * n.b, b * n.a + d * n.b, a * n.c + c * n.d, b * n.c + d * n.d, a * n.e + c * n.f + e,
      b * n.e + d * n.f + f);
  Offset ap(Offset p) => Offset(a * p.dx + c * p.dy + e, b * p.dx + d * p.dy + f);
}
