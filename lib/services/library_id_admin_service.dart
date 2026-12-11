import 'package:supabase_flutter/supabase_flutter.dart';
import '../supabase_config.dart';

class LibraryIdAdminService {
  final SupabaseClient _client;

  LibraryIdAdminService({SupabaseClient? client})
    : _client = client ?? SupabaseConfig.client;

  Future<String> generateStudentBarcode(String targetUserId) async {
    try {
      final profile = await _client
          .from('student_profiles')
          .select('student_number')
          .eq('user_id', targetUserId)
          .maybeSingle();

      final studentNumber = profile?['student_number']?.toString().trim() ?? '';
      if (studentNumber.isEmpty) {
        throw Exception(
          'Student ID number is not set for this student. Edit the patron first.',
        );
      }
      return studentNumber;
    } on PostgrestException catch (error) {
      throw Exception('Unable to load Student ID: ${error.message}');
    }
  }

  Future<String> generateFacultyQrCode(String targetUserId) async {
    try {
      final profile = await _client
          .from('faculty_profiles')
          .select('employee_number')
          .eq('user_id', targetUserId)
          .maybeSingle();

      final employeeNumber =
          profile?['employee_number']?.toString().trim() ?? '';
      if (employeeNumber.isEmpty) {
        throw Exception(
          'Employee ID number is not set for this faculty member.',
        );
      }
      return employeeNumber;
    } on PostgrestException catch (error) {
      throw Exception('Unable to load Employee ID: ${error.message}');
    }
  }
}
