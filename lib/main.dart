import 'package:flutter/material.dart';
import 'supabase_config.dart';
import 'auth_screen.dart';
import 'core/app_colors.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  String? configError;
  try {
    await SupabaseConfig.initialize();
  } catch (e) {
    configError = e.toString();
  }

  runApp(LibraryAttendanceApp(configError: configError));
}

class LibraryAttendanceApp extends StatelessWidget {
  final bool? adminScannerOnly;
  final String? configError;

  const LibraryAttendanceApp({
    super.key,
    this.adminScannerOnly,
    this.configError,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'NEMSU Library Attendance',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: AppColors.primary),
      ),
      home: configError != null
          ? _ConfigErrorScreen(message: configError!)
          : AuthScreen(adminScannerOnly: adminScannerOnly),
    );
  }
}

class _ConfigErrorScreen extends StatelessWidget {
  final String message;
  const _ConfigErrorScreen({required this.message});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Card(
            margin: const EdgeInsets.all(24),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Supabase setup needed',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Text(message),
                  const SizedBox(height: 16),
                  const Text(
                    'Run with your Supabase project values:',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  const SelectableText(
                    'flutter run -d chrome --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_ANON_KEY',
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Get them from Supabase Dashboard > Project Settings > API (Project URL + anon public key). Then apply migrations in supabase/migrations/ to that project.',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
