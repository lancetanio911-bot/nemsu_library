import 'package:flutter/material.dart';

import 'main.dart';
import 'supabase_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SupabaseConfig.initialize();

  runApp(const LibraryAttendanceApp(adminScannerOnly: false));
}
