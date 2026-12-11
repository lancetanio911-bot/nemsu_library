import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'supabase_config.dart';
import 'core/app_colors.dart';
import 'core/ui_helpers.dart';
import 'widgets/monthly_attendance_charts.dart';

class AdminStatisticalReportScreen extends StatefulWidget {
  const AdminStatisticalReportScreen({super.key});
  @override
  State<AdminStatisticalReportScreen> createState() =>
      _AdminStatisticalReportScreenState();
}

class _AdminStatisticalReportScreenState
    extends State<AdminStatisticalReportScreen> {
  bool _loading = true;
  String? _error;
  String? _savingDeptId;
  late int _selectedYear;
  late int _selectedMonth;
  List<Map<String, dynamic>> _departments = [];
  List<Map<String, dynamic>> _attendance = [];
  final Map<int, TextEditingController> _enrollmentControllers = {};
  final Map<int, int> _savedEnrollment = {};

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedYear = now.year;
    _selectedMonth = now.month;
    _loadReport();
  }

  @override
  void dispose() {
    for (final c in _enrollmentControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  DateTime get _monthStart => DateTime(_selectedYear, _selectedMonth, 1);
  DateTime get _monthEnd => DateTime(_selectedYear, _selectedMonth + 1, 0);
  String get _monthKey =>
      '${_selectedYear.toString().padLeft(4, '0')}-${_selectedMonth.toString().padLeft(2, '0')}-01';
  String get _monthLabel {
    const names = [
      '',
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return '${names[_selectedMonth]} $_selectedYear';
  }

  int _deptId(Map<String, dynamic> d) =>
      int.tryParse(d['id']?.toString() ?? '') ?? -1;
  String _deptName(Map<String, dynamic> d) =>
      (d['department_name'] ?? d['name'] ?? 'Unnamed').toString();
  void _showMessage(String message) {
    if (!mounted) return;
    showAppMessage(context, message);
  }

  bool _countsAsEntered(Map<String, dynamic> row) {
    final status = (row['attendance_status'] ?? '').toString();
    if (status == 'voided') return false;
    final timeIn = row['time_in'];
    return timeIn != null && timeIn.toString().trim().isNotEmpty;
  }

  DateTime? _visitDate(Map<String, dynamic> row) {
    final raw = row['visit_date']?.toString();
    if (raw == null) return null;
    final d = DateTime.tryParse(raw);
    if (d == null) return null;
    return DateTime(d.year, d.month, d.day);
  }

  Future<void> _loadReport() async {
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
      final departments = List<Map<String, dynamic>>.from(deptRes);
      final start = _monthStart.toIso8601String().substring(0, 10);
      final end = _monthEnd.toIso8601String().substring(0, 10);
      final attRes = await supabase
          .from('attendance')
          .select(
            'id, user_id, visit_date, time_in, time_out, attendance_status, user_profiles!inner(role, department_id)',
          )
          .gte('visit_date', start)
          .lte('visit_date', end)
          .limit(5000);
      final attendance = List<Map<String, dynamic>>.from(attRes);
      Map<int, int> enrollment = {};
      try {
        final enrollRes = await supabase
            .from('department_enrollment')
            .select('department_id, enrolled_students')
            .eq('report_month', _monthKey);
        for (final row in List<Map<String, dynamic>>.from(enrollRes)) {
          final did = int.tryParse(row['department_id']?.toString() ?? '');
          final val = int.tryParse(row['enrolled_students']?.toString() ?? '');
          if (did != null && val != null) enrollment[did] = val;
        }
      } catch (_) {
        enrollment = {};
      }
      if (!mounted) return;
      setState(() {
        _departments = departments;
        _attendance = attendance;
        _savedEnrollment
          ..clear()
          ..addAll(enrollment);
        for (final d in departments) {
          final id = _deptId(d);
          _enrollmentControllers.putIfAbsent(id, () => TextEditingController());
          _enrollmentControllers[id]!.text = enrollment.containsKey(id)
              ? enrollment[id].toString()
              : '';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> _rowsForDept(int deptId, {String? role}) {
    return _attendance.where((r) {
      if (!_countsAsEntered(r)) return false;
      final up = r['user_profiles'];
      final map = up is Map
          ? Map<String, dynamic>.from(up)
          : (up is List && up.isNotEmpty && up.first is Map
                ? Map<String, dynamic>.from(up.first)
                : <String, dynamic>{});
      final did = int.tryParse(map['department_id']?.toString() ?? '');
      if (did != deptId) return false;
      if (role != null && map['role']?.toString() != role) return false;
      return true;
    }).toList();
  }

  Set<DateTime> _serviceDaysFor(List<Map<String, dynamic>> rows) {
    final days = <DateTime>{};
    for (final r in rows) {
      final d = _visitDate(r);
      if (d != null) days.add(d);
    }
    return days;
  }

  Map<String, dynamic> _computeStats(int deptId, {String? role}) {
    final rows = _rowsForDept(deptId, role: role);
    final serviceDays = _serviceDaysFor(rows);
    final monthlyTotal = rows.length;
    final dailyAverage = serviceDays.isEmpty
        ? 0.0
        : monthlyTotal / serviceDays.length;
    final perDay = <DateTime, int>{};
    for (final r in rows) {
      final d = _visitDate(r);
      if (d == null) continue;
      perDay[d] = (perDay[d] ?? 0) + 1;
    }
    return {
      'rows': rows,
      'serviceDays': serviceDays,
      'monthlyTotal': monthlyTotal,
      'dailyAverage': dailyAverage,
      'perDay': perDay,
    };
  }

  int _enrollmentFor(int deptId) {
    final ctrl = _enrollmentControllers[deptId];
    final fromField = int.tryParse(ctrl?.text.trim() ?? '');
    return fromField ?? (_savedEnrollment[deptId] ?? 0);
  }

  Future<void> _saveEnrollment(int deptId) async {
    final ctrl = _enrollmentControllers[deptId];
    final value = int.tryParse(ctrl?.text.trim() ?? '');
    if (value == null || value < 0) {
      _showMessage('Enter a valid enrollment number (0 or more).');
      return;
    }
    setState(() => _savingDeptId = deptId.toString());
    try {
      final supabase = SupabaseConfig.client;
      final user = supabase.auth.currentUser;
      await supabase.from('department_enrollment').upsert({
        'department_id': deptId,
        'report_month': _monthKey,
        'enrolled_students': value,
        'updated_by': user?.id,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'department_id,report_month');
      _savedEnrollment[deptId] = value;
      _showMessage('Enrollment saved for $_monthLabel.');
    } catch (e) {
      _showMessage(
        'Unable to save enrollment. Run the SQL migration in supabase/migrations first. ($e)',
      );
    } finally {
      if (mounted) setState(() => _savingDeptId = null);
    }
  }

  List<List<DateTime>> _weeksInMonth() {
    final weeks = <List<DateTime>>[];
    DateTime cursor = _monthStart;
    while (!cursor.isAfter(_monthEnd)) {
      final week = <DateTime>[];
      while (!cursor.isAfter(_monthEnd)) {
        week.add(cursor);
        final isSunday = cursor.weekday == DateTime.sunday;
        cursor = cursor.add(const Duration(days: 1));
        if (isSunday) break;
      }
      weeks.add(week);
    }
    return weeks;
  }

  int _weekTotal(Map<DateTime, int> perDay, List<DateTime> week) {
    int sum = 0;
    for (final day in week) {
      sum += perDay[DateTime(day.year, day.month, day.day)] ?? 0;
    }
    return sum;
  }

  Future<void> _printReport() async {
    if (_departments.isEmpty) {
      _showMessage('No departments to report.');
      return;
    }
    final doc = pw.Document();
    final weeks = _weeksInMonth();
    final serviceDaysOverall = <DateTime>{};
    for (final r in _attendance) {
      if (_countsAsEntered(r)) {
        final d = _visitDate(r);
        if (d != null) serviceDaysOverall.add(d);
      }
    }
    String fmtDay(DateTime d) => '${d.month}/${d.day}';
    String wt(Map<DateTime, int> perDay, List<DateTime> week) {
      int sum = 0;
      for (final day in week) {
        sum += perDay[DateTime(day.year, day.month, day.day)] ?? 0;
      }
      return sum.toString();
    }

    List<String> breakdownRow(
      String label,
      Map<String, dynamic> sMap,
      List<DateTime> week,
    ) {
      final pd = sMap['perDay'] as Map<DateTime, int>;
      return [
        '  $label',
        for (final day in week)
          '${pd[DateTime(day.year, day.month, day.day)] ?? 0}',
        wt(pd, week),
      ];
    }

    List<List<String>> weekRows(List<DateTime> week) {
      final rows = <List<String>>[];
      for (final d in _departments) {
        final id = _deptId(d);
        final name = _deptName(d);
        final stats = _computeStats(id);
        final perDay = stats['perDay'] as Map<DateTime, int>;
        rows.add([
          name,
          for (final day in week)
            '${perDay[DateTime(day.year, day.month, day.day)] ?? 0}',
          wt(perDay, week),
        ]);
        rows.add(
          breakdownRow('Students', _computeStats(id, role: 'student'), week),
        );
        rows.add(
          breakdownRow('Faculty', _computeStats(id, role: 'faculty'), week),
        );
      }
      final perDayAll = <DateTime, int>{};
      for (final r in _attendance.where(_countsAsEntered)) {
        final d = _visitDate(r);
        if (d == null) continue;
        final key = DateTime(d.year, d.month, d.day);
        perDayAll[key] = (perDayAll[key] ?? 0) + 1;
      }
      rows.add([
        'GRAND TOTAL',
        for (final day in week)
          '${perDayAll[DateTime(day.year, day.month, day.day)] ?? 0}',
        wt(perDayAll, week),
      ]);
      return rows;
    }

    List<List<String>> summaryRows() {
      final out = <List<String>>[];
      for (final d in _departments) {
        final id = _deptId(d);
        final name = _deptName(d);
        final stats = _computeStats(id);
        final monthly = stats['monthlyTotal'] as int;
        final serviceDays = (stats['serviceDays'] as Set<DateTime>).length;
        final avg = stats['dailyAverage'] as double;
        final enroll = _enrollmentFor(id);
        final pct = enroll > 0 ? (avg / enroll) * 100 : null;
        out.add([
          name,
          monthly.toString(),
          serviceDays.toString(),
          avg.toStringAsFixed(2),
          enroll > 0 ? enroll.toString() : '-',
          pct != null ? '${pct.toStringAsFixed(2)}%' : '-',
        ]);
      }
      final perDayAll = <DateTime, int>{};
      final serviceDays = <DateTime>{};
      for (final r in _attendance.where(_countsAsEntered)) {
        final d = _visitDate(r);
        if (d == null) continue;
        final key = DateTime(d.year, d.month, d.day);
        perDayAll[key] = (perDayAll[key] ?? 0) + 1;
        serviceDays.add(key);
      }
      final monthly = perDayAll.values.fold<int>(0, (a, b) => a + b);
      final avg = serviceDays.isEmpty ? 0.0 : monthly / serviceDays.length;
      int totalEnroll = 0;
      bool anyEnroll = false;
      for (final d in _departments) {
        final e = _enrollmentFor(_deptId(d));
        if (e > 0) {
          totalEnroll += e;
          anyEnroll = true;
        }
      }
      final pct = anyEnroll && totalEnroll > 0
          ? (avg / totalEnroll) * 100
          : null;
      out.add([
        'GRAND TOTAL',
        monthly.toString(),
        serviceDays.length.toString(),
        avg.toStringAsFixed(2),
        anyEnroll ? totalEnroll.toString() : '-',
        pct != null ? '${pct.toStringAsFixed(2)}%' : '-',
      ]);
      return out;
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(20),
        build: (context) => [
          pw.Center(
            child: pw.Column(
              children: [
                pw.Text(
                  'NORTH EASTERN MINDANAO STATE UNIVERSITY - LIANGA CAMPUS',
                  style: pw.TextStyle(
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.Text(
                  'Daily Statistical Report on Library Attendance by Department',
                  style: pw.TextStyle(
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.Text(
                  'Month: $_monthLabel',
                  style: const pw.TextStyle(fontSize: 9),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 6),
          pw.Text(
            'Service days (days with recorded visits): ${serviceDaysOverall.length}   Count: time-in recorded (entered library), excludes voided. Per time-in.',
            style: const pw.TextStyle(fontSize: 7),
          ),
          pw.SizedBox(height: 8),
          for (int wi = 0; wi < weeks.length; wi++) ...[
            pw.Text(
              'Week ${wi + 1} - Daily Counts',
              style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 2),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontSize: 6.5,
                fontWeight: pw.FontWeight.bold,
              ),
              cellStyle: const pw.TextStyle(fontSize: 6.5),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.grey300,
              ),
              cellAlignment: pw.Alignment.center,
              headers: [
                'Department / College',
                for (final day in weeks[wi]) fmtDay(day),
                'Week Total',
              ],
              data: weekRows(weeks[wi]),
            ),
            pw.SizedBox(height: 8),
          ],
          pw.Text(
            'Monthly Summary (Totals, Averages, Attendance %)',
            style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 2),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(
              fontSize: 7,
              fontWeight: pw.FontWeight.bold,
            ),
            cellStyle: const pw.TextStyle(fontSize: 7),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            cellAlignment: pw.Alignment.center,
            headers: [
              'Department / College',
              'Monthly Total',
              'Service Days',
              'Daily Average',
              'Enrollment',
              'Attendance %',
            ],
            data: summaryRows(),
          ),
          pw.SizedBox(height: 10),
          pw.Text(
            'Prepared by: ____________________________    Date: ______________',
            style: const pw.TextStyle(fontSize: 8),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            'Note: Attendance % = (Daily Average / Official Enrollment) x 100. Enrollment saved per department/month.',
            style: pw.TextStyle(
              fontSize: 7,
              fontStyle: pw.FontStyle.italic,
            ),
          ),
        ],
      ),
    );
    await Printing.layoutPdf(onLayout: (format) async => doc.save());
  }

  Future<void> _pickMonth() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _monthStart,
      firstDate: DateTime(2020),
      lastDate: DateTime(DateTime.now().year + 2),
      helpText: 'Select any day in the report month',
    );
    if (picked == null) return;
    setState(() {
      _selectedYear = picked.year;
      _selectedMonth = picked.month;
    });
    await _loadReport();
  }

  @override
  Widget build(BuildContext context) {
    final weeks = _weeksInMonth();
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Statistical Report'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Print / Save PDF',
            onPressed: _loading ? null : _printReport,
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _loadReport,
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
                      onPressed: _loadReport,
                      child: const Text('TRY AGAIN'),
                    ),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _loadReport,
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
                            'Daily Statistical Report on Library Attendance by Department',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'NEMSU - Lianga Campus  •  Month: $_monthLabel',
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _pickMonth,
                                icon: const Icon(Icons.calendar_month),
                                label: const Text('Change Month'),
                              ),
                              FilledButton.icon(
                                onPressed: _printReport,
                                icon: const Icon(Icons.print),
                                label: const Text('Print / Save PDF'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildOverallSummary(),
                  const SizedBox(height: 12),
                  _buildChartsSection(),
                  const SizedBox(height: 12),
                  const Text(
                    'Per-Department Report (Daily counts by week, totals, averages, attendance %)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 8),
                  for (final d in _departments) _buildDeptCard(d, weeks),
                  const SizedBox(height: 16),
                  const Text(
                    'Note: Visit count = attendance records with a recorded time-in (excludes voided). Service days = days in the month with at least one recorded visit (auto). Save enrollment per department to compute Attendance %.',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildOverallSummary() {
    final all = _attendance.where(_countsAsEntered).toList();
    final serviceDays = _serviceDaysFor(all);
    final monthly = all.length;
    final avg = serviceDays.isEmpty ? 0.0 : monthly / serviceDays.length;
    Widget stat(String label, String value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey)),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: AppColors.primary,
          ),
        ),
      ],
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Wrap(
          spacing: 24,
          runSpacing: 10,
          children: [
            stat('Month Total (All)', '$monthly'),
            stat('Service Days (auto)', '${serviceDays.length}'),
            stat('Daily Average', avg.toStringAsFixed(2)),
            stat('Departments', '${_departments.length}'),
          ],
        ),
      ),
    );
  }

  Widget _buildChartsSection() {
    final studentDaily = <int, int>{};
    final facultyDaily = <int, int>{};

    for (final row in _attendance.where(_countsAsEntered)) {
      final d = _visitDate(row);
      if (d == null) continue;
      final up = row['user_profiles'];
      final map = up is Map
          ? Map<String, dynamic>.from(up)
          : (up is List && up.isNotEmpty && up.first is Map
                ? Map<String, dynamic>.from(up.first)
                : <String, dynamic>{});
      final role = map['role']?.toString();
      if (role == 'faculty') {
        facultyDaily[d.day] = (facultyDaily[d.day] ?? 0) + 1;
      } else {
        studentDaily[d.day] = (studentDaily[d.day] ?? 0) + 1;
      }
    }

    final deptItems = _departments.map((d) {
      final id = _deptId(d);
      final name = _deptName(d);
      final sStats = _computeStats(id, role: 'student');
      final fStats = _computeStats(id, role: 'faculty');
      final allStats = _computeStats(id);
      final avg = allStats['dailyAverage'] as double;
      final enroll = _enrollmentFor(id);
      final pct = enroll > 0 ? (avg / enroll) * 100 : null;
      return DepartmentChartItem(
        name: name,
        studentVisits: sStats['monthlyTotal'] as int,
        facultyVisits: fStats['monthlyTotal'] as int,
        attendancePercent: pct,
      );
    }).toList();

    return MonthlyAttendanceCharts(
      monthLabel: _monthLabel,
      daysInMonth: _monthEnd.day,
      studentDailyCounts: studentDaily,
      facultyDailyCounts: facultyDaily,
      departmentItems: deptItems,
    );
  }

  Widget _buildDeptCard(Map<String, dynamic> dept, List<List<DateTime>> weeks) {
    final id = _deptId(dept);
    final name = _deptName(dept);
    final stats = _computeStats(id);
    final perDay = stats['perDay'] as Map<DateTime, int>;
    final monthly = stats['monthlyTotal'] as int;
    final serviceDays = (stats['serviceDays'] as Set<DateTime>).length;
    final avg = stats['dailyAverage'] as double;
    final enroll = _enrollmentFor(id);
    final pct = enroll > 0 ? (avg / enroll) * 100 : null;
    final saving = _savingDeptId == id.toString();
    final studentMonthly =
        _computeStats(id, role: 'student')['monthlyTotal'] as int;
    final facultyMonthly =
        _computeStats(id, role: 'faculty')['monthlyTotal'] as int;
    String dayLabel(DateTime d) => '${d.month}/${d.day}';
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
            const SizedBox(height: 4),
            Text(
              'Students: $studentMonthly   Faculty: $facultyMonthly   (per time-in, entered only)',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 10),
            for (int wi = 0; wi < weeks.length; wi++) ...[
              Text(
                'Week ${wi + 1}',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 4),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowHeight: 32,
                  dataRowMinHeight: 28,
                  dataRowMaxHeight: 34,
                  columnSpacing: 18,
                  columns: [
                    for (final day in weeks[wi])
                      DataColumn(label: Text(dayLabel(day))),
                    const DataColumn(label: Text('Week Total')),
                  ],
                  rows: [
                    DataRow(
                      cells: [
                        for (final day in weeks[wi])
                          DataCell(
                            Text(
                              '${perDay[DateTime(day.year, day.month, day.day)] ?? 0}',
                            ),
                          ),
                        DataCell(Text('${_weekTotal(perDay, weeks[wi])}')),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
            const Divider(),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                _miniStat('Monthly Total', '$monthly'),
                _miniStat('Service Days (auto)', '$serviceDays'),
                _miniStat('Daily Average', avg.toStringAsFixed(2)),
                _miniStat(
                  'Attendance %',
                  pct != null ? '${pct.toStringAsFixed(2)}%' : '-',
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                SizedBox(
                  width: 180,
                  child: TextField(
                    controller: _enrollmentControllers[id],
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Official Enrollment',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton(
                  onPressed: saving ? null : () => _saveEnrollment(id),
                  child: Text(saving ? 'SAVING...' : 'SAVE'),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Save enrollment per dept/month for Attendance %.',
                    style: TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniStat(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey)),
        Text(
          value,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            color: AppColors.primary,
          ),
        ),
      ],
    );
  }
}
