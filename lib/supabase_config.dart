
import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseConfig {
  static const String projectUrl =
      String.fromEnvironment('SUPABASE_URL');

  static const String publishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  static Future<void> initialize() async {
    if (projectUrl.isEmpty || publishableKey.isEmpty) {
      throw Exception(
        'Supabase URL or Publishable Key is missing.',
      );
    }

    await Supabase.initialize(
      url: projectUrl,
      publishableKey: publishableKey,
    );
  }

  static bool get isInitialized {
    try {
      Supabase.instance.client;
      return true;
    } catch (_) {
      return false;
    }
  }

  static SupabaseClient get client =>
      Supabase.instance.client;
}
