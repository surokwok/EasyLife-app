import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path_provider/path_provider.dart';

import '../ui.dart';
import 'gallery_picker.dart';

/// Открывает камеру приложения. Возвращает пути снятых или выбранных фото (или null).
/// [ghostPath] — прошлое фото, которое можно показать полупрозрачным поверх кадра.
/// [counter] — подпись сверху, например «Сегодня 1 из 3 фото».
/// [multiGallery] — из галереи можно выбрать несколько фото.
Future<List<String>?> openCamera(BuildContext context, {String? ghostPath, String? counter, bool multiGallery = false}) {
  return Navigator.push<List<String>>(
    context,
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => CameraScreen(ghostPath: ghostPath, counter: counter, multiGallery: multiGallery),
    ),
  );
}

/// Снимки для блюда: главное фото (квадрат) и фото этикеток.
class MealShots {
  final String? dish;
  final List<String> labels;
  const MealShots({this.dish, this.labels = const []});
  bool get isEmpty => dish == null && labels.isEmpty;
}

/// Камера для блюда: квадратная рамка со скруглением, режимы «Блюдо» и «Этикетка».
Future<MealShots?> openMealCamera(BuildContext context, {bool labels = false}) {
  return Navigator.push<MealShots>(
    context,
    MaterialPageRoute(fullscreenDialog: true, builder: (_) => CameraScreen(meal: true, startLabels: labels)),
  );
}

/// Скругление рамки камеры — такое же, как у фото в карточке блюда.
const mealFrameRadius = 26.0;

/// Обрезает снимок до квадрата. [view] и [frame] — размер экрана с превью (превью растянуто «cover»)
/// и рамка на нём; без них берётся квадрат из центра. Возвращает путь к новому JPEG во временной папке.
Future<String> cropSquare(String path, {Size? view, Rect? frame, int maxSide = 1440}) async {
  // сначала поворачиваем по EXIF, чтобы координаты совпали с тем, что было на экране
  final upright = await FlutterImageCompress.compressWithFile(path,
      minWidth: 2400, minHeight: 2400, quality: 95, autoCorrectionAngle: true, keepExif: false);
  final bytes = upright ?? await File(path).readAsBytes();
  final codec = await ui.instantiateImageCodec(bytes);
  final img = (await codec.getNextFrame()).image;
  final w = img.width.toDouble(), h = img.height.toDouble();
  Rect src;
  if (view != null && frame != null) {
    final s = (view.width / w) > (view.height / h) ? view.width / w : view.height / h;
    final ox = (view.width - w * s) / 2, oy = (view.height - h * s) / 2;
    src = Rect.fromLTWH((frame.left - ox) / s, (frame.top - oy) / s, frame.width / s, frame.height / s);
  } else {
    final side = w < h ? w : h;
    src = Rect.fromLTWH((w - side) / 2, (h - side) / 2, side, side);
  }
  // квадрат, целиком внутри снимка
  var side = src.width < src.height ? src.width : src.height;
  if (side > w) side = w;
  if (side > h) side = h;
  final l = src.center.dx - side / 2, t = src.center.dy - side / 2;
  src = Rect.fromLTWH(l.clamp(0.0, w - side), t.clamp(0.0, h - side), side, side);
  final out = side > maxSide ? maxSide.toDouble() : side;
  final rec = ui.PictureRecorder();
  Canvas(rec).drawImageRect(img, src, Rect.fromLTWH(0, 0, out, out), Paint()..filterQuality = FilterQuality.high);
  final pic = await rec.endRecording().toImage(out.round(), out.round());
  final png = await pic.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  pic.dispose();
  final jpg = await FlutterImageCompress.compressWithList(png!.buffer.asUint8List(), quality: 90, format: CompressFormat.jpeg);
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/sq_${DateTime.now().microsecondsSinceEpoch}.jpg');
  await f.writeAsBytes(jpg);
  return f.path;
}

class CameraScreen extends StatefulWidget {
  final String? ghostPath;
  final String? counter;
  final bool multiGallery;
  final bool meal; // камера для блюда: квадратный кадр, режимы «Блюдо» / «Этикетка»
  final bool startLabels;
  const CameraScreen(
      {super.key, this.ghostPath, this.counter, this.multiGallery = false, this.meal = false, this.startLabels = false});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> with WidgetsBindingObserver {
  List<CameraDescription> cams = [];
  CameraController? ctrl;
  int flash = 0; // 0 — выкл, 1 — при снимке, 2 — всегда (фонарик)
  String? flashHint; // подпись режима на секунду после переключения
  Timer? _hintTimer;

  static const _flashModes = [FlashMode.off, FlashMode.always, FlashMode.torch];
  static const _flashNames = ['выкл', 'вкл', 'всегда'];

  /// Ставит текущий режим вспышки на камеру (после запуска, смены камеры, возврата в приложение).
  Future<void> _applyFlash() async {
    final c = ctrl;
    if (c == null || !c.value.isInitialized) return;
    try {
      await c.setFlashMode(_flashModes[flash]);
    } catch (_) {
      // у фронтальной камеры вспышки обычно нет — просто молча не включаем
    }
  }

  Future<void> _toggleFlash() async {
    setState(() {
      flash = (flash + 1) % 3;
      flashHint = 'Вспышка: ${_flashNames[flash]}';
    });
    _hintTimer?.cancel();
    _hintTimer = Timer(const Duration(milliseconds: 1100), () {
      if (mounted) setState(() => flashHint = null);
    });
    await _applyFlash();
  }

  /// Значок вспышки: перечёркнутая молния / молния цвета акцента / молния на плашке акцента.
  Widget _flashButton(Look look) {
    final Widget icon = switch (flash) {
      0 => const Icon(Icons.flash_off, color: Colors.white),
      1 => Icon(Icons.flash_on, color: look.accent),
      _ => Icon(Icons.flash_on, color: look.onAccent),
    };
    return _round(icon, ctrl == null ? null : _toggleFlash,
        tip: ['Вспышка выключена', 'Вспышка при снимке', 'Вспышка всегда'][flash], bg: flash == 2 ? look.accent : null);
  }
  int camIndex = 0;
  String? error;
  bool ghostOn = false; // контур прошлого фото включается вручную
  bool grid = false;
  int timer = 0; // 0, 3 или 10 секунд
  int countdown = 0;
  bool busy = false;
  double zoom = 1, minZoom = 1, maxZoom = 1, _baseZoom = 1;
  late bool labelMode = widget.startLabels;
  final List<String> shotLabels = []; // этикетки, снятые подряд
  Size _view = Size.zero; // размер области превью
  Rect _frame = Rect.zero; // квадратная рамка на ней

  /// Рамка: квадрат почти во всю ширину, чуть выше центра.
  Rect _frameFor(Size v) {
    final side = v.width - 24;
    final top = ((v.height - side) / 2 - 30).clamp(120.0, v.height);
    return Rect.fromLTWH(12, top, side, side);
  }

  bool get hasGhost => widget.ghostPath != null && File(widget.ghostPath!).existsSync();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hintTimer?.cancel();
    ctrl?.dispose();
    super.dispose();
  }

  bool _released = false; // камеру отпустили при сворачивании — при возврате запустить заново

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      final c = ctrl;
      if (c != null && c.value.isInitialized) {
        ctrl = null;
        _released = true;
        c.dispose();
        if (mounted) setState(() {});
      }
    } else if (state == AppLifecycleState.resumed) {
      if ((_released || ctrl == null) && cams.isNotEmpty && error == null) {
        _released = false;
        _start(camIndex);
      }
    }
  }

  Future<void> _init() async {
    try {
      cams = await availableCameras();
      if (cams.isEmpty) {
        setState(() => error = 'На телефоне не нашлось камеры. Можно выбрать фото из галереи.');
        return;
      }
      final back = cams.indexWhere((c) => c.lensDirection == CameraLensDirection.back);
      await _start(back < 0 ? 0 : back);
    } on CameraException catch (e) {
      _fail(e);
    }
  }

  Future<void> _start(int i) async {
    final old = ctrl;
    ctrl = null;
    if (mounted) setState(() {});
    await old?.dispose();
    final c = CameraController(cams[i], ResolutionPreset.high, enableAudio: false, imageFormatGroup: ImageFormatGroup.jpeg);
    try {
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      double lo = 1, hi = 1;
      try {
        lo = await c.getMinZoomLevel();
        hi = await c.getMaxZoomLevel();
      } catch (_) {}
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() {
        ctrl = c;
        camIndex = i;
        error = null;
        minZoom = lo;
        maxZoom = hi.clamp(lo, 10.0).toDouble(); // цифровое увеличение: как в камере телефона, но не больше 10×
        zoom = 1.0.clamp(minZoom, maxZoom).toDouble();
      });
      await _applyFlash();
    } on CameraException catch (e) {
      await c.dispose();
      _fail(e);
    }
  }

  void _fail(CameraException e) {
    if (!mounted) return;
    final denied = e.code.contains('AccessDenied') || e.code.contains('Permission');
    setState(() => error = denied
        ? 'Нет доступа к камере. Разреши его в настройках телефона или выбери фото из галереи.'
        : 'Камера недоступна: ${e.description ?? e.code}');
  }

  Future<void> _setZoom(double z) async {
    final c = ctrl;
    if (c == null || !c.value.isInitialized) return;
    final v = z.clamp(minZoom, maxZoom).toDouble();
    if ((v - zoom).abs() < 0.01) return;
    setState(() => zoom = v);
    try {
      await c.setZoomLevel(v);
    } catch (_) {}
  }

  String _zoomLabel(double z) => z == z.roundToDouble() ? '${z.toInt()}×' : '${z.toStringAsFixed(1)}×';

  Widget _zoomBar(Look look) {
    final stops = [for (final z in [1.0, 2.0, 3.0, 5.0]) if (z >= minZoom && z <= maxZoom + 0.01) z];
    if (stops.length < 2) return const SizedBox.shrink();
    final near = stops.lastWhere((z) => z <= zoom + 0.01, orElse: () => stops.first);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: Colors.black.withAlpha(115), borderRadius: BorderRadius.circular(22)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final z in stops)
            GestureDetector(
              onTap: () => _setZoom(z),
              child: Container(
                width: 44,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: z == near ? Colors.white.withAlpha(40) : Colors.transparent,
                ),
                child: Text(
                  z == near ? _zoomLabel(zoom) : _zoomLabel(z),
                  style: TextStyle(color: z == near ? look.accent : Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _flip() async {
    if (cams.length < 2 || busy) return;
    final cur = cams[camIndex].lensDirection;
    var next = cams.indexWhere((c) => c.lensDirection != cur);
    if (next < 0) next = (camIndex + 1) % cams.length;
    await _start(next);
  }

  Future<void> _shoot() async {
    final c = ctrl;
    if (c == null || !c.value.isInitialized || busy) return;
    setState(() => busy = true);
    for (var s = timer; s > 0; s--) {
      if (!mounted) return;
      setState(() => countdown = s);
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    if (mounted) setState(() => countdown = 0);
    try {
      HapticFeedback.mediumImpact();
      final x = await c.takePicture();
      if (!widget.meal) {
        if (mounted) Navigator.pop(context, [x.path]);
        return;
      }
      // кадр для блюда — ровно то, что внутри рамки
      final sq = await cropSquare(x.path, view: _view, frame: _frame);
      if (!mounted) return;
      if (labelMode) {
        setState(() {
          shotLabels.add(sq);
          busy = false;
        });
      } else {
        Navigator.pop(context, MealShots(dish: sq, labels: [...shotLabels]));
      }
    } on CameraException catch (e) {
      if (mounted) {
        setState(() => busy = false);
        snack(context, 'Не удалось сделать снимок: ${e.description ?? e.code}');
      }
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        snack(context, 'Не удалось обработать снимок: $e');
      }
    }
  }

  Future<void> _gallery() async {
    if (widget.meal) {
      final paths = await pickFromGallery(context, multi: labelMode, max: 10);
      if (paths.isEmpty || !mounted) return;
      if (labelMode) {
        Navigator.pop(context, MealShots(labels: [...shotLabels, ...paths])); // этикетки берём целиком
      } else {
        setState(() => busy = true);
        final sq = await cropSquare(paths.first); // фото блюда — квадрат из центра
        if (mounted) Navigator.pop(context, MealShots(dish: sq, labels: [...shotLabels]));
      }
      return;
    }
    final paths = await pickFromGallery(context, multi: widget.multiGallery);
    if (paths.isNotEmpty && mounted) Navigator.pop(context, paths);
  }

  void _close() {
    // снятые этикетки не теряем, даже если закрыли крестиком
    if (widget.meal && shotLabels.isNotEmpty) {
      Navigator.pop(context, MealShots(labels: [...shotLabels]));
    } else {
      Navigator.pop(context);
    }
  }

  /// Переключатель «Блюдо / Этикетка».
  Widget _modeSwitch(Look look) {
    Widget seg(String t, bool on, VoidCallback tap) => GestureDetector(
          onTap: tap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            decoration: BoxDecoration(color: on ? look.accent : Colors.transparent, borderRadius: BorderRadius.circular(17)),
            child: Text(t,
                style: TextStyle(color: on ? look.onAccent : Colors.white70, fontSize: 14, fontWeight: on ? FontWeight.w600 : FontWeight.w400)),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: Colors.white.withAlpha(30), borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          seg('Блюдо', !labelMode, () => setState(() => labelMode = false)),
          seg('Этикетка', labelMode, () => setState(() => labelMode = true)),
        ],
      ),
    );
  }

  Widget _preview() {
    final c = ctrl;
    if (c == null || !c.value.isInitialized) return const SizedBox.expand();
    final size = c.value.previewSize; // в альбомной ориентации: ширина > высоты
    if (size == null) return CameraPreview(c);
    return ClipRect(
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(width: size.height, height: size.width, child: CameraPreview(c)),
        ),
      ),
    );
  }

  Widget _round(Widget child, VoidCallback? onTap, {String? tip, Color? bg}) => Tooltip(
        message: tip ?? '',
        child: Material(
          color: bg ?? Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 48, height: 48, child: Center(child: child)),
          ),
        ),
      );

  Widget _chip(String text, {Color? color}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(color: Colors.black.withAlpha(115), borderRadius: BorderRadius.circular(14)),
        child: Text(text, style: TextStyle(color: color ?? Colors.white, fontSize: 13, fontWeight: FontWeight.w500)),
      );

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // щипок двумя пальцами — увеличение
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onScaleStart: (_) => _baseZoom = zoom,
            onScaleUpdate: (d) {
              if (d.pointerCount >= 2) _setZoom(_baseZoom * d.scale);
            },
            child: _preview(),
          ),
          if (widget.meal)
            LayoutBuilder(builder: (_, box) {
              _view = Size(box.maxWidth, box.maxHeight);
              _frame = _frameFor(_view);
              return IgnorePointer(child: CustomPaint(size: _view, painter: _FramePainter(_frame)));
            }),
          if (widget.meal)
            LayoutBuilder(builder: (_, box) {
              final fr = _frameFor(Size(box.maxWidth, box.maxHeight));
              return Stack(
                children: [
                  Positioned(
                    left: 16,
                    right: 16,
                    top: fr.top - 32,
                    child: Text(
                      labelMode ? 'Сними таблицу КБЖУ · можно несколько подряд' : 'Так фото будет выглядеть в карточке блюда',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ),
                  if (shotLabels.isNotEmpty)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: fr.bottom + 14,
                      child: Center(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Row(
                            children: [
                              for (final p in shotLabels)
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  child: GestureDetector(
                                    onTap: () => setState(() => shotLabels.remove(p)),
                                    child: Container(
                                      width: 42,
                                      height: 42,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: Colors.white, width: 1.5),
                                        image: DecorationImage(image: FileImage(File(p)), fit: BoxFit.cover),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
            }),
          if (hasGhost && ghostOn)
            IgnorePointer(child: Opacity(opacity: 0.35, child: Image.file(File(widget.ghostPath!), fit: BoxFit.cover))),
          if (grid && !widget.meal) IgnorePointer(child: CustomPaint(painter: _GridPainter())),
          if (grid && widget.meal)
            LayoutBuilder(builder: (_, box) {
              final fr = _frameFor(Size(box.maxWidth, box.maxHeight));
              return Stack(children: [
                Positioned.fromRect(rect: fr, child: IgnorePointer(child: CustomPaint(painter: _GridPainter()))),
              ]);
            }),
          if (error != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.4)),
              ),
            ),
          if (countdown > 0)
            Center(
              child: Text('$countdown',
                  style: TextStyle(color: look.accent, fontSize: 120, fontWeight: FontWeight.w700, shadows: const [Shadow(blurRadius: 16)])),
            ),
          // верхняя панель
          // подпись режима вспышки на секунду
          Positioned(
            left: 0,
            right: 0,
            top: MediaQuery.of(context).padding.top + 70,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: flashHint == null ? 0 : 1,
                duration: const Duration(milliseconds: 160),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(color: Colors.black.withAlpha(150), borderRadius: BorderRadius.circular(16)),
                    child: Text(flashHint ?? '', style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black54, Colors.transparent]),
              ),
              child: SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                      child: Row(
                        children: [
                          _round(const Icon(Icons.close, color: Colors.white), _close, tip: 'Закрыть'),
                          const Spacer(),
                          _flashButton(look),
                          const SizedBox(width: 18), // вспышка чуть отдельно, ближе к центру
                          if (hasGhost)
                            _round(
                              CustomPaint(size: const Size(24, 24), painter: GhostPainter(ghostOn ? look.onAccent : Colors.white)),
                              () => setState(() => ghostOn = !ghostOn),
                              tip: ghostOn ? 'Скрыть контур прошлого фото' : 'Показать контур прошлого фото',
                              bg: ghostOn ? look.accent : null,
                            ),
                          _round(
                            Stack(
                              alignment: Alignment.center,
                              children: [
                                Icon(timer == 0 ? Icons.timer_off_outlined : Icons.timer_outlined, color: timer == 0 ? Colors.white : look.accent),
                                if (timer > 0)
                                  Positioned(
                                    right: 0,
                                    bottom: 0,
                                    child: Text('$timer', style: TextStyle(color: look.accent, fontSize: 10, fontWeight: FontWeight.w700)),
                                  ),
                              ],
                            ),
                            () => setState(() => timer = timer == 0 ? 3 : (timer == 3 ? 10 : 0)),
                            tip: 'Таймер',
                          ),
                          _round(Icon(grid ? Icons.grid_on : Icons.grid_off, color: grid ? look.accent : Colors.white), () => setState(() => grid = !grid),
                              tip: 'Сетка'),
                        ],
                      ),
                    ),
                    if (widget.counter != null) Padding(padding: const EdgeInsets.only(top: 6), child: _chip(widget.counter!)),
                  ],
                ),
              ),
            ),
          ),
          // нижняя панель
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(padding: const EdgeInsets.only(bottom: 12), child: _zoomBar(look)),
                if (widget.meal) Padding(padding: const EdgeInsets.only(bottom: 14), child: _modeSwitch(look)),
                Container(
              color: Colors.black.withAlpha(115),
              padding: EdgeInsets.fromLTRB(36, 18, 36, 18 + MediaQuery.of(context).padding.bottom),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Tooltip(
                    message: 'Выбрать из галереи',
                    child: Material(
                      color: Colors.white.withAlpha(30),
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: busy ? null : _gallery,
                        child: const SizedBox(width: 52, height: 52, child: Icon(Icons.photo_library_outlined, color: Colors.white)),
                      ),
                    ),
                  ),
                  // кнопка затвора: белая с кольцом основного цвета
                  Semantics(
                    button: true,
                    label: 'Сделать снимок',
                    child: GestureDetector(
                      onTap: _shoot,
                      child: Container(
                        width: 80,
                        height: 80,
                        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: look.accent, width: 4)),
                        alignment: Alignment.center,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 120),
                          width: busy ? 52 : 62,
                          height: busy ? 52 : 62,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: ctrl == null ? Colors.white38 : Colors.white),
                        ),
                      ),
                    ),
                  ),
                  if (widget.meal && labelMode && shotLabels.isNotEmpty)
                    Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(22),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(22),
                        onTap: () => Navigator.pop(context, MealShots(labels: [...shotLabels])),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.check_rounded, color: Colors.black, size: 19),
                              const SizedBox(width: 4),
                              Text('Готово · ${shotLabels.length}',
                                  style: const TextStyle(color: Colors.black, fontSize: 15, fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    _round(const Icon(Icons.cameraswitch_outlined, color: Colors.white), cams.length < 2 ? null : _flip,
                        tip: 'Сменить камеру', bg: Colors.white.withAlpha(30)),
                ],
              ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Затемнение вокруг квадратной рамки со скруглёнными углами.
class _FramePainter extends CustomPainter {
  final Rect frame;
  _FramePainter(this.frame);

  @override
  void paint(Canvas canvas, Size size) {
    final rr = RRect.fromRectAndRadius(frame, const Radius.circular(mealFrameRadius));
    final dim = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(rr);
    canvas.drawPath(dim, Paint()..color = Colors.black.withAlpha(195));
    canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Colors.white.withAlpha(150));
  }

  @override
  bool shouldRepaint(_FramePainter o) => o.frame != frame;
}

/// Сетка «правило третей».
class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white.withAlpha(90)
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      canvas.drawLine(Offset(size.width * i / 3, 0), Offset(size.width * i / 3, size.height), p);
      canvas.drawLine(Offset(0, size.height * i / 3), Offset(size.width, size.height * i / 3), p);
    }
  }

  @override
  bool shouldRepaint(_GridPainter o) => false;
}

/// Иконка-привидение для контура прошлого фото.
class GhostPainter extends CustomPainter {
  final Color color;
  GhostPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * s
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final path = Path()
      ..moveTo(5 * s, 21 * s)
      ..lineTo(5 * s, 10 * s)
      ..arcToPoint(Offset(19 * s, 10 * s), radius: Radius.circular(7 * s))
      ..lineTo(19 * s, 21 * s)
      ..lineTo(16 * s, 19 * s)
      ..lineTo(14 * s, 21 * s)
      ..lineTo(12 * s, 19 * s)
      ..lineTo(10 * s, 21 * s)
      ..lineTo(8 * s, 19 * s)
      ..close();
    canvas.drawPath(path, stroke);
    final dot = Paint()..color = color;
    canvas.drawCircle(Offset(9.5 * s, 10 * s), 1.3 * s, dot);
    canvas.drawCircle(Offset(14.5 * s, 10 * s), 1.3 * s, dot);
  }

  @override
  bool shouldRepaint(GhostPainter o) => o.color != color;
}
