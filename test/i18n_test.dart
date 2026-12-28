import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stayup/l10n/app_localizations.dart';
import 'package:stayup/main.dart';
import 'package:stayup/src/app_pages.dart';
import 'package:stayup/src/common_widgets.dart';
import 'package:stayup/src/course_editor.dart';
import 'package:stayup/src/l10n.dart';
import 'package:stayup/src/models.dart';
import 'package:stayup/src/schedule_appearance.dart';
import 'package:stayup/src/schedule_settings.dart';

Future<void> showPage(
  WidgetTester tester,
  Locale locale,
  Widget page,
  AppState app, {
  double width = 320,
  double scale = 1.4,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 568);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localeListResolutionCallback: resolveAppLocale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (ctx, child) => AppStateScope(
        notifier: app,
        child: MediaQuery(
          data: MediaQuery.of(
            ctx,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
      ),
      home: page,
    ),
  );
  await tester.pumpAndSettle();
}

void expectDataRowsCentered(WidgetTester tester) {
  final rows = find.byType(SettingRow);
  expect(rows, findsNWidgets(2));
  for (final row in tester.widgetList<SettingRow>(rows)) {
    final area = find.descendant(
      of: find.byWidget(row),
      matching: find.byType(InkWell),
    );
    final label = tester.getRect(find.text(row.label));
    final arrow = tester.getRect(
      find.descendant(of: area, matching: find.byType(Icon)),
    );
    final center = tester.getCenter(area).dy;
    expect(label.center.dy, closeTo(center, 0.5), reason: row.label);
    expect(arrow.center.dy, closeTo(center, 0.5), reason: row.label);
    expect(arrow.left, greaterThan(label.right), reason: row.label);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
    'Chinese regions fall back to the right script and respect explicit scripts',
    () {
      for (final region in ['TW', 'HK', 'MO']) {
        expect(appStrings(Locale('zh', region)).localeName, 'zh_Hant');
      }
      for (final region in ['CN', 'SG']) {
        expect(appStrings(Locale('zh', region)).localeName, 'zh_Hans');
      }
      expect(
        appStrings(
          const Locale.fromSubtags(
            languageCode: 'zh',
            scriptCode: 'Hans',
            countryCode: 'TW',
          ),
        ).localeName,
        'zh_Hans',
      );
      expect(
        resolveAppLocale(const [
          Locale('fr'),
          Locale('ja'),
        ], AppLocalizations.supportedLocales),
        const Locale('ja'),
      );
    },
  );

  test('English singular and plural labels', () {
    final en = appStrings(const Locale('en'));
    expect(en.scheduleSettingsCoursesCount(0), '0 courses');
    expect(en.scheduleSettingsCoursesCount(1), '1 course');
    expect(en.scheduleSettingsCoursesCount(2), '2 courses');
    expect(en.scheduleSettingsDeleteSelectedSuccess(1), 'Deleted 1 course');
    expect(
      en.courseReminderNotificationBody(1, 'Room 5', 'Math'),
      'In 1 minute, you have Math at Room 5',
    );
    expect(en.schoolImportSuccess(1), endsWith('1 course'));
  });

  test(
    'defaults use the selected language and existing names are preserved',
    () async {
      final app = AppState(initialCourses: [], localeMode: kLocaleModeEnglish);
      expect(app.config.name, 'New Schedule');
      expect(app.allTimeTables.single.name, 'Timetable');
      app.renameTimeTable(0, 'Summer');
      app.updateLocaleMode(kLocaleModeJapanese);
      await app.saveToPrefs();
      final loaded = await AppState.loadFromPrefs();
      expect(loaded.allTimeTables.single.name, 'Summer');
      expect(loaded.config.name, 'New Schedule');
    },
  );

  testWidgets(
    'switch language in place, return to the schedule, and restore the preference',
    (tester) async {
      final state = AppState(
        initialCourses: [],
        localeMode: kLocaleModeEnglish,
        courseReminderMinutes: 0,
      );
      await state.saveToPrefs();
      // Skip native notification initialization in this widget test.
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await tester.pumpWidget(const WakeUpApp());
      await tester.pumpAndSettle();
      expect(find.text('Tue'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.more_horiz));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byIcon(Icons.settings_outlined));
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      final en = appStrings(const Locale('en'));
      await tester.tap(find.text(en.languageForceChineseTraditional));
      await tester.pumpAndSettle();
      final traditional = appStrings(const Locale('zh', 'TW'));
      expect(find.text(traditional.languageSettingLabel), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        (await AppState.loadFromPrefs()).localeMode,
        kLocaleModeChineseTraditional,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('週二'), findsOneWidget);
    },
  );

  test('translation catalogs have matching keys and placeholders', () {
    Map<String, dynamic> catalog(String locale) =>
        jsonDecode(File('lib/l10n/app_$locale.arb').readAsStringSync())
            as Map<String, dynamic>;
    final template = catalog('zh_Hans');
    for (final locale in AppLocalizations.supportedLocales) {
      final data = catalog(locale.toString());
      expect(
        data.keys.toSet(),
        template.keys.toSet(),
        reason: locale.toString(),
      );
      for (final key in template.keys.where((k) => !k.startsWith('@'))) {
        final text = data[key] as String;
        expect(text.trim(), isNotEmpty, reason: '$locale $key');
        final args = template['@$key']?['placeholders'] as Map?;
        final placeholders = RegExp(
          r'\{([A-Za-z]\w*)\s*[,}]',
        ).allMatches(text).map((m) => m.group(1)).toSet();
        expect(
          placeholders,
          args?.keys.toSet() ?? <String>{},
          reason: '$locale $key',
        );
      }
    }
  });
  testWidgets('Data management centers Chinese import and export actions', (
    tester,
  ) async {
    await showPage(
      tester,
      const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
      const ExportPage(),
      AppState(initialCourses: []),
      width: 425,
      scale: 1,
    );
    expectDataRowsCentered(tester);
  });

  testWidgets('About card centers both sides of each Chinese settings row', (
    tester,
  ) async {
    await showPage(
      tester,
      const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
      const AboutPage(),
      AppState(initialCourses: []),
      width: 425,
      scale: 1,
    );
    final rows = find.byType(SettingRow);
    expect(rows, findsNWidgets(4));
    for (final row in tester.widgetList<SettingRow>(rows)) {
      final area = find.descendant(
        of: find.byWidget(row),
        matching: find.byType(InkWell),
      );
      final center = tester.getCenter(area).dy;
      for (final item in [find.text(row.label), find.byWidget(row.trailing!)]) {
        expect(
          tester.getCenter(item).dy,
          closeTo(center, 0.5),
          reason: row.label,
        );
      }
    }
  });

  for (final locale in AppLocalizations.supportedLocales) {
    if (locale.languageCode == 'zh') {
      for (final (width, scale) in [(390.0, 1.0), (320.0, 1.4)]) {
        testWidgets('$locale About footer centers each line at width $width', (
          tester,
        ) async {
          await showPage(
            tester,
            locale,
            const AboutPage(),
            AppState(initialCourses: []),
            width: width,
            scale: scale,
          );
          final lines = lookupAppLocalizations(locale).aboutFooter.split('\n');
          final copyright = find.text(lines.first.trim());
          final parts = lines.last.split('，');
          await tester.scrollUntilVisible(find.text(parts.last), 160);
          await tester.pumpAndSettle();
          final center = width / 2;
          expect(tester.getCenter(copyright).dx, closeTo(center, 0.5));
          final first = tester.getRect(find.text('${parts.first}，'));
          final last = tester.getRect(find.text(parts.last));
          if (width == 390) {
            expect(last.top, first.top);
            expect((first.left + last.right) / 2, closeTo(center, 0.5));
          } else {
            expect(last.top, greaterThan(first.top));
            expect(first.center.dx, closeTo(center, 0.5));
            expect(last.center.dx, closeTo(center, 0.5));
          }
        });
      }
    }
    for (final page in <Widget>[
      const ScheduleSettingsPage(),
      const AdjustCoursePage(),
      const ScheduleDataPage(),
      const ScheduleAppearancePage(),
      const NewSchedulePage(),
      const ManageSchedulePage(),
      const GlobalSettingsPage(),
      const ClassTimeListPage(),
      const ClassTimePage(timeTableIndex: 0),
      const AboutPage(),
      const ExportPage(),
      const AddedCoursesPage(),
      AddCoursePage(onAdd: (_) {}),
      const SchoolImportPage(),
    ]) {
      testWidgets('$locale ${page.runtimeType} on a narrow screen', (
        tester,
      ) async {
        final app = AppState(
          initialCourses: [
            Course(
              id: 1,
              name: 'Math',
              day: 2,
              startSection: 10,
              span: 2,
              colorIdx: 0,
              weeks: [1],
            ),
          ],
        );
        app.addTimeTable('Winter semester');
        app.dateFormatPattern = kDateFormatMonDY;
        await showPage(tester, locale, page, app);
        if (page is ExportPage) expectDataRowsCentered(tester);
        if (page is AddedCoursesPage) {
          await tester.tap(
            find.text(lookupAppLocalizations(locale).editAction),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Math'));
          await tester.pumpAndSettle();
        }
        if (page is GlobalSettingsPage) {
          final l = lookupAppLocalizations(locale);
          final dateLocale = locale.scriptCode == 'Hant'
              ? 'zh_TW'
              : l.localeName;
          final today = DateFormat(
            kDateFormatMonDY,
            dateLocale,
          ).format(DateTime.now());
          expect(find.text('$kDateFormatMonDY  ($today)'), findsOneWidget);
          for (final label in [
            l.dateFormatSettingLabel,
            l.languageSettingLabel,
            l.darkMode,
          ]) {
            final row = find.text(label);
            await tester.ensureVisible(row);
            await tester.pumpAndSettle();
            await tester.tap(row);
            await tester.pumpAndSettle();
            expect(find.byType(BottomSheet), findsOneWidget);
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
          }
        }
      });
    }
  }
}
