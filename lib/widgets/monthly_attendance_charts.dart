import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_colors.dart';

/// Visual charts for the monthly library statistical report:
/// 1) Daily Attendance Bar Chart (Students vs Faculty across the month)
/// 2) Department Comparison Horizontal Bar Chart
/// 3) Student vs Faculty Share Summary
class MonthlyAttendanceCharts extends StatelessWidget {
  final String monthLabel;
  final int daysInMonth;
  final Map<int, int> studentDailyCounts;
  final Map<int, int> facultyDailyCounts;
  final List<DepartmentChartItem> departmentItems;

  const MonthlyAttendanceCharts({
    super.key,
    required this.monthLabel,
    required this.daysInMonth,
    required this.studentDailyCounts,
    required this.facultyDailyCounts,
    required this.departmentItems,
  });

  @override
  Widget build(BuildContext context) {
    final totalStudents = studentDailyCounts.values.fold<int>(0, (a, b) => a + b);
    final totalFaculty = facultyDailyCounts.values.fold<int>(0, (a, b) => a + b);
    final totalVisits = totalStudents + totalFaculty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildDailyTrendCard(totalStudents, totalFaculty, totalVisits),
        const SizedBox(height: 12),
        _buildDepartmentComparisonCard(),
      ],
    );
  }

  Widget _buildDailyTrendCard(int students, int faculty, int total) {
    int maxDayTotal = 1;
    for (int d = 1; d <= daysInMonth; d++) {
      final sum = (studentDailyCounts[d] ?? 0) + (facultyDailyCounts[d] ?? 0);
      if (sum > maxDayTotal) maxDayTotal = sum;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.bar_chart, color: AppColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Daily Attendance Chart — $monthLabel',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                _legendDot(AppColors.primary, 'Students ($students)'),
                _legendDot(Colors.teal, 'Faculty ($faculty)'),
              ],
            ),
            const SizedBox(height: 12),
            if (total == 0)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: Text(
                    'No attendance visits recorded for this month yet.',
                    style: TextStyle(color: Colors.grey),
                  ),
                ),
              )
            else ...[
              SizedBox(
                height: 185,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (int day = 1; day <= daysInMonth; day++)
                        _dayBar(day, maxDayTotal),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _buildRatioBar(students, faculty, total),
            ],
          ],
        ),
      ),
    );
  }

  Widget _dayBar(int day, int maxDayTotal) {
    final s = studentDailyCounts[day] ?? 0;
    final f = facultyDailyCounts[day] ?? 0;
    final sum = s + f;
    const maxBarHeight = 128.0;
    final totalHeight = sum == 0 ? 0.0 : math.max(4.0, (sum / maxDayTotal) * maxBarHeight);
    final facultyHeight = sum == 0 ? 0.0 : (f / sum) * totalHeight;
    final studentHeight = totalHeight - facultyHeight;

    return Tooltip(
      message: 'Day $day: $sum visit(s) ($s students, $f faculty)',
      child: SizedBox(
        width: 24,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (sum > 0)
              Text(
                '$sum',
                style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w600),
              ),
            const SizedBox(height: 3),
            Container(
              width: 14,
              height: maxBarHeight,
              alignment: Alignment.bottomCenter,
              decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (facultyHeight > 0)
                    Container(
                      width: 14,
                      height: facultyHeight,
                      decoration: BoxDecoration(
                        color: Colors.teal,
                        borderRadius: BorderRadius.vertical(
                          top: const Radius.circular(4),
                          bottom: studentHeight == 0
                              ? const Radius.circular(4)
                              : Radius.zero,
                        ),
                      ),
                    ),
                  if (studentHeight > 0)
                    Container(
                      width: 14,
                      height: studentHeight,
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.vertical(
                          top: facultyHeight == 0
                              ? const Radius.circular(4)
                              : Radius.zero,
                          bottom: const Radius.circular(4),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 5),
            Text(
              '$day',
              style: const TextStyle(fontSize: 10, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRatioBar(int students, int faculty, int total) {
    final studentPct = total == 0 ? 0.0 : (students / total) * 100;
    final facultyPct = total == 0 ? 0.0 : (faculty / total) * 100;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Students: ${studentPct.toStringAsFixed(1)}%',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            Text(
              'Faculty: ${facultyPct.toStringAsFixed(1)}%',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 10,
            child: Row(
              children: [
                if (students > 0)
                  Expanded(
                    flex: students,
                    child: Container(color: AppColors.primary),
                  ),
                if (faculty > 0)
                  Expanded(
                    flex: faculty,
                    child: Container(color: Colors.teal),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDepartmentComparisonCard() {
    final sorted = [...departmentItems]
      ..sort((a, b) => b.totalVisits.compareTo(a.totalVisits));
    int maxDept = 1;
    for (final item in sorted) {
      if (item.totalVisits > maxDept) maxDept = item.totalVisits;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.pie_chart_outline, color: AppColors.primary),
                SizedBox(width: 8),
                Text(
                  'Department / College Comparison',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (sorted.isEmpty)
              const Text(
                'No departments found.',
                style: TextStyle(color: Colors.grey),
              )
            else
              ...sorted.map((item) {
                final ratio = maxDept == 0 ? 0.0 : item.totalVisits / maxDept;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.name,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            '${item.totalVisits} visit(s)'
                            '${item.attendancePercent != null ? '  •  ${item.attendancePercent!.toStringAsFixed(1)}%' : ''}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: LinearProgressIndicator(
                          value: ratio,
                          minHeight: 10,
                          backgroundColor: Colors.grey.shade200,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Students: ${item.studentVisits}  •  Faculty: ${item.facultyVisits}',
                        style: const TextStyle(fontSize: 11, color: Colors.grey),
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

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    );
  }
}

class DepartmentChartItem {
  final String name;
  final int studentVisits;
  final int facultyVisits;
  final double? attendancePercent;

  const DepartmentChartItem({
    required this.name,
    required this.studentVisits,
    required this.facultyVisits,
    this.attendancePercent,
  });

  int get totalVisits => studentVisits + facultyVisits;
}
