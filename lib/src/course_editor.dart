import 'package:flutter/material.dart';
import 'l10n.dart';
import 'models.dart';
import 'common_widgets.dart';

class AddCoursePage extends StatefulWidget {
  final ValueChanged<Course>? onAdd;
  final ValueChanged<Course>? onEdit;
  final Course? editCourse; // 非 null 时为编辑模式
  const AddCoursePage({super.key, this.onAdd, this.onEdit, this.editCourse})
      : assert(editCourse != null || onAdd != null,
            'Must provide onAdd for add mode or onEdit for edit mode');

  @override
  State<AddCoursePage> createState() => _AddCoursePageState();
}

class _AddCoursePageState extends State<AddCoursePage> {
  final _nameCtrl    = TextEditingController();
  final _creditCtrl  = TextEditingController();
  final _noteCtrl    = TextEditingController();

  Color? _customColor;   // null = 随机自动
  bool   _initialized = false;

  // ── 多时间段 ──
  late List<CourseSlot> _slots;
  // 每个时间段独立的老师/地点控制器
  late List<TextEditingController> _teacherCtrls;
  late List<TextEditingController> _locCtrls;

  void _updateSlot(int idx, CourseSlot s) => setState(() => _slots[idx] = s);

  String _weekdayLabel(BuildContext context, int day) {
    switch (day) {
      case 1:
        return context.l10n.courseEditorWeekdayMon;
      case 2:
        return context.l10n.courseEditorWeekdayTue;
      case 3:
        return context.l10n.courseEditorWeekdayWed;
      case 4:
        return context.l10n.courseEditorWeekdayThu;
      case 5:
        return context.l10n.courseEditorWeekdayFri;
      case 6:
        return context.l10n.courseEditorWeekdaySat;
      case 7:
        return context.l10n.courseEditorWeekdaySun;
      default:
        return context.l10n.courseEditorWeekdayMon;
    }
  }

  String _sectionNthLabel(BuildContext context, int section) {
    return context.l10n.courseEditorSectionNthLabel(section);
  }

  // 自动选一个与已有课程不冲突的颜色
  Color _pickAutoColor(List<Course> existing) {
    final usedColors = existing
        .map((c) => c.effectiveColor.toARGB32())
        .toSet();
    for (final c in kCourseColors) {
      if (!usedColors.contains(c.toARGB32())) return c;
    }
    final hue = (existing.length * 47.0) % 360;
    return HSVColor.fromAHSV(1, hue, 0.7, 0.9).toColor();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final cfg = AppStateScope.of(context).config;

    final e = widget.editCourse;
    if (e != null) {
      _nameCtrl.text   = e.name;
      _creditCtrl.text = e.credit;
      _noteCtrl.text   = e.note;
      _customColor     = e.customColor ?? e.effectiveColor;

      _slots = e.allSlots.map((slot) =>
          slot.weeks.isEmpty ? slot : slot.withWeeks(slot.weeks)).toList();
      _teacherCtrls = _slots.map((slot) =>
          TextEditingController(text: slot.teacher)).toList();
      _locCtrls = _slots.map((slot) =>
          TextEditingController(text: slot.location)).toList();
    } else {
      _slots = [
        CourseSlot(
          day: 1,
          startSection: 1,
          endSection: 2.clamp(1, cfg.sectionsPerDay),
          startWeek: 1,
          endWeek: cfg.totalWeeks,
        ),
      ];
      _teacherCtrls = [TextEditingController()];
      _locCtrls     = [TextEditingController()];
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _creditCtrl.dispose();
    _noteCtrl.dispose();
    for (final c in _teacherCtrls) {
      c.dispose();
    }
    for (final c in _locCtrls) {
      c.dispose();
    }
    super.dispose();
  }

  // 添加一个新时间段（复制最后一个 slot，并新建独立的控制器）
  void _addSlot() {
    setState(() {
      _slots.add(_slots.last.copyWith());
      _teacherCtrls.add(TextEditingController(text: _teacherCtrls.last.text));
      _locCtrls.add(TextEditingController(text: _locCtrls.last.text));
    });
  }

  // 删除指定时间段
  void _removeSlot(int idx) {
    setState(() {
      _slots.removeAt(idx);
      _teacherCtrls[idx].dispose();
      _teacherCtrls.removeAt(idx);
      _locCtrls[idx].dispose();
      _locCtrls.removeAt(idx);
    });
  }

  void _save() {
    if (_nameCtrl.text.trim().isEmpty) {
      showAppToast(
        context,
        context.l10n.courseEditorNameRequired,
      );
      return;
    }
    final appState = AppStateScope.of(context);
    final color    = _customColor ?? _pickAutoColor(appState.courses);
    final slots = List.generate(_slots.length, (i) => _slots[i].copyWith(
      teacher: _teacherCtrls[i].text.trim(),
      location: _locCtrls[i].text.trim(),
    ));
    if (slots.any((slot) => !slot.isValid)) {
      showAppToast(context, MaterialLocalizations.of(context).dateOutOfRangeLabel);
      return;
    }
    final primary = slots.first;
    final extras = slots.skip(1).toList();

    final course = Course(
      id:           widget.editCourse?.id ?? DateTime.now().millisecondsSinceEpoch,
      name:         _nameCtrl.text.trim(),
      location:     _locCtrls[0].text.trim(),
      teacher:      _teacherCtrls[0].text.trim(),
      credit:       _creditCtrl.text.trim(),
      note:         _noteCtrl.text.trim(),
      day:          primary.day,
      startSection: primary.startSection,
      span:         primary.span,
      colorIdx:     0,
      customColor:  color,
      weeks:        primary.weeks,
      startWeek:    primary.startWeek,
      endWeek:      primary.endWeek,
      isNonWeek:    widget.editCourse?.isNonWeek ?? false,
      extraSlots:   extras,
    );

    if (widget.editCourse != null) {
      appState.editCourse(course);
      showAppToast(context, context.l10n.courseEditorEditSuccess);
    } else {
      appState.addCourse(course);
      showAppToast(context, context.l10n.courseEditorAddSuccess);
    }
    Navigator.pop(context);
  }

  // ── 选择器弹窗通用方法 ──
  void _showPicker<T>({
    required String title,
    required List<T> values,
    required T selected,
    required String Function(T) label,
    required ValueChanged<T> onChanged,
  }) {
    showModalBottomSheet(
      context: context,
      backgroundColor: ac(context).card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) {
        T current = selected;
        return StatefulBuilder(builder: (ctx, setS) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 36, height: 4,
                decoration: BoxDecoration(
                  color: ac(context).divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(context.l10n.cancelAction,
                          style: const TextStyle(color: Color(0xFFFF3B5C), fontSize: 16)),
                    ),
                    Text(title,
                        style: TextStyle(
                            color: ac(context).primaryText,
                            fontSize: 16,
                            fontWeight: FontWeight.w600)),
                    TextButton(
                      onPressed: () {
                        onChanged(current);
                        Navigator.pop(ctx);
                      },
                      child: Text(context.l10n.confirmAction,
                          style: const TextStyle(color: Color(0xFFFF3B5C), fontSize: 16)),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 220,
                child: ListWheelScrollView.useDelegate(
                  itemExtent: 44,
                  perspective: 0.003,
                  diameterRatio: 1.8,
                  physics: const FixedExtentScrollPhysics(),
                  controller: FixedExtentScrollController(
                      initialItem: values.indexOf(selected)),
                  onSelectedItemChanged: (i) => setS(() => current = values[i]),
                  childDelegate: ListWheelChildBuilderDelegate(
                    childCount: values.length,
                    builder: (_, i) => Center(
                      child: Text(
                        label(values[i]),
                        style: TextStyle(
                          color: values[i] == current
                              ? ac(context).primaryText
                              : ac(context).hint,
                          fontSize: values[i] == current ? 18 : 15,
                          fontWeight: values[i] == current
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ],
          );
        });
      },
    );
  }

  // 教学周多选（支持非连续周次）
  void _showWeekRangePicker(int slotIndex) {
    final slot = _slots[slotIndex];
    final maxWeek = AppStateScope.of(context).config.totalWeeks;
    final weeks = slot.weeks.toSet();
    final options = {...List.generate(maxWeek, (i) => i + 1), ...weeks}
        .toList()..sort();
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(context.l10n.courseEditorWeekRangeTitle),
          content: SizedBox(
            width: 320,
            child: SingleChildScrollView(
              child: Wrap(
                spacing: 6,
                children: [
                  FilterChip(
                    label: Text(MaterialLocalizations.of(ctx).selectAllButtonLabel),
                    selected: weeks.length == options.length,
                    onSelected: (selected) => setS(() {
                      weeks.clear();
                      if (selected) weeks.addAll(options);
                    }),
                  ),
                  for (final week in options)
                    FilterChip(
                      label: Text('$week'),
                      selected: weeks.contains(week),
                      onSelected: (selected) => setS(() {
                        if (selected) {
                          weeks.add(week);
                        } else {
                          weeks.remove(week);
                        }
                      }),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx),
                child: Text(context.l10n.cancelAction)),
            TextButton(
              onPressed: weeks.isEmpty ? null : () {
                _updateSlot(slotIndex, slot.withWeeks(weeks.toList()));
                Navigator.pop(ctx);
              },
              child: Text(context.l10n.confirmAction),
            ),
          ],
        ),
      ),
    );
  }

  void _showSectionPicker(int slotIndex) {
    final cfg = AppStateScope.of(context).config;
    final maxSec = cfg.sectionsPerDay;
    showModalBottomSheet(
      context: context,
      backgroundColor: ac(context).card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) {
        int tmpStart = _slots[slotIndex].startSection;
        int tmpEnd   = _slots[slotIndex].endSection;
        return StatefulBuilder(builder: (ctx, setS) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 36, height: 4,
                decoration: BoxDecoration(
                  color: ac(context).divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(context.l10n.cancelAction,
                        style: const TextStyle(color: Color(0xFFFF3B5C), fontSize: 16)),
                    ),
                    Text(context.l10n.courseEditorSelectSectionsTitle,
                        style: TextStyle(
                            color: ac(context).primaryText,
                            fontSize: 16,
                            fontWeight: FontWeight.w600)),
                    TextButton(
                      onPressed: () {
                        final end = tmpEnd < tmpStart ? tmpStart : tmpEnd;
                        _updateSlot(slotIndex,
                            _slots[slotIndex].copyWith(
                                startSection: tmpStart, endSection: end));
                        Navigator.pop(ctx);
                      },
                      child: Text(context.l10n.confirmAction,
                          style: const TextStyle(color: Color(0xFFFF3B5C), fontSize: 16)),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  Expanded(child: Column(children: [
                    Text(context.l10n.courseEditorStartSectionLabel,
                        style: TextStyle(color: ac(context).hint, fontSize: 12)),
                    SizedBox(
                      height: 200,
                      child: ListWheelScrollView.useDelegate(
                        itemExtent: 44, perspective: 0.003, diameterRatio: 1.8,
                        physics: const FixedExtentScrollPhysics(),
                        controller: FixedExtentScrollController(
                            initialItem: tmpStart - 1),
                        onSelectedItemChanged: (i) {
                          setS(() {
                            tmpStart = i + 1;
                            if (tmpEnd < tmpStart) tmpEnd = tmpStart;
                          });
                        },
                        childDelegate: ListWheelChildBuilderDelegate(
                          childCount: maxSec,
                          builder: (_, i) => Center(
                            child: Text(_sectionNthLabel(context, i + 1),
                              style: TextStyle(
                                color: i + 1 == tmpStart
                                    ? ac(ctx).primaryText
                                    : ac(ctx).hint,
                                fontSize: i + 1 == tmpStart ? 17 : 14,
                                fontWeight: i + 1 == tmpStart
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              )),
                          ),
                        ),
                      ),
                    ),
                  ])),
                  Expanded(child: Column(children: [
                    Text(context.l10n.courseEditorEndSectionLabel,
                        style: TextStyle(color: ac(context).hint, fontSize: 12)),
                    SizedBox(
                      height: 200,
                      child: ListWheelScrollView.useDelegate(
                        itemExtent: 44, perspective: 0.003, diameterRatio: 1.8,
                        physics: const FixedExtentScrollPhysics(),
                        controller: FixedExtentScrollController(
                            initialItem: (tmpEnd - 1).clamp(0, maxSec - 1)),
                        onSelectedItemChanged: (i) {
                          setS(() {
                            tmpEnd = i + 1;
                            if (tmpEnd < tmpStart) tmpStart = tmpEnd;
                          });
                        },
                        childDelegate: ListWheelChildBuilderDelegate(
                          childCount: maxSec,
                          builder: (_, i) => Center(
                            child: Text(_sectionNthLabel(context, i + 1),
                              style: TextStyle(
                                color: i + 1 == tmpEnd
                                    ? ac(ctx).primaryText
                                    : ac(ctx).hint,
                                fontSize: i + 1 == tmpEnd ? 17 : 14,
                                fontWeight: i + 1 == tmpEnd
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              )),
                          ),
                        ),
                      ),
                    ),
                  ])),
                ],
              ),
              const SizedBox(height: 24),
            ],
          );
        });
      },
    );
  }

  Widget _buildCard(BuildContext context, List<Widget> rows) {
    final colors = ac(context);
    return settingCard(context, [
      for (int i = 0; i < rows.length; i++) ...[
        rows[i],
        if (i < rows.length - 1)
          Divider(height: 0.5, thickness: 0.5, indent: 16, endIndent: 16,
              color: colors.divider),
      ],
    ]);
  }

  // Keep sparse weeks explicit while collapsing consecutive runs.
  String _weekSummary(List<int> weeks) {
    final sorted = weeks.toSet().toList()..sort();
    final ranges = <String>[];
    for (var i = 0; i < sorted.length; i++) {
      final start = sorted[i];
      while (i + 1 < sorted.length && sorted[i + 1] == sorted[i] + 1) {
        i++;
      }
      ranges.add(start == sorted[i] ? '$start' : '$start–${sorted[i]}');
    }
    return ranges.join(', ');
  }

  Widget _buildTextRow(
    BuildContext context,
    String label,
    TextEditingController ctrl,
    String hint, {
    int? maxLength,
  }) {
    final colors = ac(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Flexible(
            flex: 2,
            fit: FlexFit.tight,
            child: Text(
              label,
              style: TextStyle(
                color: colors.primaryText,
                fontWeight: FontWeight.w500,
                fontSize: 15,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: Semantics(
              label: label,
              child: TextField(
                controller: ctrl,
                maxLines: null,
                maxLength: maxLength,
                textAlign: TextAlign.end,
                style: TextStyle(color: colors.primaryText, fontSize: 15),
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: TextStyle(color: colors.hint, fontSize: 14),
                  border: InputBorder.none,
                  counterText: '',
                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTapRow(
    BuildContext context,
    String label,
    String value,
    VoidCallback onTap,
  ) {
    final colors = ac(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        child: Row(
          children: [
            Expanded(
              flex: 2,
              child: Text(
                label,
                style: TextStyle(
                  color: colors.primaryText,
                  fontWeight: FontWeight.w500,
                  fontSize: 15,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 3,
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: TextStyle(color: colors.secondaryText, fontSize: 15),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, color: colors.hint, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _buildSlotCard(BuildContext context, int i) {
    final slot = _slots[i];
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        if (_slots.length > 1)
          Row(
            children: [
              Expanded(
                child: Text(
                  l.courseEditorTimeSlotTitle(i + 1),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: scheme.primary,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => _removeSlot(i),
                tooltip: l.deleteAction,
                icon: Icon(
                  Icons.remove_circle_outline_rounded,
                  color: scheme.error,
                  size: 20,
                ),
              ),
            ],
          ),
        _buildCard(context, [
          _buildTapRow(
            context,
            l.courseEditorWeeksLabel,
            _weekSummary(slot.weeks),
            () => _showWeekRangePicker(i),
          ),
          _buildTapRow(
            context,
            l.courseEditorDayLabel,
            _weekdayLabel(context, slot.day),
            () => _showPicker<int>(
              title: l.courseEditorWeekdayTitle,
              values: List.generate(7, (d) => d + 1),
              selected: slot.day,
              label: (v) => _weekdayLabel(context, v),
              onChanged: (v) => _updateSlot(i, slot.copyWith(day: v)),
            ),
          ),
          _buildTapRow(
            context,
            l.courseEditorSectionsLabel,
            '${_sectionNthLabel(context, slot.startSection)} – ${_sectionNthLabel(context, slot.endSection)}',
            () => _showSectionPicker(i),
          ),
          _buildTextRow(
            context,
            l.courseEditorTeacherLabel,
            _teacherCtrls[i],
            l.courseEditorOptionalHint,
            maxLength: 50,
          ),
          _buildTextRow(
            context,
            l.courseEditorLocationLabel,
            _locCtrls[i],
            l.courseEditorOptionalHint,
            maxLength: 50,
          ),
        ]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStateScope.of(context);
    final previewColor = _customColor ?? _pickAutoColor(s.courses);
    final colors = ac(context);
    final l = context.l10n;
    return Scaffold(
      backgroundColor: colors.bg,
      appBar: AppBar(
        backgroundColor: colors.bg,
        scrolledUnderElevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          tooltip: l.cancelAction,
          icon: const Icon(Icons.close_rounded),
        ),
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            widget.editCourse != null
                ? l.courseEditorEditTitle
                : l.courseEditorAddTitle,
            style: TextStyle(
              color: colors.primaryText,
              fontWeight: FontWeight.w700,
              fontSize: 19,
            ),
          ),
        ),
        centerTitle: true,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _save,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 18),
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
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                _buildCard(context, [
                  _buildTextRow(
                    context,
                    l.courseEditorCourseLabel,
                    _nameCtrl,
                    l.courseEditorRequiredHint,
                    maxLength: 50,
                  ),
                  InkWell(
                    onTap: () => _showColorPicker(s.courses),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              l.courseEditorColorLabel,
                              style: TextStyle(
                                color: colors.primaryText,
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          if (_customColor == null)
                            Expanded(
                              child: Text(
                                l.autoLabel,
                                textAlign: TextAlign.end,
                                style: TextStyle(
                                  color: colors.hint,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          const SizedBox(width: 8),
                          CircleAvatar(radius: 14, backgroundColor: previewColor),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: colors.hint,
                            size: 18,
                          ),
                        ],
                      ),
                    ),
                  ),
                  _buildTextRow(
                    context,
                    l.courseEditorCreditsLabel,
                    _creditCtrl,
                    l.courseEditorOptionalHint,
                  ),
                  _buildTextRow(
                    context,
                    l.courseEditorNotesLabel,
                    _noteCtrl,
                    l.courseEditorOptionalHint,
                  ),
                ]),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        l.courseEditorTimeSlotsLabel,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: colors.primaryText,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _addSlot,
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(l.courseEditorAddSlotAction),
                    ),
                  ],
                ),
                for (int i = 0; i < _slots.length; i++)
                  _buildSlotCard(context, i),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showColorPicker(List<Course> existing) {
    final List<Color> palette = [];
    for (int h = 0; h < 360; h += 30) {
      palette.add(
          HSVColor.fromAHSV(1, h.toDouble(), 0.75, 0.95).toColor());
    }
    for (int h = 15; h < 360; h += 30) {
      palette.add(
          HSVColor.fromAHSV(1, h.toDouble(), 0.55, 0.90).toColor());
    }
    for (int h = 0; h < 360; h += 30) {
      palette.add(
          HSVColor.fromAHSV(1, h.toDouble(), 0.35, 0.95).toColor());
    }
    for (int i = 0; i < 12; i++) {
      final v = 0.3 + i * 0.06;
      palette.add(HSVColor.fromAHSV(1, 0, 0, v).toColor());
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: ac(context).card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        Color? tmpColor = _customColor;
        return StatefulBuilder(builder: (ctx, setS) {
          return Padding(
            padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: ac(context).divider,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(context.l10n.courseEditorChooseColorTitle,
                        style: TextStyle(
                            color: ac(context).primaryText,
                            fontSize: 16,
                            fontWeight: FontWeight.w600)),
                    Row(children: [
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: tmpColor ?? _pickAutoColor(existing),
                          shape: BoxShape.circle,
                          border: Border.all(
                              color: Colors.white30, width: 1.5),
                        ),
                      ),
                      const SizedBox(width: 10),
                      TextButton(
                        onPressed: () {
                          setState(() => _customColor = tmpColor);
                          Navigator.pop(ctx);
                        },
                        style: TextButton.styleFrom(
                          backgroundColor: const Color(0xFFE5E5EA),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 8),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        child: Text(context.l10n.confirmAction,
                            style: TextStyle(
                                color: ac(context).primaryText,
                                fontSize: 14)),
                      ),
                    ]),
                  ],
                ),
                const SizedBox(height: 14),

                // 自动选色选项
                GestureDetector(
                  onTap: () {
                    setS(() => tmpColor = null);
                    setState(() => _customColor = null);
                    Navigator.pop(ctx);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: _customColor == null
                        ? const Color(0xFF4ECDC4).withValues(alpha: 0.15)
                          : const Color(0xFFE5E5EA),
                      borderRadius: BorderRadius.circular(8),
                      border: _customColor == null
                          ? Border.all(
                              color: const Color(0xFF4ECDC4)
                            .withValues(alpha: 0.4))
                          : null,
                    ),
                    child: Row(children: [
                      Container(
                        width: 22,
                        height: 22,
                        decoration: const BoxDecoration(
                          gradient: SweepGradient(colors: [
                            Color(0xFFFF3B5C),
                            Color(0xFFFF9500),
                            Color(0xFFFFD60A),
                            Color(0xFF30D158),
                            Color(0xFF32ADE6),
                            Color(0xFFBF5AF2),
                            Color(0xFFFF3B5C),
                          ]),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 10),
                        Text(context.l10n.courseEditorAutoPickNoConflict,
                          style: TextStyle(
                              color: ac(context).primaryText,
                              fontSize: 13)),
                      if (_customColor == null) ...[
                        const Spacer(),
                        const Icon(Icons.check,
                            color: Color(0xFF4ECDC4), size: 16),
                      ],
                    ]),
                  ),
                ),

                // 色盘网格
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 12,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 1,
                  ),
                  itemCount: palette.length,
                  itemBuilder: (_, i) {
                    final c = palette[i];
                    final isSelected = tmpColor?.toARGB32() == c.toARGB32();
                    return GestureDetector(
                      onTap: () => setS(() => tmpColor = c),
                      child: Container(
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: isSelected
                              ? Border.all(
                                  color: ac(context).primaryText,
                                  width: 2.5)
                              : null,
                          boxShadow: isSelected
                              ? [
                                  BoxShadow(
                                  color: c.withValues(alpha: 0.6),
                                      blurRadius: 6)
                                ]
                              : null,
                        ),
                        child: isSelected
                            ? Icon(Icons.check,
                                color: ac(context).primaryText, size: 14)
                            : null,
                      ),
                    );
                  },
                ),
              ],
            ),
          );
        });
      },
    );
  }
}


// ═══════════════════════════════════════════════════════════════
// 子页面共用样式常量
// ═══════════════════════════════════════════════════════════════
const Color _kAccent  = Color(0xFFFF3B5C);
// 通用卡片行
class _SettingRow extends StatelessWidget {
  final String label;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showDivider;
  const _SettingRow(
      {required this.label,
      this.trailing,
      this.onTap,
      this.showDivider = true});

  @override
  Widget build(BuildContext context) {
    final colors = ac(context);
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        spacing: 8,
        overflowSpacing: 4,
        children: [
          Text(label,
              style: TextStyle(color: colors.primaryText, fontSize: 15)),
          onTap != null
              ? IgnorePointer(
                  child: trailing ??
                      Icon(Icons.chevron_right,
                          color: colors.hint, size: 18))
              : (trailing ??
                  Icon(Icons.chevron_right, color: colors.hint, size: 18)),
        ],
      ),
    );
    return Column(
      children: [
        GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: row,
        ),
        if (showDivider)
          Container(
              height: 0.5,
              color: colors.divider,
              margin: const EdgeInsets.only(left: 16)),
      ],
    );
  }
}

Widget _settingCard(BuildContext context, List<Widget> rows) => Container(
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
          color: ac(context).card,
          borderRadius: BorderRadius.circular(12)),
      child: Column(children: rows),
    );

// ─────────────────────────────────────────────
// 上课时间 列表页（入口）
// ─────────────────────────────────────────────

class ClassTimeListPage extends StatefulWidget {
  const ClassTimeListPage({super.key});
  @override
  State<ClassTimeListPage> createState() => _ClassTimeListPageState();
}

class _ClassTimeListPageState extends State<ClassTimeListPage> {
  @override
  Widget build(BuildContext context) {
    final s = AppStateScope.of(context);
    final tables = s.allTimeTables;
    final activeIdx = s.activeTimeTableIndex;
     final l = context.l10n;

    return Scaffold(
      backgroundColor: ac(context).bg,
      appBar: AppBar(
        backgroundColor: ac(context).card,
        elevation: 0,
        leading: buildBackLeading(
          context,
          label: l.backAction,
          color: _kAccent,
        ),
        leadingWidth: 110,
          title: Text(l.schedulePageToolClassTime,
            style: TextStyle(color: ac(context).primaryText, fontSize: 17, fontWeight: FontWeight.w600)),
        centerTitle: true,
        actions: [
          TextButton(
            onPressed: () => _newTimeTable(context, s),
              child: Text(l.classTimeNewAction,
                  style: const TextStyle(color: _kAccent, fontSize: 15)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _settingCard(context, [
            _SettingRow(
               label: l.classTimeCurrentTableLabel,
              showDivider: false,
              onTap: () => _pickActive(context, s),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: Text(tables[activeIdx].name,
                    style: TextStyle(color: ac(context).hint, fontSize: 15))),
                const SizedBox(width: 4),
                Icon(Icons.unfold_more, color: ac(context).hint, size: 16),
              ]),
            ),
          ]),
             Padding(
            padding: EdgeInsets.only(left: 6, bottom: 16, top: 4),
             child: Text(l.classTimeSelectHint,
               style: TextStyle(color: ac(context).hint, fontSize: 12)),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 6, bottom: 6),
            child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, children: [
               Text(l.classTimeTableListHeader,
                   style: TextStyle(color: ac(context).hint, fontSize: 12)),
              if (tables.length > 1)
                 Text(l.classTimeSwipeHint,
                     style: TextStyle(color: ac(context).hint, fontSize: 12)),
            ]),
          ),
          _settingCard(
              context,
              List.generate(tables.length, (i) {
                return Dismissible(
                  key: ValueKey('tt_${i}_${tables[i].name}'),
                  direction: tables.length > 1
                      ? DismissDirection.endToStart
                      : DismissDirection.none,
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 20),
                    decoration: const BoxDecoration(
                      color: Color(0xFFFF3B5C),
                      borderRadius:
                          BorderRadius.all(Radius.circular(20)),
                    ),
                    child: Icon(Icons.delete_outline,
                        color: ac(context).primaryText),
                  ),
                  confirmDismiss: (_) async {
                    if (tables.length <= 1) return false;
                    return await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            backgroundColor: ac(ctx).card,
                            shape: RoundedRectangleBorder(
                                borderRadius:
                                    BorderRadius.circular(20)),
                           title: Text(l.classTimeDeleteTitle,
                                style: TextStyle(color: ac(ctx).primaryText, fontSize: 16)),
                            content: Text(
                             l.classTimeDeleteMessage(tables[i].name),
                                style: TextStyle(
                                    color: ac(ctx).hint, fontSize: 14)),
                            actions: [
                              TextButton(
                                  onPressed: () =>
                                      Navigator.pop(ctx, false),
                             child: Text(l.cancelAction,
                               style: TextStyle(color: ac(ctx).hint))),
                              TextButton(
                                  onPressed: () =>
                                      Navigator.pop(ctx, true),
                             child: Text(l.deleteAction,
                               style: const TextStyle(
                                 color: Color(0xFFFF3B5C)))),
                            ],
                          ),
                        ) ??
                        false;
                  },
                  onDismissed: (_) => s.deleteTimeTable(i),
                  child: _SettingRow(
                    label: tables[i].name,
                    showDivider: i < tables.length - 1,
                    trailing: Icon(Icons.chevron_right,
                        color: ac(context).hint, size: 18),
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              ClassTimePage(timeTableIndex: i),
                        )),
                  ),
                );
              })),
        ],
      ),
    );
  }

  void _pickActive(BuildContext context, AppState s) {
    final l = context.l10n;
    showModalBottomSheet(
      context: context,
      backgroundColor: ac(context).card,
      shape: const RoundedRectangleBorder(
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                    color: ac(context).divider,
                    borderRadius: BorderRadius.circular(2))),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
               child: Text(l.classTimeSelectTitle,
                  style: TextStyle(
                      color: ac(ctx).primaryText,
                      fontSize: 16,
                      fontWeight: FontWeight.w600)),
            ),
            ...List.generate(s.allTimeTables.length, (i) {
              final active = i == s.activeTimeTableIndex;
              return ListTile(
                title: Text(s.allTimeTables[i].name,
                    style: TextStyle(
                        color: active ? _kAccent : ac(context).primaryText,
                        fontSize: 16)),
                trailing: active
                    ? const Icon(Icons.check, color: _kAccent)
                    : null,
                onTap: () {
                  s.switchTimeTable(i);
                  Navigator.pop(ctx);
                },
              );
            }),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _newTimeTable(BuildContext context, AppState s) {
     final l = context.l10n;
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ac(ctx).card,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14)),
         title: Text(l.classTimeNewTitle,
            style: TextStyle(color: ac(ctx).primaryText, fontSize: 16)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: TextStyle(color: ac(ctx).primaryText),
           decoration: InputDecoration(
             hintText: l.classTimeNewHint,
             hintStyle: TextStyle(color: ac(ctx).hint),
            enabledBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: Color(0xFF4ECDC4))),
            focusedBorder: UnderlineInputBorder(
                borderSide: BorderSide(
                    color: Color(0xFF4ECDC4), width: 2)),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
               child: Text(l.cancelAction,
                   style: TextStyle(color: ac(ctx).hint))),
          TextButton(
            onPressed: () {
              final name = ctrl.text.trim().isEmpty
                   ? l.classTimeDefaultName
                  : ctrl.text.trim();
              s.addTimeTable(name);
              Navigator.pop(ctx);
            },
             child: Text(l.classTimeNewAction,
                 style: const TextStyle(color: _kAccent)),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// 1. 上课时间（仿 WakeUp 风格，固定20节，检查冲突）
// ═══════════════════════════════════════════════════════════════
class ClassTimePage extends StatefulWidget {
  final int timeTableIndex;
  const ClassTimePage({super.key, required this.timeTableIndex});
  @override
  State<ClassTimePage> createState() => _ClassTimePageState();
}

class _ClassTimePageState extends State<ClassTimePage> {
  late List<List<String>> _times;
  bool _sameLength = true;
  int  _duration   = 45;
  late TextEditingController _nameCtrl;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final tt =
        AppStateScope.of(context).allTimeTables[widget.timeTableIndex];
    _nameCtrl = TextEditingController(text: tt.name);
    _times = List.generate(20, (i) {
      if (i < tt.times.length) return List<String>.from(tt.times[i]);
      return List<String>.from(kDefaultTimes[i]);
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  void _push() {
    final s = AppStateScope.of(context);
    s.updateTimeTable(widget.timeTableIndex,
        _times.map((t) => List<String>.from(t)).toList());
  }

  void _pushName(String name) {
    AppStateScope.of(context)
        .renameTimeTable(widget.timeTableIndex, name);
  }

  int _toMin(String t) {
    final p = t.split(':');
    return int.parse(p[0]) * 60 + int.parse(p[1]);
  }

  String _fromMin(int m) {
    final h = m ~/ 60;
    final min = m % 60;
    return '${h.toString().padLeft(2, '0')}:${min.toString().padLeft(2, '0')}';
  }

  void _checkOrder() {
     final l = context.l10n;
    final List<String> errors = [];
    for (int i = 0; i < _times.length; i++) {
      final s = _toMin(_times[i][0]);
      final e = _toMin(_times[i][1]);
      if (e <= s) {
        errors.add(
             l.classTimeOrderEndBeforeStart(i + 1, _times[i][0], _times[i][1]));
      }
      if (i < _times.length - 1) {
        final nextS = _toMin(_times[i + 1][0]);
        if (e > nextS) {
          errors.add(
               l.classTimeOrderOverlap(i + 1, i + 2, _times[i][1], _times[i + 1][0]));
        }
      }
    }
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: ac(context).card,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14)),
        title: Row(children: [
          Icon(
            errors.isEmpty
                ? Icons.check_circle_outline
                : Icons.warning_amber_rounded,
            color: errors.isEmpty
                ? const Color(0xFF4ECDC4)
                : const Color(0xFFFFD60A),
            size: 22,
          ),
          const SizedBox(width: 8),
          Text(
             errors.isEmpty ? l.classTimeOrderOkTitle : l.classTimeOrderConflicts(errors.length),
            style: TextStyle(
                color: ac(context).primaryText,
                fontSize: 16,
                fontWeight: FontWeight.w600),
          ),
        ]),
        content: errors.isEmpty
               ? Text(l.classTimeOrderOkMessage,
                style: TextStyle(
                    color: ac(context).hint, fontSize: 14))
            : SizedBox(
                width: double.maxFinite,
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: errors.length,
                  separatorBuilder: (_, _) => const Divider(
                      color: Color(0xFFE5E5EA), height: 16),
                  itemBuilder: (_, i) => Text(
                    errors[i],
                    style: const TextStyle(
                        color: Color(0xFFF07B8A),
                        fontSize: 13,
                        height: 1.5),
                  ),
                ),
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
             child: Text(l.okAction,
                 style: const TextStyle(
                     color: Color(0xFFFF3B5C), fontSize: 15)),
          ),
        ],
      ),
    );
  }

  void _editTime(int index) async {
     final l = context.l10n;
    final sp = _times[index][0].split(':');
    final ep = _times[index][1].split(':');

    final pickedStart = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
          hour: int.parse(sp[0]), minute: int.parse(sp[1])),
       helpText: l.classTimePickerStartHelpText(index + 1),
      builder: (ctx, child) {
        final base = Theme.of(context);
        return Theme(
          data: base.copyWith(
            colorScheme: base.colorScheme.copyWith(
              primary: const Color(0xFF4ECDC4),
            ),
          ),
          child: child!,
        );
      },
    );
    if (!mounted || pickedStart == null) return;

    String newEnd;
    if (_sameLength) {
      final startMin =
          pickedStart.hour * 60 + pickedStart.minute;
      newEnd = _fromMin(startMin + _duration);
    } else {
      final pickedEnd = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(
            hour: int.parse(ep[0]), minute: int.parse(ep[1])),
          helpText: l.classTimePickerEndHelpText(index + 1),
        builder: (ctx, child) {
          final base = Theme.of(context);
          return Theme(
            data: base.copyWith(
              colorScheme: base.colorScheme.copyWith(
                primary: const Color(0xFF4ECDC4),
              ),
            ),
            child: child!,
          );
        },
      );
      if (!mounted || pickedEnd == null) return;
      newEnd =
          '${pickedEnd.hour.toString().padLeft(2, '0')}:${pickedEnd.minute.toString().padLeft(2, '0')}';
    }

    setState(() {
      _times[index][0] =
          '${pickedStart.hour.toString().padLeft(2, '0')}:${pickedStart.minute.toString().padLeft(2, '0')}';
      _times[index][1] = newEnd;
    });
    _push();
  }

  @override
  Widget build(BuildContext context) {
     final l = context.l10n;
    return Scaffold(
      backgroundColor: ac(context).bg,
      appBar: AppBar(
        backgroundColor: ac(context).card,
        elevation: 0,
        leading: buildBackLeading(
          context,
          label: l.schedulePageToolClassTime,
          color: _kAccent,
        ),
        leadingWidth: 110,
        title: Text(
           l.classTimeEditPageTitle,
          style: TextStyle(
              color: ac(context).primaryText,
              fontSize: 17,
              fontWeight: FontWeight.w600),
        ),
        centerTitle: true,
        actions: [
          TextButton(
            onPressed: _checkOrder,
             child: Text(l.classTimeCheckOrder,
                 style: const TextStyle(
                     color: _kAccent,
                     fontSize: 14,
                     fontWeight: FontWeight.w500)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _settingCard(context, [
            _SettingRow(
               label: l.classTimeNameLabel,
              showDivider: false,
              onTap: () => _editName(),
              trailing: Text(
                _nameCtrl.text,
                style: TextStyle(color: ac(context).hint, fontSize: 15),
              ),
            ),
          ]),
             Padding(
            padding: EdgeInsets.only(left: 6, bottom: 12),
             child: Text(l.classTimeEditNameHint,
               style: TextStyle(color: ac(context).hint, fontSize: 12)),
          ),
          _settingCard(context, [
            _SettingRow(
               label: l.classTimeSameDuration,
              showDivider: _sameLength,
              trailing: Switch(
                value: _sameLength,
                onChanged: (v) => setState(() => _sameLength = v),
                activeThumbColor: const Color(0xFFFF3B5C),
              ),
            ),
            if (_sameLength) ...[
              _SettingRow(
                 label: l.classTimeDurationLabel,
                showDivider: false,
                onTap: _pickDuration,
                trailing: Text(
                  '$_duration',
                  style: TextStyle(color: ac(context).hint, fontSize: 15),
                ),
              ),
              GestureDetector(
                onTap: _pickDuration,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Text(
                     l.classTimeDurationWarning,
                    style: TextStyle(color: ac(context).hint, fontSize: 12, height: 1.5),
                  ),
                ),
              ),
            ],
          ]),
          if (!_sameLength)
            Padding(
              padding: const EdgeInsets.only(left: 6, bottom: 8),
              child: Text(
                 l.classTimeSectionListHint,
                style: TextStyle(color: ac(context).hint, fontSize: 12, height: 1.5),
              ),
            ),
          const SizedBox(height: 8),
          _settingCard(
              context,
              List.generate(20, (i) {
                return _SettingRow(
                   label: l.classTimeSectionLabel(i + 1),
                  showDivider: i < 19,
                  onTap: () => _editTime(i),
                  trailing: Text(
                    '${_times[i][0]} - ${_times[i][1]}',
                    style:
                        TextStyle(color: ac(context).hint, fontSize: 15),
                  ),
                );
              })),
          _settingCard(context, [
            _SettingRow(
               label: l.classTimeReset,
              showDivider: false,
              trailing: const SizedBox(),
              onTap: () {
                setState(() {
                  _times = kDefaultTimes
                      .map((t) => List<String>.from(t))
                      .toList();
                });
                _push();
              },
            ),
          ]),
        ],
      ),
    );
  }

  void _editName() {
       final l = context.l10n;
    final ctrl = TextEditingController(text: _nameCtrl.text);
    showDialog(
      context: context,
      builder: (bCtx) => AlertDialog(
        backgroundColor: ac(bCtx).card,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14)),
         title: Text(l.classTimeEditNameTitle,
            style: TextStyle(color: ac(bCtx).primaryText, fontSize: 16)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: TextStyle(color: ac(bCtx).primaryText),
          decoration: InputDecoration(
             hintText: l.classTimeNewHint,
            hintStyle: TextStyle(color: ac(bCtx).hint),
            enabledBorder: const UnderlineInputBorder(
                borderSide: BorderSide(color: Color(0xFF4ECDC4))),
            focusedBorder: const UnderlineInputBorder(
                borderSide: BorderSide(
                    color: Color(0xFF4ECDC4), width: 2)),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(bCtx),
               child: Text(l.cancelAction,
                 style: TextStyle(color: ac(bCtx).hint))),
          TextButton(
              onPressed: () {
                final newName = ctrl.text.trim().isEmpty
                   ? l.classTimeDefaultName
                    : ctrl.text.trim();
                setState(() => _nameCtrl.text = newName);
                _pushName(newName);
                Navigator.pop(bCtx);
              },
               child: Text(l.confirmAction,
                 style: const TextStyle(color: _kAccent))),
        ],
      ),
    );
  }

  void _pickDuration() {
    final l = context.l10n;
    showModalBottomSheet(
      context: context,
      backgroundColor: ac(context).card,
      shape: const RoundedRectangleBorder(
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(16))),
      builder: (_) {
        int tmp = _duration;
        final options = [30, 35, 40, 45, 50, 55, 60, 75, 90, 100, 120];
        return StatefulBuilder(
          builder: (ctx, setS) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 20, vertical: 12),
                  child: Row(
                      mainAxisAlignment:
                          MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx),
                               child: Text(l.cancelAction,
                                 style: const TextStyle(color: _kAccent))),
                             Text(l.classTimeDurationPickerTitle,
                            style: TextStyle(
                                color: ac(ctx).primaryText,
                                fontWeight: FontWeight.w600,
                                fontSize: 16)),
                        TextButton(
                          onPressed: () {
                            setState(() {
                              _duration = tmp;
                              for (int i = 0;
                                  i < _times.length;
                                  i++) {
                                final sMin =
                                    _toMin(_times[i][0]);
                                _times[i][1] =
                                    _fromMin(sMin + tmp);
                              }
                            });
                            _push();
                            Navigator.pop(ctx);
                          },
                           child: Text(l.confirmAction,
                             style: const TextStyle(color: _kAccent)),
                        ),
                      ]),
                ),
                SizedBox(
                  height: 200,
                  child: ListWheelScrollView.useDelegate(
                    itemExtent: 44,
                    perspective: 0.003,
                    diameterRatio: 1.8,
                    physics: const FixedExtentScrollPhysics(),
                    controller: FixedExtentScrollController(
                        initialItem: options
                            .indexOf(_duration)
                            .clamp(0, options.length - 1)),
                    onSelectedItemChanged: (i) =>
                        setS(() => tmp = options[i]),
                    childDelegate: ListWheelChildBuilderDelegate(
                      childCount: options.length,
                      builder: (_, i) => Center(
                          child: Text(
                         l.classTimeMinutes(options[i]),
                        style: TextStyle(
                          color: options[i] == tmp
                              ? ac(ctx).primaryText
                              : ac(ctx).hint,
                          fontSize: options[i] == tmp ? 18 : 15,
                          fontWeight: options[i] == tmp
                              ? FontWeight.w700
                              : FontWeight.w400,
                        ),
                      )),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
              ]),
        );
      },
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// 2. 课表设置 — 三栏入口（课表数据 / 课表外观 / 调课工具）
// ═══════════════════════════════════════════════════════════════