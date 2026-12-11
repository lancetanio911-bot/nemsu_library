import 'dart:async';

import 'package:flutter/material.dart';

import 'admin_attendance_screen.dart';
import 'admin_departments_screen.dart';
import 'admin_statistical_report_screen.dart';
import 'admin_rankings_screen.dart';
import 'auth_screen.dart';
import 'supabase_config.dart';
import 'faculty_requests_screen.dart';
import 'library_id_management_screen.dart';
import 'admin_patrons_screen.dart';
import 'core/app_colors.dart';
import 'core/formatters.dart';
import 'core/ui_helpers.dart';
import 'widgets/patron_form_dialog.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  List<Map<String, dynamic>> _pendingStudents = [];
  List<Map<String, dynamic>> _pendingScans = [];
  List<Map<String, dynamic>> _departments = [];
  List<Map<String, dynamic>> _programs = [];
  StreamSubscription<List<Map<String, dynamic>>>? _scanQueueSub;

  int _currentlyInsideCount = 0;
  int _todayVisitsCount = 0;
  int _activePatronsCount = 0;

  bool _loading = true;
  bool _autoConfirmScans = false;
  String? _error;
  String? _processingUserId;
  int? _resolvingScanId;

  @override
  void initState() {
    super.initState();
    _loadDashboardData();
    _subscribeToScanQueue();
  }

  @override
  void dispose() {
    _scanQueueSub?.cancel();
    super.dispose();
  }

  void _subscribeToScanQueue() {
    if (!SupabaseConfig.isInitialized) return;
    try {
      _scanQueueSub = SupabaseConfig.client
          .from('attendance_scan_queue')
          .stream(primaryKey: ['id'])
          .eq('status', 'pending')
          .order('scanned_at', ascending: false)
          .listen(
            (_) => _loadPendingScans(),
            onError: (_) {},
          );
    } catch (_) {
      // Realtime optional if table/publication is not yet applied.
    }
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

  String _text(dynamic value, [String fallback = 'Not provided']) {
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

  String _formatDate(dynamic value) => formatDate(value, fallback: 'Unknown');

  void _showMessage(String message) {
    if (!mounted) return;
    showAppMessage(context, message);
  }

  // =========================================================
  // LOAD DASHBOARD DATA & LIVE SCAN QUEUE
  // =========================================================

  Future<void> _loadPendingScans() async {
    try {
      final supabase = SupabaseConfig.client;
      final queueRows = await supabase
          .from('attendance_scan_queue')
          .select('id, user_id, scanned_code, requested_action, status, scanned_at')
          .eq('status', 'pending')
          .order('scanned_at', ascending: false)
          .limit(30);

      final rows = List<Map<String, dynamic>>.from(queueRows);
      final userIds = rows
          .map((r) => r['user_id']?.toString())
          .whereType<String>()
          .toSet()
          .toList();

      final usersById = <String, Map<String, dynamic>>{};
      if (userIds.isNotEmpty) {
        final profiles = await supabase
            .from('user_profiles')
            .select(
              'id, first_name, middle_name, last_name, role, '
              'departments(department_name), '
              'student_profiles(student_number, program, year_level), '
              'faculty_profiles(employee_number, position)',
            )
            .inFilter('id', userIds);
        for (final p in profiles) {
          final map = Map<String, dynamic>.from(p);
          usersById[map['id'].toString()] = map;
        }
      }

      for (final row in rows) {
        row['patron'] = usersById[row['user_id']?.toString()];
      }

      if (!mounted) return;
      setState(() {
        _pendingScans = rows;
      });

      if (_autoConfirmScans && rows.isNotEmpty) {
        for (final row in rows) {
          final qid = int.tryParse(row['id']?.toString() ?? '');
          if (qid != null && _resolvingScanId == null) {
            await _resolveScan(qid, 'confirm', silent: true);
          }
        }
      }
    } catch (_) {
      // Table may not exist yet if migration hasn't been applied.
    }
  }

  Future<void> _resolveScan(
    int queueId,
    String decision, {
    bool silent = false,
  }) async {
    if (!mounted) return;
    setState(() => _resolvingScanId = queueId);
    try {
      final res = await SupabaseConfig.client.rpc(
        'resolve_attendance_scan',
        params: {'p_queue_id': queueId, 'p_decision': decision},
      );
      if (!mounted) return;
      if (!silent) {
        final action = (res is Map ? res['action'] : null)?.toString();
        _showMessage(
          decision == 'confirm'
              ? 'Confirmed ${action == 'time_out' ? 'Time-Out' : 'Time-In'}.'
              : 'Scan rejected.',
        );
      }
      await Future.wait([_loadPendingScans(), _loadDashboardCounts()]);
    } catch (e) {
      if (!silent) _showMessage('Unable to process scan: $e');
    } finally {
      if (mounted) setState(() => _resolvingScanId = null);
    }
  }

  Future<void> _loadDashboardCounts() async {
    try {
      final supabase = SupabaseConfig.client;
      final now = DateTime.now();
      final todayStr =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

      final insideRes = await supabase
          .from('attendance')
          .select('id')
          .eq('attendance_status', 'inside');
      final todayRes = await supabase
          .from('attendance')
          .select('id')
          .eq('visit_date', todayStr)
          .neq('attendance_status', 'voided');
      final patronsRes = await supabase
          .from('user_profiles')
          .select('id')
          .inFilter('role', ['student', 'faculty'])
          .eq('account_status', 'active');

      if (!mounted) return;
      setState(() {
        _currentlyInsideCount = (insideRes as List).length;
        _todayVisitsCount = (todayRes as List).length;
        _activePatronsCount = (patronsRes as List).length;
      });
    } catch (_) {}
  }

  Future<void> _loadDashboardData() async {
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
        throw Exception('Administrator access is not authorized.');
      }

      final deptRes = await supabase
          .from('departments')
          .select('id, department_name')
          .order('department_name');
      final progRes = await supabase
          .from('programs')
          .select('id, college_id, program_name')
          .order('program_name');

      // Retrieve pending student accounts that completed their student profile
      // and exclude any pending faculty applicants.
      final response = await supabase
          .from('user_profiles')
          .select('''
            id,
            email,
            username,
            first_name,
            middle_name,
            last_name,
            contact_number,
            created_at,
            student_profiles!inner (
              student_number,
              program,
              year_level,
              section,
              nickname,
              gender,
              date_of_birth,
              home_address,
              emergency_contact_name,
              emergency_contact_number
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
        _departments = List<Map<String, dynamic>>.from(deptRes);
        _programs = List<Map<String, dynamic>>.from(progRes);
        _pendingStudents = List<Map<String, dynamic>>.from(response)
            .where((s) => !facultyApplicantIds.contains(s['id']?.toString()))
            .toList();
      });

      await Future.wait([_loadPendingScans(), _loadDashboardCounts()]);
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

  Future<void> _openAddPatronDialog() async {
    final saved = await PatronFormDialog.show(
      context,
      departments: _departments,
      programs: _programs,
    );
    if (saved) {
      _showMessage('Patron added successfully.');
      await _loadDashboardCounts();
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

      final expectedStatus = decision == 'approve' ? 'active' : 'rejected';

      if (result.toString() != expectedStatus) {
        throw Exception('Unexpected review result: $result');
      }

      if (!mounted) return;

      _showMessage(
        decision == 'approve'
            ? 'Student account approved successfully.'
            : 'Student account rejected successfully.',
      );

      await _loadDashboardData();
    } catch (error) {
      if (!mounted) return;

      _showMessage('Unable to review account: $error');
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

  Future<void> _openReviewDialog(Map<String, dynamic> student) async {
    final notesController = TextEditingController();

    final studentProfile = _embeddedMap(student['student_profiles']);

    final department = _embeddedMap(student['departments']);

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
                _detailRow('Name', _studentName(student)),
                _detailRow('Middle Name', _text(student['middle_name'])),
                _detailRow('Nickname', _text(studentProfile?['nickname'])),
                _detailRow('Username', _text(student['username'])),
                _detailRow('Email', _text(student['email'])),
                _detailRow('Cell No.', _text(student['contact_number'])),
                _detailRow('Gender', _text(studentProfile?['gender'])),
                _detailRow(
                  'Birth Date',
                  _formatDate(studentProfile?['date_of_birth']),
                ),
                _detailRow('Address', _text(studentProfile?['home_address'])),
                _detailRow(
                  'Student ID',
                  _text(studentProfile?['student_number']),
                ),
                _detailRow('Course', _text(studentProfile?['program'])),
                _detailRow('Year Level', _text(studentProfile?['year_level'])),
                _detailRow('College', _text(department?['department_name'])),
                _detailRow(
                  'Contact Person',
                  _text(studentProfile?['emergency_contact_name']),
                ),
                _detailRow(
                  'Contact Person Cell No.',
                  _text(studentProfile?['emergency_contact_number']),
                ),
                _detailRow('Registered', _formatDate(student['created_at'])),

                const SizedBox(height: 20),

                const Text(
                  'Administrator Notes',
                  style: TextStyle(fontWeight: FontWeight.bold),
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

    await _reviewStudent(student, decision, notes);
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
          Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey)),

          const SizedBox(height: 2),

          Text(value, style: const TextStyle(fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  // =========================================================
  // STUDENT APPLICATION CARD
  // =========================================================

  Widget _buildStudentCard(Map<String, dynamic> student) {
    final studentProfile = _embeddedMap(student['student_profiles']);

    final studentName = _studentName(student);

    final isProcessing = _processingUserId == student['id']?.toString();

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
                backgroundColor: AppColors.primary,

                child: Text(
                  studentName[0].toUpperCase(),
                  style: const TextStyle(color: Colors.white),
                ),
              ),

              title: Text(
                studentName,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),

              subtitle: Text(
                _text(student['email']),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),

            const Divider(),

            Text('Student Number: ${_text(studentProfile?['student_number'])}'),

            const SizedBox(height: 5),

            Text('Program: ${_text(studentProfile?['program'])}'),

            const SizedBox(height: 5),

            Text('Year Level: ${_text(studentProfile?['year_level'])}'),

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
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.visibility_outlined),

                label: Text(isProcessing ? 'PROCESSING...' : 'REVIEW ACCOUNT'),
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
          backgroundColor: AppColors.accent,
          child: Icon(Icons.school, color: AppColors.primary),
        ),

        title: const Text(
          'Faculty Access Requests',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),

        subtitle: const Text('Review and manage faculty applications.'),

        trailing: const Icon(Icons.arrow_forward_ios, size: 18),

        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const FacultyRequestsScreen()),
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
          backgroundColor: AppColors.accent,
          child: Icon(Icons.badge_outlined, color: AppColors.primary),
        ),

        title: const Text(
          'Library ID Management',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),

        subtitle: const Text(
          'Generate and print student barcodes and faculty QR codes.',
        ),

        trailing: const Icon(Icons.arrow_forward_ios, size: 18),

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
  // PATRON MANAGEMENT NAVIGATION
  // =========================================================

  Widget _buildPatronsCard() {
    return Card(
      child: ListTile(
        leading: const CircleAvatar(
          backgroundColor: AppColors.accent,
          child: Icon(Icons.groups_outlined, color: AppColors.primary),
        ),

        title: const Text(
          'Patron Management',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),

        subtitle: const Text(
          'View students and faculty, update contact/college, suspend or reactivate accounts.',
        ),

        trailing: const Icon(Icons.arrow_forward_ios, size: 18),

        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AdminPatronsScreen()),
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
          backgroundColor: AppColors.accent,
          child: Icon(Icons.fact_check_outlined, color: AppColors.primary),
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
            MaterialPageRoute(builder: (_) => const AdminAttendanceScreen()),
          );
        },
      ),
    );
  }

  Widget _buildStatisticalReportCard() {
    return Card(
      child: ListTile(
        leading: const CircleAvatar(
          backgroundColor: AppColors.accent,
          child: Icon(Icons.assessment_outlined, color: AppColors.primary),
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
          backgroundColor: AppColors.accent,
          child: Icon(Icons.emoji_events_outlined, color: AppColors.primary),
        ),
        title: const Text(
          'Top Visitor Rankings',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: const Text(
          'Top student & faculty per department for a chosen period (per time-in). Tie = staff decides.',
        ),
        trailing: const Icon(Icons.arrow_forward_ios, size: 18),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AdminRankingsScreen()),
          );
        },
      ),
    );
  }

  Widget _buildDepartmentsCard() {
    return Card(
      child: ListTile(
        leading: const CircleAvatar(
          backgroundColor: AppColors.accent,
          child: Icon(Icons.business_outlined, color: AppColors.primary),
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
            MaterialPageRoute(builder: (_) => const AdminDepartmentsScreen()),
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

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Sign out failed: $error')));
    }
  }

  Widget _buildLiveScanQueueCard() {
    return Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.qr_code_scanner, color: AppColors.primary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Live Mobile Scan Confirmations',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                if (_pendingScans.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.orange.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${_pendingScans.length} PENDING',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Colors.deepOrange,
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: 'Check for scans',
                  onPressed: _loadPendingScans,
                  icon: const Icon(Icons.refresh, size: 20),
                ),
              ],
            ),
            Row(
              children: [
                Switch(
                  value: _autoConfirmScans,
                  onChanged: (v) async {
                    setState(() => _autoConfirmScans = v);
                    if (v) await _loadPendingScans();
                  },
                ),
                const Expanded(
                  child: Text(
                    'Auto-confirm incoming scans from mobile scanner',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
              ],
            ),
            const Divider(),
            if (_pendingScans.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Waiting for scans from the mobile scanner app. When a barcode or QR code is scanned, it will appear here for confirmation.',
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                ),
              )
            else
              ..._pendingScans.map((scan) {
                final qid = int.tryParse(scan['id']?.toString() ?? '') ?? 0;
                final patron = scan['patron'] as Map<String, dynamic>?;
                final role = patron?['role']?.toString() ?? 'patron';
                final sp = _embeddedMap(patron?['student_profiles']);
                final fp = _embeddedMap(patron?['faculty_profiles']);
                final dept = _embeddedMap(patron?['departments']);
                final idNum = role == 'student'
                    ? _text(sp?['student_number'], scan['scanned_code'] ?? '')
                    : _text(fp?['employee_number'], scan['scanned_code'] ?? '');
                final action = scan['requested_action']?.toString() ?? 'time_in';
                final isTimeOut = action == 'time_out';
                final isResolving = _resolvingScanId == qid;

                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.accent.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isTimeOut ? Colors.orange : AppColors.primary,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              patron != null
                                  ? _studentName(patron)
                                  : 'Scanned ID: ${scan['scanned_code']}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: isTimeOut ? Colors.orange : Colors.green,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              isTimeOut ? 'TIME-OUT' : 'TIME-IN',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${role.toUpperCase()}  •  ID: $idNum'
                        '${sp?['program'] != null ? '  •  ${sp!['program']}' : ''}'
                        '${dept?['department_name'] != null ? '  •  ${dept!['department_name']}' : ''}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      Text(
                        'Scanned: ${formatDateTime(scan['scanned_at'])}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.grey,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: isResolving
                                  ? null
                                  : () => _resolveScan(qid, 'reject'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.red,
                              ),
                              icon: const Icon(Icons.close, size: 18),
                              label: const Text('REJECT'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: isResolving
                                  ? null
                                  : () => _resolveScan(qid, 'confirm'),
                              style: FilledButton.styleFrom(
                                backgroundColor: isTimeOut
                                    ? Colors.orange.shade700
                                    : Colors.green.shade700,
                              ),
                              icon: isResolving
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.check, size: 18),
                              label: Text(
                                isTimeOut ? 'CONFIRM OUT' : 'CONFIRM IN',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickAddPatronCard() {
    return Card(
      color: AppColors.accent,
      child: ListTile(
        leading: const CircleAvatar(
          backgroundColor: AppColors.primary,
          child: Icon(Icons.person_add_alt_1, color: Colors.white),
        ),
        title: const Text(
          'Add New Student / Faculty (Patron Form)',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: const Text(
          'Encode NEMSU Library Patron Information Form (FM-LIBS-001) without setting passwords.',
        ),
        trailing: const Icon(Icons.arrow_forward_ios, size: 18),
        onTap: _openAddPatronDialog,
      ),
    );
  }

  Widget _quickStatTile(String label, int value, IconData icon, Color color) {
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(height: 6),
              Text(
                '$value',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primary,
                ),
              ),
              Text(
                label,
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // =========================================================
  // MAIN DASHBOARD UI
  // =========================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,

      appBar: AppBar(
        title: const Text('Library Admin Dashboard'),

        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,

        actions: [
          IconButton(
            tooltip: 'Add Patron',
            onPressed: _loading ? null : _openAddPatronDialog,
            icon: const Icon(Icons.person_add_alt_1),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _loadDashboardData,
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
        onRefresh: _loadDashboardData,

        child: ListView(
          padding: const EdgeInsets.all(20),

          children: [
            // DASHBOARD WELCOME
            const Text(
              'Welcome, Library Administrator / Registrar',

              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: AppColors.primary,
              ),
            ),

            const SizedBox(height: 6),

            const Text(
              'Confirm mobile scans in real time, encode patrons, generate Student ID barcodes, and view monthly statistical charts.',
              style: TextStyle(color: Colors.grey),
            ),

            const SizedBox(height: 16),

            Row(
              children: [
                _quickStatTile(
                  'Currently Inside',
                  _currentlyInsideCount,
                  Icons.login,
                  Colors.blue,
                ),
                const SizedBox(width: 8),
                _quickStatTile(
                  "Today's Visits",
                  _todayVisitsCount,
                  Icons.today,
                  Colors.green,
                ),
                const SizedBox(width: 8),
                _quickStatTile(
                  'Active Patrons',
                  _activePatronsCount,
                  Icons.groups,
                  AppColors.primary,
                ),
              ],
            ),

            const SizedBox(height: 12),

            // LIVE SCAN CONFIRMATIONS FROM MOBILE APP
            _buildLiveScanQueueCard(),

            const SizedBox(height: 12),

            // QUICK ADD PATRON (FM-LIBS-001)
            _buildQuickAddPatronCard(),

            const SizedBox(height: 12),

            if (_pendingStudents.isNotEmpty) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.pending_actions,
                        color: AppColors.primary,
                        size: 32,
                      ),
                      const SizedBox(width: 14),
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
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],

            // FACULTY REQUESTS NAVIGATION
            _buildFacultyRequestsCard(),

            const SizedBox(height: 12),

            // LIBRARY ID MANAGEMENT NAVIGATION
            _buildLibraryIdManagementCard(),

            const SizedBox(height: 12),

            // PATRON MANAGEMENT NAVIGATION
            _buildPatronsCard(),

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

            // STUDENT APPLICATIONS HEADER (only shown if any legacy pending items exist)
            if (_pendingStudents.isNotEmpty || _loading || _error != null) ...[
              const Text(
                'Pending Account Approvals',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
            ],

            // LOADING STATE
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(32),

                child: Center(child: CircularProgressIndicator()),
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

                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),

                      const SizedBox(height: 8),

                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 12),
                      ),

                      const SizedBox(height: 12),

                      ElevatedButton(
                        onPressed: _loadDashboardData,
                        child: const Text('TRY AGAIN'),
                      ),
                    ],
                  ),
                ),
              )
            // PENDING STUDENT LIST
            else if (_pendingStudents.isNotEmpty)
              ..._pendingStudents.map(_buildStudentCard),
          ],
        ),
      ),
    );
  }
}
