import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'supabase_config.dart';
import 'core/app_colors.dart';
import 'core/formatters.dart';
import 'core/ui_helpers.dart';

class AdminAttendanceScreen extends StatefulWidget {
  const AdminAttendanceScreen({super.key});

  @override
  State<AdminAttendanceScreen> createState() => _AdminAttendanceScreenState();
}

class _AdminAttendanceScreenState extends State<AdminAttendanceScreen> {
  final TextEditingController _searchController = TextEditingController();

  List<Map<String, dynamic>> _records = [];
  Map<String, Map<String, dynamic>> _usersById = {};

  bool _loading = true;
  String? _error;
  String? _updatingAttendanceId;

  String _statusFilter = 'all';
  String _roleFilter = 'all';
  bool _todayOnly = false;
  DateTimeRange? _dateRange;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadAttendance();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _text(dynamic value, [String fallback = 'Not provided']) {
    if (value == null || value.toString().trim().isEmpty) {
      return fallback;
    }
    return value.toString();
  }

  Map<String, dynamic>? _embeddedMap(dynamic value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    if (value is List && value.isNotEmpty && value.first is Map) {
      return Map<String, dynamic>.from(value.first);
    }
    return null;
  }

  String _userName(Map<String, dynamic>? user) {
    if (user == null) return 'Unknown User';
    final first = _text(user['first_name'], '');
    final last = _text(user['last_name'], '');
    final full = '$first $last'.trim();
    return full.isEmpty ? _text(user['email'], 'Unknown User') : full;
  }

  String _departmentName(Map<String, dynamic>? user) {
    final dept = _embeddedMap(user?['departments']);
    return _text(dept?['department_name'], '—');
  }

  String _formatDate(dynamic value) => formatIsoDate(value, fallback: '—');

  String _formatDateTime(dynamic value) => formatDateTime(value, fallback: '—');

  Color _statusColor(String status) {
    switch (status) {
      case 'completed':
        return Colors.green;
      case 'inside':
        return Colors.blue;
      case 'voided':
        return Colors.grey;
      default:
        return Colors.grey;
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    showAppMessage(context, message);
  }

  Future<void> _loadAttendance() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final supabase = SupabaseConfig.client;
      final user = supabase.auth.currentUser;

      if (user == null) {
        throw Exception('Please sign in again.');
      }

      final admin = await supabase
          .from('user_profiles')
          .select('role, account_status')
          .eq('id', user.id)
          .maybeSingle();

      if (admin == null ||
          admin['role'] != 'admin' ||
          admin['account_status'] != 'active') {
        throw Exception('Administrator access is not authorized.');
      }

      final attendanceResponse = await supabase
          .from('attendance')
          .select(
            'id, user_id, visit_date, time_in, time_out, attendance_status, remarks',
          )
          .order('time_in', ascending: false)
          .limit(500);

      final records = List<Map<String, dynamic>>.from(attendanceResponse);

      final userIds = records
          .map((row) => row['user_id']?.toString())
          .whereType<String>()
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();

      final usersById = <String, Map<String, dynamic>>{};

      if (userIds.isNotEmpty) {
        final usersResponse = await supabase
            .from('user_profiles')
            .select(
              'id, email, first_name, last_name, role, departments(department_name)',
            )
            .inFilter('id', userIds);

        for (final item in usersResponse) {
          final map = Map<String, dynamic>.from(item);
          final id = map['id']?.toString();
          if (id != null) {
            usersById[id] = map;
          }
        }
      }

      if (!mounted) return;

      setState(() {
        _records = records;
        _usersById = usersById;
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

  List<Map<String, dynamic>> get _filteredRecords {
    final now = DateTime.now();
    final todayKey =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final query = _searchQuery.trim().toLowerCase();

    return _records.where((record) {
      final status = record['attendance_status']?.toString() ?? '';
      if (_statusFilter != 'all' && status != _statusFilter) {
        return false;
      }

      final user = _usersById[record['user_id']?.toString()];
      final role = user?['role']?.toString() ?? '';
      if (_roleFilter != 'all' && role != _roleFilter) {
        return false;
      }

      final visitDateStr = _formatDate(record['visit_date']);
      if (_todayOnly && visitDateStr != todayKey) {
        return false;
      }

      if (_dateRange != null) {
        final parsed = DateTime.tryParse(
          record['visit_date']?.toString() ?? '',
        );
        if (parsed == null) return false;
        final d = DateTime(parsed.year, parsed.month, parsed.day);
        final start = DateTime(
          _dateRange!.start.year,
          _dateRange!.start.month,
          _dateRange!.start.day,
        );
        final end = DateTime(
          _dateRange!.end.year,
          _dateRange!.end.month,
          _dateRange!.end.day,
        );
        if (d.isBefore(start) || d.isAfter(end)) {
          return false;
        }
      }

      if (query.isNotEmpty) {
        final name = _userName(user).toLowerCase();
        final email = _text(user?['email'], '').toLowerCase();
        final dept = _departmentName(user).toLowerCase();
        if (!name.contains(query) &&
            !email.contains(query) &&
            !dept.contains(query)) {
          return false;
        }
      }

      return true;
    }).toList();
  }

  int get _currentlyInsideCount =>
      _records.where((r) => r['attendance_status'] == 'inside').length;

  int get _todayVisitsCount {
    final now = DateTime.now();
    final todayKey =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    return _records
        .where((r) => _formatDate(r['visit_date']) == todayKey)
        .length;
  }

  Future<void> _manualTimeOut(Map<String, dynamic> record) async {
    final recordId = record['id'];
    if (recordId == null) return;

    final user = _usersById[record['user_id']?.toString()];
    final remarksController = TextEditingController(
      text: record['remarks']?.toString() ?? '',
    );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Record Manual Time-Out'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Mark ${_userName(user)} as timed out now?',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                'Time-In: ${_formatDateTime(record['time_in'])}',
                style: const TextStyle(fontSize: 13, color: Colors.grey),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: remarksController,
                maxLines: 2,
                maxLength: 300,
                decoration: const InputDecoration(
                  labelText: 'Remarks (optional)',
                  hintText: 'e.g., Manual time-out by administrator',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('CANCEL'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('CONFIRM TIME-OUT'),
            ),
          ],
        );
      },
    );

    final remarks = remarksController.text.trim();
    remarksController.dispose();

    if (confirmed != true) return;

    setState(() {
      _updatingAttendanceId = recordId.toString();
    });

    try {
      final nowUtc = DateTime.now().toUtc().toIso8601String();
      await SupabaseConfig.client
          .from('attendance')
          .update({
            'time_out': nowUtc,
            'attendance_status': 'completed',
            'remarks': remarks.isEmpty
                ? 'Manual time-out recorded by administrator'
                : remarks,
          })
          .eq('id', recordId);

      _showMessage('Manual time-out recorded successfully.');
      await _loadAttendance();
    } catch (error) {
      _showMessage('Unable to record time-out: $error');
    } finally {
      if (mounted) {
        setState(() {
          _updatingAttendanceId = null;
        });
      }
    }
  }

  Future<void> _voidAttendance(Map<String, dynamic> record) async {
    final recordId = record['id'];
    if (recordId == null) return;

    final user = _usersById[record['user_id']?.toString()];
    final notesController = TextEditingController(
      text: record['remarks']?.toString() ?? '',
    );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Void Attendance Record'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Void the visit of ${_userName(user)}? '
                'It will be excluded from reports and rankings.',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                'Visit Date: ${_formatDate(record['visit_date'])}',
                style: const TextStyle(fontSize: 13, color: Colors.grey),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: notesController,
                maxLines: 2,
                maxLength: 300,
                decoration: const InputDecoration(
                  labelText: 'Reason (optional)',
                  hintText: 'e.g., Duplicate scan / invalid visit',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('CANCEL'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('VOID RECORD'),
            ),
          ],
        );
      },
    );

    final notes = notesController.text.trim();
    notesController.dispose();

    if (confirmed != true) return;

    setState(() {
      _updatingAttendanceId = recordId.toString();
    });

    try {
      await SupabaseConfig.client.rpc(
        'void_attendance',
        params: {
          'p_attendance_id': int.tryParse(recordId.toString()),
          'p_notes': notes.isEmpty ? null : notes,
        },
      );

      _showMessage('Attendance record voided successfully.');
      await _loadAttendance();
    } catch (error) {
      _showMessage('Unable to void attendance: $error');
    } finally {
      if (mounted) {
        setState(() {
          _updatingAttendanceId = null;
        });
      }
    }
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 1),
      initialDateRange: _dateRange,
    );

    if (picked != null && mounted) {
      setState(() {
        _dateRange = picked;
        _todayOnly = false;
      });
    }
  }

  String _csvEscape(String value) => csvEscape(value);

  Future<void> _copyCsvReport() async {
    final rows = _filteredRecords;
    if (rows.isEmpty) {
      _showMessage('No attendance records to export.');
      return;
    }

    final buffer = StringBuffer();
    buffer.writeln(
      'Name,Email,Role,College,Visit Date,Time-In,Time-Out,Status,Remarks',
    );

    for (final record in rows) {
      final user = _usersById[record['user_id']?.toString()];
      final line = [
        _userName(user),
        _text(user?['email'], ''),
        _text(user?['role'], ''),
        _departmentName(user),
        _formatDate(record['visit_date']),
        _formatDateTime(record['time_in']),
        _formatDateTime(record['time_out']),
        _text(record['attendance_status'], ''),
        _text(record['remarks'], ''),
      ].map(_csvEscape).join(',');
      buffer.writeln(line);
    }

    await Clipboard.setData(ClipboardData(text: buffer.toString()));
    _showMessage(
      'Copied ${rows.length} attendance record(s) as CSV to clipboard.',
    );
  }

  Future<void> _printPdfReport() async {
    final rows = _filteredRecords;
    if (rows.isEmpty) {
      _showMessage('No attendance records to export.');
      return;
    }

    try {
      final document = pw.Document();
      final tableData = rows.map((record) {
        final user = _usersById[record['user_id']?.toString()];
        return [
          _userName(user),
          _text(user?['role'], '').toUpperCase(),
          _formatDate(record['visit_date']),
          _formatDateTime(record['time_in']),
          _formatDateTime(record['time_out']),
          _text(record['attendance_status'], '').toUpperCase(),
        ];
      }).toList();

      document.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4.landscape,
          margin: const pw.EdgeInsets.all(24),
          build: (context) => [
            pw.Text(
              'NEMSU Library Attendance Report',
              style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              'Generated: ${_formatDateTime(DateTime.now().toIso8601String())} • Total Records: ${rows.length}',
              style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
            ),
            pw.SizedBox(height: 14),
            pw.TableHelper.fromTextArray(
              headers: const [
                'Name',
                'Role',
                'Visit Date',
                'Time-In',
                'Time-Out',
                'Status',
              ],
              data: tableData,
              headerStyle: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColor.fromInt(0xFF174A73),
              ),
              cellStyle: const pw.TextStyle(fontSize: 8.5),
              cellPadding: const pw.EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 5,
              ),
            ),
          ],
        ),
      );

      await Printing.layoutPdf(
        onLayout: (_) async => document.save(),
        name: 'NEMSU_Library_Attendance_Report',
      );
    } catch (error) {
      _showMessage('Unable to export PDF: $error');
    }
  }

  Widget _summaryCard(String label, String value, IconData icon, Color color) {
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 24),
              const SizedBox(height: 8),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                label,
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilters() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _searchController,
              decoration: InputDecoration(
                labelText: 'Search by name, email, or college',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchQuery.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      ),
                border: const OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _searchQuery = value),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                DropdownButton<String>(
                  value: _statusFilter,
                  items: const [
                    DropdownMenuItem(value: 'all', child: Text('All Statuses')),
                    DropdownMenuItem(
                      value: 'inside',
                      child: Text('Inside (Open)'),
                    ),
                    DropdownMenuItem(
                      value: 'completed',
                      child: Text('Completed'),
                    ),
                    DropdownMenuItem(value: 'voided', child: Text('Voided')),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _statusFilter = value);
                  },
                ),
                DropdownButton<String>(
                  value: _roleFilter,
                  items: const [
                    DropdownMenuItem(value: 'all', child: Text('All Roles')),
                    DropdownMenuItem(value: 'student', child: Text('Students')),
                    DropdownMenuItem(value: 'faculty', child: Text('Faculty')),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _roleFilter = value);
                  },
                ),
                FilterChip(
                  label: const Text('Today Only'),
                  selected: _todayOnly,
                  onSelected: (selected) {
                    setState(() {
                      _todayOnly = selected;
                      if (selected) _dateRange = null;
                    });
                  },
                ),
                OutlinedButton.icon(
                  onPressed: _pickDateRange,
                  icon: const Icon(Icons.date_range, size: 18),
                  label: Text(
                    _dateRange == null
                        ? 'Date Range'
                        : '${_formatDate(_dateRange!.start)} → ${_formatDate(_dateRange!.end)}',
                  ),
                ),
                if (_dateRange != null)
                  TextButton(
                    onPressed: () => setState(() => _dateRange = null),
                    child: const Text('Clear Dates'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecordCard(Map<String, dynamic> record) {
    final user = _usersById[record['user_id']?.toString()];
    final status = _text(record['attendance_status'], 'unknown');
    final color = _statusColor(status);
    final isOpenOrIncomplete = status == 'inside';
    final isUpdating = _updatingAttendanceId == record['id']?.toString();

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _userName(user),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_text(user?['role'], 'user').toUpperCase()} • ${_departmentName(user)}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                        ),
                      ),
                    ],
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
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 18),
            Text('Visit Date: ${_formatDate(record['visit_date'])}'),
            const SizedBox(height: 3),
            Text('Time-In: ${_formatDateTime(record['time_in'])}'),
            const SizedBox(height: 3),
            Text('Time-Out: ${_formatDateTime(record['time_out'])}'),
            if (record['remarks'] != null &&
                record['remarks'].toString().trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Remarks: ${record['remarks']}',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
            if (isOpenOrIncomplete) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: isUpdating ? null : () => _manualTimeOut(record),
                  icon: isUpdating
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.logout),
                  label: Text(
                    isUpdating ? 'UPDATING...' : 'RECORD MANUAL TIME-OUT',
                  ),
                ),
              ),
            ],
            if (status != 'voided' && status != 'unknown') ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: isUpdating ? null : () => _voidAttendance(record),
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                  icon: const Icon(Icons.block),
                  label: const Text('VOID RECORD'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredRecords;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Attendance Logs & Reports'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Copy CSV to clipboard',
            onPressed: _loading ? null : _copyCsvReport,
            icon: const Icon(Icons.table_view_outlined),
          ),
          IconButton(
            tooltip: 'Export / Print PDF',
            onPressed: _loading ? null : _printPdfReport,
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _loadAttendance,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadAttendance,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                _summaryCard(
                  'Currently Inside',
                  '$_currentlyInsideCount',
                  Icons.login,
                  Colors.blue,
                ),
                const SizedBox(width: 10),
                _summaryCard(
                  'Visits Today',
                  '$_todayVisitsCount',
                  Icons.today,
                  Colors.green,
                ),
                const SizedBox(width: 10),
                _summaryCard(
                  'Filtered Results',
                  '${filtered.length}',
                  Icons.filter_list,
                  AppColors.primary,
                ),
              ],
            ),
            const SizedBox(height: 14),
            _buildFilters(),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              )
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
                        'Unable to load attendance logs.',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: _loadAttendance,
                        child: const Text('TRY AGAIN'),
                      ),
                    ],
                  ),
                ),
              )
            else if (filtered.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(
                    child: Text(
                      'No attendance records match the selected filters.',
                      style: TextStyle(color: Colors.grey),
                    ),
                  ),
                ),
              )
            else
              ...filtered.map(_buildRecordCard),
          ],
        ),
      ),
    );
  }
}
