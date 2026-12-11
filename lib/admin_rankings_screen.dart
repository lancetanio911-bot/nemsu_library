import 'package:flutter/material.dart';

import 'supabase_config.dart';
import 'core/app_colors.dart';

class AdminRankingsScreen extends StatefulWidget {
  const AdminRankingsScreen({super.key});

  @override
  State<AdminRankingsScreen> createState() => _AdminRankingsScreenState();
}

class _AdminRankingsScreenState extends State<AdminRankingsScreen> {
  bool _loading = true;
  String? _error;
  late DateTimeRange _range;
  List<Map<String, dynamic>> _departments = [];
  List<Map<String, dynamic>> _attendance = [];

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _range = DateTimeRange(
      start: DateTime(now.year, now.month, 1),
      end: DateTime(now.year, now.month + 1, 0),
    );
    _load();
  }

  DateTime get _rangeStart => _range.start;
  DateTime get _rangeEnd => _range.end;

  static const _monthNames = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  String _fmtDate(DateTime d) => '${_monthNames[d.month - 1]} ${d.day}, ${d.year}';

  String get _rangeLabel =>
      '${_fmtDate(_rangeStart)} - ${_fmtDate(_rangeEnd)}';

  bool _counts(Map<String, dynamic> row) {
    final status = (row['attendance_status'] ?? '').toString();
    if (status == 'voided') return false;
    final t = row['time_in'];
    return t != null && t.toString().trim().isNotEmpty;
  }

  Map<String, dynamic> _profile(Map<String, dynamic> row) {
    final up = row['user_profiles'];
    if (up is Map) return Map<String, dynamic>.from(up);
    if (up is List && up.isNotEmpty && up.first is Map) {
      return Map<String, dynamic>.from(up.first);
    }
    return {};
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final supabase = SupabaseConfig.client;
      final user = supabase.auth.currentUser;
      if (user == null) throw Exception('Please sign in again.');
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
      final deptRes = await supabase
          .from('departments')
          .select('id, department_name')
          .order('department_name');
      final start = _rangeStart.toIso8601String().substring(0, 10);
      final end = _rangeEnd.toIso8601String().substring(0, 10);
      final attRes = await supabase
          .from('attendance')
          .select(
            'id, user_id, visit_date, time_in, attendance_status, user_profiles!inner(id, first_name, last_name, email, role, department_id)',
          )
          .gte('visit_date', start)
          .lte('visit_date', end)
          .limit(5000);
      if (!mounted) return;
      setState(() {
        _departments = List<Map<String, dynamic>>.from(deptRes);
        _attendance = List<Map<String, dynamic>>.from(attRes);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: _range,
      firstDate: DateTime(2020),
      lastDate: DateTime(DateTime.now().year + 2),
      helpText: 'Select the recognition period',
    );
    if (picked == null) return;
    setState(() => _range = picked);
    await _load();
  }

  List<Map<String, dynamic>> _rankForDept(int deptId, String role) {
    final counts = <String, int>{};
    final users = <String, Map<String, dynamic>>{};
    for (final row in _attendance) {
      if (!_counts(row)) continue;
      final p = _profile(row);
      if (p['role']?.toString() != role) continue;
      final did = int.tryParse(p['department_id']?.toString() ?? '');
      if (did != deptId) continue;
      final uid = (p['id'] ?? row['user_id'])?.toString();
      if (uid == null || uid.isEmpty) continue;
      counts[uid] = (counts[uid] ?? 0) + 1;
      users[uid] = p;
    }
    final list = counts.entries.map((e) {
      final p = users[e.key] ?? {};
      final first = (p['first_name'] ?? '').toString().trim();
      final last = (p['last_name'] ?? '').toString().trim();
      final name = ('$first $last').trim().isEmpty
          ? (p['email']?.toString() ?? 'Unknown')
          : ('$first $last').trim();
      return {
        'user_id': e.key,
        'name': name,
        'email': p['email']?.toString() ?? '',
        'visits': e.value,
      };
    }).toList();
    list.sort((a, b) {
      final c = (b['visits'] as int).compareTo(a['visits'] as int);
      if (c != 0) return c;
      return (a['name'] as String).compareTo(b['name'] as String);
    });
    return list;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Top Visitor Rankings'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      color: Colors.red,
                      size: 40,
                    ),
                    const SizedBox(height: 10),
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: _load,
                      child: const Text('TRY AGAIN'),
                    ),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Departmental Visitor Rankings',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Period: $_rangeLabel  •  NEMSU - Lianga Campus',
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Rule: count = per time-in (entered library), excluding voided. Separate Student/Faculty ranking per department. Ties are flagged for staff decision.',
                            style: TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: _pickRange,
                            icon: const Icon(Icons.date_range),
                            label: const Text('Change Period'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final d in _departments) _buildDept(d),
                ],
              ),
            ),
    );
  }

  Widget _buildDept(Map<String, dynamic> dept) {
    final id = int.tryParse(dept['id']?.toString() ?? '') ?? -1;
    final name = (dept['department_name'] ?? 'Unnamed').toString();
    final students = _rankForDept(id, 'student');
    final faculty = _rankForDept(id, 'faculty');
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 10),
            _buildRoleRanking('Top Students', students, Colors.blue),
            const SizedBox(height: 10),
            _buildRoleRanking('Top Faculty', faculty, Colors.green),
          ],
        ),
      ),
    );
  }

  Widget _buildRoleRanking(
    String title,
    List<Map<String, dynamic>> ranked,
    Color color,
  ) {
    if (ranked.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(fontWeight: FontWeight.w600, color: color),
          ),
          const SizedBox(height: 4),
          const Text(
            'No visits recorded for this period.',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      );
    }
    final topVisits = ranked.first['visits'] as int;
    final tiedTop = ranked.where((r) => r['visits'] == topVisits).toList();
    final hasTie = tiedTop.length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              title,
              style: TextStyle(fontWeight: FontWeight.w600, color: color),
            ),
            const SizedBox(width: 8),
            if (hasTie)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'TIE - staff decides',
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.orange,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        for (int i = 0; i < ranked.length && i < 5; i++)
          _rankRow(i + 1, ranked[i], ranked[i]['visits'] == topVisits),
      ],
    );
  }

  Widget _rankRow(int place, Map<String, dynamic> row, bool isTop) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: Text(
              '#$place',
              style: TextStyle(
                fontWeight: isTop ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ),
          Expanded(
            child: Text(
              row['name']?.toString() ?? 'Unknown',
              style: TextStyle(
                fontWeight: isTop ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ),
          Text(
            '${row['visits']} visit(s)',
            style: TextStyle(
              color: isTop ? AppColors.primary : Colors.grey[700],
              fontWeight: isTop ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
          if (isTop)
            const Padding(
              padding: EdgeInsets.only(left: 6),
              child: Icon(Icons.star, size: 16, color: Colors.amber),
            ),
        ],
      ),
    );
  }
}
