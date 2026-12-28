import 'dart:async';

import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import '../l10n/app_localizations.dart';
import 'course_reminder.dart';
import 'l10n.dart';
import 'models.dart';

enum ReminderAccess {
  ready,
  notificationsOff,
  channelOff,
  bannersOff,
  inexact,
  unavailable;

  bool get canNotify => this == ready || this == inexact || this == bannersOff;
}

class LocalNotificationService {
  LocalNotificationService._();

  static final LocalNotificationService instance = LocalNotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static const String _channelId = 'course_reminder_channel';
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

  static NotificationDetails _notificationDetails(AppLocalizations l10n) =>
      NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          l10n.courseReminder,
          channelDescription: l10n.courseReminderChannelDescription,
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentBanner: true,
          presentList: true,
          presentSound: true,
        ),
        macOS: const DarwinNotificationDetails(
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

    const androidSettings = AndroidInitializationSettings('ic_course_reminder');
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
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
      // Darwin returns false when permission requests are deferred.
      await _plugin.initialize(settings: initializationSettings);
      _pluginAvailable = true;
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

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  // The default schedule has reminders enabled. Ask once, never on every sync.
  static const _requestedKey = 'course_reminder_permission_requested';

  Future<void> requestInitialAccess() async {
    if (!_pluginAvailable) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_requestedKey) != true) {
        await reminderAccess(request: true);
      }
    } catch (e) {
      debugPrint('Could not read initial reminder permission preference: $e');
    }
  }

  Future<bool> _canScheduleExactly(
    AndroidFlutterLocalNotificationsPlugin android,
  ) async {
    try {
      return await android.canScheduleExactNotifications() == true;
    } on PlatformException {
      return false;
    }
  }

  Future<ReminderAccess> reminderAccess({bool request = false}) async {
    if (!_initialized || !_pluginAvailable) return ReminderAccess.unavailable;
    try {
      if (request) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_requestedKey, true);
      }
      final android = _android;
      if (android != null) {
        if (await android.areNotificationsEnabled() != true) {
          if (!request) return ReminderAccess.notificationsOff;
          await android.requestNotificationsPermission();
          if (await android.areNotificationsEnabled() != true) {
            return ReminderAccess.notificationsOff;
          }
        }
        final channels = await android.getNotificationChannels();
        final channel = channels?.where((c) => c.id == _channelId).firstOrNull;
        if (channel?.importance == Importance.none) {
          return ReminderAccess.channelOff;
        }
        if (channel != null &&
            channel.importance.value < Importance.high.value) {
          return ReminderAccess.bannersOff;
        }
        return await _canScheduleExactly(android)
            ? ReminderAccess.ready
            : ReminderAccess.inexact;
      }

      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      final mac = _plugin
          .resolvePlatformSpecificImplementation<
            MacOSFlutterLocalNotificationsPlugin
          >();
      Future<NotificationsEnabledOptions?> check() async =>
          ios != null ? ios.checkPermissions() : mac?.checkPermissions();
      var status = await check();
      if (request && status?.isEnabled != true) {
        await ios?.requestPermissions(alert: true, badge: true, sound: true);
        await mac?.requestPermissions(alert: true, badge: true, sound: true);
        status = await check();
      }
      if (status == null) return ReminderAccess.unavailable;
      if (status.isProvisionalEnabled) return ReminderAccess.bannersOff;
      if (!status.isEnabled) return ReminderAccess.notificationsOff;
      return status.isAlertEnabled
          ? ReminderAccess.ready
          : ReminderAccess.bannersOff;
    } catch (e) {
      debugPrint('Course reminder permission check failed: $e');
      return ReminderAccess.unavailable;
    }
  }

  Future<bool> openReminderSettings(ReminderAccess access) async {
    try {
      final android = _android;
      if (android != null) {
        if (access == ReminderAccess.inexact) {
          await android.requestExactAlarmsPermission();
          return true;
        }
        return await const MethodChannel(
              'stayup/notifications',
            ).invokeMethod<bool>(
              'openSettings',
              access == ReminderAccess.notificationsOff ? null : _channelId,
            ) ==
            true;
      }
      final uri = defaultTargetPlatform == TargetPlatform.macOS
          ? 'x-apple.systempreferences:com.apple.Notifications-Settings.extension'
          : 'app-settings:';
      return await launchUrl(
        Uri.parse(uri),
        mode: LaunchMode.externalApplication,
      );
    } catch (e) {
      debugPrint('Unable to open reminder settings: $e');
      return false;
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
      if (!(await reminderAccess()).canNotify) return false;

      debugPrint(
        'LocalNotificationService: showing notification id=$notificationId, title=$title, body=$body',
      );
      await _plugin.show(
        id: notificationId,
        title: title,
        body: body,
        notificationDetails: _notificationDetails(appStrings()),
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
    final access = reminderMinutes > 0 ? await reminderAccess() : null;
    if (access == ReminderAccess.unavailable) return;
    if (access == null || !access.canNotify) {
      await _plugin.cancelAllPendingNotifications();
      _scheduledFingerprints.clear();
      return;
    }
    await _configureLocalTimeZone();
    final l10n = appStrings(appState.appLocale);
    final details = _notificationDetails(l10n);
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
      if (!notifyAt.isAfter(now)) continue;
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
    final android = _android;
    var mode = AndroidScheduleMode.inexactAllowWhileIdle;
    if (android != null &&
        (access == ReminderAccess.ready ||
            (access == ReminderAccess.bannersOff &&
                await _canScheduleExactly(android)))) {
      mode = AndroidScheduleMode.exactAllowWhileIdle;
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
            notificationDetails: details,
            androidScheduleMode: scheduleMode,
            title: plan.title,
            body: plan.body,
          );
      try {
        await schedule(mode);
      } on ArgumentError {
        // A near-term reminder can expire during the native pending query.
        if (plan.notifyAt.isAfter(DateTime.now())) rethrow;
        continue;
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
