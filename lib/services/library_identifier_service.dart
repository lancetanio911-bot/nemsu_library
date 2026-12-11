import 'package:supabase_flutter/supabase_flutter.dart';

import '../supabase_config.dart';

class AttendanceScanResult {
  final bool success;
  final String action;
  final String status;
  final String message;
  final String? firstName;
  final String? lastName;
  final String? role;
  final String? attendanceId;
  final String? queueId;
  final String? identifierNumber;

  const AttendanceScanResult({
    required this.success,
    required this.action,
    this.status = '',
    required this.message,
    this.firstName,
    this.lastName,
    this.role,
    this.attendanceId,
    this.queueId,
    this.identifierNumber,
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
      status: readString(['status']) ?? '',
      message:
          readString(['message', 'error']) ?? 'The scan request was processed.',
      firstName: readString(['first_name', 'firstName']),
      lastName: readString(['last_name', 'lastName']),
      role: readString(['role']),
      attendanceId: readString(['attendance_id', 'attendanceId']),
      queueId: readString(['queue_id', 'queueId']),
      identifierNumber: readString(['identifier_number', 'identifierNumber']),
    );
  }
}

class LibraryIdentifierService {
  final SupabaseClient _client;

  LibraryIdentifierService({SupabaseClient? client})
    : _client = client ?? SupabaseConfig.client;

  Future<AttendanceScanResult> processScan(
    String identifier, {
    String? requestedAction,
  }) async {
    final trimmed = identifier.trim();
    if (trimmed.isEmpty) {
      throw Exception('The scanned identifier is empty.');
    }

    final data = await _client.rpc(
      'submit_attendance_scan',
      params: {
        'p_scanned_code': trimmed,
        'p_requested_action': ?requestedAction,
      },
    );

    if (data is! Map) {
      throw Exception('Invalid response from the attendance service.');
    }

    final responseMap = Map<String, dynamic>.from(data);
    final nested = responseMap['result'] ?? responseMap['data'];

    final resultMap = nested is Map
        ? Map<String, dynamic>.from(nested)
        : responseMap;

    if (resultMap['success'] == null && responseMap['success'] == true) {
      resultMap['success'] = true;
    }

    return AttendanceScanResult.fromJson(resultMap);
  }
}
