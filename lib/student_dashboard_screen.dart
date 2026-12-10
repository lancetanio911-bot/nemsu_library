
import 'package:flutter/material.dart';

import 'auth_screen.dart';
import 'supabase_config.dart';

class StudentDashboardScreen extends StatefulWidget {
  const StudentDashboardScreen({super.key});

  @override
  State<StudentDashboardScreen> createState() =>
      _StudentDashboardScreenState();
}

class _StudentDashboardScreenState
    extends State<StudentDashboardScreen> {
  Map<String, dynamic>? _userProfile;
  Map<String, dynamic>? _studentProfile;

  List<Map<String, dynamic>> _attendance = [];
  List<Map<String, dynamic>> _notifications = [];
  Map<String, dynamic>? _libraryIdApplication;

  bool _loading = true;
  String? _error;
  String? _markingNotificationId;

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  // =========================================================
  // DATA HELPERS
  // =========================================================

  String _displayText(
    dynamic value, [
    String fallback = 'Not provided',
  ]) {
    if (value == null || value.toString().trim().isEmpty) {
      return fallback;
    }

    return value.toString();
  }

  Map<String, dynamic>? _embeddedMap(dynamic value) {
    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }

    if (value is List && value.isNotEmpty && value.first is Map) {
      return Map<String, dynamic>.from(value.first);
    }

    return null;
  }

  String get _departmentName {
    final department =
        _embeddedMap(_userProfile?['departments']);

    return _displayText(department?['department_name']);
  }

  String get _studentName {
    final firstName =
        _displayText(_userProfile?['first_name'], '');

    final lastName =
        _displayText(_userProfile?['last_name'], '');

    final name = '$firstName $lastName'.trim();

    return name.isEmpty ? 'Student' : name;
  }

  int get _completedVisits {
    return _attendance.where((record) {
      return record['attendance_status'] == 'completed';
    }).length;
  }

  int get _thisMonthVisits {
    final now = DateTime.now();

    return _attendance.where((record) {
      if (record['attendance_status'] != 'completed') {
        return false;
      }

      final visitDate =
          DateTime.tryParse(record['visit_date']?.toString() ?? '');

      if (visitDate == null) return false;

      return visitDate.year == now.year &&
          visitDate.month == now.month;
    }).length;
  }

  int get _unreadNotifications {
    return _notifications.where((notification) {
      return notification['is_read'] == false;
    }).length;
  }

  String _formatDate(dynamic value) {
    if (value == null) return 'Not available';

    final date = DateTime.tryParse(value.toString());

    if (date == null) return 'Not available';

    return '${date.month}/${date.day}/${date.year}';
  }

  String _formatDateTime(dynamic value) {
    if (value == null) return 'Not recorded';

    final date = DateTime.tryParse(value.toString());

    if (date == null) return 'Not recorded';

    final local = date.toLocal();

    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';

    return '${local.month}/${local.day}/${local.year} '
        '$hour:$minute $period';
  }

  Color _attendanceColor(String status) {
    switch (status) {
      case 'completed':
        return Colors.green;

      case 'open':
        return Colors.blue;

      case 'incomplete':
        return Colors.orange;

      case 'voided':
        return Colors.grey;

      default:
        return Colors.grey;
    }
  }

  // =========================================================
  // LOAD STUDENT DASHBOARD DATA
  // =========================================================

  Future<void> _loadDashboard() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final supabase = SupabaseConfig.client;
      final user = supabase.auth.currentUser;

      if (user == null) {
        throw Exception('No active session. Please sign in again.');
      }

      // Verify that this is an active student account.
      final profile = await supabase
          .from('user_profiles')
          .select('''
            id,
            email,
            first_name,
            last_name,
            role,
            account_status,
            departments (
              department_name
            )
          ''')
          .eq('id', user.id)
          .maybeSingle();

      if (profile == null) {
        throw Exception('Student profile was not found.');
      }

      if (profile['role'] != 'student' ||
          profile['account_status'] != 'active') {
        throw Exception('Student dashboard access is not authorized.');
      }

      // Load academic information.
      final studentProfile = await supabase
          .from('student_profiles')
          .select('''
            student_number,
            program,
            year_level,
            section
          ''')
          .eq('user_id', user.id)
          .maybeSingle();

      if (studentProfile == null) {
        throw Exception('Student academic information was not found.');
      }

      // Load this student's attendance history.
      final attendanceResponse = await supabase
          .from('attendance')
          .select('''
            id,
            visit_date,
            time_in,
            time_out,
            attendance_status,
            remarks
          ''')
          .eq('user_id', user.id)
          .order('time_in', ascending: false);

      // Load this student's notifications.
      final notificationResponse = await supabase
          .from('notifications')
          .select('''
            id,
            title,
            message,
            notification_type,
            is_read,
            created_at
          ''')
          .eq('user_id', user.id)
          .order('created_at', ascending: false);

      if (!mounted) return;

      setState(() {
        _userProfile = Map<String, dynamic>.from(profile);

        _studentProfile =
            Map<String, dynamic>.from(studentProfile);

        _attendance =
            List<Map<String, dynamic>>.from(attendanceResponse);

        _notifications =
            List<Map<String, dynamic>>.from(notificationResponse);
        _libraryIdApplication = _libraryIdApplication; // set below
      });
      Map<String, dynamic>? idApp;
      try {
        idApp = await supabase.from('library_id_applications').select('status, notes, ready_at, claimed_at, updated_at').eq('user_id', user.id).maybeSingle();
      } catch (_) { idApp = null; }
      if (mounted) {
        setState(() { _libraryIdApplication = idApp == null ? null : Map<String, dynamic>.from(idApp); });
      }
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
  // MARK NOTIFICATION AS READ
  // =========================================================

  Future<void> _markNotificationAsRead(
    Map<String, dynamic> notification,
  ) async {
    final user = SupabaseConfig.client.auth.currentUser;

    if (user == null) return;

    final notificationId = notification['id'];

    if (notificationId == null) return;

    setState(() {
      _markingNotificationId = notificationId.toString();
    });

    try {
      await SupabaseConfig.client
          .from('notifications')
          .update({'is_read': true})
          .eq('id', notificationId)
          .eq('user_id', user.id);

      await _loadDashboard();
    } catch (error) {
      if (!mounted) return;

      _showMessage('Unable to update notification: $error');
    } finally {
      if (mounted) {
        setState(() {
          _markingNotificationId = null;
        });
      }
    }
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

      _showMessage('Sign out failed: $error');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  // =========================================================
  // PROFILE CARD
  // =========================================================

  Widget _buildProfileCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(
                  Icons.person_outline,
                  color: Color(0xFF174A73),
                ),
                SizedBox(width: 8),
                Text(
                  'Student Information',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),

            const Divider(height: 24),

            _profileDetail(
              'Full Name',
              _studentName,
            ),

            _profileDetail(
              'Email',
              _displayText(_userProfile?['email']),
            ),

            _profileDetail(
              'Student Number',
              _displayText(_studentProfile?['student_number']),
            ),

            _profileDetail(
              'Program',
              _displayText(_studentProfile?['program']),
            ),

            _profileDetail(
              'Year Level',
              _displayText(_studentProfile?['year_level']),
            ),

            _profileDetail(
              'Section',
              _displayText(_studentProfile?['section']),
            ),

            _profileDetail(
              'College',
              _departmentName,
            ),
          ],
        ),
      ),
    );
  }

  Widget _profileDetail(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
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

          const SizedBox(height: 3),

          Text(
            value,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================
  // LIBRARY ID STATUS
  // =========================================================

  Widget _buildLibraryIdStatusCard() {
    final app = _libraryIdApplication;
    final status = app?['status']?.toString();
    String label; Color color; IconData icon;
    switch (status) {
      case 'ready_for_pickup': label = 'Ready for Pickup'; color = Colors.green; icon = Icons.check_circle; break;
      case 'processing': label = 'For Processing / Printing'; color = Colors.orange; icon = Icons.print; break;
      case 'claimed': label = 'Claimed'; color = Colors.blueGrey; icon = Icons.badge; break;
      case 'cancelled': label = 'Cancelled'; color = Colors.red; icon = Icons.cancel; break;
      case 'pending': label = 'Pending'; color = Colors.amber; icon = Icons.hourglass_top; break;
      default: label = 'Not Requested Yet'; color = Colors.grey; icon = Icons.badge_outlined;
    }
    final notes = app?['notes']?.toString().trim();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Library ID Status', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const Divider(height: 24),
          Row(children: [
            Icon(icon, color: color),
            const SizedBox(width: 10),
            Expanded(child: Text(label, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: color))),
          ]),
          if (status == 'ready_for_pickup') ...[
            const SizedBox(height: 10),
            const Text('Your library ID is ready. Please claim it at the NEMSU-Lianga Campus Library.', style: TextStyle(fontSize: 13)),
          ],
          if (notes != null && notes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Note: $notes', style: const TextStyle(fontSize: 12, color: Colors.grey)),
          ],
        ]),
      ),
    );
  }

  // =========================================================
  // ATTENDANCE SUMMARY
  // =========================================================

  Widget _buildAttendanceSummary() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Attendance Overview',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),

        const SizedBox(height: 12),

        Row(
          children: [
            Expanded(
              child: _summaryCard(
                'Completed Visits',
                _completedVisits.toString(),
                Icons.library_books,
                Colors.green,
              ),
            ),

            const SizedBox(width: 12),

            Expanded(
              child: _summaryCard(
                'This Month',
                _thisMonthVisits.toString(),
                Icons.calendar_month,
                Colors.blue,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _summaryCard(
    String title,
    String value,
    IconData icon,
    Color color,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              icon,
              color: color,
              size: 30,
            ),

            const SizedBox(height: 12),

            Text(
              value,
              style: const TextStyle(
                fontSize: 27,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 4),

            Text(
              title,
              style: const TextStyle(
                fontSize: 12,
                color: Colors.grey,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================
  // ATTENDANCE HISTORY
  // =========================================================

  Widget _buildAttendanceHistory() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Recent Attendance History',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),

            const Divider(height: 24),

            if (_attendance.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Column(
                    children: [
                      Icon(
                        Icons.history,
                        size: 40,
                        color: Colors.grey,
                      ),

                      SizedBox(height: 8),

                      Text(
                        'No attendance records yet.',
                        style: TextStyle(color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              )
            else
              ..._attendance.take(10).map((record) {
                final status =
                    _displayText(record['attendance_status']);

                final color = _attendanceColor(status);

                return Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment:
                            MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _formatDate(record['visit_date']),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                            ),
                          ),

                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),

                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(20),
                            ),

                            child: Text(
                              status.toUpperCase(),
                              style: TextStyle(
                                color: color,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 8),

                      Text(
                        'Time-In: ${_formatDateTime(record['time_in'])}',
                      ),

                      const SizedBox(height: 4),

                      Text(
                        'Time-Out: ${_formatDateTime(record['time_out'])}',
                      ),

                      if (record['remarks'] != null &&
                          record['remarks'].toString().isNotEmpty) ...[
                        const SizedBox(height: 4),

                        Text(
                          'Remarks: ${record['remarks']}',
                          style: const TextStyle(
                            color: Colors.grey,
                            fontSize: 12,
                          ),
                        ),
                      ],

                      const Divider(height: 20),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  // =========================================================
  // NOTIFICATIONS
  // =========================================================

  Widget _buildNotifications() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Notifications',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),

                if (_unreadNotifications > 0)
                  Badge(
                    label: Text(
                      _unreadNotifications.toString(),
                    ),
                    child: const Icon(Icons.notifications_outlined),
                  ),
              ],
            ),

            const Divider(height: 24),

            if (_notifications.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text(
                    'No notifications available.',
                    style: TextStyle(color: Colors.grey),
                  ),
                ),
              )
            else
              ..._notifications.take(10).map((notification) {
                final isRead = notification['is_read'] == true;

                final notificationId =
                    notification['id']?.toString();

                final isProcessing =
                    notificationId == _markingNotificationId;

                return ListTile(
                  contentPadding: EdgeInsets.zero,

                  leading: Icon(
                    isRead
                        ? Icons.notifications_none
                        : Icons.notifications_active,
                    color: isRead
                        ? Colors.grey
                        : const Color(0xFF174A73),
                  ),

                  title: Text(
                    _displayText(notification['title']),
                    style: TextStyle(
                      fontWeight: isRead
                          ? FontWeight.normal
                          : FontWeight.bold,
                    ),
                  ),

                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 5),

                      Text(
                        _displayText(notification['message']),
                      ),

                      const SizedBox(height: 5),

                      Text(
                        _formatDateTime(notification['created_at']),
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.grey,
                        ),
                      ),
                    ],
                  ),

                  trailing: isRead
                      ? null
                      : isProcessing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                              ),
                            )
                          : IconButton(
                              tooltip: 'Mark as read',
                              icon: const Icon(
                                Icons.done,
                                color: Colors.green,
                              ),
                              onPressed: () {
                                _markNotificationAsRead(
                                  notification,
                                );
                              },
                            ),
                );
              }),
          ],
        ),
      ),
    );
  }

  // =========================================================
  // MAIN DASHBOARD
  // =========================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF3F6FA),

      appBar: AppBar(
        title: const Text('Student Dashboard'),

        backgroundColor: const Color(0xFF174A73),
        foregroundColor: Colors.white,

        actions: [
          IconButton(
            tooltip: 'Refresh dashboard',
            onPressed: _loading ? null : _loadDashboard,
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
        onRefresh: _loadDashboard,

        child: _loading
             ? ListView(
                 children: [
                  const SizedBox(height: 250),
                  const Center(
                    child: CircularProgressIndicator(),
      ),
    ],
  )
            : _error != null
                ? ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      const SizedBox(height: 100),

                      const Icon(
                        Icons.error_outline,
                        color: Colors.red,
                        size: 55,
                      ),

                      const SizedBox(height: 15),

                      const Text(
                        'Unable to load student dashboard.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 10),

                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                      ),

                      const SizedBox(height: 20),

                      Center(
                        child: ElevatedButton(
                          onPressed: _loadDashboard,
                          child: const Text('TRY AGAIN'),
                        ),
                      ),
                    ],
                  )
                : ListView(
                    padding: const EdgeInsets.all(20),

                    children: [
                      Text(
                        'Welcome, $_studentName!',
                        style: const TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF174A73),
                        ),
                      ),

                      const SizedBox(height: 6),

                      const Text(
                        'Your library account and attendance overview.',
                        style: TextStyle(
                          color: Colors.grey,
                        ),
                      ),

                      const SizedBox(height: 20),

                      _buildProfileCard(),

                      const SizedBox(height: 20),

                                  // LIBRARY ID STATUS
            _buildLibraryIdStatusCard(),

            const SizedBox(height: 20),

            _buildAttendanceSummary(),

                      const SizedBox(height: 20),

                      _buildAttendanceHistory(),

                      const SizedBox(height: 20),

                      _buildNotifications(),

                      const SizedBox(height: 24),

                      const Center(
                        child: Text(
                          'NEMSU – Lianga Campus',
                          style: TextStyle(
                            color: Colors.grey,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}
