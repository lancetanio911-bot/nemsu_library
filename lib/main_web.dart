import 'package:flutter/material.dart';

import 'main.dart';
import 'supabase_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  String? configError;
  try {
    await SupabaseConfig.initialize();
  } catch (e) {
    configError = e.toString();
  }

  runApp(
    LibraryAttendanceApp(adminScannerOnly: false, configError: configError),
  );
}
