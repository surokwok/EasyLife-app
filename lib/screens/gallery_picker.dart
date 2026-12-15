import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:photo_manager/photo_manager.dart';

import '../app_icon.dart';
import '../ui.dart';

/// Своя галерея: сетка фото с телефона в стиле приложения.
/// multi — можно отметить несколько (до max). Возвращает пути к файлам.
/// Если доступа к фото нет или что-то пошло не так — открывает системный выбор.
Future<List<String>> pickFromGallery(BuildContext context, {bool multi = false, int max = 20}) async {
  PermissionState ps;
  try {
    ps = await AppIcon.external(() => PhotoManager.requestPermissionExtend(
          requestOption: const PermissionRequestOption(
            androidPermission: AndroidPermission(type: RequestType.image, mediaLocation: false),
          ),
        ));
  } catch (_) {
    return _systemPicker(multi);
  }
  if (!ps.hasAccess) {
    if (!context.mounted) return [];
    final again = await showAppDialog<bool>(
      context,
      icon: Icons.photo_library_outlined,
      title: 'Нет доступа к фото',
      text: 'Разреши доступ к фото в настройках телефона.\nИли выбери снимок через системное окно.',
      actions: const [
        DlgAction('Настройки', true, kind: DlgKind.primary),
        DlgAction('Системное окно', false),
      ],
    );
    if (again == true) {
      await AppIcon.external(() => PhotoManager.openSetting());
      return [];
    }
    if (again == false) return _systemPicker(multi);
    return [];
  }
  if (!context.mounted) return [];
  final r = await Navigator.push<List<String>>(
    context,
    MaterialPageRoute(fullscreenDialog: true, builder: (_) => GalleryPicker(multi: multi, max: max, limited: !ps.isAuth)),
  );
  return r ?? [];
}

Future<List<String>> _systemPicker(bool multi) async {
  final picker = ImagePicker();
  if (multi) {
    final xs = await AppIcon.external(() => picker.pickMultiImage());
    return [for (final x in xs) x.path];
  }
  final x = await AppIcon.external(() => picker.pickImage(source: ImageSource.gallery));
  return x == null ? [] : [x.path];
}

class GalleryPicker extends StatefulWidget {
  final bool multi;
  final int max;
  final bool limited; // доступ только к выбранным фото (Android 14)
  const GalleryPicker({super.key, this.multi = false, this.max = 20, this.limited = false});
  @override
  State<GalleryPicker> createState() => _GalleryPickerState();
}

class _GalleryPickerState extends State<GalleryPicker> {
  static const _page = 90;
  List<AssetPathEntity> albums = [];
  AssetPathEntity? album;
  final List<AssetEntity> assets = [];
  final List<AssetEntity> picked = [];
  int page = 0;
  bool loading = true, more = true, finishing = false;
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    scroll.addListener(() {
      if (scroll.position.pixels > scroll.position.maxScrollExtent - 900) _loadMore();
    });
    _init();
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      // новые сверху: по дате создания, по убыванию
      final list = await PhotoManager.getAssetPathList(
        type: RequestType.image,
        filterOption: FilterOptionGroup(
          orders: [OrderOption(type: OrderOptionType.createDate, asc: false)],
        ),
      );
      albums = list;
      album = list.isEmpty ? null : list.firstWhere((a) => a.isAll, orElse: () => list.first);
    } catch (_) {
      albums = [];
      album = null;
    }
    await _reload();
  }

  Future<void> _reload() async {
    setState(() {
      assets.clear();
      page = 0;
      more = true;
      loading = true;
    });
    await _loadMore(force: true);
  }

  Future<void> _loadMore({bool force = false}) async {
    final a = album;
    if (a == null) {
      setState(() => loading = false);
      return;
    }
    if (!more || (loading && !force)) return;
    loading = true;
    final next = await a.getAssetListPaged(page: page, size: _page);
    if (!mounted) return;
    setState(() {
      assets.addAll(next);
      page++;
      more = next.length == _page;
      loading = false;
    });
  }

  void _toggle(AssetEntity e) {
    if (!widget.multi) {
      picked
        ..clear()
        ..add(e);
      _done();
      return;
    }
    setState(() {
      if (picked.contains(e)) {
        picked.remove(e);
      } else if (picked.length < widget.max) {
        picked.add(e);
      } else {
        snack(context, 'Можно выбрать до ${widget.max} фото');
      }
    });
  }

  Future<void> _done() async {
    if (picked.isEmpty || finishing) return;
    setState(() => finishing = true);
    final paths = <String>[];
    for (final e in picked) {
      final File? f = await e.file;
      if (f != null) paths.add(f.path);
    }
    if (mounted) Navigator.pop(context, paths);
  }

  Future<void> _chooseAlbum() async {
    final a = await showChoiceSheet<AssetPathEntity>(
      context,
      'Альбомы',
      [for (final x in albums) ChoiceItem(x, x.isAll ? 'Все фото' : x.name, icon: x.isAll ? Icons.photo_library_outlined : Icons.folder_outlined)],
      selected: album,
    );
    if (a == null || a == album) return;
    album = a;
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final mq = MediaQuery.of(context);
    final title = album == null ? 'Галерея' : (album!.isAll ? 'Все фото' : album!.name);
    return Scaffold(
      backgroundColor: look.bg,
      body: Stack(
        children: [
          if (assets.isEmpty)
            Center(
              child: loading
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.photo_library_outlined, size: 52, color: look.muted),
                          const SizedBox(height: 12),
                          Text('Фото не найдены', style: TextStyle(color: look.muted, fontSize: 16)),
                        ],
                      ),
                    ),
            )
          else
            GridView.builder(
              controller: scroll,
              padding: EdgeInsets.fromLTRB(3, mq.padding.top + 66 + (widget.limited ? 52 : 0), 3, mq.padding.bottom + 100),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 3, crossAxisSpacing: 3),
              itemCount: assets.length,
              itemBuilder: (_, i) {
                final e = assets[i];
                final n = picked.indexOf(e);
                return GestureDetector(
                  onTap: () => _toggle(e),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(borderRadius: BorderRadius.circular(6), child: _Thumb(e)),
                      AnimatedOpacity(
                        opacity: n >= 0 ? 1 : 0,
                        duration: const Duration(milliseconds: 150),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(6),
                            color: Colors.black.withAlpha(60),
                            border: Border.all(color: look.accent, width: 3),
                          ),
                        ),
                      ),
                      if (widget.multi)
                        Positioned(
                          top: 6,
                          right: 6,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: n >= 0 ? look.accent : Colors.black.withAlpha(70),
                              border: Border.all(color: Colors.white, width: 2),
                            ),
                            child: n >= 0
                                ? Center(
                                    child: Text('${n + 1}',
                                        style: TextStyle(color: look.onAccent, fontSize: 12, fontWeight: FontWeight.w700)),
                                  )
                                : null,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          // шапка из стекла
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: ClipRect(
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: Container(
                  color: look.bg.withAlpha(170),
                  padding: EdgeInsets.fromLTRB(4, mq.padding.top + 6, 12, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
                          Expanded(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: albums.length > 1 ? _chooseAlbum : null,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                                child: Row(
                                  children: [
                                    Flexible(
                                      child: Text(title,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                                    ),
                                    if (albums.length > 1) Icon(Icons.expand_more, color: look.muted),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (widget.limited)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 2, 0, 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text('Видны только разрешённые фото',
                                    style: TextStyle(color: look.muted, fontSize: 13)),
                              ),
                              TextButton(
                                onPressed: () async {
                                  await AppIcon.external(() => PhotoManager.presentLimited());
                                  await _init();
                                },
                                child: const Text('Добавить'),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // кнопка готово
          if (widget.multi)
            Positioned(
              left: 24,
              right: 24,
              bottom: mq.padding.bottom + 20,
              child: AnimatedSlide(
                offset: picked.isEmpty ? const Offset(0, 2) : Offset.zero,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: PillButton(
                  kind: DlgKind.primary,
                  icon: finishing ? null : Icons.check_rounded,
                  label: finishing ? 'Готовлю…' : 'Добавить ${picked.length}',
                  onTap: _done,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Превью из галереи: маленькая картинка, кэшируется, пока экран открыт.
class _Thumb extends StatefulWidget {
  final AssetEntity e;
  const _Thumb(this.e);
  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  static final Map<String, Uint8List> _cache = {};
  Uint8List? data;

  @override
  void initState() {
    super.initState();
    data = _cache[widget.e.id];
    if (data == null) {
      widget.e.thumbnailDataWithSize(const ThumbnailSize.square(240), quality: 80).then((d) {
        if (d == null) return;
        if (_cache.length > 600) _cache.clear();
        _cache[widget.e.id] = d;
        if (mounted) setState(() => data = d);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final d = data;
    if (d == null) return ColoredBox(color: look.card2);
    return Image.memory(d, fit: BoxFit.cover, gaplessPlayback: true);
  }
}
