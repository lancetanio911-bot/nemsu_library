
import 'package:flutter/material.dart';

import 'admin_attendance_screen.dart';
import 'admin_departments_screen.dart';
import 'admin_statistical_report_screen.dart';
import 'admin_rankings_screen.dart';
import 'auth_screen.dart';
import 'supabase_config.dart';
import 'faculty_requests_screen.dart';
import 'library_id_management_screen.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() =>
      _AdminDashboardScreenState();
}

class _AdminDashboardScreenState
    extends State<AdminDashboardScreen> {
  List<Map<String, dynamic>> _pendingStudents = [];

  bool _loading = true;
  String? _error;
  String? _processingUserId;

  @override
  void initState() {
    super.initState();
    _loadPendingStudents();
  }

  // =========================================================
  // DATA HELPERS
  // =========================================================

  Map<String, dynamic>? _embeddedMap(dynamic value) {
    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }

    if (value is List && value.isNotEmpty && value.first is Map) {
      return Map<String, dynamic>.from(value.first);
    }

    return null;
  }

  String _text(
    dynamic value, [
    String fallback = 'Not provided',
  ]) {
    if (value == null || value.toString().trim().isEmpty) {
      return fallback;
    }

    return value.toString();
  }

  String _studentName(Map<String, dynamic> student) {
    final first = _text(student['first_name'], '');
    final last = _text(student['last_name'], '');

    final name = '$first $last'.trim();

    return name.isEmpty ? 'Unnamed student' : name;
  }

  String _formatDate(dynamic value) {
    if (value == null) return 'Unknown';

    final date = DateTime.tryParse(value.toString());

    if (date == null) return 'Unknown';

    final local = date.toLocal();

    return '${local.month}/${local.day}/${local.year}';
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  // =========================================================
  // LOAD PENDING STUDENT ACCOUNTS
  // =========================================================

  Future<void> _loadPendingStudents() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final supabase = SupabaseConfig.client;
      final user = supabase.auth.currentUser;

      if (user == null) {
        throw Exception('No authenticated user. Please sign in.');
      }

      // Verify active administrator status.
      final adminProfile = await supabase
          .from('user_profiles')
          .select('role, account_status')
          .eq('id', user.id)
          .maybeSingle();

      if (adminProfile == null ||
          adminProfile['role'] != 'admin' ||
          adminProfile['account_status'] != 'active') {
        throw Exception(
          'Administrator access is not authorized.',
        );
      }

      // Retrieve pending student accounts that completed their student profile
      // and exclude any pending faculty applicants.
      final response = await supabase
          .from('user_profiles')
          .select('''
            id,
            email,
            first_name,
            last_name,
            created_at,
            student_profiles!inner (
              student_number,
              program,
              year_level,
              section
            ),
            departments (
              department_name
            )
          ''')
          .eq('role', 'student')
          .eq('account_status', 'pending')
          .order('created_at', ascending: false);

      final pendingFacultyRequests = await supabase
          .from('faculty_access_requests')
          .select('user_id')
          .eq('request_status', 'pending');

      final facultyApplicantIds = pendingFacultyRequests
          .map((row) => row['user_id']?.toString())
          .whereType<String>()
          .toSet();

      if (!mounted) return;

      setState(() {
        _pendingStudents = List<Map<String, dynamic>>.from(response)
            .where((s) => !facultyApplicantIds.contains(s['id']?.toString()))
            .toList();
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _error = error.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  // =========================================================
  // REVIEW STUDENT ACCOUNT
  // =========================================================

  Future<void> _reviewStudent(
    Map<String, dynamic> student,
    String decision,
    String notes,
  ) async {
    final studentId = student['id']?.toString();

    if (studentId == null) return;

    setState(() {
      _processingUserId = studentId;
    });

    try {
      // Call the secure PostgreSQL approval function.
      final result = await SupabaseConfig.client.rpc(
        'review_student_account',
        params: {
          'p_student_user_id': studentId,
          'p_decision': decision,
          'p_admin_notes': notes.isEmpty ? null : notes,
        },
      );

      final expectedStatus =
          decision == 'approve' ? 'active' : 'rejected';

      if (result.toString() != expectedStatus) {
        throw Exception('Unexpected review result: $result');
      }

      if (!mounted) return;

      _showMessage(
        decision == 'approve'
            ? 'Student account approved successfully.'
            : 'Student account rejected successfully.',
      );

      await _loadPendingStudents();
    } catch (error) {
      if (!mounted) return;

      _showMessage(
        'Unable to review account: $error',
      );
    } finally {
      if (mounted) {
        setState(() {
          _processingUserId = null;
        });
      }
    }
  }

  // =========================================================
  // STUDENT REVIEW DIALOG
  // =========================================================

  Future<void> _openReviewDialog(
    Map<String, dynamic> student,
  ) async {
    final notesController = TextEditingController();

    final studentProfile =
        _embeddedMap(student['student_profiles']);

    final department =
        _embeddedMap(student['departments']);

    final decision = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Review Student Account'),

          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _detailRow(
                  'Name',
                  _studentName(student),
                ),

                _detailRow(
                  'Email',
                  _text(student['email']),
                ),

                _detailRow(
                  'Student Number',
                  _text(studentProfile?['student_number']),
                ),

                _detailRow(
                  'Program',
                  _text(studentProfile?['program']),
                ),

                _detailRow(
                  'Year Level',
                  _text(studentProfile?['year_level']),
                ),

                _detailRow(
                  'Section',
                  _text(studentProfile?['section']),
                ),

                _detailRow(
                  'College',
                  _text(department?['department_name']),
                ),

                _detailRow(
                  'Registered',
                  _formatDate(student['created_at']),
                ),

                const SizedBox(height: 20),

                const Text(
                  'Administrator Notes',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 8),

                TextField(
                  controller: notesController,
                  maxLines: 3,
                  maxLength: 1000,
                  decoration: const InputDecoration(
                    hintText: 'Enter review notes (optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),

          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
              },
              child: const Text('CANCEL'),
            ),

            OutlinedButton(
              onPressed: () {
                Navigator.pop(dialogContext, 'reject');
              },
              child: const Text('REJECT'),
            ),

            FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext, 'approve');
              },
              child: const Text('APPROVE'),
            ),
          ],
        );
      },
    );

    final notes = notesController.text.trim();

    notesController.dispose();

    if (!mounted || decision == null) return;

    await _reviewStudent(
      student,
      decision,
      notes,
    );
  }

  // =========================================================
  // STUDENT DETAILS
  // =========================================================

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: Colors.grey,
            ),
          ),

          const SizedBox(height: 2),

          Text(
            value,
            style: const TextStyle(
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================
  // STUDENT APPLICATION CARD
  // =========================================================

  Widget _buildStudentCard(
    Map<String, dynamic> student,
  ) {
    final studentProfile =
        _embeddedMap(student['student_profiles']);

    final studentName = _studentName(student);

    final isProcessing =
        _processingUserId == student['id']?.toString();

    return Card(
      margin: const EdgeInsets.only(bottom: 12),

      child: Padding(
        padding: const EdgeInsets.all(12),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,

          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,

              leading: CircleAvatar(
                backgroundColor: const Color(0xFF174A73),

                child: Text(
                  studentName[0].toUpperCase(),
                  style: const TextStyle(
                    color: Colors.white,
                  ),
                ),
              ),

              title: Text(
                studentName,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                ),
              ),

              subtitle: Text(
                _text(student['email']),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),

            const Divider(),

            Text(
              'Student Number: ${_text(studentProfile?['student_number'])}',
            ),

            const SizedBox(height: 5),

            Text(
              'Program: ${_text(studentProfile?['program'])}',
            ),

            const SizedBox(height: 5),

            Text(
              'Year Level: ${_text(studentProfile?['year_level'])}',
            ),

            const SizedBox(height: 12),

            SizedBox(
              width: double.infinity,

              child: FilledButton.icon(
                onPressed: isProcessing
                    ? null
                    : () => _openReviewDialog(student),

                icon: isProcessing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                        ),
                      )
                    : const Icon(
                        Icons.visibility_outlined,
                      ),

                label: Text(
                  isProcessing
                      ? 'PROCESSING...'
                      : 'REVIEW ACCOUNT',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================
  // FACULTY REQUESTS NAVIGATION
  // =========================================================

  Widget _buildFacultyRequestsCard() {
    return Card(
      child: ListTile(
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFE8F1FC),
          child: Icon(
            Icons.school,
            color: Color(0xFF174A73),
          ),
        ),

        title: const Text(
          'Faculty Access Requests',
          style: TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),

        subtitle: const Text(
          'Review and manage faculty applications.',
        ),

        trailing: const Icon(
          Icons.arrow_forward_ios,
          size: 18,
        ),

        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const FacultyRequestsScreen(),
            ),
          );
        },
      ),
    );
  }

  // =========================================================
  // LIBRARY ID MANAGEMENT NAVIGATION
  // =========================================================

  Widget _buildLibraryIdManagementCard() {
    return Card(
      child: ListTile(
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFE8F1FC),
          child: Icon(
            Icons.badge_outlined,
            color: Color(0xFF174A73),
          ),
        ),

        title: const Text(
          'Library ID Management',
          style: TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),

        subtitle: const Text(
          'Generate and print student barcodes and faculty QR codes.',
        ),

        trailing: const Icon(
          Icons.arrow_forward_ios,
          size: 18,
        ),

        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const LibraryIdManagementScreen(),
            ),
          );
        },
      ),
    );
  }

  // =========================================================
  // ATTENDANCE LOGS & DEPARTMENTS NAVIGATION
  // =========================================================

  Widget _buildAttendanceLogsCard() {
    return Card(
      child: ListTile(
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFE8F1FC),
          child: Icon(
            Icons.fact_check_outlined,
            color: Color(0xFF174A73),
          ),
        ),
        title: const Text(
          'Attendance Logs & Reports',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: const Text(
          'View live/historical visits, record manual time-outs, and export CSV/PDF.',
        ),
        trailing: const Icon(Icons.arrow_forward_ios, size: 18),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const AdminAttendanceScreen(),
            ),
          );
        },
      ),
    );
  }

  Widget _buildStatisticalReportCard() {
    return Card(
      child: ListTile(
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFE8F1FC),
          child: Icon(
            Icons.assessment_outlined,
            color: Color(0xFF174A73),
          ),
        ),
        title: const Text(
          'Statistical Report (By Department)',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: const Text(
          'Monthly daily/weekly/monthly totals, daily average, attendance %, printable report.',
        ),
        trailing: const Icon(Icons.arrow_forward_ios, size: 18),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const AdminStatisticalReportScreen(),
            ),
          );
        },
      ),
    );
  }

  Widget _buildRankingsCard() {
    return Card(
      child: ListTile(
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFE8F1FC),
          child: Icon(Icons.emoji_events_outlined, color: Color(0xFF174A73)),
        ),
        title: const Text('Top Visitor Rankings', style: TextStyle(fontWeight: FontWeight.bold)),
        subtitle: const Text('Monthly top student & faculty per department (per time-in). Tie = staff decides.'),
        trailing: const Icon(Icons.arrow_forward_ios, size: 18),
        onTap: () {
          Navigator.push(context, MaterialPageRoute(builder: (_) => const AdminRankingsScreen()));
        },
      ),
    );
  }

  Widget _buildDepartmentsCard() {
    return Card(
      child: ListTile(
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFE8F1FC),
          child: Icon(
            Icons.business_outlined,
            color: Color(0xFF174A73),
          ),
        ),
        title: const Text(
          'Colleges & Programs',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: const Text(
          'Add, edit, or remove colleges and academic programs.',
        ),
        trailing: const Icon(Icons.arrow_forward_ios, size: 18),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const AdminDepartmentsScreen(),
            ),
          );
        },
      ),
    );
  }

  // =========================================================
  // SIGN OUT
  // =========================================================

  Future<void> _signOut() async {
    try {
      await SupabaseConfig.client.auth.signOut();

      if (!mounted) return;

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const AuthScreen()),
        (route) => false,
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Sign out failed: $error'),
        ),
      );
    }
  }

  // =========================================================
  // MAIN DASHBOARD UI
  // =========================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF3F6FA),

      appBar: AppBar(
        title: const Text('Library Admin Dashboard'),

        backgroundColor: const Color(0xFF174A73),
        foregroundColor: Colors.white,

        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _loadPendingStudents,
            icon: const Icon(Icons.refresh),
          ),

          IconButton(
            tooltip: 'Sign out',
            onPressed: _signOut,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),

      body: RefreshIndicator(
        onRefresh: _loadPendingStudents,

        child: ListView(
          padding: const EdgeInsets.all(20),

          children: [
            // DASHBOARD WELCOME
            const Text(
              'Welcome, Library Administrator',

              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: Color(0xFF174A73),
              ),
            ),

            const SizedBox(height: 6),

            const Text(
              'Monitor student and faculty registrations and manage account approvals.',
              style: TextStyle(
                color: Colors.grey,
              ),
            ),

            const SizedBox(height: 22),

            // PENDING STUDENT COUNT
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),

                child: Row(
                  children: [
                    const Icon(
                      Icons.pending_actions,
                      color: Color(0xFF174A73),
                      size: 40,
                    ),

                    const SizedBox(width: 16),

                    const Expanded(
                      child: Text(
                        'Pending Student Accounts',

                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ),

                    Text(
                      '${_pendingStudents.length}',

                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF174A73),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 12),

            // FACULTY REQUESTS NAVIGATION
            _buildFacultyRequestsCard(),

            const SizedBox(height: 12),

            // LIBRARY ID MANAGEMENT NAVIGATION
            _buildLibraryIdManagementCard(),

            const SizedBox(height: 12),

            // ATTENDANCE LOGS & REPORTS NAVIGATION
            _buildAttendanceLogsCard(),

            const SizedBox(height: 12),

            // STATISTICAL REPORT NAVIGATION
            _buildStatisticalReportCard(),

            const SizedBox(height: 12),

            // RANKINGS NAVIGATION
            _buildRankingsCard(),

            const SizedBox(height: 12),

            // COLLEGES & PROGRAMS NAVIGATION
            _buildDepartmentsCard(),

            const SizedBox(height: 24),

            // STUDENT APPLICATIONS HEADER
            const Text(
              'Student Account Applications',

              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 12),

            // LOADING STATE
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(32),

                child: Center(
                  child: CircularProgressIndicator(),
                ),
              )

            // ERROR STATE
            else if (_error != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),

                  child: Column(
                    children: [
                      const Icon(
                        Icons.error_outline,
                        color: Colors.red,
                        size: 40,
                      ),

                      const SizedBox(height: 10),

                      const Text(
                        'Unable to load student accounts.',

                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 8),

                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12,
                        ),
                      ),

                      const SizedBox(height: 12),

                      ElevatedButton(
                        onPressed: _loadPendingStudents,
                        child: const Text('TRY AGAIN'),
                      ),
                    ],
                  ),
                ),
              )

            // EMPTY STATE
            else if (_pendingStudents.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(30),

                  child: Column(
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        color: Colors.green,
                        size: 50,
                      ),

                      SizedBox(height: 12),

                      Text(
                        'No pending student accounts.',

                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      SizedBox(height: 6),

                      Text(
                        'New student applications will appear here.',
                        textAlign: TextAlign.center,

                        style: TextStyle(
                          color: Colors.grey,
                        ),
                      ),
                    ],
                  ),
                ),
              )

            // PENDING STUDENT LIST
            else
              ..._pendingStudents.map(_buildStudentCard),
          ],
        ),
      ),
    );
  }
}
