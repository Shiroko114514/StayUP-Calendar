import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stayup/l10n/app_localizations.dart';
import 'package:stayup/src/course_reminder.dart';
import 'package:stayup/src/models.dart';
import 'package:stayup/src/pages/global_settings_page.dart';
import 'package:stayup/src/schedule_settings.dart';

Course course({
  List<int> weeks = const [1, 3, 5],
  List<CourseSlot> extraSlots = const [],
}) => Course(
  id: 1,
  name: 'Biology',
  teacher: 'A',
  location: 'Room A',
  day: 1,
  startSection: 2,
  span: 2,
  colorIdx: 0,
  customColor: const Color(0xff123456),
  weeks: weeks,
  startWeek: 1,
  endWeek: 5,
  extraSlots: extraSlots,
);

CourseSlot extra() => CourseSlot(
  day: 4,
  startSection: 3,
  endSection: 4,
  startWeek: 1,
  endWeek: 5,
  weeks: [2, 4],
  teacher: 'B',
  location: 'Room B',
);

AppState state({List<Course> courses = const []}) => AppState(
  initialCourses: courses,
  allConfigs: [
    ScheduleConfig(
      name: 'Semester',
      firstWeekDay: DateTime(2026, 9, 1),
      sectionsPerDay: 12,
      totalWeeks: 20,
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('course reminder switch controls the lead time dropdown', (
    tester,
  ) async {
    final app = AppState(initialCourses: [], courseReminderMinutes: 0);
    await tester.pumpWidget(
      AppStateScope(
        notifier: app,
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: GlobalSettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final toggle = find.descendant(
      of: find.widgetWithText(MergeSemantics, '课程提醒'),
      matching: find.byType(Switch),
    );
    final dropdown = find.byType(DropdownButton<int>);
    expect(dropdown, findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('提前10分钟提醒'), findsOneWidget);
    expect(
      tester
          .widget<DropdownButton<int>>(dropdown)
          .items!
          .map((item) => item.value),
      [5, 10, 15, 30],
    );

    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('提前15分钟提醒').last);
    await tester.pumpAndSettle();
    expect(app.courseReminderMinutes, 15);
    expect((await AppState.loadFromPrefs()).courseReminderMinutes, 15);

    await tester.tap(find.text('课程提醒'));
    await tester.pumpAndSettle();
    expect(dropdown, findsNothing);
    expect((await AppState.loadFromPrefs()).courseReminderMinutes, 0);
  });

  test('move exactly one occurrence and preserve other slots and metadata', () {
    final original = course(extraSlots: [extra()]);
    final moved = original.moveOccurrences(3, 1, 4, 3);
    expect(moved.allSlots.first.weeks, [1, 5]);
    expect(moved.allSlots.first.day, 1);
    expect(moved.allSlots[1].weeks, [2, 4]);
    expect(moved.allSlots[1].teacher, 'B');
    expect(moved.allSlots.last.day, 3);
    expect(moved.allSlots.last.weeks, [4]);
    expect(moved.customColor, original.customColor);
    expect(moved.id, original.id);
    expect(original.allSlots.first.weeks, [1, 3, 5]);
  });

  test('move an extra slot and merge with an existing matching occurrence', () {
    final original = course(extraSlots: [extra()]);
    final moved = original.moveOccurrences(2, 4, 4, 4);
    expect(moved.allSlots.length, 2);
    expect(moved.allSlots.last.weeks, [4]);
    expect(moved.allSlots.first.weeks, [1, 3, 5]);
  });

  test('moving the only primary occurrence retains the course metadata', () {
    final moved = course(
      weeks: [1],
      extraSlots: [extra()],
    ).moveOccurrences(1, 1, 2, 5);
    expect(moved.allSlots.length, 2);
    expect(moved.allSlots.last.day, 5);
    expect(moved.allSlots.last.teacher, 'A');
    expect(moved.allSlots.last.location, 'Room A');
  });

  test(
    'slot edits and JSON round trip retain sparse weeks and distinct location',
    () {
      final original = course(extraSlots: [extra()]);
      final edited = original.withSlots([
        original.allSlots.first.copyWith(teacher: 'New teacher'),
        original.allSlots.last.copyWith(location: 'Room C'),
      ]);
      final restored = Course.fromJson(edited.toJson());
      expect(restored.weeks, [1, 3, 5]);
      expect(restored.allSlots.last.weeks, [2, 4]);
      expect(restored.allSlots.last.teacher, 'B');
      expect(restored.allSlots.last.location, 'Room C');
    },
  );

  test(
    'old additional slots without location or weeks use legacy defaults',
    () {
      final slot = CourseSlot.fromJson({
        'day': 2,
        'startSection': 1,
        'endSection': 2,
        'startWeek': 1,
        'endWeek': 3,
      });
      final restored = course(extraSlots: [slot]);
      expect(restored.allSlots.last.weeks, [1, 2, 3]);
      expect(restored.allSlots.last.location, 'Room A');
      expect(restored.allSlots.last.teacher, 'A');
    },
  );

  test(
    'Monday week arithmetic handles pre-semester and DST calendar dates',
    () {
      final first = DateTime(2026, 9, 1);
      expect(ScheduleDates.weekOf(DateTime(2026, 8, 30), first), 0);
      expect(ScheduleDates.weekOf(DateTime(2026, 8, 31), first), 1);
      expect(ScheduleDates.weekOf(DateTime(2026, 9, 7), first), 2);
      expect(ScheduleDates.weekOf(DateTime(2026, 11, 2), first), 10);
      expect(ScheduleDates.addDays(DateTime(2026, 10, 25), 1).day, 26);
      expect(ScheduleDates.addDays(DateTime(2026, 3, 29), 1).hour, 0);
    },
  );

  test('reminder occurrences include extra slots beyond fourteen days', () {
    final app = state(
      courses: [
        course(extraSlots: [extra()]),
      ],
    );
    final upcoming = CourseReminderManager.upcomingOccurrences(
      app,
      DateTime(2026, 8, 30),
    );
    expect(upcoming.length, 5);
    expect(upcoming.where((o) => o.course.location == 'Room B').length, 2);
    expect(upcoming.last.start, DateTime(2026, 9, 28, 8, 55));
    expect(upcoming.map((o) => o.key).toSet().length, 5);
    expect(
      CourseReminderManager.occurrencesOn(app, DateTime(2026, 8, 24)),
      isEmpty,
    );
    app.dispose();
  });

  test('invalid import is atomic and duplicate IDs are rejected', () {
    final app = state(courses: [course()]);
    Map<String, dynamic> payload(ScheduleConfig config, List<Course> courses) =>
        {
          'format': 'stayup.schedule',
          'version': 1,
          'schedule': {
            'config': config.toJson(),
            'courses': courses.map((c) => c.toJson()).toList(),
          },
        };
    expect(
      () => app.importScheduleFromJsonMap(
        payload(app.config.copyWith(totalWeeks: 0), [course()]),
      ),
      throwsFormatException,
    );
    expect(
      () => app.importScheduleFromJsonMap(
        payload(app.config, [course(), course()]),
      ),
      throwsFormatException,
    );
    expect(
      () => app.importScheduleFromJsonMap(
        payload(app.config, [
          course(weeks: [0, 21]),
        ]),
      ),
      throwsFormatException,
    );
    expect(app.allConfigs.length, 1);
    expect(app.courses.length, 1);
    app.dispose();
  });

  test('calendar date round-trips independently of local offset', () {
    final config = ScheduleConfig(
      name: 'Term',
      firstWeekDay: DateTime(2026, 9, 1),
    );
    final json = config.toJson()..['firstWeekDay'] = 0;
    final restored = ScheduleConfig.fromJson(json);
    expect(restored.firstWeekDay, DateTime(2026, 9, 1));
  });

  test('invalid extra slot cannot be imported', () {
    final app = state();
    final invalid = course(
      extraSlots: [
        CourseSlot(
          day: 8,
          startSection: 2,
          endSection: 1,
          startWeek: 1,
          endWeek: 2,
        ),
      ],
    );
    expect(
      () => app.importScheduleFromJsonMap({
        'schedule': {
          'config': app.config.toJson(),
          'courses': [invalid.toJson()],
        },
      }),
      throwsFormatException,
    );
    expect(app.allConfigs.length, 1);
    app.dispose();
  });

  test('adjust a full day across weeks and keep adjacent classes', () async {
    final adjacent = Course(
      id: 2,
      name: 'Physics',
      day: 7,
      startSection: 4,
      span: 1,
      colorIdx: 1,
      weeks: [20],
    );
    final app = state(
      courses: [
        course(
          extraSlots: [
            extra().copyWith(
              day: 1,
              startSection: 5,
              endSection: 6,
              weeks: [1, 4],
            ),
          ],
        ),
        adjacent,
      ],
    );
    final first = DateTime(2026, 8, 31);
    final last = DateTime(2027, 1, 17);
    final change = ScheduleAdjustment(app, 0, first, last);
    expect(change.moving.map((c) => c.location), ['Room A', 'Room B']);
    expect(change.conflicts, isEmpty);
    var calls = 0;
    app.addListener(() => calls++);
    expect(app.applyAdjustment(change), isTrue);
    expect(calls, 1);
    expect(app.courses.last, same(adjacent));
    expect(CourseReminderManager.occurrencesOn(app, first), isEmpty);
    expect(
      CourseReminderManager.occurrencesOn(
        app,
        last,
      ).map((o) => o.course.startSection),
      [2, 4, 5],
    );
    expect(app.courses.first.weeks, [3, 5]);
    expect(app.courses.first.extraSlots.first.weeks, [4]);
    expect(app.applyAdjustment(change), isFalse);
    await app.saveToPrefs();
    final restored = await AppState.loadFromPrefs();
    expect(restored.courses.first.toJson(), app.courses.first.toJson());
  });

  test('reject invalid or conflicting moves without partial changes', () {
    final app = state(
      courses: [
        course(extraSlots: [extra()]),
        Course(
          id: 2,
          name: 'English',
          day: 1,
          startSection: 8,
          span: 1,
          colorIdx: 1,
          weeks: [1],
        ),
      ],
    );
    final original = app.courses;
    final monday = DateTime(2026, 8, 31);
    final sunday = DateTime(2026, 9, 6);
    final overlap = ScheduleAdjustment(app, 0, monday, DateTime(2026, 9, 10));
    expect(overlap.moving, hasLength(2));
    expect(overlap.conflicts.single.location, 'Room B');
    for (final change in [
      overlap,
      ScheduleAdjustment(app, 0, monday, null),
      ScheduleAdjustment(app, 0, monday, DateTime(2026, 8, 31, 15)),
      ScheduleAdjustment(app, 0, sunday, monday),
      ScheduleAdjustment(app, 0, monday, DateTime(2026, 8, 30)),
      ScheduleAdjustment(app, 0, monday, DateTime(2027, 1, 18)),
      ScheduleAdjustment(app, 0, monday, DateTime(2026, 9, 14)),
    ]) {
      expect(change.canMove, isFalse);
      expect(app.applyAdjustment(change), isFalse);
      expect(app.courses, same(original));
    }
    expect(
      app.applyAdjustment(ScheduleAdjustment(app, 0, monday, sunday)),
      isTrue,
    );
    expect(app.courses.last.day, 7);
    expect(app.courses.first.allSlots.last.day, 7);
  });

  testWidgets('adjustment fits a narrow screen in every supported locale', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = AppState(
      initialCourses: [course()],
      allConfigs: [
        ScheduleConfig(
          name: 'Fall semester 2024',
          firstWeekDay: DateTime(2024, 9, 2),
        ),
      ],
    );
    for (final locale in AppLocalizations.supportedLocales) {
      await tester.pumpWidget(
        AppStateScope(
          notifier: app,
          child: MaterialApp(
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const AdjustCoursePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: locale.toString());
      expect(find.text('Biology'), findsOneWidget);
    }
  });

  testWidgets('adjust another schedule from settings only after confirmation', (
    tester,
  ) async {
    const toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(toastChannel, (_) async => true);
    addTearDown(() => messenger.setMockMethodCallHandler(toastChannel, null));
    final app = AppState(
      initialCourses: [
        course(extraSlots: [extra()]),
      ],
      allConfigs: [
        ScheduleConfig(
          name: 'Fall',
          firstWeekDay: DateTime(2024, 9, 3),
          totalWeeks: 5,
        ),
        ScheduleConfig(name: 'Spring', firstWeekDay: DateTime(2025, 2, 3)),
      ],
    )..switchSchedule(1);
    await tester.pumpWidget(
      AppStateScope(
        notifier: app,
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ScheduleSettingsPage(),
        ),
      ),
    );
    Future<void> tap(String text) async {
      await tester.tap(find.text(text).last);
      await tester.pumpAndSettle();
    }

    Future<void> pick(String label, int day) async {
      await tap(label);
      final calendar = tester.widget<CalendarDatePicker>(
        find.byType(CalendarDatePicker),
      );
      expect(calendar.firstDate, DateTime(2024, 9, 2));
      expect(calendar.lastDate, DateTime(2024, 10, 6));
      await tap('$day');
      await tap('确定');
    }

    await tester.pumpAndSettle();
    await tap('调课工具');
    expect(find.text('Spring'), findsOneWidget);
    expect(find.textContaining('原日期没有课程'), findsOneWidget);
    await tap('要调整的课表');
    await tap('Fall');
    await pick('原日期', 2);
    expect(find.text('Biology'), findsOneWidget);
    await pick('调至', 2);
    expect(find.text('请选择不同的日期。'), findsOneWidget);
    await pick('调至', 12);
    expect(find.textContaining('节次冲突'), findsOneWidget);
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, '确定'))
          .onPressed,
      isNull,
    );
    await pick('调至', 15);
    await tap('确定');
    expect(find.byType(AlertDialog), findsOneWidget);
    await tap('取消');
    expect(app.allCourses.first.single.weeks, [1, 3, 5]);
    await tap('确定');
    await tap('确定');
    expect(find.byType(ScheduleSettingsPage), findsOneWidget);
    expect(app.activeScheduleIndex, 1);
    expect(app.courses, isEmpty);
    final restored = await AppState.loadFromPrefs();
    final moved = restored.allCourses.first.single;
    expect(moved.weeks, [3, 5]);
    expect(moved.extraSlots.last.weeks, [2]);
    expect(moved.extraSlots.last.day, 7);
  });

  test('deleting an earlier timetable keeps selected timetable', () async {
    final app = state();
    app.addTimeTable('Second');
    app.addTimeTable('Third');
    app.switchTimeTable(1);
    app.deleteTimeTable(0);
    expect(app.activeTimeTableIndex, 0);
    expect(app.allTimeTables[app.activeTimeTableIndex].name, 'Second');
    await app.saveToPrefs();
    app.dispose();
  });
}
