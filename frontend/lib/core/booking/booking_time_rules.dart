import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest.dart' as timezone_data;
import 'package:timezone/timezone.dart' as timezone;

class BookingTimeRules {
  BookingTimeRules._();

  static bool _timezoneDataInitialized = false;

  static timezone.Location _location(String timezoneId) {
    if (!_timezoneDataInitialized) {
      timezone_data.initializeTimeZones();
      _timezoneDataInitialized = true;
    }
    return timezone.getLocation(timezoneId);
  }

  static timezone.TZDateTime now(String timezoneId) {
    return timezone.TZDateTime.now(_location(timezoneId));
  }

  static timezone.TZDateTime dateOnly(String timezoneId, DateTime date) {
    return timezone.TZDateTime(
      _location(timezoneId),
      date.year,
      date.month,
      date.day,
    );
  }

  static timezone.TZDateTime at(
    String timezoneId,
    DateTime date,
    TimeOfDay time,
  ) {
    return timezone.TZDateTime(
      _location(timezoneId),
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
  }

  static bool isFuture(
    String timezoneId,
    DateTime date,
    TimeOfDay time, {
    DateTime? now,
  }) {
    return at(
      timezoneId,
      date,
      time,
    ).isAfter(now ?? BookingTimeRules.now(timezoneId));
  }

  static bool isSameDate(DateTime first, DateTime second) {
    return first.year == second.year &&
        first.month == second.month &&
        first.day == second.day;
  }

  static bool isSameTime(TimeOfDay first, TimeOfDay second) {
    return first.hour == second.hour && first.minute == second.minute;
  }

  static List<TimeOfDay> availableSlots({
    required String timezoneId,
    required DateTime date,
    required List<Map<String, dynamic>> branchHours,
    DateTime? now,
  }) {
    final dayName = DateFormat('EEEE').format(date).toUpperCase();
    int openMinute;
    int closeMinute;

    if (branchHours.isEmpty) {
      openMinute = 10 * 60;
      closeMinute = 24 * 60;
    } else {
      Map<String, dynamic>? schedule;
      for (final row in branchHours) {
        if (row['weekday']?.toString().toUpperCase() == dayName) {
          schedule = row;
          break;
        }
      }
      if (schedule == null || schedule['closed'] == true) return [];
      openMinute = _minutesSinceMidnight(schedule['openTime']?.toString());
      closeMinute = _minutesSinceMidnight(schedule['closeTime']?.toString());
    }

    final current = now ?? BookingTimeRules.now(timezoneId);
    final slots = <TimeOfDay>[];
    for (var minute = openMinute; minute + 60 <= closeMinute; minute += 60) {
      final time = TimeOfDay(hour: minute ~/ 60, minute: minute % 60);
      if (at(timezoneId, date, time).isAfter(current)) slots.add(time);
    }
    return slots;
  }

  static String toIso8601String(timezone.TZDateTime value) {
    final offset = value.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final offsetText =
        '$sign${offset.inHours.abs().toString().padLeft(2, '0')}:${(offset.inMinutes.abs() % 60).toString().padLeft(2, '0')}';
    return "${DateFormat("yyyy-MM-dd'T'HH:mm:ss").format(value)}$offsetText";
  }

  static int _minutesSinceMidnight(String? value) {
    if (value == null) {
      throw const FormatException('Branch hours are missing a time');
    }
    final parts = value.split(':');
    if (parts.length < 2) throw FormatException('Invalid branch time: $value');
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null ||
        minute == null ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59) {
      throw FormatException('Invalid branch time: $value');
    }
    return hour * 60 + minute;
  }
}
