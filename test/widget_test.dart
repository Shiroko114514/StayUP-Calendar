import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stayup/src/course_reminder.dart';
import 'package:stayup/src/models.dart';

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
