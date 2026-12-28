import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stayup/l10n/app_localizations.dart';
import 'package:stayup/src/course_editor.dart';
import 'package:stayup/src/models.dart';
import 'package:stayup/src/pages/global_settings_page.dart';
import 'package:stayup/src/schedule_page.dart';
import 'package:stayup/src/schedule_settings.dart';

AppState _semester({List<Course> courses = const [], int weeks = 6}) =>
    AppState(
      courseReminderMinutes: 0,
      initialCourses: courses,
      allConfigs: [
        ScheduleConfig(
          name: 'Software Engineering',
          firstWeekDay: ScheduleDates.addDays(DateTime.now(), -7),
          totalWeeks: weeks,
        ),
      ],
    );

Future<void> _show(
  WidgetTester tester,
  AppState app, {
  Locale locale = const Locale('en'),
  double scale = 1,
  bool dark = false,
  Widget home = const SchedulePage(),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 568);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: ThemeData(
        brightness: dark ? Brightness.dark : Brightness.light,
        extensions: [dark ? AppColors.dark : AppColors.light],
      ),
      builder: (context, child) => AppStateScope(
        notifier: app,
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: child!,
        ),
      ),
      home: home,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final (locale, expected) in const [
    (Locale('zh'), '周二  第3–4节'),
    (Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'), '周二  第3–4节'),
    (Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'), '週二  第3–4節'),
    (Locale('en'), 'Tue  3-4'),
    (Locale('ja'), '火  3-4限'),
  ]) {
    testWidgets('added courses show the weekday once in $locale', (
      tester,
    ) async {
      final app = _semester(
        courses: [
          Course(
            id: 1,
            name: 'Math',
            day: DateTime.tuesday,
            startSection: 3,
            span: 2,
            colorIdx: 0,
            weeks: [1],
          ),
        ],
      );
      await _show(tester, app, locale: locale, home: const AddedCoursesPage());
      expect(find.text(expected), findsOneWidget);
    });
  }

  testWidgets('week slider previews while dragging and switches on release', (
    tester,
  ) async {
    final app = _semester();
    await _show(tester, app);
    expect(find.text('Week 2'), findsOneWidget);
    expect(find.text('No courses yet'), findsOneWidget);
    expect(find.text('Import Schedule'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    final slider = find.byType(Slider);
    final control = tester.widget<Slider>(slider);
    expect(control.value, 2);
    expect(control.min, 1);
    expect(control.max, 6);
    expect(control.divisions, 5);
    final rect = tester.getRect(slider);
    final drag = await tester.startGesture(
      rect.centerLeft + const Offset(55, 0),
    );
    await drag.moveTo(rect.centerRight - const Offset(4, 0));
    await tester.pump();
    expect(tester.widget<Slider>(slider).value, 6);
    expect(find.text('Week 2'), findsOneWidget);
    await drag.up();
    await tester.pumpAndSettle();
    expect(slider, findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Week 6'), findsOneWidget);
    await tester.tap(find.byTooltip('Today'));
    await tester.pumpAndSettle();
    expect(find.text('Week 2'), findsOneWidget);
    await tester.tap(find.text('Add Course'));
    await tester.pumpAndSettle();
    expect(find.byType(AddCoursePage), findsOneWidget);
    expect(find.text('1–6'), findsOneWidget);
  });

  testWidgets(
    'single period course fits and opens full details with custom times',
    (tester) async {
      final course = Course(
        id: 1,
        name: 'Computer Architecture and Organization',
        location: 'Engineering Building 3, Room 415',
        teacher: 'Aleksandra Wiśniewska-Kowalczyk',
        note: 'Bring a laptop',
        day: 1,
        startSection: 1,
        span: 1,
        colorIdx: 0,
        customColor: Colors.black,
        weeks: [2, 3, 4, 6],
      );
      final app = _semester(courses: [course]);
      app.customTimes[0] = ['07:30', '08:20'];
      await _show(tester, app, dark: true, scale: 2);
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        AppColors.dark.card,
      );
      await tester.tap(find.text(course.name));
      await tester.pumpAndSettle();
      expect(find.text('07:30 – 08:20'), findsOneWidget);
      expect(find.text(course.teacher), findsOneWidget);
      expect(find.text(course.note), findsOneWidget);
      await tester.ensureVisible(find.text('Edit'));
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.byType(AddCoursePage), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('2–4, 6'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('2–4, 6'), findsOneWidget);
    },
  );

  testWidgets('switching schedules also switches the available weeks', (
    tester,
  ) async {
    final app = _semester();
    app.allConfigs.add(
      ScheduleConfig(name: 'Lab', firstWeekDay: DateTime.now(), totalWeeks: 1),
    );
    app.allCourses.add([]);
    await _show(tester, app);
    await tester.tap(find.text('Week 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lab'));
    await tester.pumpAndSettle();
    expect(find.text('Week 1'), findsOneWidget);
    expect(find.text('Lab'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.value, 1);
    expect(slider.max, 1);
    expect(slider.onChanged, isNull);
  });

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('narrow layout with large text in $locale', (tester) async {
      final app = _semester(weeks: 20);
      await _show(tester, app, locale: locale, scale: 2);
      await tester.drag(find.byType(PageView), const Offset(-270, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.more_horiz));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byIcon(Icons.settings_outlined));
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      expect(find.byType(GlobalSettingsPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
