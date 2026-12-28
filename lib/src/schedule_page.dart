import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'dart:async';
import 'dart:math' as math;
import 'l10n.dart';
import 'models.dart';
import 'common_widgets.dart';
import 'course_editor.dart';
import 'schedule_settings.dart';
import 'schedule_appearance.dart';
import 'app_pages.dart';
import 'course_reminder.dart';
import 'local_notification_service.dart';

class SchedulePage extends StatefulWidget {
  const SchedulePage({super.key});

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage>
    with WidgetsBindingObserver {
  int _currentWeek = 1;
  late final PageController _pageController;
  DateTime _today = DateTime.now();
  int _lastActiveIndex = -1; // 追踪课表切换

  // 课前提醒相关
  late Timer _reminderTimer;
  final Map<String, DateTime> _remindedOccurrences = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // 启动定时器，每分钟检查一次是否需要提醒（仅在功能开启时）
    _reminderTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        _refreshClock();
        _checkAndShowReminder();
      }
    });
    // 初始化时也立即检查一次
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _checkAndShowReminder();
        unawaited(_recoverPhoto());
      }
    });
  }

  Future<void> _recoverPhoto() async {
    try {
      final photo = await AppStateScope.of(context).images.recover();
      if (!mounted || photo == null) return;
      // After Android recreated the activity, ask for an explicit save.
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ScheduleAppearancePage(recovered: photo),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.appearancePickError)),
        );
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppStateScope.of(context);
    final idx = state.activeScheduleIndex;
    final switched = _lastActiveIndex != -1 && idx != _lastActiveIndex;
    final firstBuild = _lastActiveIndex == -1;
    final cfg = state.config;
    final targetWeek = switched || firstBuild
        ? (cfg.containsDate(_today)
              ? ScheduleDates.weekOf(_today, cfg.firstWeekDay)
              : 1)
        : _currentWeek.clamp(1, cfg.totalWeeks);
    if (firstBuild) {
      _currentWeek = targetWeek;
      _pageController = PageController(initialPage: targetWeek - 1);
    }
    if (switched) _remindedOccurrences.clear();
    if (targetWeek != _currentWeek) {
      _currentWeek = targetWeek;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pageController.hasClients) {
          _pageController.jumpToPage(_currentWeek - 1);
        }
      });
    }
    _lastActiveIndex = idx;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pageController.dispose();
    _reminderTimer.cancel(); // 停止提醒定时器
    super.dispose();
  }

  void _refreshClock({bool forceSync = false}) {
    final now = DateTime.now();
    final changedDay = ScheduleDates.day(now) != ScheduleDates.day(_today);
    setState(() => _today = now);
    if (changedDay) {
      _remindedOccurrences.removeWhere(
        (_, start) => start.isBefore(ScheduleDates.day(now)),
      );
    }
    if (changedDay || forceSync) {
      unawaited(
        LocalNotificationService.instance.syncCourseReminderSchedules(
          AppStateScope.of(context),
        ),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _refreshClock(forceSync: true);
      _checkAndShowReminder();
    }
  }

  int _currentSectionIdx(List<List<String>> customTimes) {
    final now = TimeOfDay.now();
    final total = now.hour * 60 + now.minute;
    for (int i = 0; i < customTimes.length; i++) {
      final s = customTimes[i][0].split(':');
      final e = customTimes[i][1].split(':');
      final sMin = int.parse(s[0]) * 60 + int.parse(s[1]);
      final eMin = int.parse(e[0]) * 60 + int.parse(e[1]);
      if (total >= sMin && total <= eMin) return i;
    }
    return -1;
  }

  /// 检查和显示课前提醒
  void _checkAndShowReminder() {
    final appState = AppStateScope.of(context);
    final reminderMinutes = appState.courseReminderMinutes;

    // 检查功能是否开启
    if (reminderMinutes <= 0) return;

    final now = DateTime.now();
    final occurrences = [
      ...CourseReminderManager.occurrencesOn(appState, now),
      ...CourseReminderManager.occurrencesOn(
        appState,
        ScheduleDates.addDays(now, 1),
      ),
    ];
    for (final occurrence in occurrences) {
      final remaining = occurrence.start.difference(now);
      if (remaining <= Duration.zero ||
          remaining > Duration(minutes: reminderMinutes) ||
          _remindedOccurrences.containsKey(occurrence.key)) {
        continue;
      }
      if (!mounted) return;
      _remindedOccurrences[occurrence.key] = occurrence.start;
      CourseReminderManager.showUpcomingClassReminder(
        context,
        occurrence.course,
        (remaining.inSeconds / 60).ceil(),
        occurrence.startTime,
      );
      break;
    }
  }

  void _deleteCourse(int id) => AppStateScope.of(context).deleteCourse(id);

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final cfg = appState.config;
    final visibleDays = appState.showWeekend ? 7 : 5;
    final times = appState.customTimes.take(cfg.sectionsPerDay).toList();
    final todayWeek = ScheduleDates.weekOf(_today, cfg.firstWeekDay);

    final appearance = cfg.appearance;
    final headerColor = ac(context).card.withValues(alpha: 0.86);
    return Theme(
      data: scheduleTheme(context, appearance.seed),
      child: Scaffold(
        backgroundColor: ac(context).card,
        body: ScheduleBackdrop(
          imageId: appearance.imageId,
          opacity: appearance.opacity,
          child: SafeArea(
            child: Column(
              children: [
                Material(
                  color: headerColor,
                  child: _Header(
                    today: _today,
                    week: _currentWeek,
                    todayWeek: todayWeek,
                    onMore: () => _showMoreMenu(context),
                    onToday: () => _goToWeek(todayWeek),
                    onAdd: () => _showAddPage(context),
                    onImport: _importSchedule,
                  ),
                ),
                Expanded(
                  child: PageView.builder(
                    controller: _pageController,
                    itemCount: cfg.totalWeeks,
                    onPageChanged: (page) =>
                        setState(() => _currentWeek = page + 1),
                    itemBuilder: (context, page) {
                      final week = page + 1;
                      final todayCol = week == todayWeek ? _today.weekday : -1;
                      final byDay = List.generate(
                        visibleDays,
                        (_) => <Course>[],
                      );
                      for (final course in appState.courses) {
                        if (!appState.showNonWeek && course.isNonWeek) continue;
                        for (final slot in course.allSlots) {
                          if (slot.isValid &&
                              slot.day <= visibleDays &&
                              slot.startSection <= times.length &&
                              slot.weeks.contains(week)) {
                            byDay[slot.day - 1].add(course.forSlot(slot));
                          }
                        }
                      }
                      // Keep the seven-column grid usable at large accessibility sizes.
                      return MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.3,
                        child: Column(
                          children: [
                            ColoredBox(
                              color: headerColor,
                              child: _DayHeader(
                                weekMonday: ScheduleDates.addDays(
                                  cfg.firstDate,
                                  page * 7,
                                ),
                                todayCol: todayCol,
                                visibleDays: visibleDays,
                              ),
                            ),
                            Expanded(
                              child: appState.courses.isEmpty
                                  ? MediaQuery(
                                      data: MediaQuery.of(context),
                                      child: _EmptySchedule(
                                        onAdd: () => _showAddPage(context),
                                        onImport: _importSchedule,
                                      ),
                                    )
                                  : _ScheduleGrid(
                                      byDay: byDay,
                                      currentSectionIdx:
                                          todayCol > 0 &&
                                              todayCol <= visibleDays
                                          ? _currentSectionIdx(times)
                                          : -1,
                                      todayCol: todayCol,
                                      onCourseTap: (course) =>
                                          _showDetailSheet(context, course),
                                      customTimes: times,
                                      showSection: appState.showSection,
                                    ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _importSchedule() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SchoolImportPage()),
    );
  }

  void _goToWeek(int week) {
    if (week == _currentWeek) return;
    // Skip unrelated weeks when jumping across the semester.
    if (MediaQuery.disableAnimationsOf(context) ||
        (week - _currentWeek).abs() > 1) {
      _pageController.jumpToPage(week - 1);
    } else {
      _pageController.animateToPage(
        week - 1,
        duration: const Duration(milliseconds: 200),
        curve: const Cubic(0.77, 0, 0.175, 1),
      );
    }
  }

  void _showSheet(Widget child) {
    final theme = scheduleTheme(
      context,
      AppStateScope.of(context).config.appearance.seed,
    );
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: ac(context).card,
      sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : const AnimationStyle(
              duration: Duration(milliseconds: 250),
              reverseDuration: Duration(milliseconds: 200),
            ),
      builder: (_) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Theme(data: theme, child: child),
        ),
      ),
    );
  }

  // ── 详情底部弹窗 ──
  void _showDetailSheet(BuildContext context, Course course) {
    _showSheet(
      _CourseDetailSheet(
        course: course,
        onDelete: () async {
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (_) => AlertDialog(
              scrollable: true,
              backgroundColor: ac(context).card,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              title: Text(context.l10n.schedulePageDeleteCourse),
              content: Text(
                context.l10n.scheduleSettingsDeleteNamedCourseMessage(
                  course.name,
                ),
                style: TextStyle(color: ac(context).hint),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(
                    context.l10n.cancelAction,
                    style: TextStyle(color: ac(context).hint),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(
                    context.l10n.deleteAction,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
            ),
          );
          if (!context.mounted || confirmed != true) return;
          _deleteCourse(course.id);
          showAppToast(context, context.l10n.scheduleSettingsDeleteSuccess);
          Navigator.pop(context);
        },
        onEdit: () {
          final appState = AppStateScope.of(context);
          final original = appState.courses.firstWhere(
            (c) => c.id == course.id,
          );
          Navigator.pop(context);
          Navigator.push(
            context,
            MaterialPageRoute(
              fullscreenDialog: true,
              builder: (_) => AddCoursePage(
                editCourse: original,
                onEdit: (updated) => appState.editCourse(updated),
              ),
            ),
          );
        },
      ),
    );
  }

  // ── 更多菜单（含周选择器）──
  void _showMoreMenu(BuildContext context) {
    _showSheet(
      _MoreMenuSheet(
        currentWeek: _currentWeek,
        onWeekChanged: (week) {
          Navigator.pop(context);
          _goToWeek(week);
        },
      ),
    );
  }

  // ── 添加课程全屏页 ──
  void _showAddPage(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => AddCoursePage(
          onAdd: (_) {}, // _save 内部已直接调用 appState.addCourse
        ),
      ),
    );
  }
}

const _timeWidth = 48.0;
const _digits = [FontFeature.tabularFigures()];

class _Header extends StatelessWidget {
  final DateTime today;
  final int week;
  final int todayWeek;
  final VoidCallback onMore;
  final VoidCallback onToday;
  final VoidCallback onAdd;
  final VoidCallback onImport;

  const _Header({
    required this.today,
    required this.week,
    required this.todayWeek,
    required this.onMore,
    required this.onToday,
    required this.onAdd,
    required this.onImport,
  });

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final colors = ac(context);
    final l = context.l10n;
    final isCurrent = week == todayWeek;
    final date = isCurrent
        ? today
        : ScheduleDates.addDays(app.config.firstDate, (week - 1) * 7);
    final dateText = DateFormat(app.dateFormatPattern, context.dateLocale).format(date);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: onMore,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      foregroundColor: colors.primaryText,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              l.schedulePageCurrentWeek(week),
                              style: const TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w700,
                                fontFeatures: _digits,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: scheme.primary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (!isCurrent && app.config.containsDate(today))
                IconButton.filledTonal(
                  onPressed: onToday,
                  tooltip: l.schedulePageToday,
                  icon: const Icon(Icons.today_outlined),
                ),
              IconButton.filled(
                tooltip: l.courseEditorAddTitle,
                onPressed: onAdd,
                icon: const Icon(Icons.add),
              ),
              IconButton(
                tooltip: l.schoolImportScheduleAction,
                onPressed: onImport,
                icon: const Icon(Icons.download_outlined),
              ),
              IconButton(
                tooltip: l.scheduleSettingsMoreTitle,
                onPressed: onMore,
                icon: const Icon(Icons.more_horiz),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 6, right: 10),
            child: Row(
              children: [
                Flexible(
                  child: Tooltip(
                    message: app.config.name,
                    child: Text(
                      app.config.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(Icons.circle, size: 3, color: colors.hint),
                ),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      dateText,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.hint,
                        fontFeatures: _digits,
                      ),
                    ),
                  ),
                ),
                if (!app.config.containsDate(today)) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      l.schedulePageNotCurrentWeek,
                      style: TextStyle(color: colors.hint, fontSize: 12),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  final DateTime weekMonday;
  final int todayCol;
  final int visibleDays;
  const _DayHeader({
    required this.weekMonday,
    required this.todayCol,
    required this.visibleDays,
  });

  @override
  Widget build(BuildContext context) {
    final locale = context.dateLocale;
    final scheme = Theme.of(context).colorScheme;
    final colors = ac(context);
    final weekday = DateFormat.E(locale);
    final month = DateFormat.MMM(locale);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.divider, width: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: Row(
          children: [
            SizedBox(
              width: _timeWidth,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    month.format(weekMonday),
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.hint,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
            for (int i = 0; i < visibleDays; i++)
              Expanded(
                child: Builder(
                  builder: (context) {
                    final current = todayCol == i + 1;
                    final date = ScheduleDates.addDays(weekMonday, i);
                    return Center(
                      child: Container(
                        width: 42,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        padding: const EdgeInsets.symmetric(
                          vertical: 6,
                          horizontal: 2,
                        ),
                        decoration: BoxDecoration(
                          color: current ? scheme.primary : null,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                weekday.format(date),
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.25,
                                  color: current
                                      ? scheme.onPrimary
                                      : colors.hint,
                                ),
                              ),
                            ),
                            const SizedBox(height: 3),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                date.day == 1 && i > 0
                                    ? DateFormat.Md(locale).format(date)
                                    : '${date.day}',
                                style: TextStyle(
                                  fontSize: 16,
                                  height: 1.2,
                                  fontWeight: FontWeight.w600,
                                  color: current
                                      ? scheme.onPrimary
                                      : colors.primaryText,
                                  fontFeatures: _digits,
                                ),
                              ),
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
    );
  }
}

class _EmptySchedule extends StatelessWidget {
  final VoidCallback onAdd;
  final VoidCallback onImport;
  const _EmptySchedule({required this.onAdd, required this.onImport});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Material(
          color: ac(context).card.withValues(alpha: 0.89),
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _CalendarIllustration(),
                const SizedBox(height: 20),
                Text(
                  l.scheduleSettingsNoCourses,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                    color: ac(context).primaryText,
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: onAdd,
                  icon: const Icon(Icons.add),
                  label: Text(l.courseEditorAddTitle),
                ),
                TextButton.icon(
                  onPressed: onImport,
                  icon: const Icon(Icons.download_outlined),
                  label: Text(l.schoolImportScheduleAction),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// Mirror the course palette and grid on the first-run screen.
class _CalendarIllustration extends StatelessWidget {
  const _CalendarIllustration();

  @override
  Widget build(BuildContext context) {
    final colors = ac(context);
    final primary = Theme.of(context).colorScheme.primary;
    final cells = <int, Color>{
      0: kCourseColors[0],
      2: kCourseColors[2],
      4: kCourseColors[6],
      6: kCourseColors[3],
      8: kCourseColors[1],
      10: kCourseColors[2],
      12: kCourseColors[4],
    };
    return Container(
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.divider),
        boxShadow: [
          BoxShadow(
            color: primary.withValues(alpha: 0.09),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (int i = 0; i < 5; i++)
                Container(
                  width: 12,
                  height: 4,
                  margin: const EdgeInsets.fromLTRB(5, 2, 5, 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(2),
                    color: i == 2 ? primary : colors.divider,
                  ),
                ),
            ],
          ),
          for (int row = 0; row < 3; row++)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int col = 0; col < 5; col++)
                  Container(
                    width: 18,
                    height: 16,
                    margin: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      color: cells[5 * row + col] ?? colors.bg,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ScheduleGrid extends StatelessWidget {
  final List<List<Course>> byDay;
  final int currentSectionIdx;
  final int todayCol;
  final ValueChanged<Course> onCourseTap;
  final List<List<String>> customTimes;
  final bool showSection;

  const _ScheduleGrid({
    required this.byDay,
    required this.currentSectionIdx,
    required this.todayCol,
    required this.onCourseTap,
    required this.customTimes,
    required this.showSection,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ac(context);
    final scheme = Theme.of(context).colorScheme;
    final rule = BorderSide(
      color: colors.divider.withValues(alpha: colors.divider.a * 0.6),
      width: 0.5,
    );
    final tint = scheme.primary.withValues(alpha: 0.055);
    final count = customTimes.length;
    return SingleChildScrollView(
      child: SizedBox(
        height: count * kSlotHeight,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: _timeWidth,
              child: ColoredBox(color: colors.card.withValues(alpha: 0.82)),
            ),
            Column(
              children: List.generate(count, (i) {
                final current = i == currentSectionIdx;
                return Container(
                  height: kSlotHeight,
                  decoration: BoxDecoration(
                    color: current ? tint : null,
                    border: Border(bottom: rule),
                  ),
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: _timeWidth,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        children: [
                          if (showSection) ...[
                            Text(
                              '${i + 1}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                fontFeatures: _digits,
                                color: current
                                    ? scheme.primary
                                    : colors.secondaryText,
                              ),
                            ),
                            const SizedBox(height: 2),
                          ],
                          for (final time in customTimes[i])
                            Text(
                              time,
                              style: TextStyle(
                                fontSize: 10,
                                height: 1.3,
                                fontFeatures: _digits,
                                color: current ? scheme.primary : colors.hint,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(width: _timeWidth),
                for (final (index, day) in byDay.indexed)
                  Expanded(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: index + 1 == todayCol ? tint : null,
                        border: Border(left: rule),
                      ),
                      child: Stack(
                        children: [
                          for (final course in day)
                            Positioned(
                              top: (course.startSection - 1) * kSlotHeight + 2,
                              left: 2,
                              right: 2,
                              height:
                                  math.min(
                                        count - course.startSection + 1,
                                        course.span,
                                      ) *
                                      kSlotHeight -
                                  4,
                              child: _CourseCard(
                                course: course,
                                onTap: () => onCourseTap(course),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Color _courseColor(BuildContext context, Course course) =>
    course.customColor ??
    (course.colorIdx % kCourseColors.length == 0
        ? AppStateScope.of(context).themeColor
        : course.effectiveColor);

class _CourseCard extends StatelessWidget {
  static final _fourHanCharacters = RegExp(
    r'^[\u3400-\u4DBF\u4E00-\u9FFF]{4}$',
  );
  final Course course;
  final VoidCallback onTap;

  const _CourseCard({required this.course, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = ac(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = _courseColor(context, course);
    final surface = Color.alphaBlend(
      color.withValues(
        alpha: course.isNonWeek
            ? 0.12
            : dark
            ? 0.27
            : 0.30,
      ),
      colors.card,
    );
    final ink = Color.lerp(color, colors.primaryText, dark ? 0.76 : 0.68)!;
    final tag = course.isNonWeek
        ? context.l10n.schedulePageCourseNotCurrentWeekTag
        : null;
    return Semantics(
      button: true,
      label: [
        ?tag,
        course.name,
        course.location,
      ].where((s) => s.isNotEmpty).join(', '),
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: surface,
        borderRadius: BorderRadius.circular(9),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: LayoutBuilder(
            builder: (context, box) {
              final compact = box.maxHeight < kSlotHeight;
              final wide = box.maxWidth >= 72;
              final fontSize = wide
                  ? 14.0
                  : box.maxWidth < 39
                  ? 11.0
                  : 12.0;
              final scale = MediaQuery.textScalerOf(context);
              // Balance four-character titles across two lines in narrow columns.
              final balance =
                  _fourHanCharacters.hasMatch(course.name) &&
                  box.maxWidth - 4 < 4 * scale.scale(fontSize);
              final showMark = !compact && !course.isNonWeek;
              final room = box.maxHeight - 8 - (showMark ? 10 : 0);
              final line = scale.scale(fontSize) * 1.3;
              final showRoom =
                  course.location.isNotEmpty && room >= line * 3 + 4;
              final locationLines = compact ? 1 : 2;
              final nameLines =
                  ((room -
                              (showRoom ? locationLines * line + 4 : 0) -
                              (tag != null ? line : 0)) /
                          line)
                      .floor()
                      .clamp(1, 6);
              return Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: wide ? 6 : 2,
                  vertical: 4,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (showMark) ...[
                      Container(
                        width: 16,
                        height: 3,
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(height: 7),
                    ],
                    if (tag != null)
                      Text(
                        tag,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: ink, fontSize: 9, height: 1.2),
                      ),
                    Flexible(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: balance
                              ? 2.5 * scale.scale(fontSize)
                              : double.infinity,
                        ),
                        child: Text(
                          course.name,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: fontSize,
                            height: 1.3,
                            color: ink,
                          ),
                          maxLines: nameLines,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (showRoom) ...[
                      const SizedBox(height: 4),
                      Text(
                        course.location,
                        style: TextStyle(
                          fontSize: wide ? 12 : 10,
                          height: 1.25,
                          color: ink,
                        ),
                        maxLines: locationLines,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _CourseDetailSheet extends StatelessWidget {
  final Course course;
  final VoidCallback onDelete;
  final VoidCallback onEdit;

  const _CourseDetailSheet({
    required this.course,
    required this.onDelete,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final colors = ac(context);
    final scheme = Theme.of(context).colorScheme;
    final times = AppStateScope.of(context).customTimes;
    final end = course.startSection + course.span - 1;
    final period = l.schedulePageCourseTime(
      context.courseTimeWeekday(course.day),
      course.startSection,
      end,
    );
    final details = [
      (
        Icons.schedule_outlined,
        period,
        end <= times.length
            ? '${times[course.startSection - 1][0]} – ${times[end - 1][1]}'
            : '',
      ),
      if (course.location.isNotEmpty)
        (
          Icons.location_on_outlined,
          l.courseEditorLocationLabel,
          course.location,
        ),
      if (course.teacher.isNotEmpty)
        (
          Icons.person_outline_rounded,
          l.courseEditorTeacherLabel,
          course.teacher,
        ),
      if (course.credit.isNotEmpty)
        (Icons.school_outlined, l.courseEditorCreditsLabel, course.credit),
      if (course.note.isNotEmpty)
        (Icons.notes_rounded, l.courseEditorNotesLabel, course.note),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              width: 6,
              height: 26,
              decoration: BoxDecoration(
                color: _courseColor(context, course),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                course.name,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: colors.primaryText,
                ),
              ),
            ),
            IconButton(
              onPressed: () => Navigator.pop(context),
              tooltip: l.schedulePageClose,
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final (icon, label, value) in details)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: scheme.primary, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      Text(
                        label,
                        style: TextStyle(color: colors.hint, fontSize: 15),
                      ),
                      if (value.isNotEmpty)
                        Text(
                          value,
                          style: TextStyle(
                            color: colors.primaryText,
                            fontWeight: FontWeight.w500,
                            fontSize: 15,
                            fontFeatures: _digits,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: TextButton(
                style: TextButton.styleFrom(foregroundColor: scheme.error),
                onPressed: onDelete,
                child: Text(
                  l.schedulePageDeleteCourse,
                  textAlign: TextAlign.center,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: Text(l.editAction),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _WeekSlider extends StatefulWidget {
  const _WeekSlider({
    required this.currentWeek,
    required this.totalWeeks,
    required this.onWeekChanged,
  });

  final int currentWeek;
  final int totalWeeks;
  final ValueChanged<int> onWeekChanged;

  @override
  State<_WeekSlider> createState() => _WeekSliderState();
}

class _WeekSliderState extends State<_WeekSlider> {
  int? _previewWeek;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = widget.totalWeeks;
    final week = (_previewWeek ?? widget.currentWeek).clamp(1, total);
    return Row(
      children: [
        Container(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 28),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: ShapeDecoration(
            color: scheme.primaryContainer,
            shape: const StadiumBorder(),
          ),
          child: Text(
            '$week',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: scheme.onPrimaryContainer,
              fontSize: 14,
              fontWeight: FontWeight.w700,
              fontFeatures: _digits,
            ),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: scheme.primary,
              inactiveTrackColor: ac(context).divider,
              thumbColor: scheme.primary,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 12),
              trackHeight: 4,
            ),
            child: Slider(
              value: week.toDouble(),
              min: 1,
              max: total.toDouble(),
              divisions: total > 1 ? total - 1 : null,
              semanticFormatterCallback: (value) =>
                  context.l10n.schedulePageCurrentWeek(value.round()),
              onChanged: total > 1
                  ? (value) => setState(() => _previewWeek = value.round())
                  : null,
              onChangeEnd: (value) => widget.onWeekChanged(value.round()),
            ),
          ),
        ),
      ],
    );
  }
}

class _MoreMenuSheet extends StatelessWidget {
  final int currentWeek;
  final ValueChanged<int> onWeekChanged;
  const _MoreMenuSheet({
    required this.currentWeek,
    required this.onWeekChanged,
  });

  void _open(BuildContext context, Widget page, {bool dialog = false}) {
    final nav = Navigator.of(context);
    nav.pop();
    nav.push(MaterialPageRoute(fullscreenDialog: dialog, builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final l = context.l10n;
    final colors = ac(context);
    final title = TextStyle(
      fontWeight: FontWeight.w600,
      fontSize: 16,
      color: colors.primaryText,
    );
    final tools = [
      (
        Icons.schedule_outlined,
        l.schedulePageToolClassTime,
        const ClassTimeListPage(),
      ),
      (
        Icons.tune_rounded,
        l.schedulePageToolScheduleSettings,
        const ScheduleSettingsPage(),
      ),
      (
        Icons.inbox_outlined,
        l.schedulePageToolAddedCourses,
        const AddedCoursesPage(),
      ),
      (
        Icons.settings_outlined,
        l.globalSettingsTitle,
        const GlobalSettingsPage(),
      ),
      (Icons.storage_outlined, l.dataManagementTitle, const ExportPage()),
      (Icons.info_outline, l.aboutTitle, const AboutPage()),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.schedulePageWeekLabel, style: title),
        const SizedBox(height: 8),
        _WeekSlider(
          currentWeek: currentWeek,
          totalWeeks: app.config.totalWeeks,
          onWeekChanged: onWeekChanged,
        ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(l.schedulePageSwitchSchedule, style: title),
            Wrap(
              children: [
                TextButton(
                  onPressed: () =>
                      _open(context, const NewSchedulePage(), dialog: true),
                  child: Text(l.newScheduleButton),
                ),
                TextButton(
                  onPressed: () => _open(context, const ManageSchedulePage()),
                  child: Text(l.manageScheduleTitle),
                ),
              ],
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final (i, cfg) in app.allConfigs.indexed)
              ChoiceChip(
                selected: app.activeScheduleIndex == i,
                label: Text(
                  cfg.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                selectedColor: scheme.primaryContainer,
                onSelected: (_) {
                  app.switchSchedule(i);
                  Navigator.pop(context);
                },
              ),
          ],
        ),
        Divider(height: 32, color: colors.divider),
        LayoutBuilder(
          builder: (context, box) {
            final cols =
                MediaQuery.textScalerOf(context).scale(14) > 19 ||
                    box.maxWidth < 300
                ? 2
                : 3;
            return Wrap(
              runSpacing: 8,
              children: [
                for (final (icon, label, page) in tools)
                  SizedBox(
                    width: box.maxWidth / cols,
                    child: TextButton(
                      onPressed: () => _open(context, page),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: Column(
                        children: [
                          Icon(icon, size: 24, color: scheme.primary),
                          const SizedBox(height: 6),
                          Text(
                            label,
                            style: TextStyle(
                              color: colors.secondaryText,
                              fontSize: 13,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
