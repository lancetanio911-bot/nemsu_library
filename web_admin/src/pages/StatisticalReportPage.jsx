import React, { useEffect, useMemo, useState } from 'react';
import {
  ArcElement,
  BarElement,
  CategoryScale,
  Chart as ChartJS,
  Legend,
  LinearScale,
  Tooltip,
} from 'chart.js';
import { Bar, Doughnut } from 'react-chartjs-2';
import { Download, Printer, Save } from 'lucide-react';
import { csvEscape, firstEmbedded, supabase } from '../supabaseClient';

ChartJS.register(
  CategoryScale,
  LinearScale,
  BarElement,
  ArcElement,
  Tooltip,
  Legend,
);

const ORDERED_DEPARTMENTS = [
  'BEED',
  'BSED-Science',
  'BSES',
  'BSBA-FM & BE',
  'BSCS',
  'BSHM',
  'BSFI',
  'BSMB',
  'FACULTY',
  'VISITOR',
];

export default function StatisticalReportPage({ notify }) {
  const now = new Date();
  const [monthValue, setMonthValue] = useState(
    `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`,
  );
  const [departments, setDepartments] = useState([]);
  const [attendance, setAttendance] = useState([]);
  const [visitors, setVisitors] = useState([]);
  const [enrollmentInputs, setEnrollmentInputs] = useState({});
  const [savingAll, setSavingAll] = useState(false);
  const [loading, setLoading] = useState(true);
  const [preparedBy, setPreparedBy] = useState('Library Encoder');
  const [notedBy, setNotedBy] = useState('School Librarian III');

  const [year, month] = monthValue.split('-').map(Number);
  const daysInMonth = new Date(year, month, 0).getDate();
  const monthStart = `${monthValue}-01`;
  const monthEnd = `${monthValue}-${String(daysInMonth).padStart(2, '0')}`;

  async function loadReport() {
    setLoading(true);
    try {
      const [deptRes, attRes, visRes, enrollRes] = await Promise.all([
        supabase.from('departments').select('id, department_name'),
        supabase
          .from('attendance')
          .select(
            'id, user_id, visit_date, time_in, attendance_status, user_profiles!inner(role, department_id)',
          )
          .gte('visit_date', monthStart)
          .lte('visit_date', monthEnd)
          .neq('attendance_status', 'voided')
          .limit(5000),
        supabase
          .from('visitor_logs')
          .select('id, visit_date, status')
          .gte('visit_date', monthStart)
          .lte('visit_date', monthEnd)
          .neq('status', 'voided'),
        supabase
          .from('department_enrollment')
          .select('department_id, enrolled_students')
          .eq('report_month', monthStart),
      ]);

      const rawDepts = deptRes.data || [];
      rawDepts.sort((a, b) => {
        const ia = ORDERED_DEPARTMENTS.indexOf(a.department_name);
        const ib = ORDERED_DEPARTMENTS.indexOf(b.department_name);
        if (ia !== -1 && ib !== -1) return ia - ib;
        if (ia !== -1) return -1;
        if (ib !== -1) return 1;
        return a.department_name.localeCompare(b.department_name);
      });

      const enrollMap = {};
      for (const row of enrollRes.data || []) {
        enrollMap[row.department_id] = String(row.enrolled_students ?? '');
      }

      setDepartments(rawDepts);
      setAttendance(attRes.data || []);
      setVisitors(visRes.data || []);
      setEnrollmentInputs(enrollMap);
    } catch (err) {
      notify(`Unable to load statistical report: ${err.message || err}`);
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    loadReport();
  }, [monthValue]);

  // Group days of the month into Weeks 1..5 (Mon-Sun style)
  const weeks = useMemo(() => {
    const out = [];
    let current = [];
    for (let d = 1; d <= daysInMonth; d++) {
      current.push(d);
      const weekday = new Date(year, month - 1, d).getDay();
      if (weekday === 0 || d === daysInMonth) {
        out.push(current);
        current = [];
      }
    }
    return out;
  }, [year, month, daysInMonth]);

  const computed = useMemo(() => {
    const serviceDaysSet = new Set();
    const dailyStudents = Array(daysInMonth + 1).fill(0);
    const dailyFaculty = Array(daysInMonth + 1).fill(0);
    const dailyVisitors = Array(daysInMonth + 1).fill(0);

    const facultyDept = departments.find(
      (d) => d.department_name.toUpperCase() === 'FACULTY',
    );
    const visitorDept = departments.find(
      (d) => d.department_name.toUpperCase() === 'VISITOR',
    );

    const perDeptDay = {};
    for (const d of departments) {
      perDeptDay[d.id] = Array(daysInMonth + 1).fill(0);
    }

    for (const r of attendance) {
      if (!r.visit_date) continue;
      const day = Number(String(r.visit_date).slice(8, 10));
      if (!day || day < 1 || day > daysInMonth) continue;
      serviceDaysSet.add(day);

      const up = firstEmbedded(r.user_profiles) || {};
      const role = up.role;
      if (role === 'faculty') {
        dailyFaculty[day] += 1;
      } else {
        dailyStudents[day] += 1;
      }

      let targetDeptId = up.department_id;
      if (role === 'faculty' && facultyDept) {
        targetDeptId = facultyDept.id;
      }
      if (targetDeptId && perDeptDay[targetDeptId]) {
        perDeptDay[targetDeptId][day] += 1;
      }
    }

    for (const v of visitors) {
      if (!v.visit_date) continue;
      const day = Number(String(v.visit_date).slice(8, 10));
      if (!day || day < 1 || day > daysInMonth) continue;
      serviceDaysSet.add(day);
      dailyVisitors[day] += 1;
      if (visitorDept && perDeptDay[visitorDept.id]) {
        perDeptDay[visitorDept.id][day] += 1;
      }
    }

    const serviceDays = serviceDaysSet.size;
    const rows = departments.map((dept) => {
      const counts = perDeptDay[dept.id] || Array(daysInMonth + 1).fill(0);
      const overallTotal = counts.reduce((a, b) => a + b, 0);
      const enrollees = Number(enrollmentInputs[dept.id]) || 0;
      const dailyAverage = serviceDays > 0 ? overallTotal / serviceDays : 0;
      const percentage = enrollees > 0 ? (dailyAverage / enrollees) * 100 : null;
      return {
        dept,
        counts,
        overallTotal,
        enrollees,
        dailyAverage,
        percentage,
      };
    });

    // Compute Rank by Percentage descending (matching Excel FM-LIBS-016)
    const rankable = rows
      .filter((r) => r.percentage !== null)
      .sort((a, b) => b.percentage - a.percentage);
    const rankMap = {};
    rankable.forEach((r, idx) => {
      rankMap[r.dept.id] = idx + 1;
    });

    const grandDayCounts = Array(daysInMonth + 1).fill(0);
    for (let d = 1; d <= daysInMonth; d++) {
      grandDayCounts[d] = dailyStudents[d] + dailyFaculty[d] + dailyVisitors[d];
    }
    const grandTotal = rows.reduce((a, r) => a + r.overallTotal, 0);
    const totalEnrollees = rows.reduce((a, r) => a + r.enrollees, 0);
    const grandDailyAvg = serviceDays > 0 ? grandTotal / serviceDays : 0;
    const grandPct =
      totalEnrollees > 0 ? (grandDailyAvg / totalEnrollees) * 100 : 0;

    return {
      serviceDays,
      dailyStudents,
      dailyFaculty,
      dailyVisitors,
      rows: rows.map((r) => ({ ...r, rank: rankMap[r.dept.id] ?? '-' })),
      grandDayCounts,
      grandTotal,
      totalEnrollees,
      grandDailyAvg,
      grandPct,
    };
  }, [departments, attendance, visitors, enrollmentInputs, daysInMonth]);

  async function saveEnrollments() {
    setSavingAll(true);
    try {
      const { data: authData } = await supabase.auth.getUser();
      const payload = departments.map((d) => ({
        department_id: d.id,
        report_month: monthStart,
        enrolled_students: Math.max(0, Number(enrollmentInputs[d.id]) || 0),
        updated_by: authData?.user?.id || null,
        updated_at: new Date().toISOString(),
      }));
      const { error } = await supabase
        .from('department_enrollment')
        .upsert(payload, { onConflict: 'department_id,report_month' });
      if (error) throw error;
      notify('Enrollment counts saved for this month.');
    } catch (err) {
      notify(`Failed to save enrollments: ${err.message || err}`);
    } finally {
      setSavingAll(false);
    }
  }

  function exportCsv() {
    const header = [
      'Department',
      ...Array.from({ length: daysInMonth }, (_, i) => `Day ${i + 1}`),
      'Over-all Total',
      'No. of Enrollees',
      'Daily Average',
      'Percentage',
      'Rank',
    ];
    const lines = [
      header.map(csvEscape).join(','),
      ...computed.rows.map((r) =>
        [
          r.dept.department_name,
          ...Array.from({ length: daysInMonth }, (_, i) => r.counts[i + 1]),
          r.overallTotal,
          r.enrollees,
          r.dailyAverage.toFixed(2),
          r.percentage !== null ? `${r.percentage.toFixed(2)}%` : '-',
          r.rank,
        ]
          .map(csvEscape)
          .join(','),
      ),
    ];
    const blob = new Blob([lines.join('\n')], { type: 'text/csv;charset=utf-8;' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `FM-LIBS-016_${monthValue}.csv`;
    a.click();
    URL.revokeObjectURL(url);
  }

  const dayLabels = Array.from({ length: daysInMonth }, (_, i) => String(i + 1));
  const dailyChartData = {
    labels: dayLabels,
    datasets: [
      {
        label: 'Students',
        data: dayLabels.map((d) => computed.dailyStudents[Number(d)]),
        backgroundColor: '#174a73',
      },
      {
        label: 'Faculty',
        data: dayLabels.map((d) => computed.dailyFaculty[Number(d)]),
        backgroundColor: '#0d9488',
      },
      {
        label: 'Visitors',
        data: dayLabels.map((d) => computed.dailyVisitors[Number(d)]),
        backgroundColor: '#f59e0b',
      },
    ],
  };

  const deptChartData = {
    labels: computed.rows.map((r) => r.dept.department_name),
    datasets: [
      {
        label: 'Monthly Visits',
        data: computed.rows.map((r) => r.overallTotal),
        backgroundColor: '#2563eb',
      },
    ],
  };

  const totalS = computed.dailyStudents.reduce((a, b) => a + b, 0);
  const totalF = computed.dailyFaculty.reduce((a, b) => a + b, 0);
  const totalV = computed.dailyVisitors.reduce((a, b) => a + b, 0);
  const splitData = {
    labels: ['Students', 'Faculty', 'Visitors'],
    datasets: [
      {
        data: [totalS, totalF, totalV],
        backgroundColor: ['#174a73', '#0d9488', '#f59e0b'],
      },
    ],
  };

  const monthHeading = new Date(year, month - 1, 1)
    .toLocaleString('en-US', { month: 'long', year: 'numeric' })
    .toUpperCase();

  return (
    <div>
      <div className="card no-print">
        <div className="row" style={{ justifyContent: 'space-between' }}>
          <div className="row">
            <label className="field">
              MONTH &amp; YEAR
              <input
                type="month"
                value={monthValue}
                onChange={(e) => setMonthValue(e.target.value)}
              />
            </label>
            <div style={{ paddingTop: 14, fontSize: 13 }}>
              <strong>Total Days of Service:</strong> {computed.serviceDays}
            </div>
          </div>
          <div className="row">
            <button
              type="button"
              className="btn btn-outline"
              onClick={saveEnrollments}
              disabled={savingAll}
            >
              <Save size={15} /> {savingAll ? 'Saving...' : 'Save Enrollees'}
            </button>
            <button type="button" className="btn btn-outline" onClick={exportCsv}>
              <Download size={15} /> Export CSV
            </button>
            <button type="button" className="btn" onClick={() => window.print()}>
              <Printer size={15} /> Print / PDF
            </button>
          </div>
        </div>
      </div>

      {/* CHARTS SECTION */}
      <div className="charts-grid no-print">
        <div className="card">
          <h3 className="card-title">Daily Library Attendance Chart — {monthHeading}</h3>
          <div style={{ height: 260 }}>
            <Bar
              data={dailyChartData}
              options={{
                responsive: true,
                maintainAspectRatio: false,
                scales: {
                  x: { stacked: true },
                  y: { stacked: true, beginAtZero: true, ticks: { precision: 0 } },
                },
              }}
            />
          </div>
        </div>

        <div className="card">
          <h3 className="card-title">Patron Share</h3>
          <div style={{ height: 260 }}>
            <Doughnut
              data={splitData}
              options={{ responsive: true, maintainAspectRatio: false }}
            />
          </div>
        </div>
      </div>

      <div className="card no-print">
        <h3 className="card-title">Department Visits Comparison</h3>
        <div style={{ height: 220 }}>
          <Bar
            data={deptChartData}
            options={{
              responsive: true,
              maintainAspectRatio: false,
              scales: { y: { beginAtZero: true, ticks: { precision: 0 } } },
            }}
          />
        </div>
      </div>

      {/* OFFICIAL FM-LIBS-016 TABLE */}
      <div className="card">
        <div style={{ textAlign: 'center', marginBottom: 12 }}>
          <div style={{ fontSize: 11, textAlign: 'right', color: 'var(--muted)' }}>
            FM-LIBS-016 / REV001 / 01.26.2023 / PAGE 1
          </div>
          <h2 style={{ margin: '2px 0', fontSize: 16 }}>
            Daily Statistical Report on Library Attendance By Department
          </h2>
          <div style={{ fontSize: 13 }}>
            <strong>{monthHeading}</strong> &nbsp;•&nbsp; Total Days of Service:{' '}
            <strong>{computed.serviceDays}</strong>
          </div>
        </div>

        {loading ? (
          <p>Loading statistical report...</p>
        ) : (
          <div className="table-wrap">
            <table className="excel-table">
              <thead>
                <tr>
                  <th>Department</th>
                  {weeks.map((week, wi) => (
                    <React.Fragment key={wi}>
                      {week.map((day) => (
                        <th key={day}>{day}</th>
                      ))}
                      <th className="week-total-col">W{wi + 1}</th>
                    </React.Fragment>
                  ))}
                  <th>Over-all Total</th>
                  <th>No. of Enrollees</th>
                  <th>Daily Average</th>
                  <th>Percentage</th>
                  <th>Rank</th>
                </tr>
              </thead>
              <tbody>
                {computed.rows.map((r) => (
                  <tr key={r.dept.id}>
                    <td>{r.dept.department_name}</td>
                    {weeks.map((week, wi) => {
                      const wSum = week.reduce((sum, d) => sum + r.counts[d], 0);
                      return (
                        <React.Fragment key={wi}>
                          {week.map((day) => (
                            <td key={day}>{r.counts[day] || ''}</td>
                          ))}
                          <td className="week-total-col">{wSum}</td>
                        </React.Fragment>
                      );
                    })}
                    <td>
                      <strong>{r.overallTotal}</strong>
                    </td>
                    <td>
                      <input
                        type="number"
                        min="0"
                        value={enrollmentInputs[r.dept.id] ?? ''}
                        onChange={(e) =>
                          setEnrollmentInputs((prev) => ({
                            ...prev,
                            [r.dept.id]: e.target.value,
                          }))
                        }
                        style={{ width: 68, padding: '3px 5px', textAlign: 'center' }}
                      />
                    </td>
                    <td>{r.dailyAverage.toFixed(2)}</td>
                    <td>{r.percentage !== null ? `${r.percentage.toFixed(2)}%` : '—'}</td>
                    <td>
                      <strong>{r.rank}</strong>
                    </td>
                  </tr>
                ))}

                <tr style={{ background: '#f8fafc', fontWeight: 700 }}>
                  <td>Total</td>
                  {weeks.map((week, wi) => {
                    const wSum = week.reduce(
                      (sum, d) => sum + computed.grandDayCounts[d],
                      0,
                    );
                    return (
                      <React.Fragment key={wi}>
                        {week.map((day) => (
                          <td key={day}>{computed.grandDayCounts[day] || 0}</td>
                        ))}
                        <td className="week-total-col">{wSum}</td>
                      </React.Fragment>
                    );
                  })}
                  <td>{computed.grandTotal}</td>
                  <td>{computed.totalEnrollees}</td>
                  <td>{computed.grandDailyAvg.toFixed(2)}</td>
                  <td>{computed.grandPct.toFixed(2)}%</td>
                  <td>—</td>
                </tr>
              </tbody>
            </table>
          </div>
        )}

        <div className="row" style={{ justifyContent: 'space-between', marginTop: 18, fontSize: 12 }}>
          <div>
            <strong>Formula:</strong> Daily Average = Over-All Total / Total Days of Service &nbsp;|&nbsp; Percentage = (Daily Average / No. of Enrollees) × 100
          </div>
          <div className="row">
            <label className="field">
              Prepared by:
              <input
                value={preparedBy}
                onChange={(e) => setPreparedBy(e.target.value)}
                style={{ padding: '4px 8px', fontSize: 12 }}
              />
            </label>
            <label className="field">
              Noted by:
              <input
                value={notedBy}
                onChange={(e) => setNotedBy(e.target.value)}
                style={{ padding: '4px 8px', fontSize: 12 }}
              />
            </label>
          </div>
        </div>
      </div>
    </div>
  );
}
