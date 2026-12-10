
import 'package:supabase_flutter/supabase_flutter.dart';
import '../supabase_config.dart';

class LibraryIdAdminService {
  final SupabaseClient _client;

  LibraryIdAdminService({SupabaseClient? client})
      : _client = client ?? SupabaseConfig.client;

  static const String _functionName = 'library-attendance-scan';

  Future<String> generateStudentBarcode(String targetUserId) {
    return _generateIdentifier(
      targetUserId: targetUserId,
      identifierType: 'school_barcode',
    );
  }

  Future<String> generateFacultyQrCode(String targetUserId) {
    return _generateIdentifier(
      targetUserId: targetUserId,
      identifierType: 'faculty_qr',
    );
  }

  Future<String> _generateIdentifier({
    required String targetUserId,
    required String identifierType,
  }) async {
    try {
      final response = await _client.functions.invoke(
        _functionName,
        body: {
          'action': 'generate',
          'target_user_id': targetUserId,
          'identifier_type': identifierType,
        },
      );

      final raw = response.data;
      if (raw is! Map) {
        throw Exception('Invalid response from the ID generation service.');
      }

      final data = Map<String, dynamic>.from(raw);

      if (data['success'] != true) {
        throw Exception(
          data['message']?.toString() ??
              'Unable to generate library ID.',
        );
      }

      final identifier = data['identifier']?.toString();

      if (identifier == null || identifier.isEmpty) {
        throw Exception('The generated identifier was not returned.');
      }

      return identifier;
    } on FunctionException catch (error) {
      final details = error.details;
      final serverMessage = details is Map
          ? details['message']?.toString()
          : details?.toString();
      throw Exception(
        'ID generation failed: ${serverMessage ?? error.reasonPhrase ?? error.toString()}',
      );
    } on PostgrestException catch (error) {
      throw Exception('ID generation failed: ${error.message}');
    } catch (error) {
      throw Exception('ID generation failed: $error');
    }
  }
}
