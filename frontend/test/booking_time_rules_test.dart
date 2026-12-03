import 'package:dine_master/core/booking/booking_time_rules.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const timezoneId = 'Asia/Kolkata';

  test('today exposes only branch-hour slots later than restaurant time', () {
    final date = DateTime(2026, 12, 3);
    final now = BookingTimeRules.at(
      timezoneId,
      date,
      const TimeOfDay(hour: 11, minute: 30),
    );

    final slots = BookingTimeRules.availableSlots(
      timezoneId: timezoneId,
      date: date,
      now: now,
      branchHours: [
        {
          'weekday': 'THURSDAY',
          'openTime': '10:00:00',
          'closeTime': '14:00:00',
          'closed': false,
        },
      ],
    );

    expect(slots.map((slot) => '${slot.hour}:${slot.minute}'), [
      '12:0',
      '13:0',
    ]);
  });

  test('future dates keep all slots in configured opening hours', () {
    final date = DateTime(2026, 12, 4);
    final now = BookingTimeRules.at(
      timezoneId,
      DateTime(2026, 12, 3),
      const TimeOfDay(hour: 23, minute: 0),
    );

    final slots = BookingTimeRules.availableSlots(
      timezoneId: timezoneId,
      date: date,
      now: now,
      branchHours: [
        {
          'weekday': 'FRIDAY',
          'openTime': '09:30:00',
          'closeTime': '12:30:00',
          'closed': false,
        },
      ],
    );

    expect(slots.map((slot) => '${slot.hour}:${slot.minute}'), [
      '9:30',
      '10:30',
      '11:30',
    ]);
  });

  test('closed branch day has no slots', () {
    final slots = BookingTimeRules.availableSlots(
      timezoneId: timezoneId,
      date: DateTime(2026, 12, 3),
      now: BookingTimeRules.at(
        timezoneId,
        DateTime(2026, 12, 2),
        const TimeOfDay(hour: 12, minute: 0),
      ),
      branchHours: [
        {'weekday': 'THURSDAY', 'closed': true},
      ],
    );

    expect(slots, isEmpty);
  });
}
