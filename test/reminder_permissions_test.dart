import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stayup/l10n/app_localizations.dart';
import 'package:stayup/src/local_notification_service.dart';
import 'package:stayup/src/pages/global_settings_page.dart';
import 'package:stayup/src/models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const notifications = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final service = LocalNotificationService.instance;
  final calls = <MethodCall>[];
  var allowed = false;
  var banners = true;
  var exact = false;
  var importance = 4;

  setUp(() {
    calls.clear();
    SharedPreferences.setMockInitialValues({});
    allowed = false;
    banners = true;
    exact = false;
    importance = 4;
    messenger.setMockMethodCallHandler(notifications, (call) async {
      calls.add(call);
      return switch (call.method) {
        'initialize' => defaultTargetPlatform == TargetPlatform.android,
        'areNotificationsEnabled' ||
        'requestNotificationsPermission' => allowed,
        'getNotificationChannels' => [
          {
            'id': 'course_reminder_channel',
            'name': 'Course Reminders',
            'importance': importance,
            'showBadge': true,
            'bypassDnd': false,
            'playSound': true,
            'enableLights': false,
            'enableVibration': true,
            'ledColor': 0,
          },
        ],
        'canScheduleExactNotifications' => exact,
        'pendingNotificationRequests' => [],
        'checkPermissions' => {'isEnabled': allowed, 'isAlertEnabled': banners},
        'requestPermissions' => allowed,
        _ => null,
      };
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(notifications, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test(
    'deferred Apple authorization, denied notifications and muted banners',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      IOSFlutterLocalNotificationsPlugin.registerWith();
      await service.initialize();
      expect(await service.reminderAccess(), ReminderAccess.notificationsOff);
      expect(calls.any((c) => c.method == 'requestPermissions'), isFalse);
      await service.requestInitialAccess();
      await service.requestInitialAccess();
      expect(
        calls.where((c) => c.method == 'requestPermissions'),
        hasLength(1),
      );
      allowed = true;
      banners = false;
      expect(await service.reminderAccess(), ReminderAccess.bannersOff);
      banners = true;
      expect(await service.reminderAccess(), ReminderAccess.ready);
    },
  );

  test(
    'Android checks permission, channel and exact alarms before scheduling',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      await service.initialize();
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      final state = AppState(
        initialCourses: [
          Course(
            id: 1,
            name: 'Physics',
            day: tomorrow.weekday,
            startSection: 1,
            span: 1,
            colorIdx: 0,
            weeks: [1],
          ),
        ],
        allConfigs: [
          ScheduleConfig(name: 'Test', firstWeekDay: tomorrow, totalWeeks: 1),
        ],
      );
      expect(
        await service.reminderAccess(request: true),
        ReminderAccess.notificationsOff,
      );
      await service.syncCourseReminderSchedules(state);
      expect(
        calls.where((c) => c.method == 'requestNotificationsPermission'),
        hasLength(1),
      );
      expect(calls.last.method, 'cancelAllPendingNotifications');
      allowed = true;
      importance = 0;
      expect(await service.reminderAccess(), ReminderAccess.channelOff);
      importance = 3;
      expect(await service.reminderAccess(), ReminderAccess.bannersOff);
      importance = 4;
      expect(await service.reminderAccess(), ReminderAccess.inexact);
      await service.syncCourseReminderSchedules(state);
      expect(calls.last.method, 'zonedSchedule');
      final details = calls.last.arguments['platformSpecifics'];
      expect(details['scheduleMode'], 'inexactAllowWhileIdle');
      expect(details['importance'], Importance.high.value);
      exact = true;
      await service.syncCourseReminderSchedules(state);
      expect(
        calls.last.arguments['platformSpecifics']['scheduleMode'],
        'exactAllowWhileIdle',
      );
      state.updateCourseReminderEnabled(false);
      await service.syncCourseReminderSchedules(state);
      expect(calls.last.method, 'cancelAllPendingNotifications');
    },
  );

  testWidgets(
    'settings recheck denied notifications on resume without prompting',
    (tester) async {
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      await service.initialize();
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
      expect(find.text('前往设置'), findsNothing);
      await tester.tap(find.text('课程提醒'));
      await tester.pumpAndSettle();
      expect(find.textContaining('系统通知已关闭'), findsOneWidget);
      expect(find.text('前往设置'), findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      allowed = true;
      exact = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('前往设置'), findsNothing);
      expect(find.text('提前10分钟提醒'), findsOneWidget);
      expect(
        calls.where((c) => c.method == 'requestNotificationsPermission'),
        hasLength(1),
      );
    },
  );
}
