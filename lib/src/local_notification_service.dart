import 'dart:async';

import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import '../l10n/app_localizations.dart';
import 'course_reminder.dart';
import 'models.dart';

class LocalNotificationService {
  LocalNotificationService._();

  static final LocalNotificationService instance = LocalNotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static const String _channelId = 'course_reminder_channel';
  static const String _channelName = 'Course Reminders';
  static const String _channelDescription =
      'Reminder notifications before class';
  // iOS keeps at most 64 pending notifications; leave headroom.
  static const int _applePendingLimit = 60;
  static const int _androidPendingLimit = 500;
  bool get _supportsScheduling =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  bool _syncing = false;
  bool _syncRequestedAgain = false;
  bool _pluginAvailable = true;
  bool _initialized = false;
  final Map<int, String> _scheduledFingerprints = {};

  static const NotificationDetails _notificationDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDescription,
      importance: Importance.max,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentBanner: true,
      presentList: true,
      presentSound: true,
    ),
    macOS: DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentBanner: true,
      presentList: true,
      presentSound: true,
    ),
  );

  Future<void> initialize() async {
    if (_initialized) {
      return;
    }

    if (!_supportsScheduling) {
      _pluginAvailable = false;
      _initialized = true;
      return;
    }
    await _configureLocalTimeZone();

    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
      defaultPresentAlert: true,
      defaultPresentBadge: true,
      defaultPresentBanner: true,
      defaultPresentList: true,
      defaultPresentSound: true,
    );
    const initializationSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
      macOS: darwinSettings,
    );

    try {
      await _plugin.initialize(settings: initializationSettings);
      await _requestPermissions();
      _initialized = true;
    } catch (e) {
      _pluginAvailable = false;
      debugPrint('LocalNotificationService unavailable: $e');
    }
  }

  bool get isPluginAvailable => _pluginAvailable;

  Future<void> _configureLocalTimeZone() async {
    tz.initializeTimeZones();
    try {
      final timezoneInfo = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(timezoneInfo.identifier));
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }
  }

  Future<void> _requestPermissions() async {
    // Android
    final androidPlugin = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (androidPlugin != null) {
      await androidPlugin.requestNotificationsPermission();
      // Exact alarms are optional; use inexact alarms when not granted.
      try {
        await androidPlugin.requestExactAlarmsPermission();
      } catch (e) {
        debugPrint('Exact alarm permission unavailable: $e');
      }
    }

    // iOS
    final iosPlugin = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (iosPlugin != null) {
      final granted = await iosPlugin.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      debugPrint('iOS notification permissions granted: $granted');
    }

    // macOS
    final macosPlugin = _plugin
        .resolvePlatformSpecificImplementation<
          MacOSFlutterLocalNotificationsPlugin
        >();
    if (macosPlugin != null) {
      await macosPlugin.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
    }
  }

  Future<bool> showCourseReminder({
    required int notificationId,
    required String title,
    required String body,
  }) async {
    if (!_pluginAvailable) {
      debugPrint('LocalNotificationService: show skipped - plugin unavailable');
      return false;
    }

    try {
      // Ensure permissions are requested before showing notification
      await _requestPermissions();

      debugPrint(
        'LocalNotificationService: showing notification id=$notificationId, title=$title, body=$body',
      );
      await _plugin.show(
        id: notificationId,
        title: title,
        body: body,
        notificationDetails: _notificationDetails,
      );
      debugPrint('LocalNotificationService: show completed successfully');
      return true;
    } on MissingPluginException catch (e) {
      _pluginAvailable = false;
      debugPrint('LocalNotificationService show failed: $e');
      return false;
    } catch (e) {
      debugPrint('LocalNotificationService show error: $e');
      return false;
    }
  }

  Future<void> syncCourseReminderSchedules(AppState appState) async {
    if (_syncing) {
      _syncRequestedAgain = true;
      return;
    }

    _syncing = true;
    try {
      do {
        _syncRequestedAgain = false;
        try {
          await _syncCourseReminderSchedulesInternal(appState);
        } catch (e) {
          debugPrint('Course reminder synchronization failed: $e');
        }
      } while (_syncRequestedAgain);
    } finally {
      _syncing = false;
    }
  }

  Future<void> _syncCourseReminderSchedulesInternal(AppState appState) async {
    if (!_pluginAvailable) {
      return;
    }

    final reminderMinutes = appState.courseReminderMinutes;
    if (reminderMinutes <= 0) {
      await _plugin.cancelAllPendingNotifications();
      _scheduledFingerprints.clear();
      return;
    }
    await _configureLocalTimeZone();
    final l10n = _resolveAppLocalizations(appState);
    final now = DateTime.now();
    final plans = <_ScheduledCourseReminder>[];
    final ids = <int>{};
    for (final occurrence in CourseReminderManager.upcomingOccurrences(
      appState,
      now,
    )) {
      final notifyAt = occurrence.start.subtract(
        Duration(minutes: reminderMinutes),
      );
      if (!notifyAt.isAfter(now.add(const Duration(seconds: 5)))) continue;
      final location = occurrence.course.location.isNotEmpty
          ? occurrence.course.location
          : l10n.courseReminderLocationUnknown;
      var id = _notificationId(occurrence.key);
      while (!ids.add(id)) {
        id = (id + 1) & 0x7fffffff;
      }
      plans.add(
        _ScheduledCourseReminder(
          id: id,
          notifyAt: notifyAt,
          title: l10n.schedulePageUpcomingClass,
          body: l10n.courseReminderNotificationBody(
            reminderMinutes,
            location,
            occurrence.course.name,
          ),
        ),
      );
    }
    plans.sort((a, b) => a.notifyAt.compareTo(b.notifyAt));
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    var mode = AndroidScheduleMode.inexactAllowWhileIdle;
    if (android != null) {
      try {
        if (await android.canScheduleExactNotifications() == true) {
          mode = AndroidScheduleMode.exactAllowWhileIdle;
        }
      } catch (_) {
        // Permission check is not supported on all Android versions.
      }
    }
    final selected = plans
        .take(android != null ? _androidPendingLimit : _applePendingLimit)
        .toList();
    final pending = await _plugin.pendingNotificationRequests();
    final desiredIds = selected.map((plan) => plan.id).toSet();
    final pendingIds = pending.map((request) => request.id).toSet();
    _scheduledFingerprints.removeWhere((id, _) => !desiredIds.contains(id));
    // Remove only obsolete notifications; avoid cancelling all on each change.
    for (final request in pending) {
      if (!desiredIds.contains(request.id)) {
        await _plugin.cancel(id: request.id);
      }
    }
    for (final plan in selected) {
      String fingerprint() =>
          '${plan.notifyAt.millisecondsSinceEpoch}|'
          '${plan.title}|${plan.body}|$mode';
      if (pendingIds.contains(plan.id) &&
          _scheduledFingerprints[plan.id] == fingerprint()) {
        continue;
      }
      Future<void> schedule(AndroidScheduleMode scheduleMode) =>
          _plugin.zonedSchedule(
            id: plan.id,
            scheduledDate: tz.TZDateTime.from(plan.notifyAt, tz.local),
            notificationDetails: _notificationDetails,
            androidScheduleMode: scheduleMode,
            title: plan.title,
            body: plan.body,
          );
      try {
        await schedule(mode);
      } on PlatformException catch (e) {
        if (e.code != 'exact_alarms_not_permitted') rethrow;
        mode = AndroidScheduleMode.inexactAllowWhileIdle;
        await schedule(mode);
      }
      _scheduledFingerprints[plan.id] = fingerprint();
    }
  }

  // Stable across process restarts; collisions are handled within each plan.
  int _notificationId(String key) {
    var hash = 0x811c9dc5;
    for (final unit in key.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return hash & 0x7fffffff;
  }

  AppLocalizations _resolveAppLocalizations(AppState appState) {
    final locale =
        appState.appLocale ?? WidgetsBinding.instance.platformDispatcher.locale;
    final supported = AppLocalizations.supportedLocales;
    final resolved = basicLocaleListResolution([locale], supported);
    return lookupAppLocalizations(resolved);
  }
}

class _ScheduledCourseReminder {
  final int id;
  final DateTime notifyAt;
  final String title;
  final String body;

  const _ScheduledCourseReminder({
    required this.id,
    required this.notifyAt,
    required this.title,
    required this.body,
  });
}
