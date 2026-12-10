import 'package:flutter_test/flutter_test.dart';
import 'package:nemsu_library_attendance/main.dart';
import 'package:nemsu_library_attendance/services/library_identifier_service.dart';

void main() {
  testWidgets(
    'Web login screen allows sign in and registration',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        const LibraryAttendanceApp(adminScannerOnly: false),
      );

      expect(find.text('NEMSU Library Attendance'), findsOneWidget);
      expect(find.text('Sign in to your account'), findsOneWidget);
      expect(find.text('SIGN IN'), findsOneWidget);
      expect(find.text('Email Address'), findsOneWidget);
      expect(find.text("Don't have an account? Register"), findsOneWidget);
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

  test('AttendanceScanResult parses flat and camelCase fields', () {
    final result = AttendanceScanResult.fromJson({
      'success': true,
      'action': 'time_in',
      'message': 'Time-in recorded.',
      'first_name': 'Jane',
      'last_name': 'Doe',
      'role': 'student',
      'attendance_id': 42,
    });

    expect(result.success, isTrue);
    expect(result.action, 'time_in');
    expect(result.message, 'Time-in recorded.');
    expect(result.firstName, 'Jane');
    expect(result.lastName, 'Doe');
    expect(result.role, 'student');
    expect(result.attendanceId, '42');
  });
}
