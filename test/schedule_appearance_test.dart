import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stayup/l10n/app_localizations.dart';
import 'package:stayup/src/models.dart';
import 'package:stayup/src/schedule_appearance.dart';
import 'package:stayup/src/schedule_images.dart';
import 'package:stayup/src/schedule_page.dart';
import 'package:stayup/src/schedule_settings.dart';

class _Photos extends ScheduleImages {
  Uint8List? selection;
  final files = <String, Uint8List>{};
  int counter = 0;
  bool fail = false;
  @override
  Future<Uint8List?> pick() async => selection;
  @override
  Future<Uint8List?> recover() async => null;
  @override
  Future<String> write(Uint8List bytes) async {
    if (fail) throw const FileSystemException();
    final id = (++counter).toString();
    files[id] = bytes;
    return id;
  }

  @override
  Future<Uint8List?> read(String id) async => files[id];
  @override
  Future<void> remove(String id) async {
    files.remove(id);
  }
}

AppState _app(ScheduleImages photos) => AppState(
  initialCourses: [],
  images: photos,
  courseReminderMinutes: 0,
  allConfigs: [
    ScheduleConfig(name: 'Fall', firstWeekDay: DateTime(2026, 9, 1)),
    ScheduleConfig(name: 'Spring', firstWeekDay: DateTime(2027, 2, 1)),
  ],
);

Future<void> _show(
  WidgetTester tester,
  AppState state, {
  bool dark = false,
  Widget home = const ScheduleSettingsPage(),
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 640);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: ThemeData(
        brightness: dark ? Brightness.dark : Brightness.light,
        extensions: [dark ? AppColors.dark : AppColors.light],
      ),
      builder: (context, child) => AppStateScope(
        notifier: state,
        child: MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
      ),
      home: home,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );

  test(
    'copies and validates the image separately from the picker file',
    () async {
      final dir = await Directory.systemTemp.createTemp('stayup-test-');
      addTearDown(() => dir.delete(recursive: true));
      final photos = ScheduleImages(directory: dir);
      final source = File('${dir.path}/photo.png');
      await source.writeAsBytes(png);
      final bytes = await photos.prepare(XFile(source.path));
      final id = await photos.write(bytes);
      await source.delete();
      expect(await ScheduleImages(directory: dir).read(id), bytes);
      expect(await photos.read('../photo.png'), isNull);
      await photos.remove(id);
      expect(await photos.read(id), isNull);
      await expectLater(
        photos.prepare(XFile.fromData(Uint8List(5))),
        throwsA(anything),
      );
    },
  );

  test(
    'appearance stays local to the schedule and survives restart, reorder, and rename',
    () async {
      final photos = _Photos();
      final app = _app(photos);
      final id = await photos.write(png);
      app.updateAppearance(
        ScheduleAppearance(imageId: id, seed: 0xff2563eb, opacity: 0.5),
      );
      app.updateActiveConfig(totalWeeks: 16);
      app.renameSchedule(0, 'Autumn');
      app.reorderSchedules([1, 0]);
      app.updateThemeMode(kThemeModeDark);
      await app.saveToPrefs();
      final restored = await AppState.loadFromPrefs();
      expect(restored.config.appearance.imageId, id);
      expect(restored.config.appearance.seed, 0xff2563eb);
      expect(restored.config.appearance.opacity, 0.5);
      expect(restored.themeMode, kThemeModeDark);
      restored.switchSchedule(0);
      expect(restored.config.appearance.imageId, isNull);
      expect(restored.config.appearance.seed, isNull);
      final export = app.exportActiveScheduleJson();
      expect(jsonEncode(export), isNot(contains('imageId')));
      export['schedule']['config']['appearance'] = {'imageId': id};
      restored.importScheduleFromJsonMap(export);
      expect(restored.config.appearance.imageId, isNull);
      app.removeSchedule(1);
      await app.saveToPrefs();
      expect(photos.files, isEmpty);
    },
  );

  testWidgets(
    'gallery cancel, preview, save, replace, and restore plain background',
    (tester) async {
      final photos = _Photos();
      final app = _app(photos);
      await _show(tester, app, dark: true);
      await _tap(tester, find.text('课表外观'));
      await _tap(tester, find.text('从相册选择'));
      expect(find.byType(Slider), findsNothing);
      photos.selection = png;
      await _tap(tester, find.text('从相册选择'));
      await _tap(tester, find.byTooltip('紫色'));
      expect(app.config.appearance.seed, isNull);
      expect(photos.files, isEmpty);
      final slider = find.byType(Slider);
      await tester.ensureVisible(slider);
      await tester.drag(slider, const Offset(45, 0));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('保存'));
      expect(app.config.appearance.imageId, '1');
      expect(app.config.appearance.opacity, greaterThan(0.35));
      expect(app.config.appearance.seed, 0xff7c3aed);
      await _tap(tester, find.text('课表外观'));
      await _tap(tester, find.text('更换图片'));
      photos.fail = true;
      await _tap(tester, find.text('保存'));
      expect(app.config.appearance.imageId, '1');
      expect(photos.files.keys, ['1']);
      photos.fail = false;
      await _tap(tester, find.text('保存'));
      expect(photos.files.keys, ['2']);
      await _tap(tester, find.text('课表外观'));
      await _tap(tester, find.text('移除背景'));
      await _tap(tester, find.byTooltip('取消'));
      expect(photos.files.keys, ['2']);
      await _tap(tester, find.text('课表外观'));
      await _tap(tester, find.text('移除背景'));
      await _tap(tester, find.text('保存'));
      expect(app.config.appearance.imageId, isNull);
      expect(photos.files, isEmpty);
    },
  );

  testWidgets(
    'background and accent follow the active schedule and global brightness',
    (tester) async {
      final photos = _Photos();
      final app = _app(photos);
      final id = await photos.write(png);
      app.updateAppearance(ScheduleAppearance(imageId: id, seed: 0xff2563eb));
      await _show(tester, app, home: const SchedulePage(), dark: true);
      expect(find.byType(Image), findsOneWidget);
      final theme = Theme.of(tester.element(find.byType(ScheduleBackdrop)));
      expect(theme.brightness, Brightness.dark);
      expect(
        theme.colorScheme.primary,
        ColorScheme.fromSeed(
          seedColor: const Color(0xff2563eb),
          brightness: Brightness.dark,
        ).primary,
      );
      app.switchSchedule(1);
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsNothing);
    },
  );

  testWidgets('missing background can be reset with larger text', (
    tester,
  ) async {
    final app = _app(_Photos());
    app.updateAppearance(const ScheduleAppearance(imageId: '42'));
    await _show(tester, app, scale: 2);
    await _tap(tester, find.text('课表外观'));
    expect(find.textContaining('背景图片已不可用'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('移除背景'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await _tap(tester, find.text('移除背景'));
    await _tap(tester, find.text('保存'));
    expect(app.config.appearance.imageId, isNull);
  });
}
