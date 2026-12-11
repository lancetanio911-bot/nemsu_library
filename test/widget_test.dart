import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nemsu_library_attendance/main.dart';
import 'package:nemsu_library_attendance/services/library_identifier_service.dart';
import 'package:nemsu_library_attendance/widgets/monthly_attendance_charts.dart';

void main() {
  testWidgets(
    'Web login screen is restricted to Admin and Registrar staff',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        const LibraryAttendanceApp(adminScannerOnly: false),
      );

      expect(find.text('NEMSU Library Attendance'), findsOneWidget);
      expect(
        find.text('Admin & Registrar Staff — Sign in to continue'),
        findsOneWidget,
      );
      expect(find.text('SIGN IN'), findsOneWidget);
      expect(find.text('Email Address'), findsOneWidget);
      expect(find.text("Don't have an account? Register"), findsNothing);
    },
  );

  testWidgets(
    'Mobile scanner login screen restricts to library admins',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        const LibraryAttendanceApp(adminScannerOnly: true),
      );

      expect(find.text('NEMSU Library Attendance'), findsOneWidget);
      expect(
        find.text('Library Admin Scanner — Sign in to continue'),
        findsOneWidget,
      );
      expect(find.text('SIGN IN'), findsOneWidget);
      expect(find.text('Email Address'), findsOneWidget);
      expect(find.text("Don't have an account? Register"), findsNothing);
    },
  );

  test('AttendanceScanResult parses queued and direct scan fields', () {
    final result = AttendanceScanResult.fromJson({
      'success': true,
      'action': 'time_in',
      'status': 'pending',
      'queue_id': 9,
      'identifier_number': '1002911',
      'message': 'Sent to Admin Dashboard for confirmation.',
      'first_name': 'Kaiser',
      'last_name': 'Octobre',
      'role': 'student',
      'attendance_id': 42,
    });

    expect(result.success, isTrue);
    expect(result.action, 'time_in');
    expect(result.status, 'pending');
    expect(result.queueId, '9');
    expect(result.identifierNumber, '1002911');
    expect(result.firstName, 'Kaiser');
    expect(result.lastName, 'Octobre');
    expect(result.role, 'student');
    expect(result.attendanceId, '42');
  });

  testWidgets('MonthlyAttendanceCharts displays chart headers and departments', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MonthlyAttendanceCharts(
              monthLabel: 'December 2026',
              daysInMonth: 31,
              studentDailyCounts: {1: 5, 2: 8},
              facultyDailyCounts: {1: 1, 2: 2},
              departmentItems: [
                DepartmentChartItem(
                  name: 'DCS',
                  studentVisits: 13,
                  facultyVisits: 3,
                  attendancePercent: 12.5,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('Daily Attendance Chart — December 2026'), findsOneWidget);
    expect(find.text('Department / College Comparison'), findsOneWidget);
    expect(find.text('DCS'), findsOneWidget);
  });
}
