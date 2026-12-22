import 'package:flutter/material.dart';
import 'models.dart';
import 'l10n.dart';
import 'common_widgets.dart';

/// 课程提醒管理器，处理所有与课前提醒相关的逻辑
class CourseReminderManager {
  static int timeStringToMinutes(String timeStr) {
    final parts = timeStr.split(':');
    if (parts.length != 2) throw const FormatException('Invalid time');
    final hour = int.parse(parts[0]);
    final minute = int.parse(parts[1]);
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      throw const FormatException('Invalid time');
    }
    return hour * 60 + minute;
  }

  /// Returns real occurrences (including additional slots) sorted by start time.
  static List<CourseOccurrence> occurrencesOn(AppState state, DateTime date) {
    final week = ScheduleDates.weekOf(date, state.config.firstWeekDay);
    if (week < 1 || week > state.config.totalWeeks) return [];
    final result = <CourseOccurrence>[];
    for (final course in state.courses) {
      final slots = course.allSlots;
      for (var i = 0; i < slots.length; i++) {
        final slot = slots[i];
        if (!slot.isValid ||
            slot.day != date.weekday ||
            !slot.weeks.contains(week) ||
            slot.startSection < 1 ||
            slot.startSection > state.config.sectionsPerDay ||
            slot.startSection > state.customTimes.length) {
          continue;
        }
        final row = state.customTimes[slot.startSection - 1];
        if (row.isEmpty) continue;
        try {
          final minutes = timeStringToMinutes(row.first);
          result.add(
            CourseOccurrence(
              course.forSlot(slot),
              DateTime(
                date.year,
                date.month,
                date.day,
                minutes ~/ 60,
                minutes % 60,
              ),
              row.first,
              i,
            ),
          );
        } on FormatException {
          continue;
        }
      }
    }
    result.sort((a, b) => a.start.compareTo(b.start));
    return result;
  }

  static List<CourseOccurrence> upcomingOccurrences(
    AppState state,
    DateTime now,
  ) {
    final lastDate = ScheduleDates.addDays(
      ScheduleDates.monday(state.config.firstWeekDay),
      state.config.totalWeeks * 7 - 1,
    );
    final firstDate = ScheduleDates.monday(state.config.firstWeekDay);
    var date = ScheduleDates.day(now);
    if (date.isBefore(firstDate)) date = firstDate;
    final result = <CourseOccurrence>[];
    while (!date.isAfter(lastDate)) {
      result.addAll(
        occurrencesOn(state, date).where((c) => c.start.isAfter(now)),
      );
      date = ScheduleDates.addDays(date, 1);
    }
    return result;
  }

  /// 显示下一节课提醒弹窗
  static void showUpcomingClassReminder(
    BuildContext context,
    Course course,
    int minutesUntilClass,
    String startTimeStr,
  ) {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: ac(context).card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text(
          context.l10n.schedulePageUpcomingClass,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 课程名称
            Text(
              course.name,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w500,
                color: Color(0xFF1A1A2E),
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 12),
            // 时间信息
            Row(
              children: [
                const Icon(
                  Icons.access_time,
                  size: 16,
                  color: Color(0xFF888888),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '$startTimeStr ${context.l10n.schedulePageRemainMinutes(minutesUntilClass)}',
                    style: const TextStyle(
                      fontSize: 14,
                      color: Color(0xFF666666),
                    ),
                  ),
                ),
              ],
            ),
            if (course.location.isNotEmpty) ...[
              const SizedBox(height: 8),
              // 位置信息
              Row(
                children: [
                  const Icon(
                    Icons.location_on,
                    size: 16,
                    color: Color(0xFF888888),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      course.location,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Color(0xFF666666),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ],
            if (course.teacher.isNotEmpty) ...[
              const SizedBox(height: 8),
              // 教师信息
              Row(
                children: [
                  const Icon(Icons.person, size: 16, color: Color(0xFF888888)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      course.teacher,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Color(0xFF666666),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              context.l10n.okAction,
              style: TextStyle(color: ac(context).hint),
            ),
          ),
        ],
      ),
    );
  }
}

class CourseOccurrence {
  final Course course;
  final DateTime start;
  final String startTime;
  final int slotIndex;
  const CourseOccurrence(
    this.course,
    this.start,
    this.startTime,
    this.slotIndex,
  );

  String get key => '${course.id}:${start.toIso8601String()}:$slotIndex';
}
