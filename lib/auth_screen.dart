import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_config.dart';
import 'admin_dashboard_screen.dart';
import 'admin_scanner_screen.dart';
import 'core/app_colors.dart';
import 'core/ui_helpers.dart';

class AuthScreen extends StatefulWidget {
  final bool? adminScannerOnly;

  const AuthScreen({super.key, this.adminScannerOnly});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  static const bool _envAdminScannerOnly = bool.fromEnvironment(
    'ADMIN_SCANNER_ONLY',
    defaultValue: false,
  );

  final _formKey = GlobalKey<FormState>();

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _isLoading = false;
  bool _restoringSession = false;
  bool _obscurePassword = true;

  bool get _isAdminScannerOnly =>
      widget.adminScannerOnly ?? (_envAdminScannerOnly || !kIsWeb);

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  // =========================================================
  // DISPLAY MESSAGE
  // =========================================================

  void _showMessage(String message) {
    if (!mounted) return;
    showAppMessage(context, message);
  }

  // =========================================================
  // SESSION RESTORATION & ROLE ROUTING
  // =========================================================

  Future<void> _restoreSession() async {
    if (!SupabaseConfig.isInitialized) return;

    final session = SupabaseConfig.client.auth.currentSession;
    if (session == null) return;

    setState(() {
      _restoringSession = true;
    });

    try {
      await _routeAuthenticatedUser(session.user);
    } catch (_) {
      try {
        await SupabaseConfig.client.auth.signOut();
      } catch (_) {}
    } finally {
      if (mounted) {
        setState(() {
          _restoringSession = false;
        });
      }
    }
  }

  Future<void> _routeAuthenticatedUser(User user) async {
    final supabase = SupabaseConfig.client;

    // Retrieve the authenticated user's profile.
    final profile = await supabase
        .from('user_profiles')
        .select('first_name, last_name, role, account_status')
        .eq('id', user.id)
        .maybeSingle();

    if (profile == null) {
      await supabase.auth.signOut();

      throw Exception(
        'Your user profile was not found. Contact the administrator.',
      );
    }

    final role = profile['role'] as String;
    final status = profile['account_status'] as String;

    if (!mounted) return;

    if (role != 'admin' || status != 'active') {
      await supabase.auth.signOut();

      if (!mounted) return;

      _showMessage(
        'Access denied. Only active library administrators or registrar staff may sign in.',
      );
      return;
    }

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => _isAdminScannerOnly
            ? const AdminScannerScreen()
            : const AdminDashboardScreen(),
      ),
    );
  }

  // =========================================================
  // LOGIN
  // =========================================================

  Future<void> _handleLogin() async {
    final supabase = SupabaseConfig.client;

    // Authenticate using email and password.
    final response = await supabase.auth.signInWithPassword(
      email: _emailController.text.trim(),
      password: _passwordController.text,
    );

    final user = response.user;

    if (user == null) {
      throw Exception('Login failed. Please try again.');
    }

    await _routeAuthenticatedUser(user);
  }

  // =========================================================
  // FORM SUBMISSION
  // =========================================================

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
    });

    try {
      await _handleLogin();
    } catch (error) {
      _showMessage('Error: $error');
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  // =========================================================
  // LOGIN UI (ADMIN / REGISTRAR STAFF ONLY)
  // =========================================================

  @override
  Widget build(BuildContext context) {

    if (_restoringSession) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: AppColors.primary),
              SizedBox(height: 16),
              Text(
                'Restoring session...',
                style: TextStyle(color: Colors.grey),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,

      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),

          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),

            child: Card(
              elevation: 3,
              color: Colors.white,

              child: Padding(
                padding: const EdgeInsets.all(28),

                child: Form(
                  key: _formKey,

                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,

                    children: [
                      // APP ICON
                      Icon(
                        _isAdminScannerOnly
                            ? Icons.qr_code_scanner
                            : Icons.local_library,
                        size: 65,
                        color: AppColors.primary,
                      ),

                      const SizedBox(height: 16),

                      // APP NAME
                      const Text(
                        'NEMSU Library Attendance',
                        textAlign: TextAlign.center,

                        style: TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primary,
                        ),
                      ),

                      const SizedBox(height: 8),

                      Text(
                        _isAdminScannerOnly
                            ? 'Library Admin Scanner — Sign in to continue'
                            : 'Admin & Registrar Staff — Sign in to continue',

                        textAlign: TextAlign.center,

                        style: const TextStyle(color: Colors.grey),
                      ),

                      const SizedBox(height: 28),

                      // EMAIL
                      TextFormField(
                        controller: _emailController,

                        keyboardType: TextInputType.emailAddress,

                        decoration: const InputDecoration(
                          labelText: 'Email Address',
                          prefixIcon: Icon(Icons.email_outlined),
                          border: OutlineInputBorder(),
                        ),

                        validator: (value) {
                          if (value == null ||
                              !RegExp(
                                r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                              ).hasMatch(value.trim())) {
                            return 'Enter a valid email address.';
                          }

                          return null;
                        },
                      ),

                      const SizedBox(height: 16),

                      // PASSWORD
                      TextFormField(
                        controller: _passwordController,

                        obscureText: _obscurePassword,

                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outline),

                          border: const OutlineInputBorder(),

                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_off
                                  : Icons.visibility,
                            ),

                            onPressed: () {
                              setState(() {
                                _obscurePassword = !_obscurePassword;
                              });
                            },
                          ),
                        ),

                        validator: (value) {
                          if (value == null || value.length < 8) {
                            return 'Password must have at least 8 characters.';
                          }

                          return null;
                        },
                      ),

                      const SizedBox(height: 24),

                      // SUBMIT BUTTON
                      ElevatedButton(
                        onPressed: _isLoading ? null : _submit,

                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,

                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),

                        child: _isLoading
                            ? const CircularProgressIndicator(
                                color: Colors.white,
                              )
                            : const Text('SIGN IN'),
                      ),

                      const SizedBox(height: 16),

                      // CAMPUS NAME
                      const Text(
                        'NEMSU – Lianga Campus',
                        textAlign: TextAlign.center,

                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
