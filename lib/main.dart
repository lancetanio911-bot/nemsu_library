
import 'package:flutter/material.dart';
import 'supabase_config.dart';
import 'auth_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SupabaseConfig.initialize();

  runApp(const LibraryAttendanceApp());
}

class LibraryAttendanceApp extends StatelessWidget {
  final bool? adminScannerOnly;

  const LibraryAttendanceApp({
    super.key,
    this.adminScannerOnly,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'NEMSU Library Attendance',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF174A73),
        ),
      ),
      home: AuthScreen(adminScannerOnly: adminScannerOnly),
    );
  }
}
