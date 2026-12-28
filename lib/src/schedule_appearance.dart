import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'common_widgets.dart';
import 'l10n.dart';
import 'models.dart';

ThemeData scheduleTheme(BuildContext context, int? seed) {
  final theme = Theme.of(context);
  if (seed == null) return theme;
  return theme.copyWith(
    colorScheme: ColorScheme.fromSeed(
      seedColor: Color(seed),
      brightness: theme.brightness,
    ),
  );
}

/// The image stays fixed while the timetable pages and scrolls above it.
class ScheduleBackdrop extends StatefulWidget {
  const ScheduleBackdrop({
    super.key,
    required this.imageId,
    required this.opacity,
    required this.child,
    this.preview,
    this.reportMissing = false,
  });

  final String? imageId;
  final double opacity;
  final Widget child;
  final Uint8List? preview;
  final bool reportMissing;

  @override
  State<ScheduleBackdrop> createState() => _ScheduleBackdropState();
}

class _ScheduleBackdropState extends State<ScheduleBackdrop> {
  String? _loadedId;
  Future<Uint8List?>? _image;

  Widget _missing() => ColoredBox(
    color: ac(context).card,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: Text(
            context.l10n.appearanceMissing,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final id = widget.imageId;
    final app = AppStateScope.of(context);
    if (_loadedId != id) {
      _loadedId = id;
      _image = id == null ? null : app.images.read(id);
    }
    return FutureBuilder<Uint8List?>(
      future: _image,
      builder: (context, snapshot) {
        // A FutureBuilder can retain the old value while a new read is pending.
        final loaded = snapshot.connectionState == ConnectionState.done;
        final bytes = widget.preview ?? (loaded ? snapshot.data : null);
        if (widget.reportMissing && loaded && id != null && bytes == null) {
          return _missing();
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            if (bytes == null)
              const SizedBox.shrink()
            else
              Image.memory(
                bytes,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                opacity: AlwaysStoppedAnimation(widget.opacity),
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            widget.child,
          ],
        );
      },
    );
  }
}

class ScheduleAppearancePage extends StatefulWidget {
  const ScheduleAppearancePage({super.key, this.recovered});
  final Uint8List? recovered;

  @override
  State<ScheduleAppearancePage> createState() => _ScheduleAppearancePageState();
}

class _ScheduleAppearancePageState extends State<ScheduleAppearancePage> {
  late final ScheduleConfig _original;
  int? _seed;
  String? _imageId;
  Uint8List? _preview;
  double _opacity = 0.35;
  bool _initialized = false;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _original = AppStateScope.of(context).config;
    final appearance = _original.appearance;
    _seed = appearance.seed;
    _imageId = appearance.imageId;
    _opacity = appearance.opacity;
    _preview = widget.recovered;
  }

  void _error(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _pick() async {
    final images = AppStateScope.of(context).images;
    setState(() => _busy = true);
    try {
      final photo = await images.pick();
      if (mounted && photo != null) {
        setState(() {
          _preview = photo;
          _imageId = null;
        });
      }
    } catch (_) {
      if (mounted) _error(context.l10n.appearancePickError);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final app = AppStateScope.of(context);
    setState(() => _busy = true);
    try {
      final bytes = _preview;
      final id = bytes == null ? _imageId : await app.images.write(bytes);
      if (!mounted || !identical(app.config, _original)) {
        if (bytes != null && id != null) await app.images.remove(id);
        if (mounted) _error(context.l10n.appearanceSaveError);
        return;
      }
      app.updateAppearance(
        ScheduleAppearance(seed: _seed, imageId: id, opacity: _opacity),
      );
      Navigator.pop(context);
    } catch (_) {
      if (mounted) _error(context.l10n.appearanceSaveError);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = scheduleTheme(context, _seed);
    final colors = ac(context);
    final hasImage = _imageId != null || _preview != null;
    final options = <int?, String>{
      null: l.appearanceDefault,
      0xff2563eb: l.appearanceBlue,
      0xff7c3aed: l.appearancePurple,
      0xffdb2777: l.appearancePink,
      0xffea580c: l.appearanceOrange,
      0xff168450: l.appearanceGreen,
    };
    final labelStyle = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      color: colors.primaryText,
    );
    return Theme(
      data: theme,
      child: Scaffold(
        backgroundColor: colors.bg,
        appBar: AppBar(
          backgroundColor: colors.bg,
          scrolledUnderElevation: 0,
          leading: IconButton(
            tooltip: l.cancelAction,
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close_rounded),
          ),
          centerTitle: true,
          title: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              l.scheduleSettingsAppearanceTitle,
              style: TextStyle(
                color: colors.primaryText,
                fontWeight: FontWeight.w700,
                fontSize: 19,
              ),
            ),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                onPressed: _busy ? null : _save,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                child: Text(l.saveAction),
              ),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  Material(
                    borderRadius: BorderRadius.circular(18),
                    clipBehavior: Clip.antiAlias,
                    color: colors.card,
                    child: SizedBox(
                      height: 192,
                      child: ScheduleBackdrop(
                        imageId: _imageId,
                        preview: _preview,
                        opacity: _opacity,
                        reportMissing: true,
                        child: _ScheduleSample(name: _original.name),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Material(
                    borderRadius: BorderRadius.circular(18),
                    color: colors.card,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 12,
                            children: [
                              Text(l.appearanceTheme, style: labelStyle),
                              Text(
                                options[_seed] ?? '',
                                style: TextStyle(
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              for (final entry in options.entries)
                                Expanded(
                                  child: _ColorSwatch(
                                    label: entry.value,
                                    color: entry.key == null
                                        ? Theme.of(context).colorScheme.primary
                                        : Color(entry.key!),
                                    selected: _seed == entry.key,
                                    onPressed: _busy
                                        ? null
                                        : () =>
                                              setState(() => _seed = entry.key),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  settingCard(context, [
                    SettingRow(
                      icon: Icons.photo_library_outlined,
                      label: l.appearanceBackground,
                      value: hasImage
                          ? l.appearanceReplace
                          : l.appearanceChoose,
                      onTap: _busy ? null : _pick,
                      showDivider: hasImage,
                      trailing: _busy
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : null,
                    ),
                    if (hasImage) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                l.appearanceOpacity,
                                style: labelStyle,
                              ),
                            ),
                            Text(
                              '${(_opacity * 100).round()}%',
                              style: TextStyle(
                                color: theme.colorScheme.primary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Semantics(
                        label: l.appearanceOpacity,
                        child: Slider(
                          min: 0.05,
                          max: 0.7,
                          divisions: 13,
                          value: _opacity,
                          semanticFormatterCallback: (v) =>
                              '${(v * 100).round()}%',
                          onChanged: _busy
                              ? null
                              : (v) => setState(() => _opacity = v),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                _imageId = null;
                                _preview = null;
                                _opacity = 0.35;
                              }),
                        icon: const Icon(Icons.hide_image_outlined, size: 18),
                        label: Text(l.appearanceRemove),
                        style: TextButton.styleFrom(
                          foregroundColor: theme.colorScheme.error,
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                  ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorSwatch extends StatelessWidget {
  const _ColorSwatch({
    required this.label,
    required this.color,
    required this.selected,
    required this.onPressed,
  });
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      child: IconButton(
        tooltip: label,
        onPressed: onPressed,
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
        icon: SizedBox.square(
          dimension: 38,
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              border: Border.all(color: ac(context).card, width: 3),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: Theme.of(context).colorScheme.primary,
                        spreadRadius: 1.5,
                      ),
                    ]
                  : null,
            ),
            child: selected
                ? Icon(
                    Icons.check_rounded,
                    size: 20,
                    color: color.computeLuminance() > 0.4
                        ? Colors.black
                        : Colors.white,
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

class _ScheduleSample extends StatelessWidget {
  const _ScheduleSample({required this.name});
  final String name;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = ac(context);
    final now = DateTime.now();
    final date = DateFormat.MMMd(context.dateLocale);
    return ExcludeSemantics(
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.2,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
              color: colors.card.withValues(alpha: 0.86),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    date.format(now),
                    style: TextStyle(fontSize: 13, color: colors.secondaryText),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Row(
                children: [
                  for (int i = 0; i < 7; i++)
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          color: i == now.weekday - 1
                              ? scheme.primary.withValues(alpha: 0.09)
                              : null,
                          border: Border(
                            left: BorderSide(
                              color: colors.divider.withValues(alpha: 0.55),
                              width: 0.5,
                            ),
                          ),
                        ),
                        child: Column(
                          children: [
                            const SizedBox(height: 8),
                            CircleAvatar(
                              radius: 16,
                              backgroundColor: i == now.weekday - 1
                                  ? scheme.primary
                                  : colors.card.withValues(alpha: 0.7),
                              child: Text(
                                '${ScheduleDates.addDays(ScheduleDates.monday(now), i).day}',
                                style: TextStyle(
                                  color: i == now.weekday - 1
                                      ? scheme.onPrimary
                                      : colors.primaryText,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            if (i < 5 && i != 3)
                              Container(
                                margin: EdgeInsets.fromLTRB(
                                  3,
                                  i.isEven ? 10 : 52,
                                  3,
                                  0,
                                ),
                                height: 38,
                                decoration: BoxDecoration(
                                  color: Color.alphaBlend(
                                    kCourseColors[i].withValues(alpha: 0.50),
                                    colors.card,
                                  ),
                                  borderRadius: BorderRadius.circular(7),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
