
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_config.dart';
import 'student_profile_screen.dart';
import 'admin_dashboard_screen.dart';
import 'admin_scanner_screen.dart';
import 'student_dashboard_screen.dart';
import 'faculty_request_screen.dart';
import 'faculty_dashboard_screen.dart';

class AuthScreen extends StatefulWidget {
  final bool? adminScannerOnly;

  const AuthScreen({
    super.key,
    this.adminScannerOnly,
  });

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  static const bool _envAdminScannerOnly =
      bool.fromEnvironment('ADMIN_SCANNER_ONLY', defaultValue: false);

  final _formKey = GlobalKey<FormState>();

  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _isLogin = true;
  bool _isLoading = false;
  bool _restoringSession = false;
  bool _obscurePassword = true;

  // Requested registration type, not an assigned database role.
  String _requestedAccountType = 'student';

  bool get _isAdminScannerOnly =>
      widget.adminScannerOnly ?? (_envAdminScannerOnly || !kIsWeb);

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();

    super.dispose();
  }

  // =========================================================
  // DISPLAY MESSAGE
  // =========================================================

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
      ),
    );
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
        .select(
          'first_name, last_name, role, account_status',
        )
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

    // Mobile scanner app is strictly restricted to active administrators.
    if (_isAdminScannerOnly) {
      if (role != 'admin' || status != 'active') {
        await supabase.auth.signOut();

        if (!mounted) return;

        _showMessage(
          'Access denied. The mobile scanner app is restricted to active library administrators.',
        );
        return;
      }

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => const AdminScannerScreen(),
        ),
      );
      return;
    }

    // =======================================================
    // PENDING ACCOUNTS (WEB)
    // =======================================================

    if (status == 'pending') {
      if (role == 'student') {
        // Check whether the student has completed their profile.
        final studentProfile = await supabase
            .from('student_profiles')
            .select('user_id')
            .eq('user_id', user.id)
            .maybeSingle();

        if (!mounted) return;

        // Faculty applicants initially receive the default
        // student role. This metadata only identifies the
        // requested application type.
        final requestedType =
            user.userMetadata?['requested_account_type']
                ?.toString();

        if (requestedType == 'faculty' &&
            studentProfile == null) {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (_) => const FacultyRequestScreen(),
            ),
          );

          return;
        }

        if (studentProfile == null) {
          // Student has not completed academic information.
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (_) => const StudentProfileScreen(),
            ),
          );
        } else {
          // Student profile exists but approval is pending.
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (_) => const AccountStatusScreen(
                role: 'student',
                accountStatus: 'pending',
              ),
            ),
          );
        }
      } else {
        // Other pending account types.
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => AccountStatusScreen(
              role: role,
              accountStatus: status,
            ),
          ),
        );
      }

      return;
    }

    // =======================================================
    // REJECTED OR SUSPENDED ACCOUNTS
    // =======================================================

    if (status != 'active') {
      await supabase.auth.signOut();

      if (!mounted) return;

      _showMessage(
        'Your account is $status. Contact the library administrator.',
      );

      return;
    }

    // =======================================================
    // ACTIVE ACCOUNT DASHBOARD ROUTING (WEB)
    // =======================================================

    if (!mounted) return;

    // ADMINISTRATOR DASHBOARD
    if (role == 'admin') {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => const AdminDashboardScreen(),
        ),
      );

      return;
    }

    // STUDENT DASHBOARD
    if (role == 'student') {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => const StudentDashboardScreen(),
        ),
      );

      return;
    }

    // FACULTY DASHBOARD
    if (role == 'faculty') {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => const FacultyDashboardScreen(),
        ),
      );

      return;
    }

    // OTHER ACTIVE ROLES
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => AccountStatusScreen(
          role: role,
          accountStatus: status,
        ),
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
  // REGISTRATION
  // =========================================================

  Future<void> _handleRegistration() async {
    if (_isAdminScannerOnly) {
      throw Exception(
        'Registration is only available on the web application.',
      );
    }

    final requestedType = _requestedAccountType;

    final response = await SupabaseConfig.client.auth.signUp(
      email: _emailController.text.trim(),
      password: _passwordController.text,
      emailRedirectTo: Uri.base.origin,
      data: {
        'first_name': _firstNameController.text.trim(),
        'last_name': _lastNameController.text.trim(),

        // Application preference only.
        // The actual database role remains student
        // until the administrator approves a faculty request.
        'requested_account_type': requestedType,
      },
    );

    if (response.user == null) {
      throw Exception('Registration could not be completed.');
    }

    if (!mounted) return;

    setState(() {
      _isLogin = true;
      _requestedAccountType = 'student';

      _passwordController.clear();
      _confirmPasswordController.clear();
    });

    if (response.session != null) {
      // This occurs when email confirmation is disabled.

      if (requestedType == 'faculty') {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => const FacultyRequestScreen(),
          ),
        );
      } else {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => const StudentProfileScreen(),
          ),
        );
      }
    } else {
      _showMessage(
        requestedType == 'faculty'
            ? 'Faculty account registration successful! Confirm your email, then sign in to submit your faculty application.'
            : 'Registration successful! Confirm your email, then sign in to complete your student profile.',
      );
    }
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
      if (_isLogin || _isAdminScannerOnly) {
        await _handleLogin();
      } else {
        await _handleRegistration();
      }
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
  // LOGIN AND REGISTRATION UI
  // =========================================================

  @override
  Widget build(BuildContext context) {
    final isLoginView = _isLogin || _isAdminScannerOnly;

    if (_restoringSession) {
      return const Scaffold(
        backgroundColor: Color(0xFFF3F6FA),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(
                color: Color(0xFF174A73),
              ),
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
      backgroundColor: const Color(0xFFF3F6FA),

      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),

          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: 430,
            ),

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
                        color: const Color(0xFF174A73),
                      ),

                      const SizedBox(height: 16),

                      // APP NAME
                      const Text(
                        'NEMSU Library Attendance',
                        textAlign: TextAlign.center,

                        style: TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF174A73),
                        ),
                      ),

                      const SizedBox(height: 8),

                      Text(
                        _isAdminScannerOnly
                            ? 'Library Admin Scanner — Sign in to continue'
                            : isLoginView
                                ? 'Sign in to your account'
                                : 'Create your account',

                        textAlign: TextAlign.center,

                        style: const TextStyle(
                          color: Colors.grey,
                        ),
                      ),

                      const SizedBox(height: 28),

                      // ACCOUNT TYPE
                      if (!isLoginView) ...[
                        DropdownButtonFormField<String>(
                          initialValue: _requestedAccountType,

                          decoration: const InputDecoration(
                            labelText: 'Account Type',
                            prefixIcon: Icon(Icons.person_outline),
                            border: OutlineInputBorder(),
                          ),

                          items: const [
                            DropdownMenuItem(
                              value: 'student',
                              child: Text('Student'),
                            ),

                            DropdownMenuItem(
                              value: 'faculty',
                              child: Text('Faculty Member'),
                            ),
                          ],

                          onChanged: _isLoading
                              ? null
                              : (value) {
                                  if (value != null) {
                                    setState(() {
                                      _requestedAccountType = value;
                                    });
                                  }
                                },
                        ),

                        const SizedBox(height: 8),

                        Text(
                          _requestedAccountType == 'faculty'
                              ? 'Faculty applicants must submit their employee information and wait for administrator verification.'
                              : 'Students must complete their academic information and wait for administrator approval.',

                          style: const TextStyle(
                            color: Colors.grey,
                            fontSize: 12,
                            height: 1.4,
                          ),
                        ),

                        const SizedBox(height: 20),

                        // FIRST NAME
                        TextFormField(
                          controller: _firstNameController,

                          decoration: const InputDecoration(
                            labelText: 'First Name',
                            prefixIcon: Icon(Icons.person_outline),
                            border: OutlineInputBorder(),
                          ),

                          validator: (value) {
                            if (value == null ||
                                value.trim().isEmpty) {
                              return 'Enter your first name.';
                            }

                            return null;
                          },
                        ),

                        const SizedBox(height: 16),

                        // LAST NAME
                        TextFormField(
                          controller: _lastNameController,

                          decoration: const InputDecoration(
                            labelText: 'Last Name',
                            prefixIcon: Icon(Icons.person_outline),
                            border: OutlineInputBorder(),
                          ),

                          validator: (value) {
                            if (value == null ||
                                value.trim().isEmpty) {
                              return 'Enter your last name.';
                            }

                            return null;
                          },
                        ),

                        const SizedBox(height: 16),
                      ],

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
                                _obscurePassword =
                                    !_obscurePassword;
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

                      // CONFIRM PASSWORD
                      if (!isLoginView) ...[
                        const SizedBox(height: 16),

                        TextFormField(
                          controller: _confirmPasswordController,

                          obscureText: true,

                          decoration: const InputDecoration(
                            labelText: 'Confirm Password',
                            prefixIcon: Icon(Icons.lock_outline),
                            border: OutlineInputBorder(),
                          ),

                          validator: (value) {
                            if (value != _passwordController.text) {
                              return 'Passwords do not match.';
                            }

                            return null;
                          },
                        ),
                      ],

                      const SizedBox(height: 24),

                      // SUBMIT BUTTON
                      ElevatedButton(
                        onPressed: _isLoading ? null : _submit,

                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF174A73),
                          foregroundColor: Colors.white,

                          padding: const EdgeInsets.symmetric(
                            vertical: 16,
                          ),
                        ),

                        child: _isLoading
                            ? const CircularProgressIndicator(
                                color: Colors.white,
                              )
                            : Text(
                                isLoginView
                                    ? 'SIGN IN'
                                    : 'CREATE ACCOUNT',
                              ),
                      ),

                      if (!_isAdminScannerOnly) ...[
                        const SizedBox(height: 16),

                        // SWITCH LOGIN / REGISTRATION
                        TextButton(
                          onPressed: _isLoading
                              ? null
                              : () {
                                  setState(() {
                                    _isLogin = !_isLogin;
                                    _requestedAccountType = 'student';

                                    _formKey.currentState?.reset();
                                  });
                                },

                          child: Text(
                            isLoginView
                                ? "Don't have an account? Register"
                                : 'Already have an account? Sign In',
                          ),
                        ),
                      ],

                      const SizedBox(height: 8),

                      // CAMPUS NAME
                      const Text(
                        'NEMSU – Lianga Campus',
                        textAlign: TextAlign.center,

                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                        ),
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
