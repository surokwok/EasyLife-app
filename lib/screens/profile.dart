import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../goalcalc.dart';
import '../mascot/gecko.dart';
import '../mascot/gecko_view.dart';
import '../models.dart';
import '../state.dart';
import '../ui.dart';
import 'diary.dart';
import 'gallery_picker.dart';
import 'goals.dart';
import 'settings.dart';

/// Геккон у аватарки: сидит справа, голова вверх.
final _profilePose = GeckoPose(-80, (i) => i < 90 ? .004 : .02, curl: .6);

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  Future<void> _avatarMenu(BuildContext context) async {
    final p = app.me;
    final has = p.avatar != null;
    final choice = await showChoiceSheet<String>(context, 'Аватар', [
      const ChoiceItem('pick', 'Выбрать фото', icon: Icons.photo_library_outlined),
      if (has) const ChoiceItem('adjust', 'Изменить положение', icon: Icons.crop_free),
      if (has) const ChoiceItem('delete', 'Удалить фото', icon: Icons.delete_outline, danger: true),
    ]);
    if (!context.mounted || choice == null) return;
    if (choice == 'delete') {
      p.avatar = null;
      app.commit();
      return;
    }
    if (choice == 'pick') {
      final picked = await pickFromGallery(context);
      if (picked.isEmpty) return;
      final rel = await app.savePhoto(XFile(picked.first), folder: 'avatars');
      p
        ..avatar = rel
        ..avatarScale = 1
        ..avatarDx = 0
        ..avatarDy = 0;
      app.commit();
    }
    if (!context.mounted || p.avatar == null) return;
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const AvatarEditor()));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final p = app.me;
        final look = Look.of(context);
        final today = dkey(DateTime.now());
        final goalKcal = app.goalOn(today).kcal;
        final w = p.latestWeight?.kg;
        final h = p.heightCm;
        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
              children: [
                Stack(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: Column(
                        children: [
                          const SizedBox(height: 8),
                          // геккон сидит рядом с аватаркой
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              GestureDetector(
                                onTap: () => _avatarMenu(context),
                                child: _Avatar(profile: p, size: 112),
                              ),
                              Positioned(
                                left: 92,
                                top: 32,
                                child: GeckoPoseView(pose: _profilePose, scale: .4, size: const Size(70, 90), headAt: const Offset(24, 14)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          GestureDetector(
                            onTap: () async {
                              final t = await askText(context, 'Имя профиля', initial: p.name, maxLength: 30);
                              if (t != null && t.isNotEmpty) {
                                p.name = t;
                                app.commit();
                              }
                            },
                            child: Text(p.name,
                                maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700)),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      right: 0,
                      top: 70,
                      child: IconButton(
                        onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
                        icon: Icon(Icons.settings_outlined, size: 30, color: look.accentFg),
                      ),
                    ),
                  ],
                ),
                const SectionTitle('Физические параметры'),
                Row(
                  children: [
                    Expanded(
                      child: StatTile(
                        icon: Icons.cake_outlined,
                        label: 'Возраст',
                        value: p.age == null ? 'указать' : '${p.age} ${plural(p.age!, 'год', 'года', 'лет')}',
                        onTap: () async {
                          final r = await pickDate(
                            context,
                            p.birthDate == null ? DateTime(2000) : parseKey(p.birthDate!),
                            title: 'Дата рождения',
                            first: DateTime(1930),
                            last: DateTime.now(),
                          );
                          if (r != null) {
                            p.birthDate = dkey(r);
                            app.profileChanged();
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: StatTile(
                        icon: Icons.straighten,
                        label: 'Рост',
                        value: h == null ? 'указать' : '${fmtNum(h)} см',
                        onTap: () async {
                          var title = 'Рост', text = h == null ? '' : fmtNum(h);
                          while (context.mounted) {
                            final t = await askText(context, title, initial: text, suffix: 'см', number: true);
                            if (t == null) return;
                            final v = parseNum(t);
                            if (v != null && v >= 80 && v <= 250) {
                              p.heightCm = v;
                              app.profileChanged();
                              return;
                            }
                            title = 'Рост от 80 до 250 см';
                            text = t;
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: StatTile(
                        icon: Icons.person_outline,
                        label: 'Пол',
                        value: p.sex == 'm' ? 'Мужской' : 'Женский',
                        onTap: () async {
                          final r = await showChoiceSheet<String>(
                            context,
                            'Пол',
                            const [
                              ChoiceItem('m', 'Мужской', icon: Icons.male),
                              ChoiceItem('f', 'Женский', icon: Icons.female),
                            ],
                            selected: p.sex,
                          );
                          if (r != null) {
                            p.sex = r;
                            app.profileChanged();
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: StatTile(
                        icon: Icons.track_changes,
                        label: 'Текущая цель',
                        value: goalLabel(p),
                        sub: goalKcal > 0 ? 'Норма: ${f0(goalKcal)} ккал' : null,
                        onTap: () => openGoals(context),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: StatTile(
                        icon: Icons.monitor_weight_outlined,
                        label: 'Целевой вес',
                        value: p.plan == null ? 'Задать' : '${fmtNum(p.plan!.targetKg)} кг',
                        onTap: () => showWeightGoalSheet(context),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DiaryTile(), // не const: должен обновляться вместе с фото
                const SectionTitle('Сводка и достижения'),
                _streak(look),
                const SizedBox(height: 10),
                _bmi(look, w, h),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _streak(Look look) {
    final n = app.streak();
    return Panel(
      child: Row(
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(color: look.accent.withAlpha(look.dark ? 36 : 70), borderRadius: BorderRadius.circular(16)),
            child: Icon(Icons.local_fire_department, size: 32, color: look.accentFg),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Серия дней', style: TextStyle(color: look.muted)),
                Text(n == 0 ? 'Пока нет' : '$n ${plural(n, 'день', 'дня', 'дней')} подряд',
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                if (n == 0) Text('добавь приём пищи или итог дня', style: TextStyle(fontSize: 12, color: look.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bmi(Look look, double? w, double? h) {
    if (w == null || h == null) {
      return Panel(
        child: Row(
          children: [
            Icon(Icons.monitor_weight_outlined, color: look.muted),
            const SizedBox(width: 12),
            Expanded(child: Text('Укажи рост и внеси вес, чтобы увидеть индекс массы тела.', style: TextStyle(color: look.muted))),
          ],
        ),
      );
    }
    final b = bmiOf(w, h);
    final double frac = (b.clamp(15.0, 40.0).toDouble() - 15) / 25;
    const segs = [3.5, 6.5, 5.0, 10.0];
    final colors = [MC.time, MC.good, MC.warn, MC.over];
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Индекс массы тела (ИМТ)', style: TextStyle(color: look.muted)),
          const SizedBox(height: 4),
          Text.rich(TextSpan(children: [
            TextSpan(text: b.toStringAsFixed(1), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
            TextSpan(text: '  •  ${bmiLabel(b)}', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: look.accentFg)),
          ])),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, c) {
              final width = c.maxWidth;
              return SizedBox(
                height: 20,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      top: 6,
                      bottom: 6,
                      child: Row(
                        children: [
                          for (var i = 0; i < segs.length; i++)
                            Expanded(
                              flex: (segs[i] * 10).round(),
                              child: Container(
                                margin: const EdgeInsets.symmetric(horizontal: 1),
                                decoration: BoxDecoration(color: colors[i].withAlpha(look.dark ? 150 : 190), borderRadius: BorderRadius.circular(4)),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Positioned(
                      left: frac * width - 9,
                      top: 1,
                      child: Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: look.card,
                          shape: BoxShape.circle,
                          border: Border.all(color: look.text, width: 3),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Круглый аватар: фото обрезается кругом с учётом сохранённого положения.
class _Avatar extends StatelessWidget {
  final Profile profile;
  final double size;
  const _Avatar({required this.profile, required this.size});

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final path = profile.avatar;
    Widget inner = Center(child: Icon(Icons.person, size: size * 0.55, color: look.muted));
    if (path != null) {
      final f = File(app.photoFile(path));
      if (f.existsSync()) {
        inner = Transform(
          transform: Matrix4.diagonal3Values(profile.avatarScale, profile.avatarScale, 1)
            ..setTranslationRaw(profile.avatarDx * size, profile.avatarDy * size, 0),
          child: Image.file(f, width: size, height: size, fit: BoxFit.cover, cacheWidth: (size * 3 * profile.avatarScale).round()),
        );
      }
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: look.card2),
      foregroundDecoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: look.accentFg.withAlpha(140), width: 2)),
      child: ClipOval(child: SizedBox(width: size, height: size, child: inner)),
    );
  }
}

/// Аватар для списков.
class ProfileAvatar extends StatelessWidget {
  final Profile profile;
  final double size;
  const ProfileAvatar({super.key, required this.profile, this.size = 44});
  @override
  Widget build(BuildContext context) => _Avatar(profile: profile, size: size);
}

/// Экран, где фото двигают и масштабируют пальцами внутри круга.
class AvatarEditor extends StatefulWidget {
  const AvatarEditor({super.key});
  @override
  State<AvatarEditor> createState() => _AvatarEditorState();
}

class _AvatarEditorState extends State<AvatarEditor> {
  final ctrl = TransformationController();
  static const double view = 300;

  @override
  void initState() {
    super.initState();
    final p = app.me;
    ctrl.value = Matrix4.diagonal3Values(p.avatarScale, p.avatarScale, 1)..setTranslationRaw(p.avatarDx * view, p.avatarDy * view, 0);
  }

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  void _save() {
    final m = ctrl.value;
    final t = m.getTranslation();
    app.me
      ..avatarScale = m.getMaxScaleOnAxis()
      ..avatarDx = t.x / view
      ..avatarDy = t.y / view;
    app.commit();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final path = app.me.avatar;
    final f = path == null ? null : File(app.photoFile(path));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Положение фото', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
        backgroundColor: look.bg,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            children: [
              Text('Двигай фото пальцем и раздвигай двумя пальцами, чтобы приблизить.',
                  textAlign: TextAlign.center, style: TextStyle(color: look.muted, height: 1.4)),
              const Spacer(),
              Center(
                child: SizedBox(
                  width: view,
                  height: view,
                  child: Stack(
                    children: [
                      ClipRect(
                        child: InteractiveViewer(
                          transformationController: ctrl,
                          minScale: 1,
                          maxScale: 6,
                          boundaryMargin: EdgeInsets.zero,
                          child: SizedBox(
                            width: view,
                            height: view,
                            child: f != null && f.existsSync()
                                ? Image.file(f, width: view, height: view, fit: BoxFit.cover)
                                : Container(color: look.card2),
                          ),
                        ),
                      ),
                      // затемнение вокруг круга
                      IgnorePointer(child: CustomPaint(size: const Size(view, view), painter: _CircleMask(look.bg, look.accentFg))),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 56,
                      child: OutlinedButton(
                        onPressed: () => ctrl.value = Matrix4.identity(),
                        style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
                        child: const Text('Сбросить'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(flex: 2, child: AccentButton(label: 'Готово', onPressed: _save)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CircleMask extends CustomPainter {
  final Color bg, ring;
  _CircleMask(this.bg, this.ring);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final circle = Path()..addOval(rect.deflate(2));
    final outside = Path.combine(PathOperation.difference, Path()..addRect(rect), circle);
    canvas.drawPath(outside, Paint()..color = bg.withAlpha(190));
    canvas.drawOval(rect.deflate(2), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = ring);
  }

  @override
  bool shouldRepaint(_CircleMask o) => o.bg != bg || o.ring != ring;
}
