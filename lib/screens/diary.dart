import 'dart:ui' as ui;
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../mascot/gecko.dart';
import '../mascot/gecko_view.dart';
import '../models.dart';
import '../state.dart';
import '../ui.dart';
import 'camera_screen.dart';

const _sectionName = 'Фотодневник';

/// Надпись пустого дневника: геккон гуляет вокруг и на ней не останавливается.
final _emptyText = GlobalKey();
final _emptyPose = GeckoPose(-90, (i) => i < 90 ? 0 : .02, curl: 1);

String _short(String date) => DateFormat('d MMM', 'ru').format(parseKey(date)).replaceAll('.', '');
String _long(String date) => DateFormat('d MMMM yyyy', 'ru').format(parseKey(date));
String _weekday(String date) => DateFormat('EEEE', 'ru').format(parseKey(date));

String _daysWord(int n) {
  final m10 = n % 10, m100 = n % 100;
  if (m10 == 1 && m100 != 11) return 'день';
  if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) return 'дня';
  return 'дней';
}

String _photosWord(int n) => 'фото';

/// Превью фото дневника; при включённом размытии — размыто.
class DiaryThumb extends StatelessWidget {
  final DiaryPhoto photo;
  final double radius;
  final bool full; // показывать большое фото, а не превью
  final bool allowBlur;
  final bool reveal; // глаз открыт — скрытые фото показываем
  final BoxFit fit;
  const DiaryThumb(
      {super.key, required this.photo, this.radius = 12, this.full = false, this.allowBlur = true, this.reveal = false, this.fit = BoxFit.cover});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final rel = full || photo.thumb.isEmpty ? photo.file : photo.thumb;
    final f = File(app.photoFile(rel));
    final hide = allowBlur && photo.hidden && !reveal && !full;
    // Приватность — «мозаика»: картинка декодируется в 10 точек шириной и растягивается без сглаживания.
    final Widget img = f.existsSync()
        ? Image.file(
            f,
            fit: fit,
            width: double.infinity,
            height: double.infinity,
            gaplessPlayback: true,
            cacheWidth: hide ? 10 : null,
            filterQuality: hide ? FilterQuality.none : FilterQuality.medium,
          )
        : Container(color: look.card2, child: Icon(Icons.image_not_supported_outlined, color: look.muted));
    return ClipRRect(borderRadius: BorderRadius.circular(radius), child: img);
  }
}

/// Фото, которое можно увеличивать щипком (до 4×) и двойным тапом.
class ZoomPhoto extends StatefulWidget {
  final Widget child;
  final TransformationController? controller;
  final VoidCallback? onTap;
  const ZoomPhoto({super.key, required this.child, this.controller, this.onTap});
  @override
  State<ZoomPhoto> createState() => _ZoomPhotoState();
}

class _ZoomPhotoState extends State<ZoomPhoto> {
  TransformationController? _own;
  Offset _tap = Offset.zero;
  TransformationController get tc => widget.controller ?? (_own ??= TransformationController());

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  void _toggle() {
    if (tc.value.getMaxScaleOnAxis() > 1.01) {
      tc.value = Matrix4.identity();
    } else {
      const s = 2.5;
      tc.value = Matrix4.diagonal3Values(s, s, 1)..setTranslationRaw(-_tap.dx * (s - 1), -_tap.dy * (s - 1), 0);
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: widget.onTap,
        onDoubleTapDown: (d) => _tap = d.localPosition,
        onDoubleTap: _toggle,
        child: InteractiveViewer(transformationController: tc, minScale: 1, maxScale: 4, child: widget.child),
      );
}

/// Плитка в профиле: последнее фото, количество, дата.
class DiaryTile extends StatelessWidget {
  const DiaryTile({super.key});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final last = app.diaryLatest;
    final n = app.me.diary.length;
    return Panel(
      padding: const EdgeInsets.all(12),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DiaryScreen())),
      child: Row(
        children: [
          SizedBox(
            width: 64,
            height: 80,
            child: last == null
                ? Container(
                    decoration: BoxDecoration(color: look.card2, borderRadius: BorderRadius.circular(14)),
                    child: Icon(Icons.photo_camera_outlined, color: look.muted),
                  )
                : DiaryThumb(photo: last, radius: 14),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(_sectionName, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text(
                  last == null ? 'Добавь первое фото и следи за изменениями' : '$n ${_photosWord(n)} · последнее ${_short(last.date)}',
                  style: TextStyle(color: look.muted, fontSize: 13),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: look.muted),
        ],
      ),
    );
  }
}

/// Открывает камеру и окно «Новые фото».
Future<void> addDiaryPhotos(BuildContext context, {String? date}) async {
  final today = dkey(DateTime.now());
  final n = app.diaryOn(today).length;
  final ghost = app.diaryGhostPhoto; // выбранный призрак, иначе последнее фото
  final paths = await openCamera(
    context,
    ghostPath: ghost == null ? null : app.photoFile(ghost.file),
    counter: 'Сегодня $n из ${AppState.diaryPerDay} фото',
    multiGallery: true,
  );
  if (paths == null || paths.isEmpty || !context.mounted) return;
  // тянуть вниз нельзя: закрытие только с вопросом, чтобы снимок не пропал случайно
  await showSheet<void>(context, (_) => NewPhotosSheet(paths: paths, date: date), enableDrag: false);
}

/// Спрашивает, какое фото дня заменить. null — не добавлять.
Future<DiaryPhoto?> askReplace(BuildContext context, String date, {String? exceptId}) {
  final list = [for (final d in app.diaryOn(date)) if (d.id != exceptId) d];
  return showAppDialog<DiaryPhoto>(
    context,
    icon: Icons.swap_horiz,
    title: 'За ${_short(date)} уже ${AppState.diaryPerDay} фото',
    text: 'Нажми на фото, которое заменить новым.',
    body: (ctx) => Row(
      children: [
        for (final d in list)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: AspectRatio(
                aspectRatio: 3 / 4,
                child: GestureDetector(
                  onTap: () => Navigator.pop(ctx, d),
                  child: ClipRRect(borderRadius: BorderRadius.circular(14), child: DiaryThumb(photo: d, allowBlur: false)),
                ),
              ),
            ),
          ),
      ],
    ),
    actions: const [DlgAction('Не добавлять', null)],
  );
}

// ---------------------------------------------------------------------------
// Анимированные значки: глаз (моргание) и шторка
// ---------------------------------------------------------------------------

/// Глаз: открыт — скрытые фото видны; закрыт — скрытые в квадратиках. Переход — моргание.
class BlinkEye extends StatefulWidget {
  final bool open;
  final Color color;
  final double size;
  const BlinkEye({super.key, required this.open, required this.color, this.size = 24});
  @override
  State<BlinkEye> createState() => _BlinkEyeState();
}

class _BlinkEyeState extends State<BlinkEye> with SingleTickerProviderStateMixin {
  late final AnimationController ac =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 350), value: widget.open ? 0 : 1);

  @override
  void didUpdateWidget(BlinkEye old) {
    super.didUpdateWidget(old);
    if (old.open != widget.open) widget.open ? ac.reverse() : ac.forward();
  }

  @override
  void dispose() {
    ac.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: ac,
        builder: (_, __) => CustomPaint(
          size: Size.square(widget.size),
          painter: _EyePainter(Curves.easeInOutCubic.transform(ac.value), widget.color),
        ),
      );
}

class _EyePainter extends CustomPainter {
  final double t; // 0 — открыт, 1 — закрыт
  final Color color;
  _EyePainter(this.t, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // открытый глаз сплющивается по вертикали и гаснет
    if (t < 1) {
      final a = ((1 - t) * 255).round();
      canvas.save();
      canvas.translate(12 * s, 12 * s);
      canvas.scale(1, 1 - 0.92 * t);
      canvas.translate(-12 * s, -12 * s);
      final eye = Path()
        ..moveTo(2 * s, 12 * s)
        ..quadraticBezierTo(12 * s, -1 * s, 22 * s, 12 * s)
        ..quadraticBezierTo(12 * s, 25 * s, 2 * s, 12 * s)
        ..close();
      canvas.drawPath(eye, stroke..color = color.withAlpha(a));
      canvas.drawCircle(Offset(12 * s, 12 * s), 3 * s, Paint()..color = color.withAlpha(a));
      canvas.restore();
    }
    // закрытый глаз с ресницами проявляется
    if (t > 0) {
      final p = stroke..color = color.withAlpha((t * 255).round());
      final lid = Path()
        ..moveTo(3 * s, 11 * s)
        ..quadraticBezierTo(12 * s, 18 * s, 21 * s, 11 * s);
      canvas.drawPath(lid, p);
      canvas.drawLine(Offset(6 * s, 14 * s), Offset(4.5 * s, 16.2 * s), p);
      canvas.drawLine(Offset(12 * s, 15.6 * s), Offset(12 * s, 18 * s), p);
      canvas.drawLine(Offset(18 * s, 14 * s), Offset(19.5 * s, 16.2 * s), p);
    }
  }

  @override
  bool shouldRepaint(_EyePainter o) => o.t != t || o.color != color;
}

/// Корзина: при открытии крышка приподнимается и откидывается на петле слева.
class AnimatedTrash extends StatefulWidget {
  final bool open;
  final Color color;
  final double size;
  const AnimatedTrash({super.key, required this.open, required this.color, this.size = 24});
  @override
  State<AnimatedTrash> createState() => _AnimatedTrashState();
}

class _AnimatedTrashState extends State<AnimatedTrash> with SingleTickerProviderStateMixin {
  late final AnimationController ac =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 260), value: widget.open ? 1 : 0);

  @override
  void didUpdateWidget(AnimatedTrash old) {
    super.didUpdateWidget(old);
    if (old.open != widget.open) widget.open ? ac.forward() : ac.reverse();
  }

  @override
  void dispose() {
    ac.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: ac,
        builder: (_, __) => CustomPaint(
          size: Size.square(widget.size),
          painter: _TrashPainter(Curves.easeOutBack.transform(ac.value), widget.color),
        ),
      );
}

class _TrashPainter extends CustomPainter {
  final double t; // 0 — закрыта, 1 — крышка открыта
  final Color color;
  _TrashPainter(this.t, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // бак
    final body = Path()
      ..moveTo(5.5 * s, 8 * s)
      ..lineTo(6.8 * s, 20 * s)
      ..quadraticBezierTo(7 * s, 21.2 * s, 8.4 * s, 21.2 * s)
      ..lineTo(15.6 * s, 21.2 * s)
      ..quadraticBezierTo(17 * s, 21.2 * s, 17.2 * s, 20 * s)
      ..lineTo(18.5 * s, 8 * s);
    canvas.drawPath(body, p);
    canvas.drawLine(Offset(10 * s, 11.5 * s), Offset(10.3 * s, 17.5 * s), p);
    canvas.drawLine(Offset(14 * s, 11.5 * s), Offset(13.7 * s, 17.5 * s), p);
    // крышка: поднимается и поворачивается вокруг левого края
    canvas.save();
    canvas.translate(4 * s, (5.5 - 2.2 * t) * s);
    canvas.rotate(-0.55 * t);
    canvas.drawLine(Offset.zero, Offset(16 * s, 0), p);
    final handle = Path()
      ..moveTo(5.5 * s, 0)
      ..lineTo(6.2 * s, -2.2 * s)
      ..lineTo(9.8 * s, -2.2 * s)
      ..lineTo(10.5 * s, 0);
    canvas.drawPath(handle, p);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TrashPainter o) => o.t != t || o.color != color;
}

/// Круглая «стеклянная» кнопка: размытие фона, тонкая светлая обводка.
class GlassCircle extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final String? tooltip;
  final double size;
  final bool dark; // поверх фото — тёмное стекло
  const GlassCircle({super.key, required this.child, this.onTap, this.tooltip, this.size = 44, this.dark = true});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final Widget btn = ClipOval(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Material(
          color: dark ? Colors.black.withAlpha(80) : look.card2.withAlpha(170),
          shape: CircleBorder(side: BorderSide(color: Colors.white.withAlpha(dark ? 40 : 18))),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: size, height: size, child: Center(child: child)),
          ),
        ),
      ),
    );
    return tooltip == null ? btn : Tooltip(message: tooltip!, child: btn);
  }
}

/// Размытая копия фото на фоне — заполняет поля вокруг целого кадра.
class PhotoBackdrop extends StatelessWidget {
  final DiaryPhoto photo;
  final double sigma;
  final int dim; // затемнение 0–255
  const PhotoBackdrop({super.key, required this.photo, this.sigma = 30, this.dim = 120});

  @override
  Widget build(BuildContext context) {
    final rel = photo.thumb.isEmpty ? photo.file : photo.thumb;
    final f = File(app.photoFile(rel));
    if (!f.existsSync()) return const ColoredBox(color: Colors.black);
    return Stack(
      fit: StackFit.expand,
      children: [
        ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp),
          child: Image.file(f, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: 200),
        ),
        ColoredBox(color: Colors.black.withAlpha(dim)),
      ],
    );
  }
}

/// Значок «Сравнить» — шторка; при нажатии ручка проезжает влево-вправо.
class CurtainIcon extends StatefulWidget {
  final Color color;
  final double size;
  final VoidCallback? onTap;
  final String tooltip;
  final Color? bg;
  const CurtainIcon({super.key, required this.color, this.size = 24, this.onTap, this.tooltip = 'Сравнить', this.bg});
  @override
  State<CurtainIcon> createState() => _CurtainIconState();
}

class _CurtainIconState extends State<CurtainIcon> with SingleTickerProviderStateMixin {
  late final AnimationController ac = AnimationController(vsync: this, duration: const Duration(milliseconds: 480));
  late final Animation<double> dx = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: -6.0).chain(CurveTween(curve: Curves.easeOut)), weight: 1),
    TweenSequenceItem(tween: Tween(begin: -6.0, end: 6.0).chain(CurveTween(curve: Curves.easeInOut)), weight: 2),
    TweenSequenceItem(tween: Tween(begin: 6.0, end: 0.0).chain(CurveTween(curve: Curves.easeIn)), weight: 1),
  ]).animate(ac);

  @override
  void dispose() {
    ac.dispose();
    super.dispose();
  }

  Future<void> _tap() async {
    if (widget.onTap == null) return;
    await ac.forward(from: 0);
    widget.onTap!();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Tooltip(
      message: widget.tooltip,
      child: Material(
        color: widget.bg ?? Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: enabled ? _tap : null,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: AnimatedBuilder(
                animation: dx,
                builder: (_, __) => CustomPaint(
                  size: Size.square(widget.size),
                  painter: _CurtainPainter(dx.value, enabled ? widget.color : widget.color.withAlpha(90)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CurtainPainter extends CustomPainter {
  final double dx;
  final Color color;
  _CurtainPainter(this.dx, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * s
      ..strokeCap = StrokeCap.round;
    final frame = RRect.fromRectAndRadius(Rect.fromLTWH(3 * s, 4 * s, 18 * s, 16 * s), Radius.circular(3 * s));
    canvas.drawRRect(frame, p);
    final x = (12 + dx) * s;
    canvas.drawLine(Offset(x, 4 * s), Offset(x, 20 * s), p);
    canvas.drawCircle(Offset(x, 12 * s), 2.4 * s, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_CurtainPainter o) => o.dx != dx || o.color != color;
}

// ---------------------------------------------------------------------------
// Галерея: лента по датам, крупный заголовок, шапка-стекло
// ---------------------------------------------------------------------------

class DiaryScreen extends StatefulWidget {
  const DiaryScreen({super.key});
  @override
  State<DiaryScreen> createState() => _DiaryScreenState();
}

class _DiaryScreenState extends State<DiaryScreen> {
  String? year; // null — все годы
  bool reveal = false; // глаз открыт: скрытые фото видны (при каждом входе — закрыт)
  final Set<String> selected = {}; // режим выбора нескольких фото
  final scroll = ScrollController();
  double offset = 0;

  bool get selecting => selected.isNotEmpty;

  @override
  void initState() {
    super.initState();
    scroll.addListener(() {
      final o = scroll.offset.clamp(0.0, 140.0).toDouble();
      if (o != offset) setState(() => offset = o);
    });
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  List<DiaryPhoto> _selectedPhotos() => [for (final d in app.me.diary) if (selected.contains(d.id)) d];

  Future<void> _ghostSelected(List<DiaryPhoto> list) async {
    if (list.length != 1) {
      HapticFeedback.heavyImpact();
      Future<void>.delayed(const Duration(milliseconds: 120), HapticFeedback.heavyImpact);
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      snack(context, 'Выберите одно фото');
      return;
    }
    final p = list.first;
    HapticFeedback.lightImpact();
    app.setDiaryGhost(app.isDiaryGhost(p) ? null : p.id);
    setState(selected.clear);
  }

  Future<void> _deleteSelected() async {
    final list = _selectedPhotos();
    setState(() => trashOpen = true);
    final ok = await confirm(context, 'Удалить выбранные фото (${list.length})? Их нельзя будет вернуть.');
    if (mounted) setState(() => trashOpen = false);
    if (!ok) return;
    for (final d in list) {
      app.deleteDiaryPhoto(d);
    }
    setState(selected.clear);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final look = Look.of(context);
        final top = MediaQuery.of(context).padding.top;
        final all = app.diarySorted;
        selected.removeWhere((id) => !all.any((d) => d.id == id));
        final years = {for (final d in all) d.date.substring(0, 4)}.toList()..sort((a, b) => b.compareTo(a));
        if (year != null && !years.contains(year)) year = null;
        final shown = year == null ? all : [for (final d in all) if (d.date.startsWith(year!)) d];
        final days = <String, List<DiaryPhoto>>{};
        for (final d in shown) {
          days.putIfAbsent(d.date, () => []).add(d);
        }
        final first = all.isEmpty ? null : all.last.date;
        // заголовок сжимается плавно: крупный уходит вверх и гаснет, маленький проявляется следом
        // крупный успевает погаснуть раньше, чем проявится маленький — они не накладываются
        final big = Curves.easeOut.transform((offset / 45).clamp(0.0, 1.0));
        final small = Curves.easeOut.transform(((offset - 45) / 40).clamp(0.0, 1.0));
        final glass = Curves.easeOut.transform((offset / 100).clamp(0.0, 1.0)); // наверху шапка прозрачная

        return PopScope(
          canPop: !selecting,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && selecting) setState(selected.clear);
          },
          child: Scaffold(
            floatingActionButton: selecting
                ? null
                : FloatingActionButton(
                    tooltip: 'Добавить фото',
                    backgroundColor: look.accent,
                    foregroundColor: look.onAccent,
                    shape: const CircleBorder(),
                    onPressed: () => addDiaryPhotos(context),
                    child: const Icon(Icons.add, size: 30),
                  ),
            body: Stack(
              children: [
                if (all.isEmpty)
                  _empty(look)
                else
                  ListView(
                    controller: scroll,
                    padding: EdgeInsets.fromLTRB(0, top + 56, 0, 110),
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                        child: Opacity(
                          opacity: 1 - big,
                          child: Transform.translate(
                            offset: Offset(0, -12 * big),
                            child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(_sectionName, style: TextStyle(fontSize: 32, fontWeight: FontWeight.w700)),
                              Text('${all.length} фото · с ${_short(first!)}', style: TextStyle(color: look.muted, fontSize: 13)),
                            ],
                          ),
                          ),
                        ),
                      ),
                      if (years.length > 1)
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: Row(
                            children: [
                              _yearChip(look, 'Все', year == null, () => setState(() => year = null)),
                              for (final y in years) _yearChip(look, y, year == y, () => setState(() => year = y)),
                            ],
                          ),
                        ),
                      for (final e in days.entries)
                        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: _day(look, e.key, e.value, shown)),
                    ],
                  ),
                // шапка: стекло проявляется по мере прокрутки, нижний край растворяется
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: ShaderMask(
                    shaderCallback: (r) => const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.black, Colors.black, Colors.transparent],
                      stops: [0, 0.72, 1],
                    ).createShader(r),
                    blendMode: BlendMode.dstIn,
                    child: ClipRect(
                      child: BackdropFilter(
                        filter: ui.ImageFilter.blur(sigmaX: 18 * glass + 0.01, sigmaY: 18 * glass + 0.01),
                        child: Container(
                          padding: EdgeInsets.fromLTRB(4, top + 4, 8, 22),
                          color: look.bg.withAlpha(((selecting ? 1.0 : glass) * 110).round()),
                          child: selecting ? _selectionHeader(look) : _header(look, all, small),
                        ),
                      ),
                    ),
                  ),
                ),
                // плавающая стеклянная панель выбора
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 18 + MediaQuery.of(context).padding.bottom,
                  child: IgnorePointer(
                    ignoring: !selecting,
                    child: AnimatedSlide(
                      offset: selecting ? Offset.zero : const Offset(0, 1.6),
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      child: AnimatedOpacity(
                        opacity: selecting ? 1 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: Center(child: _selectionBar(look)),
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

  Widget _header(Look look, List<DiaryPhoto> all, double small) => Row(
        children: [
          IconButton(tooltip: 'Назад', onPressed: () => Navigator.maybePop(context), icon: const Icon(Icons.arrow_back)),
          Expanded(
            child: Opacity(
              opacity: small,
              child: Transform.translate(
                offset: Offset(0, 8 * (1 - small)), // маленький заголовок «подъезжает» снизу
                child: const Text(_sectionName, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis),
              ),
            ),
          ),
          CurtainIcon(
            color: look.text,
            bg: look.card2,
            onTap: all.length < 2
                ? null
                : () => Navigator.push(context, MaterialPageRoute(builder: (_) => DiaryCompare(reveal: reveal))),
          ),
          const SizedBox(width: 8),
          Tooltip(
            message: reveal ? 'Спрятать скрытые фото' : 'Показать скрытые фото',
            child: Material(
              color: look.card2,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => setState(() => reveal = !reveal),
                child: SizedBox(width: 44, height: 44, child: Center(child: BlinkEye(open: reveal, color: reveal ? look.accentFg : look.text))),
              ),
            ),
          ),
        ],
      );

  Widget _selectionHeader(Look look) => Row(
        children: [
          IconButton(tooltip: 'Отменить выбор', onPressed: () => setState(selected.clear), icon: const Icon(Icons.close)),
          const SizedBox(width: 4),
          Expanded(child: Text('Выбрано: ${selected.length}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
        ],
      );

  bool trashOpen = false;
  bool? eyeOverride; // пока панель уезжает, держим глаз в новом положении

  Widget _selectionBar(Look look) {
    final list = _selectedPhotos();
    final allHidden = list.isNotEmpty && list.every((d) => d.hidden);
    final eyeOpen = eyeOverride ?? !allHidden;
    Widget act(Widget icon, String label, VoidCallback onTap, {Color? color}) => InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(width: 30, height: 30, child: Center(child: icon)),
                const SizedBox(height: 2),
                Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: color ?? look.text)),
              ],
            ),
          ),
        );
    return ClipRRect(
      borderRadius: BorderRadius.circular(30),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color: look.card.withAlpha(150),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: look.text.withAlpha(22)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              act(BlinkEye(open: eyeOpen, color: look.text, size: 28), allHidden ? 'Показать' : 'Скрыть', () async {
                // глаз моргает, фото меняют вид, панель уезжает
                app.setDiaryHidden(list, !allHidden);
                setState(() => eyeOverride = allHidden);
                await Future<void>.delayed(const Duration(milliseconds: 420));
                if (mounted) setState(selected.clear);
                await Future<void>.delayed(const Duration(milliseconds: 260));
                if (mounted) setState(() => eyeOverride = null);
              }),
              Container(width: 1, height: 34, color: look.text.withAlpha(25)),
              () {
                // призрак — только одно фото; при нескольких кнопка серая
                final one = list.length == 1;
                final dim = one ? look.text : look.muted.withAlpha(110);
                return act(
                  CustomPaint(size: const Size(26, 26), painter: GhostPainter(dim)),
                  'Призрак',
                  () => _ghostSelected(list),
                  color: dim,
                );
              }(),
              Container(width: 1, height: 34, color: look.text.withAlpha(25)),
              act(AnimatedTrash(open: trashOpen, color: MC.over, size: 28), 'Удалить', _deleteSelected, color: MC.over),
            ],
          ),
        ),
      ),
    );
  }

  Widget _empty(Look look) {
    final hidden = geckoMode(context) == GeckoMode.hidden;
    final text = Column(
      key: _emptyText,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hidden) ...[
          Icon(Icons.photo_camera_outlined, size: 56, color: look.muted),
          const SizedBox(height: 14),
        ],
        const Text('Пока нет фото', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(
          'Снимай себя, например в зеркале, и сравнивай, как меняется тело. До ${AppState.diaryPerDay} фото в день.',
          textAlign: TextAlign.center,
          style: TextStyle(color: look.muted, height: 1.4),
        ),
      ],
    );
    if (hidden) return Center(child: Padding(padding: const EdgeInsets.all(32), child: text));
    // геккон гуляет внутри пустого блока
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SizedBox(
          height: 400,
          child: Stack(
            children: [
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: GeckoLayer(
                    seek: false,
                    scale: .38,
                    target: _emptyText,
                    avoid: [_emptyText],
                    pose: _emptyPose,
                    poseAt: const Offset(0, -130),
                  ),
                ),
              ),
              Align(alignment: const Alignment(0, .6), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: text)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _yearChip(Look look, String text, bool sel, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Material(
          color: sel ? look.accent : look.card2,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              child: Text(text, style: TextStyle(color: sel ? look.onAccent : look.text, fontWeight: FontWeight.w500)),
            ),
          ),
        ),
      );

  void _tapPhoto(DiaryPhoto p, List<DiaryPhoto> shown) {
    if (selecting) {
      setState(() => selected.contains(p.id) ? selected.remove(p.id) : selected.add(p.id));
      return;
    }
    Navigator.push(context, MaterialPageRoute(builder: (_) => DiaryViewer(startId: p.id, ids: [for (final s in shown) s.id])));
  }

  Widget _day(Look look, String date, List<DiaryPhoto> photos, List<DiaryPhoto> shown) {
    final notes = [for (final p in photos) if (p.caption.isNotEmpty) p.caption];
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 22,
            child: Column(
              children: [
                Container(
                  margin: const EdgeInsets.only(top: 5),
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: look.accent2),
                ),
                Expanded(child: Container(width: 2, color: look.card2)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(_short(date), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                      const SizedBox(width: 8),
                      Text(_weekday(date), style: TextStyle(color: look.muted, fontSize: 13)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final p in photos)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: SizedBox(
                            width: 92,
                            height: 122,
                            child: GestureDetector(
                              onTap: () => _tapPhoto(p, shown),
                              onLongPress: () => setState(() => selected.add(p.id)),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  DiaryThumb(photo: p, reveal: reveal),
                                  if (selected.contains(p.id))
                                    DecoratedBox(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: look.accent, width: 3),
                                        color: Colors.black.withAlpha(60),
                                      ),
                                    ),
                                  if (selecting)
                                    Positioned(
                                      top: 6,
                                      right: 6,
                                      child: Container(
                                        width: 22,
                                        height: 22,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: selected.contains(p.id) ? look.accent : Colors.black.withAlpha(90),
                                          border: Border.all(color: Colors.white, width: 1.5),
                                        ),
                                        child: selected.contains(p.id) ? Icon(Icons.check, size: 14, color: look.onAccent) : null,
                                      ),
                                    ),
                                  if (app.isDiaryGhost(p) && !selecting)
                                    Positioned(
                                      top: 6,
                                      right: 6,
                                      child: Container(
                                        padding: const EdgeInsets.all(2),
                                        decoration: BoxDecoration(color: Colors.black.withAlpha(90), shape: BoxShape.circle),
                                        child: CustomPaint(
                                          size: const Size(14, 14),
                                          painter: GhostPainter(Colors.white.withAlpha(210)),
                                        ),
                                      ),
                                    ),
                                  if (p.hidden && !selecting)
                                    Positioned(
                                      left: 6,
                                      bottom: 6,
                                      child: Container(
                                        padding: const EdgeInsets.all(3),
                                        decoration: BoxDecoration(color: Colors.black.withAlpha(110), shape: BoxShape.circle),
                                        child: const Icon(Icons.visibility_off_outlined, size: 13, color: Colors.white),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (notes.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(notes.join(' · '), style: TextStyle(color: look.muted, fontSize: 13)),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Окно «Новые фото»: дата и подпись для каждого снимка
// ---------------------------------------------------------------------------

class _NewItem {
  final String path;
  DateTime date;
  final TextEditingController caption = TextEditingController();
  _NewItem(this.path, this.date);
}

class NewPhotosSheet extends StatefulWidget {
  final List<String> paths;
  final String? date;
  const NewPhotosSheet({super.key, required this.paths, this.date});
  @override
  State<NewPhotosSheet> createState() => _NewPhotosSheetState();
}

class _NewPhotosSheetState extends State<NewPhotosSheet> {
  late final List<_NewItem> items;
  bool busy = false;
  int done = 0;

  @override
  void initState() {
    super.initState();
    final d = widget.date == null ? dayOnly(DateTime.now()) : parseKey(widget.date!);
    items = [for (final p in widget.paths) _NewItem(p, d)];
  }

  @override
  void dispose() {
    for (final i in items) {
      i.caption.dispose();
    }
    super.dispose();
  }

  Future<DateTime?> _pick(DateTime init) => pickDate(context, init, last: DateTime.now(), title: 'Дата фото');

  /// Закрыть, не сохранив снимки, — только после вопроса.
  Future<void> _tryClose() async {
    if (busy) return;
    final n = items.length;
    final ok = await showAppDialog<bool>(
      context,
      icon: Icons.warning_amber_rounded,
      danger: true,
      title: 'Закрыть без сохранения?',
      text: n == 1 ? 'Фото не сохранится в дневник.' : 'Фото ($n) не сохранятся в дневник.',
      actions: const [DlgAction('Остаться', false), DlgAction('Закрыть', true, kind: DlgKind.danger)],
    );
    if (ok == true && mounted) Navigator.pop(context);
  }

  Future<void> _save() async {
    setState(() {
      busy = true;
      done = 0;
    });
    var skipped = 0;
    for (final it in items) {
      final date = dkey(it.date);
      if (app.diaryOn(date).length >= AppState.diaryPerDay) {
        final old = await askReplace(context, date);
        if (!mounted) return;
        if (old == null) {
          skipped++;
          setState(() => done++);
          continue;
        }
        app.deleteDiaryPhoto(old);
      }
      try {
        await app.addDiaryPhoto(it.path, date, it.caption.text);
      } catch (e) {
        skipped++;
      }
      if (!mounted) return;
      setState(() => done++);
    }
    if (!mounted) return;
    Navigator.pop(context);
    if (skipped > 0) snack(context, 'Не добавлено фото: $skipped');
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _tryClose();
      },
      child: SheetFrame(
      title: items.length == 1 ? 'Новое фото' : 'Новые фото',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (items.length > 1)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: busy
                    ? null
                    : () async {
                        final r = await _pick(items.first.date);
                        if (r != null) {
                          setState(() {
                            for (final i in items) {
                              i.date = r;
                            }
                          });
                        }
                      },
                icon: const Icon(Icons.event, size: 20),
                label: const Text('Одна дата для всех'),
              ),
            ),
          for (final it in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(File(it.path), width: 72, height: 96, fit: BoxFit.cover, cacheWidth: 220),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        OutlinedButton.icon(
                          onPressed: busy
                              ? null
                              : () async {
                                  final r = await _pick(it.date);
                                  if (r != null) setState(() => it.date = r);
                                },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: look.text,
                            alignment: Alignment.centerLeft,
                            side: BorderSide(color: look.muted.withAlpha(110)),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                            minimumSize: const Size(0, 44),
                          ),
                          icon: Icon(Icons.event, size: 18, color: look.muted),
                          label: Text(relDay(it.date)),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: it.caption,
                          enabled: !busy,
                          maxLength: 80,
                          decoration: deco(context, 'Подпись (по желанию)').copyWith(counterText: ''),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              'Не больше ${AppState.diaryPerDay} фото в день. Фото хранятся только в приложении и не попадают в галерею телефона.',
              style: TextStyle(color: look.muted, fontSize: 12, height: 1.35),
            ),
          ),
          AccentButton(
            label: busy ? 'Сохраняю $done из ${items.length}…' : 'Сохранить',
            onPressed: busy ? null : _save,
          ),
        ],
      ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Просмотр одного фото
// ---------------------------------------------------------------------------

class DiaryViewer extends StatefulWidget {
  final String startId;
  final List<String> ids;
  const DiaryViewer({super.key, required this.startId, required this.ids});
  @override
  State<DiaryViewer> createState() => _DiaryViewerState();
}

class _DiaryViewerState extends State<DiaryViewer> {
  late final PageController pc;
  late List<String> ids;
  int index = 0;
  final tc = TransformationController();
  bool zoomed = false;
  int pointers = 0; // пальцев на экране: два и больше — это щипок, листание выключаем

  @override
  void initState() {
    super.initState();
    ids = [...widget.ids];
    index = ids.indexOf(widget.startId).clamp(0, ids.length - 1).toInt();
    pc = PageController(initialPage: index);
    tc.addListener(() {
      final z = tc.value.getMaxScaleOnAxis() > 1.01;
      if (z != zoomed) setState(() => zoomed = z);
    });
  }

  @override
  void dispose() {
    pc.dispose();
    tc.dispose();
    super.dispose();
  }

  DiaryPhoto? _byId(String id) {
    for (final d in app.me.diary) {
      if (d.id == id) return d;
    }
    return null;
  }

  bool trashOpen = false;

  Future<void> _delete(DiaryPhoto p) async {
    setState(() => trashOpen = true);
    final ok = await confirm(context, 'Удалить это фото из дневника? Его нельзя будет вернуть.');
    if (mounted) setState(() => trashOpen = false);
    if (!ok) return;
    app.deleteDiaryPhoto(p);
    setState(() {
      ids.remove(p.id);
      if (index >= ids.length) index = ids.length - 1;
    });
    if (ids.isEmpty && mounted) Navigator.pop(context);
  }

  /// Страница листается «в глубину»: соседние карточки уменьшаются и чуть поворачиваются.
  Widget _page3d(int i, Widget child) => AnimatedBuilder(
        animation: pc,
        child: child,
        builder: (_, c) {
          double d = 0;
          if (pc.hasClients && pc.position.haveDimensions) {
            d = ((pc.page ?? index.toDouble()) - i).clamp(-1.0, 1.0);
          } else {
            d = (index - i).toDouble().clamp(-1.0, 1.0);
          }
          final sc = 1 - 0.12 * d.abs();
          final m = Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateY(d * 0.35)
            ..multiply(Matrix4.diagonal3Values(sc, sc, 1));
          return Opacity(
            opacity: (1 - 0.5 * d.abs()).clamp(0.0, 1.0),
            child: Transform(
              alignment: d > 0 ? Alignment.centerRight : Alignment.centerLeft,
              transform: m,
              child: c,
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final look = Look.of(context);
        final mq = MediaQuery.of(context);
        ids = [for (final id in ids) if (_byId(id) != null) id];
        if (ids.isEmpty) return const Scaffold(backgroundColor: Colors.black);
        final cur = _byId(ids[index.clamp(0, ids.length - 1).toInt()])!;
        final ofDay = app.diaryOn(cur.date);
        final capH = cur.caption.isEmpty ? 0.0 : 54.0;
        return Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: [
              // фон — размытая копия текущего фото, мягко сменяется при листании
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                child: PhotoBackdrop(key: ValueKey(cur.id), photo: cur, sigma: 40, dim: 140),
              ),
              Listener(
                onPointerDown: (_) => setState(() => pointers++),
                onPointerUp: (_) => setState(() => pointers = (pointers - 1).clamp(0, 10).toInt()),
                onPointerCancel: (_) => setState(() => pointers = (pointers - 1).clamp(0, 10).toInt()),
                child: PageView.builder(
                  controller: pc,
                  itemCount: ids.length,
                  physics: (zoomed || pointers >= 2) ? const NeverScrollableScrollPhysics() : null,
                  onPageChanged: (i) => setState(() {
                    index = i;
                    tc.value = Matrix4.identity();
                  }),
                  itemBuilder: (_, i) {
                    final p = _byId(ids[i]);
                    if (p == null) return const SizedBox();
                    final f = File(app.photoFile(p.file));
                    return _page3d(
                      i,
                      Padding(
                        padding: EdgeInsets.fromLTRB(14, mq.padding.top + 70, 14, mq.padding.bottom + 24 + capH),
                        child: Center(
                          child: f.existsSync()
                              ? _PhotoCard(
                                  file: f,
                                  corner: _GhostToggle(photo: p),
                                  child: ZoomPhoto(
                                    controller: i == index ? tc : null,
                                    child: Image.file(f, fit: BoxFit.contain, gaplessPlayback: true),
                                  ),
                                )
                              : Icon(Icons.image_not_supported_outlined, color: look.muted, size: 48),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: Row(
                      children: [
                        GlassCircle(
                          tooltip: 'Закрыть',
                          onTap: () => Navigator.pop(context),
                          child: const Icon(Icons.close_rounded, color: Colors.white, size: 22),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_long(cur.date),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
                              if (ofDay.length > 1)
                                Text('${ofDay.indexWhere((d) => d.id == cur.id) + 1} из ${ofDay.length} за день',
                                    style: const TextStyle(color: Colors.white70, fontSize: 12)),
                            ],
                          ),
                        ),
                        GlassCircle(
                          tooltip: cur.hidden ? 'Показать в ленте' : 'Скрыть в ленте',
                          onTap: () => app.setDiaryHidden([cur], !cur.hidden),
                          child: BlinkEye(open: !cur.hidden, color: cur.hidden ? look.accent : Colors.white),
                        ),
                        const SizedBox(width: 8),
                        GlassCircle(
                          tooltip: 'Изменить дату или подпись',
                          onTap: () => showSheet<void>(context, (_) => DiaryEditSheet(photo: cur)),
                          child: const Icon(Icons.edit_outlined, color: Colors.white, size: 21),
                        ),
                        const SizedBox(width: 8),
                        GlassCircle(
                          tooltip: 'Удалить',
                          onTap: () => _delete(cur),
                          child: AnimatedTrash(open: trashOpen, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (cur.caption.isNotEmpty)
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: mq.padding.bottom + 18,
                  child: Text(cur.caption,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.35, shadows: [Shadow(blurRadius: 8)])),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Фото в карточке: скругление и глубокая тень — кадр «выдвинут» вперёд.
/// Размер карточки — ровно по пропорциям фото.
class _PhotoCard extends StatefulWidget {
  final File file;
  final Widget child;
  final Widget? corner; // поверх фото в правом верхнем углу, не масштабируется вместе с фото
  const _PhotoCard({required this.file, required this.child, this.corner});
  @override
  State<_PhotoCard> createState() => _PhotoCardState();
}

class _PhotoCardState extends State<_PhotoCard> {
  static final Map<String, double> _ratios = {};
  double? ratio;
  ImageStream? _stream;
  ImageStreamListener? _l;

  @override
  void initState() {
    super.initState();
    ratio = _ratios[widget.file.path];
    if (ratio == null) {
      _stream = FileImage(widget.file).resolve(ImageConfiguration.empty);
      _l = ImageStreamListener((info, _) {
        final r = info.image.width / info.image.height;
        _ratios[widget.file.path] = r;
        if (mounted) setState(() => ratio = r);
      });
      _stream!.addListener(_l!);
    }
  }

  @override
  void dispose() {
    if (_l != null) _stream?.removeListener(_l!);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final card = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(color: Colors.black.withAlpha(150), blurRadius: 40, spreadRadius: 2, offset: const Offset(0, 22)),
          BoxShadow(color: Colors.black.withAlpha(70), blurRadius: 10, offset: const Offset(0, 4)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: ColoredBox(color: Colors.black, child: widget.child),
      ),
    );
    if (ratio == null) return const SizedBox.expand();
    final c = widget.corner;
    return AspectRatio(
      aspectRatio: ratio!,
      child: c == null ? card : Stack(fit: StackFit.expand, children: [card, Positioned(top: 10, right: 10, child: c)]),
    );
  }
}

/// Значок призрака на открытом фото: назначить фото призраком для камеры или снять.
class _GhostToggle extends StatelessWidget {
  final DiaryPhoto photo;
  const _GhostToggle({required this.photo});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final on = app.isDiaryGhost(photo);
        return GlassCircle(
          size: 34,
          tooltip: on ? 'Призрак для камеры' : 'Сделать призраком',
          onTap: () {
            HapticFeedback.lightImpact();
            app.setDiaryGhost(on ? null : photo.id);
          },
          child: AnimatedSwitcher(
            duration: motion(context, 180),
            child: CustomPaint(
              key: ValueKey(on),
              size: const Size(20, 20),
              painter: GhostPainter(on ? Look.of(context).accent : Colors.white.withAlpha(130)),
            ),
          ),
        );
      },
    );
  }
}

/// Изменение даты и подписи фото.
class DiaryEditSheet extends StatefulWidget {
  final DiaryPhoto photo;
  const DiaryEditSheet({super.key, required this.photo});
  @override
  State<DiaryEditSheet> createState() => _DiaryEditSheetState();
}

class _DiaryEditSheetState extends State<DiaryEditSheet> {
  late DateTime date;
  late final TextEditingController caption;

  @override
  void initState() {
    super.initState();
    date = parseKey(widget.photo.date);
    caption = TextEditingController(text: widget.photo.caption);
  }

  @override
  void dispose() {
    caption.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final p = widget.photo;
    final d = dkey(date);
    if (d != p.date) {
      final others = [for (final x in app.diaryOn(d)) if (x.id != p.id) x];
      if (others.length >= AppState.diaryPerDay) {
        final old = await askReplace(context, d, exceptId: p.id);
        if (old == null || !mounted) return;
        app.deleteDiaryPhoto(old);
      }
    }
    app.updateDiaryPhoto(p, date: d, caption: caption.text);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return SheetFrame(
      title: 'Фото',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton.icon(
            onPressed: () async {
              final r = await pickDate(context, date, last: DateTime.now(), title: 'Дата фото');
              if (r != null) setState(() => date = r);
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: look.text,
              side: BorderSide(color: look.muted.withAlpha(110)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25)),
              minimumSize: const Size(0, 50),
            ),
            icon: Icon(Icons.event, size: 18, color: look.muted),
            label: Text(relDay(date)),
          ),
          const SizedBox(height: 12),
          TextField(controller: caption, maxLength: 80, decoration: deco(context, 'Подпись').copyWith(counterText: '')),
          const SizedBox(height: 16),
          AccentButton(label: 'Сохранить', onPressed: _save),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Сравнение: два фото рядом, снизу лента выбора
// ---------------------------------------------------------------------------

class DiaryCompare extends StatefulWidget {
  final bool reveal;
  const DiaryCompare({super.key, this.reveal = false});
  @override
  State<DiaryCompare> createState() => _DiaryCompareState();
}

class _DiaryCompareState extends State<DiaryCompare> {
  String? leftId, rightId;
  int active = 1; // какую сторону меняет лента: 0 — левую, 1 — правую
  bool sync = true; // увеличивать обе половины одинаково
  final tcL = TransformationController(), tcR = TransformationController();

  @override
  void initState() {
    super.initState();
    // синхронное увеличение: что сделали с одной половиной — то же со второй
    tcL.addListener(() {
      if (sync && tcR.value != tcL.value) tcR.value = tcL.value.clone();
    });
    tcR.addListener(() {
      if (sync && tcL.value != tcR.value) tcL.value = tcR.value.clone();
    });
  }

  @override
  void dispose() {
    tcL.dispose();
    tcR.dispose();
    super.dispose();
  }

  void _resetZoom() {
    tcL.value = Matrix4.identity();
    tcR.value = Matrix4.identity();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final look = Look.of(context);
        // по возрастанию даты: лента читается слева направо, как время
        final list = app.diarySorted.reversed.toList();
        if (list.length < 2) {
          return Scaffold(appBar: AppBar(), body: const Center(child: Text('Для сравнения нужно хотя бы 2 фото')));
        }
        DiaryPhoto find(String? id, DiaryPhoto fallback) => list.firstWhere((d) => d.id == id, orElse: () => fallback);
        final l = find(leftId, list.first);
        final r = find(rightId, list.last);
        leftId = l.id;
        rightId = r.id;
        final days = parseKey(r.date).difference(parseKey(l.date)).inDays.abs();

        Widget half(DiaryPhoto p, int side) => Expanded(
              child: ClipRect(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    PhotoBackdrop(photo: p, sigma: 24, dim: 90), // фото целиком, поля — размытая копия
                    ZoomPhoto(
                      key: ValueKey('${side}_${p.id}'),
                      controller: side == 0 ? tcL : tcR,
                      onTap: () => setState(() => active = side),
                      child: DiaryThumb(photo: p, full: true, radius: 0, fit: BoxFit.contain),
                    ),
                    if (active == side)
                      IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: look.accent, width: 3)))),
                    Positioned(
                      left: side == 0 ? 10 : null,
                      right: side == 1 ? 10 : null,
                      bottom: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: active == side ? look.accent : Colors.black.withAlpha(140),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _short(p.date),
                          style: TextStyle(color: active == side ? look.onAccent : Colors.white, fontSize: 13, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );

        return Scaffold(
          backgroundColor: Colors.black,
          body: Column(
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Row(children: [half(l, 0), const SizedBox(width: 3), half(r, 1)]),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      child: Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black87, Colors.transparent]),
                        ),
                        child: SafeArea(
                          bottom: false,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(4, 4, 4, 20),
                            child: Row(
                              children: [
                                IconButton(tooltip: 'Закрыть', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close, color: Colors.white)),
                                const Spacer(),
                                IconButton(
                                  tooltip: sync ? 'Увеличение: обе половины вместе' : 'Увеличение: каждая половина отдельно',
                                  onPressed: () => setState(() {
                                    sync = !sync;
                                    if (sync) tcR.value = tcL.value.clone();
                                  }),
                                  icon: Icon(sync ? Icons.link : Icons.link_off, color: sync ? look.accent : Colors.white),
                                ),
                                IconButton(
                                  tooltip: 'Поменять местами',
                                  onPressed: () => setState(() {
                                    final t = leftId;
                                    leftId = rightId;
                                    rightId = t;
                                    _resetZoom();
                                  }),
                                  icon: const Icon(Icons.swap_horiz, color: Colors.white),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                color: look.bg,
                padding: EdgeInsets.fromLTRB(0, 14, 0, 16 + MediaQuery.of(context).padding.bottom),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(active == 0 ? 'Выбери фото для левой стороны' : 'Выбери фото для правой стороны',
                                style: TextStyle(color: look.muted, fontSize: 13)),
                          ),
                          Text('$days ${_daysWord(days)} между фото',
                              style: TextStyle(color: look.accentFg, fontSize: 13, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 76,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: list.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, i) {
                          final p = list[i];
                          final isL = p.id == l.id, isR = p.id == r.id;
                          return GestureDetector(
                            onTap: () => setState(() {
                              if (active == 0) {
                                leftId = p.id;
                              } else {
                                rightId = p.id;
                              }
                              _resetZoom();
                            }),
                            child: Container(
                              width: 56,
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: isR ? look.accent : (isL ? look.text : Colors.transparent), width: 2),
                              ),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  DiaryThumb(photo: p, radius: 9, reveal: true), // в сравнении видно всё, чтобы было из чего выбрать
                                  if (isL || isR)
                                    Positioned(
                                      top: 3,
                                      left: 4,
                                      child: Text(isL ? 'Л' : 'П',
                                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700, shadows: [Shadow(blurRadius: 4)])),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
