
import 'package:supabase_flutter/supabase_flutter.dart';

import '../supabase_config.dart';

class AttendanceScanResult {
  final bool success;
  final String action;
  final String message;
  final String? firstName;
  final String? lastName;
  final String? role;
  final String? attendanceId;

  const AttendanceScanResult({
    required this.success,
    required this.action,
    required this.message,
    this.firstName,
    this.lastName,
    this.role,
    this.attendanceId,
  });

  factory AttendanceScanResult.fromJson(Map<String, dynamic> json) {
    String? readString(List<String> keys) {
      for (final key in keys) {
        final value = json[key];
        if (value is String && value.isNotEmpty) {
          return value;
        }
        if (value is num) {
          return value.toString();
        }
      }
      return null;
    }

    return AttendanceScanResult(
      success: json['success'] == true,
      action: readString(['action', 'scan_action']) ?? 'unknown',
      message: readString(['message', 'error']) ??
          'The scan request was processed.',
      firstName: readString(['first_name', 'firstName']),
      lastName: readString(['last_name', 'lastName']),
      role: readString(['role']),
      attendanceId: readString(['attendance_id', 'attendanceId']),
    );
  }
}

class LibraryIdentifierService {
  final SupabaseClient _client;

  LibraryIdentifierService({SupabaseClient? client})
      : _client = client ?? SupabaseConfig.client;

  static const String _functionName = 'library-attendance-scan';

  Future<AttendanceScanResult> processScan(String identifier) async {
    if (identifier.trim().isEmpty) {
      throw Exception('The scanned identifier is empty.');
    }

    final response = await _client.functions.invoke(
      _functionName,
      body: {
        'action': 'scan',
        'identifier': identifier.trim(),
      },
    );

    final data = response.data;

    if (data is! Map) {
      throw Exception('Invalid response from the attendance service.');
    }

    final responseMap = Map<String, dynamic>.from(data);

    // Support responses where the scan result is nested.
    final nested = responseMap['result'] ?? responseMap['data'];

    final resultMap = nested is Map
        ? Map<String, dynamic>.from(nested)
        : responseMap;

    if (resultMap['success'] == null &&
        responseMap['success'] == true) {
      resultMap['success'] = true;
    }

    return AttendanceScanResult.fromJson(resultMap);
  }
}
